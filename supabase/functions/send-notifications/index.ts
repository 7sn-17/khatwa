// Supabase Edge Function: send-notifications (PRD §12, §15.2)
//
// The only thing that talks to Firebase. It drains pending rows from
// `notifications_log` over FCM HTTP v1, renders the Arabic text, and writes the
// outcome back into the log. Batch work, never a loop per member
// (PRD §3.2.4).
//
// It is called by:
//   * the pg_cron dispatcher `khatwa_notify_dispatch` — the 06:00 wird, the
//     afternoon reminder and the 10 PM warning (PRD §12.1), and
//   * one async poke per real completion — so "a friend finished" arrives at
//     once (PRD §12.2.5).
//
// Secrets: FIREBASE_SERVICE_ACCOUNT — the Firebase service-account JSON for
// project `khatwa-quran`. Without it the queue is left untouched and the
// function reports `not_configured`, so nothing is lost while it is being set
// up (no notification is ever marked failed just because a secret is missing).

import { createClient } from "npm:@supabase/supabase-js@2";

const SEND_LIMIT = 200;
const CONCURRENCY = 8;
const MAX_ATTEMPTS = 3;
// One drain runs at a time (the DB slot stops concurrent invocations from
// double-sending), but a poke that lands during a drain now waits for its turn
// instead of being dropped, so a burst of completions never leaves a
// "a friend finished" row sitting until the 15-minute catch-up dispatcher.
const THROTTLE_SECONDS = 3;
const CLAIM_ATTEMPTS = 6;
const CLAIM_DELAY_MS = 1000;

type PendingRow = {
  id: number;
  user_id: string;
  group_id: string | null;
  type: string;
  day: string;
  data: Record<string, unknown>;
  attempts: number;
};

type ServiceAccount = {
  project_id: string;
  client_email: string;
  private_key: string;
};

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

// --------------------------------------------------------------------------
// Text (Arabic only for now, per PRD §1; the sender owns it so the app can be
// localised later without touching the database).
// --------------------------------------------------------------------------
function fill(template: string, vars: Record<string, unknown>): string {
  return template.replace(/\{(\w+)\}/g, (match, key: string) =>
    key in vars && vars[key] != null ? String(vars[key]) : match
  );
}

function render(row: PendingRow): { title: string; body: string } {
  const d = row.data ?? {};
  switch (row.type) {
    case "wird":
      // No "this reminder was late" note: the person using the app must never
      // read the server's own scheduling details (owner's decision, PRD §12.5).
      return {
        title: "وِرد اليوم",
        body: fill(
          "صفحات اليوم {start_page}–{end_page} في «{group_name}».",
          d,
        ),
      };
    case "afternoon":
      return {
        title: "وِردك اليوم لم يكتمل بعد",
        body: fill(
          "صفحات اليوم {start_page}–{end_page} في «{group_name}» ما زالت بانتظارك.",
          d,
        ),
      };
    case "warning":
      return {
        title: "بقي القليل على نهاية اليوم",
        body: fill(
          "لم تُتمّ وِردك بعد: صفحات {start_page}–{end_page} في «{group_name}». أنهِه قبل منتصف الليل لتحافظ على سلسلتك.",
          d,
        ),
      };
    case "friend_finished":
      return {
        title: fill("{name} أتمّ وِرده اليوم", d),
        body: "أنهِ وِردك أنت أيضًا، وكن معه في الصف.",
      };
    case "friend_bid":
      return {
        title: fill("{name} زايد اليوم", d),
        body: fill(
          "{name} قرأ {extra_pages} صفحات إضافية بعد وِرده.",
          d,
        ),
      };
    case "winner":
      return {
        title: fill("فائز اليوم: {name}", d),
        body: fill(
          "{name} تصدّر المجموعة بـ {points} نقطة، بعد {pages} صفحات أنهى {time}.",
          d,
        ),
      };
    case "group_frozen":
      return {
        title: "سلسلة المجموعة لم تنكسر",
        body: "لم يكتمل وِرد أمس، فحُفظت السلسلة كما هي: لم تزد ولم تنكسر.",
      };
    case "freeze_available":
      return {
        title: "أصبح بإمكانك التجميد",
        body: fill(
          "رصيدك {balance} نقطة، ويمكنك الحصول على تجميد من بطاقة الوِرد.",
          d,
        ),
      };
    case "nudge":
      return {
        title: fill("تذكير من {name}", d),
        body: fill("{name} يذكّرك بإتمام وِردك اليوم.", d),
      };
    case "member_joined":
      return {
        title: fill("{name} انضم إلى «{group}»", d),
        body: "رحّبوا به، وليكن وِرده معكم.",
      };
    case "member_left":
      return {
        title: fill("{name} غادر «{group}»", d),
        body: "خرج من المجموعة، وسلسلة المجموعة كما هي.",
      };
    case "member_kicked":
      return Boolean(d.target)
        ? {
            title: fill("انتهت عضويتك في «{group}»", d),
            body: "لم تعُد عضوًا في هذه المجموعة.",
          }
        : {
            title: fill("{name} أُخرج من «{group}»", d),
            body: "أخرجه مدير المجموعة.",
          };
    case "member_banned":
      return Boolean(d.target)
        ? {
            title: fill("تم حظرك من «{group}»", d),
            body: "لا يمكنك الانضمام إلى هذه المجموعة مجددًا.",
          }
        : {
            title: fill("{name} حُظر في «{group}»", d),
            body: "حظره مدير المجموعة.",
          };
    case "join_requested":
      return {
        title: fill("طلب انضمام إلى «{group}»", d),
        body: fill(
          "{name} طلب الانضمام إلى المجموعة، والقرار قرارك.",
          d,
        ),
      };
    case "join_approved":
      return {
        title: fill("تمت الموافقة على انضمامك إلى «{group}»", d),
        body: "مرحبًا بك معنا، وِرد اليوم بانتظارك.",
      };
    case "join_rejected":
      return {
        title: fill("لم تتم الموافقة على انضمامك إلى «{group}»", d),
        body: "لم يوافق مدير المجموعة على طلبك هذه المرة.",
      };
    case "report_received":
      return {
        title: "بلاغ جديد للمراجعة",
        body: fill("وصل بلاغ في «{group}» بسبب: {reason}.", d),
      };
    case "usage_alert":
      return {
        title: "تنبيه استهلاك الخطة المجانية",
        body: fill("{metric} بلغ {percent}% من الحد المجاني ({limit}).", d),
      };
    default:
      return { title: "خطوة", body: "" };
  }
}
function base64url(bytes: Uint8Array): string {
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

function pemToDer(pem: string): Uint8Array {
  const body = pem
    .replace(/\\n/g, "\n")
    .replace(/-----BEGIN PRIVATE KEY-----/, "")
    .replace(/-----END PRIVATE KEY-----/, "")
    .replace(/\s+/g, "");
  const binary = atob(body);
  const der = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) der[i] = binary.charCodeAt(i);
  return der;
}

let cachedToken: { value: string; expiresAt: number } | null = null;

async function accessToken(sa: ServiceAccount): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  if (cachedToken && cachedToken.expiresAt - 60 > now) return cachedToken.value;

  const key = await crypto.subtle.importKey(
    "pkcs8",
    pemToDer(sa.private_key),
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const encoder = new TextEncoder();
  const unsigned = `${base64url(encoder.encode(JSON.stringify({
    alg: "RS256",
    typ: "JWT",
  })))}.${
    base64url(encoder.encode(JSON.stringify({
      iss: sa.client_email,
      scope: "https://www.googleapis.com/auth/firebase.messaging",
      aud: "https://oauth2.googleapis.com/token",
      iat: now,
      exp: now + 3600,
    })))
  }`;
  const signature = await crypto.subtle.sign(
    "RSASSA-PKCS1-v1_5",
    key,
    encoder.encode(unsigned),
  );
  const assertion = `${unsigned}.${base64url(new Uint8Array(signature))}`;

  const response = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion,
    }),
  });
  if (!response.ok) {
    throw new Error(`oauth_failed:${response.status}:${await response.text()}`);
  }
  const payload = await response.json() as {
    access_token: string;
    expires_in: number;
  };
  cachedToken = {
    value: payload.access_token,
    expiresAt: now + payload.expires_in,
  };
  return cachedToken.value;
}

type SendOutcome =
  | { kind: "sent" }
  | { kind: "transient"; error: string }
  | { kind: "permanent"; error: string; dropToken?: boolean };

async function sendOne(
  sa: ServiceAccount,
  token: string,
  bearer: string,
  title: string,
  body: string,
  data: Record<string, string>,
): Promise<SendOutcome> {
  const response = await fetch(
    `https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`,
    {
      method: "POST",
      headers: {
        Authorization: `Bearer ${bearer}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        message: {
          token,
          notification: { title, body },
          data,
          android: { priority: "high" },
        },
      }),
    },
  );

  if (response.ok) return { kind: "sent" };

  const text = await response.text();
  const status = (() => {
    try {
      return (JSON.parse(text) as {
        error?: { status?: string; message?: string };
      }).error?.status ?? "";
    } catch {
      return "";
    }
  })();

  if (status === "UNREGISTERED" || status === "NOT_FOUND" ||
    status === "SENDER_ID_MISMATCH") {
    return { kind: "permanent", error: status, dropToken: true };
  }
  if (status === "INVALID_ARGUMENT") {
    return { kind: "permanent", error: status };
  }
  return {
    kind: "transient",
    error: `${response.status}${status ? `:${status}` : ""}`,
  };
}

async function inBatches<T>(
  items: T[],
  size: number,
  work: (item: T) => Promise<void>,
): Promise<void> {
  for (let i = 0; i < items.length; i += size) {
    await Promise.all(items.slice(i, i + size).map(work));
  }
}

function sleep(ms: number): Promise<void> {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

Deno.serve(async (req: Request) => {
  if (req.method !== "POST") return json({ error: "method_not_allowed" }, 405);

  const url = Deno.env.get("SUPABASE_URL")!;
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  const admin = createClient(url, serviceKey, {
    auth: { persistSession: false },
  });

  // The endpoint is reachable without a JWT, so the single-drain slot lives in
  // the database where it cannot be bypassed. If another drain holds it, wait
  // for it (a few seconds) instead of 429-ing, so this poke is not dropped and
  // its rows are picked up by the next drain without waiting for the dispatcher.
  let claimed = false;
  for (let attempt = 0; attempt < CLAIM_ATTEMPTS && !claimed; attempt++) {
    const { data } = await admin.rpc("claim_notifier_slot", {
      p_seconds: THROTTLE_SECONDS,
    });
    claimed = data === true;
    if (!claimed && attempt < CLAIM_ATTEMPTS - 1) {
      await sleep(CLAIM_DELAY_MS);
    }
  }
  if (!claimed) return json({ ok: false, reason: "throttled" }, 429);

  const raw = Deno.env.get("FIREBASE_SERVICE_ACCOUNT");
  if (!raw) {
    // Fail soft: leave every pending row alone so the next run (after the
    // secret is added) still sends it.
    return json({ ok: false, reason: "not_configured" }, 200);
  }
  let sa: ServiceAccount;
  try {
    sa = JSON.parse(raw) as ServiceAccount;
  } catch {
    return json({ ok: false, reason: "bad_service_account" }, 500);
  }

  const { data: rows, error: readError } = await admin
    .from("notifications_log")
    .select("id, user_id, group_id, type, day, data, attempts")
    .eq("status", "pending")
    .order("id")
    .limit(SEND_LIMIT);
  if (readError) return json({ error: readError.message }, 500);
  if (!rows || rows.length === 0) {
    return json({ ok: true, sent: 0, failed: 0, skipped: 0, reason: "empty" });
  }

  const pending = rows as PendingRow[];
  const userIds = [...new Set(pending.map((row) => row.user_id))];
  const { data: tokenRows } = await admin
    .from("device_tokens")
    .select("token, user_id")
    .in("user_id", userIds);

  const tokensByUser = new Map<string, string[]>();
  for (const row of tokenRows ?? []) {
    const list = tokensByUser.get(row.user_id) ?? [];
    list.push(row.token);
    tokensByUser.set(row.user_id, list);
  }

  const today = new Date(Date.now() + 3 * 60 * 60 * 1000)
    .toISOString()
    .slice(0, 10);
  let bearer: string;
  try {
    bearer = await accessToken(sa);
  } catch (error) {
    return json({ ok: false, reason: "auth_failed", error: `${error}` }, 500);
  }

  const dropped = new Set<string>();
  let sent = 0;
  let failed = 0;
  let skipped = 0;

  await inBatches(pending, CONCURRENCY, async (row) => {
    const attempts = row.attempts + 1;
    const patch = (fields: Record<string, unknown>) =>
      admin.from("notifications_log").update({
        attempts,
        ...fields,
      }).eq("id", row.id);

    // Nothing goes out after midnight: a row from an earlier day is dropped.
    if (row.day < today) {
      skipped++;
      await patch({ status: "skipped", error: "stale_day" });
      return;
    }

    const tokens = tokensByUser.get(row.user_id) ?? [];
    if (tokens.length === 0) {
      skipped++;
      await patch({ status: "skipped", error: "no_device" });
      return;
    }

    const text = render(row);
    const data: Record<string, string> = { type: row.type };
    if (row.group_id) data.group_id = row.group_id;

    const outcomes = await Promise.all(
      tokens.map((token) => sendOne(sa, token, bearer, text.title, text.body, data)),
    );
    for (const [index, outcome] of outcomes.entries()) {
      if (outcome.kind === "permanent" && outcome.dropToken) {
        dropped.add(tokens[index]);
      }
    }

    const errors = outcomes
      .filter((outcome) => outcome.kind !== "sent")
      .map((outcome) => `${outcome.kind}:${"error" in outcome ? outcome.error : ""}`);

    if (outcomes.some((outcome) => outcome.kind === "sent")) {
      sent++;
      await patch({
        status: "sent",
        title: text.title,
        body: text.body,
        error: errors.length ? errors.join(",") : null,
        sent_at: new Date().toISOString(),
      });
      return;
    }

    // Everything failed. Retry a transient failure a couple of times, then give
    // up so a stuck row cannot block the queue forever.
    const transient = outcomes.every((outcome) => outcome.kind === "transient");
    if (transient && attempts < MAX_ATTEMPTS) {
      await patch({ status: "pending", error: errors.join(",") });
      return;
    }
    failed++;
    await patch({ status: "failed", error: errors.join(",") });
  });

  if (dropped.size > 0) {
    await admin.from("device_tokens").delete().in("token", [...dropped]);
  }

  return json({ ok: true, sent, failed, skipped, dropped: dropped.size });
});
