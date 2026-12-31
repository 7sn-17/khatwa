// Supabase Edge Function: send-notifications (PRD §12, §15.2)
//
// The only thing that talks to Firebase. It drains pending rows from
// `notifications_log` over FCM HTTP v1, renders the Arabic text, and writes the
// outcome back into the log. Batch work, never a loop per member
// (PRD §3.2.4).
//
// Addressing. FCM now targets an app instance by its **Firebase Installation
// ID (FID)**: `message.fid`, not the deprecated `message.token` (which still
// accepts an FID only as a migration courtesy). The row in `device_tokens` is
// that FID, uploaded by the app on every `onRegistered` callback.
//
// Two kinds of delivery live here. A pushed row goes over FCM HTTP v1. A row
// that **cannot be pushed at all** is **rendered and marked sent without FCM**
// so it still reaches the member's inbox: a push that cannot go out must never
// make the whole notification vanish, which is exactly what a `skipped` row did
// (the inbox only reads `sent`). "Cannot be pushed" covers a row with no
// registered device, a member whose only FID FCM answers `NOT_FOUND` for (their
// app was reinstalled and the dead row had not been dropped yet — until
// 2026-12-18 those rows were written `failed` and the apology broadcast would
// have vanished for them too), and a transient failure that outlived its
// retries. The same path carries `push_enabled = false` rows (the
// friend-finished tail), so a big group's news arrives without an interruption.
//
// Deployment: this function **must be deployed with `verify_jwt: false`**. The
// database calls it through `poke_notifier()` → `pg_net`, with no Authorization
// header, and `public.claim_notifier_slot` is what keeps one drain running at a
// time. A redeploy with the default (`true`) is refused with
// `401 UNAUTHORIZED_NO_AUTH_HEADER` before this code runs at all — that is how
// every push was silenced from 2026-12-15 00:19 to 2026-12-18 (deployed v21).
// `supabase/config.toml` pins the setting for the CLI; the MCP deploy must pass
// `verify_jwt: false` explicitly.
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
// The slot is held for the drain's whole lifetime and released when it ends:
// a 3-second window was shorter than a real drain (200 rows over FCM), so a
// poke could claim mid-flight and a second drain would send the same rows
// again. A crash frees it after this many seconds.
const CLAIM_SECONDS = 60;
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
  push_enabled?: boolean;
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
/// Values that are a **person's or a group's own words**, not a number: a name
/// ("John Smith"), a group name, a reason, an admin's message. They are wrapped
/// in a first-strong isolate (`FSI` … `PDI`) before they are dropped into an
/// Arabic sentence, because a Latin name inside Arabic otherwise reorders the
/// sentence around it — a leading English name even flips the whole Android
/// notification to left-to-right (owner's report, 2026-12-12). The isolate lets
/// the run pick its own direction (Arabic stays Arabic, Latin becomes LTR) and
/// never leaks into the text beside it.
const ISOLATED_KEYS = new Set([
  "name",
  "group",
  "group_name",
  "reported",
  "reason",
  "message",
  "metric",
]);

/// Substitutes `{key}` placeholders, isolating the user-authored ones.
function fill(template: string, vars: Record<string, unknown>): string {
  return template.replace(/\{(\w+)\}/g, (match, key: string) => {
    if (!(key in vars) || vars[key] == null) return match;
    const value = String(vars[key]);
    return ISOLATED_KEYS.has(key) ? `\u2068${value}\u2069` : value;
  });
}

/// Standard Gregorian month names used in every notification date.
const ARABIC_GREGORIAN_MONTHS = [
  "يناير",
  "فبراير",
  "مارس",
  "أبريل",
  "مايو",
  "يونيو",
  "يوليو",
  "أغسطس",
  "سبتمبر",
  "أكتوبر",
  "نوفمبر",
  "ديسمبر",
];

/// A Gregorian date in Damascus as `28 ديسمبر 2026`, never a Levantine month
/// name and never dependent on the device locale.
function damascusDateText(instant: Date): string {
  try {
    const parts = new Intl.DateTimeFormat("en-CA", {
      timeZone: "Asia/Damascus",
      year: "numeric",
      month: "2-digit",
      day: "2-digit",
    }).formatToParts(instant);
    const value = (type: string) =>
      parts.find((part) => part.type === type)?.value ?? "";
    const year = value("year");
    const month = Number(value("month"));
    const day = Number(value("day"));
    if (!year || !Number.isFinite(month) || month < 1 || month > 12) {
      return instant.toISOString().slice(0, 10);
    }
    return `${day} ${ARABIC_GREGORIAN_MONTHS[month - 1]} ${year}`;
  } catch {
    return instant.toISOString().slice(0, 10);
  }
}

/// Natural Arabic point count for a deduction: `عشر نقاط`, `خمس وعشرون نقطة`,
/// `نقطة واحدة`. Falls back to digits above 100.
function arabicPointsCount(amount: number): string {
  const n = Math.trunc(amount);
  if (!Number.isFinite(n) || n <= 0) return "نقاط";
  if (n === 1) return "نقطة واحدة";
  if (n === 2) return "نقطتان";
  const small = [
    "",
    "",
    "",
    "ثلاث",
    "أربع",
    "خمس",
    "ست",
    "سبع",
    "ثماني",
    "تسع",
    "عشر",
  ];
  if (n <= 10) return `${small[n]} نقاط`;
  const teens = [
    "",
    "إحدى عشرة",
    "اثنتا عشرة",
    "ثلاث عشرة",
    "أربع عشرة",
    "خمس عشرة",
    "ست عشرة",
    "سبع عشرة",
    "ثماني عشرة",
    "تسع عشرة",
  ];
  if (n <= 19) return `${teens[n - 10]} نقطة`;
  if (n < 100) {
    const tens = [
      "",
      "عشر",
      "عشرين",
      "ثلاثين",
      "أربعين",
      "خمسين",
      "ستين",
      "سبعين",
      "ثمانين",
      "تسعين",
    ];
    const ten = Math.floor(n / 10);
    const unit = n % 10;
    if (unit === 0) return `${tens[ten]} نقطة`;
    if (unit === 1) return `إحدى و${tens[ten]} نقطة`;
    if (unit === 2) return `اثنتان و${tens[ten]} نقطة`;
    return `${small[unit]} و${tens[ten]} نقطة`;
  }
  if (n === 100) return "مئة نقطة";
  return `${n} نقطة`;
}

/// The metric's own name, in the app's words: a usage alert must never make the
/// admin read a column name.
const USAGE_METRICS: Record<string, string> = {
  db_bytes: "حجم قاعدة البيانات",
  mau: "المستخدمون النشطون شهريًا",
  edge_invocations: "استدعاءات الدوال",
  realtime_messages: "رسائل اللحظية",
  realtime_peak_connections: "أعلى اتصالات متزامنة",
  egress_bytes: "حجم نقل البيانات",
};

/// A byte count in the unit a person reads — bytes, kB, MB or GB, one decimal at
/// most. Digits stay Latin (the app's own convention); only the unit is Arabic.
function humanBytes(value: unknown): string {
  const bytes = Number(value);
  if (!Number.isFinite(bytes) || bytes <= 0) return "غير معروف";
  const mb = bytes / (1024 * 1024);
  if (mb >= 1024) return `${one(mb / 1024)} جيجابايت`;
  if (mb >= 1) return `${one(mb)} ميجابايت`;
  const kb = bytes / 1024;
  if (kb >= 1) return `${one(kb)} كيلوبايت`;
  return `${bytes} بايت`;
}

function one(n: number): number {
  return Math.round(n * 10) / 10;
}

function render(row: PendingRow): { title: string; body: string } {
  const d = row.data ?? {};
  switch (row.type) {
    case "wird":
      return {
        title: fill("وِرد اليوم", d),
        // The reminder may go out late, but the user never reads the
        // server's own scheduling details (owner's decision).
        body: fill("صفحات اليوم: {start_page}–{end_page} في «{group_name}»", d),
      };
    case "afternoon":
      return {
        title: fill("تذكير: وِردك لم يكتمل", d),
        body: fill(
          "ما زالت صفحات اليوم {start_page}–{end_page} في «{group_name}» بانتظارك.",
          d,
        ),
      };
    case "warning":
      return {
        title: "آخر تنبيه قبل منتصف الليل",
        body: fill(
          "بقي ساعتان على نهاية اليوم، ولم تُتمّ وِردك ({start_page}–{end_page}).",
          d,
        ),
      };
    case "friend_finished":
      return {
        title: fill("{name} أتمّ وِرده", d),
        body: fill("{name} أنهى وِرد اليوم. لا تتأخّر أنت أيضًا.", d),
      };
    case "friend_bid": {
      if (d.is_addition === true) {
        const pages = Number(d.extra_pages);
        const phrase = pages === 1
          ? "بصفحة واحدة"
          : pages === 2
          ? "بصفحتين"
          : `بـ${Number.isFinite(pages) ? pages : 0} صفحات`;
        return {
          title: fill("{name} زايد فوق مزايدته", d),
          body: fill(
            `{name} زايد فوق مزايدته ${phrase} — لا تتأخّر أنت أيضًا.`,
            d,
          ),
        };
      }
      return {
        title: fill("{name} زايد اليوم", d),
        body: fill("{name} زايد +{extra_pages} صفحات — لا تتأخّر أنت أيضًا.", d),
      };
    }
    case "group_frozen":
      return {
        title: "تجمّدت سلسلة المجموعة",
        body: "لم يكتمل اليوم، فوقفت السلسلة مكانها ولم تنكسر.",
      };
    case "group_broken":
      return {
        title: fill("انكسرت سلسلة «{group}»", d),
        body: fill(
          "بعد {days} من الأيام، انكسرت سلسلة المجموعة. ابدأوا من جديد اليوم.",
          d,
        ),
      };
    case "streak_broken":
      return {
        title: "انكسرت سلسلتك",
        body: fill(
          "انكسرت سلسلتك في «{group}» بعد {days} من الأيام. ابدأ من جديد اليوم.",
          d,
        ),
      };
    case "freeze_available":
      return {
        title: "صار عندك تجميد",
        body: fill("بلغ رصيدك {balance} نقطة — يمكنك الحصول على تجميد من بطاقة الورد.", d),
      };
    case "freeze_earned":
      return {
        title: "اكتسبت تجميداً جديداً",
        body: fill(
          "وصلت إلى {days} يوم التزام، وصار عندك {available} تجميد. يُستخدم تلقائياً عند الغياب.",
          d,
        ),
      };
    case "freeze_used":
      return {
        title: "حُميت سلسلتك بالتجميد",
        body: Number(d.penalty) > 0
          ? fill(
            "استُخدم تجميد تلقائياً لأنك لم تُنهِ ورد اليوم، وحُفظت سلسلتك. خُصم {penalty} نقاط.",
            d,
          )
          : "استُخدم تجميد تلقائياً لأنك لم تُنهِ ورد اليوم، وحُفظت سلسلتك.",
      };
    case "nudge":
      return {
        title: fill("{name} يقول لك", d),
        // The title already names the sender and says «يقول لك»; the body
        // must not repeat either, or the phone reads the same thing twice
        // (owner's report, 2026-12-12).
        body: "شدّ حيلك وأنهِ وِردك.",
      };
    case "member_joined":
      return {
        title: fill("{name} انضم إلى {group}", d),
        body: fill("{name} صار معكم في المجموعة. رحّبوا به.", d),
      };
    case "admin_transferred":
      return {
        title: fill("أصبحت مشرف «{group}»", d),
        body: "انتقل الإشراف إليك بعد مغادرة المشرف السابق.",
      };
    case "group_migrated":
      return {
        title: fill("أصبحت في مجموعة واحدة: «{group}»", d),
        body: "صفحاتك ونقاطك وسلسلتك كما هي.",
      };
    case "member_left":
      return {
        title: fill("{name} غادر {group}", d),
        body: fill("{name} خرج من المجموعة. سلسلة المجموعة لا تتأثّر.", d),
      };
    case "member_kicked":
      return Boolean(d.target)
        ? {
            title: fill("أُخرجت من {group}", d),
            body: "لم تعُد عضوًا في هذه المجموعة. يمكنك الانضمام بكود جديد إن سمح المشرف.",
          }
        : {
            title: fill("{name} أُخرج من {group}", d),
            body: fill("أخرج المشرف {name} من المجموعة.", d),
          };
    case "member_banned":
      return Boolean(d.target)
        ? {
            title: fill("تم حظرك من {group}", d),
            body: "لا يمكنك العودة إلى هذه المجموعة.",
          }
        : {
            title: fill("{name} حُظر في {group}", d),
            body: fill("حظر المشرف {name} في هذه المجموعة.", d),
          };
    case "report_received": {
      // App-admin only. New rows carry the target's name and the scope; older
      // pending rows may carry only the group, so both shapes render cleanly.
      const scope = typeof d.scope === "string" ? d.scope : "";
      const reported = typeof d.reported === "string" ? d.reported.trim() : "";
      const group = typeof d.group === "string" ? d.group.trim() : "";
      const subject = reported.length > 0
        ? fill("بلاغ عن {reported}", d)
        : "بلاغ جديد";
      const place = group.length > 0 ? fill(" في «{group}»", d) : "";
      const reason = typeof d.reason === "string" && d.reason.trim().length > 0
        ? fill(": {reason}", d)
        : "";
      return {
        title: scope === "global"
          ? "بلاغ عام جديد إلى إدارة التطبيق"
          : "بلاغ جديد إلى إدارة التطبيق",
        body: `${subject}${place}${reason}. راجعه من لوحة الإدارة.`,
      };
    }
    case "join_requested":
      return {
        title: fill("{name} بدّه ينضم إلى «{group}»", d),
        body: fill("طلب {name} ينضم للمجموعة، والقرار إلك.", d),
      };
    case "join_approved":
      return {
        title: fill("أهلاً بك في «{group}»", d),
        body: "وافق المشرف على انضمامك، وِرد اليوم بانتظارك.",
      };
    case "join_rejected":
      return {
        title: "ما تمّت الموافقة على انضمامك",
        body: fill("«{group}» ما وافقت على طلبك هالمرة.", d),
      };
    case "khatmah_approaching":
      return {
        title: "بقي القليل على الختمة",
        body: fill(
          "بقيت {remaining} صفحات في «{group}» حتى تكتمل الختمة.",
          d,
        ),
      };
    case "khatmah_finished":
      return {
        title: "تمّت الختمة",
        body: fill("أتمّت «{group}» ختمة القرآن. بارك الله فيكم جميعًا.", d),
      };
    case "achievement": {
      const milestone = Number(d.milestone);
      const group = typeof d.group === "string" ? d.group : "";
      if (milestone >= 100) {
        return {
          title: "سلسلتك 100 يوم",
          body: `مية يوم بلا انقطاع في «${group}» — صرت من أهل الثبات.`,
        };
      }
      if (milestone >= 30) {
        return {
          title: "سلسلتك 30 يومًا",
          body: `شهر كامل بلا انقطاع في «${group}». ماشاء الله، كمّل.`,
        };
      }
      return {
        title: "سلسلتك 7 أيام",
        body: `سبعة أيام بلا انقطاع في «${group}» — هاد إنجاز، لا توقّف هلق.`,
      };
    }
    case "usage_alert":
      // The measurement itself, next to the limit it is compared with: a bare
      // percentage tells an admin nothing about what to do, and a misconfigured
      // limit reads at sight this way ("18 ميجابايت من حد 1 بايت").
      return {
        title: "تنبيه استخدام الخطة المجانية",
        body: `${USAGE_METRICS[String(d.metric)] ?? String(d.metric)} بلغ ` +
          `${humanBytes(d.used)} من حد ${humanBytes(d.limit)} ` +
          `(${d.percent}%).`,
      };
    case "member_limit_approved":
      return {
        title: fill("حد أعضاء «{group}» صار {limit}", d),
        // The app admin's own words, verbatim, when they wrote them; the
        // default wording otherwise. Never template-filled: it is plain text.
        body: typeof d.message === "string" && d.message.length > 0
          ? d.message
          : "تمت زيادة حد أعضاء المجموعة",
      };
    case "member_limit_request_rejected":
      return {
        title: fill("حد أعضاء «{group}» بقي كما هو", d),
        // The rejection reason, verbatim.
        body: typeof d.message === "string" ? d.message : "",
      };
    case "member_warning":
      return {
        title: fill("تحذير من مجموعة «{group}»", d),
        // The group admin's own words, verbatim — one field, nothing filled in
        // around it, so the member reads exactly what was written for them.
        body: typeof d.message === "string" ? d.message : "",
      };
    case "group_announcement":
      return {
        title: fill("إعلان من مجموعة «{group}»", d),
        // The announcement, verbatim.
        body: typeof d.message === "string" ? d.message : "",
      };
    case "app_warning":
      return {
        title: "تحذير من إدارة التطبيق",
        // The app admin's own words, verbatim — one field, nothing filled in
        // around it, exactly like the group admin's warning.
        body: typeof d.message === "string" ? d.message : "",
      };
    case "app_broadcast_push":
      // The app admin's own words, verbatim on both parts: a broadcast the
      // owner wrote is never re-templated by the sender.
      return {
        title: typeof d.title === "string" && d.title.length > 0
          ? d.title
          : "خطوة",
        body: typeof d.body === "string" ? d.body : "",
      };
    case "group_deleted":
      return {
        title: fill("لم تعد مجموعة «{group}» موجودة", d),
        body: "حُذفت المجموعة التي كنت فيها. الصفحات التي قرأتها محفوظة في سجلّك.",
      };
    case "referral_joined":
      // The inviter is told who came through their code; the invitee is told
      // where the points came from. `role` is the only difference, and `name`
      // is the invitee's own words, so it is isolated by `fill`.
      if (d.role === "inviter") {
        return {
          title: fill("{name} انضم عبر كود دعوتك", d),
          body: fill("وصلك {points} نقاط، ووصل صديقك مثلها. شكراً لأنك دعوت.", d),
        };
      }
      return {
        title: "تمّ تفعيل كود الدعوة",
        body: fill("أضفنا {points} نقاط إلى رصيدك، ومثلها لصديقك.", d),
      };
    case "admin_new_suggestion":
      // App admins only; the excerpt is the suggestion's own title.
      return {
        title: "اقتراح جديد",
        body: typeof d.excerpt === "string" && d.excerpt.length > 0
          ? d.excerpt
          : "وصل اقتراح جديد إلى «رأيك مسموع».",
      };
    case "suggestion_like":
      // In-app only (push_enabled = false): an inbox line, never a push.
      return {
        title: "اقتراحك أعجب أحدهم",
        body: typeof d.likes === "number" && d.likes > 1
          ? `${d.likes} أشخاص أُعجبوا باقتراحك في «رأيك مسموع».`
          : "أُعجب أحدهم باقتراحك في «رأيك مسموع».",
      };
    case "suggestion_admin_reply":
      // The maintainers answered this member's own suggestion. The excerpt is
      // their own words, so it is left as its own paragraph, never isolated.
      return {
        title: "رد الإدارة على اقتراحك",
        body: typeof d.excerpt === "string" && d.excerpt.length > 0
          ? d.excerpt
          : "اطّلع على رد الإدارة على اقتراحك في «رأيك مسموع».",
      };
    case "verification_badge": {
      const badge = typeof d.badge === "string" ? d.badge : "none";
      const previous = typeof d.previous === "string" ? d.previous : "none";
      if (badge === "gray") {
        return {
          title: "شارة الإدارة",
          body: "أصبحت شارة الإدارة ظاهرة بجانب اسمك في خطوة.",
        };
      }
      if (badge === "blue") {
        return {
          title: "شارة توثيق",
          body: "أصبحت شارة التوثيق ظاهرة بجانب اسمك في خطوة.",
        };
      }
      return {
        title: "تحديث شارة الحساب",
        body: previous === "gray"
          ? "أُزيلت شارة الإدارة من حسابك."
          : "أُزيلت شارة التوثيق من حسابك.",
      };
    }
    case "points_deduction":
    case "points_deduction_admin": {
      // The one deduction notice: plain amount and cause, no blame, no extra
      // review sentence. The inbox card and the tap target carry the detail.
      const amount = Number(d.amount);
      const phrase = arabicPointsCount(amount);
      const kind = typeof d.kind === "string" ? d.kind : "adjustment";
      const rawReason = typeof d.reason === "string" ? d.reason.trim() : "";
      let reasonText = "خصم إداري";
      if (kind === "absence") {
        reasonText = "الغياب عن ورد اليوم";
      } else if (kind === "freeze") {
        reasonText = "التجميد";
      } else if (rawReason.length > 0 && rawReason !== "absence_penalty") {
        reasonText = fill("{reason}", { reason: rawReason });
      }
      return {
        title: "تم خصم من نقاطك",
        body: `تم خصم ${phrase} بسبب ${reasonText}`,
      };
    }
    case "penalty": {
      // A decision about this member — a warning, a mute, a points deduction,
      // a pages/streak reset, a group/app ban, or a suspension. No switch owns
      // the kind, so it is always delivered. The title and first line name the
      // effect; the window/amount comes from the server payload; the admin's
      // own reason stays verbatim as its own paragraph.
      const type = typeof d.type === "string" ? d.type : "";
      const preset = typeof d.preset === "string" ? d.preset : "";
      const presetText = preset === "24h"
        ? "24 ساعة"
        : preset === "7d"
        ? "7 أيام"
        : preset === "30d"
        ? "30 يوماً"
        : "";
      let endsText = "";
      if (typeof d.ends_at === "string" && d.ends_at.length > 0) {
        const ends = new Date(d.ends_at);
        if (!Number.isNaN(ends.getTime())) {
          endsText = damascusDateText(ends);
        }
      }
      const when = presetText || endsText;
      const amount = Number(d.amount);
      const reason = typeof d.reason === "string" ? d.reason.trim() : "";
      if (type === "points_deduction") {
        const reasonText = reason.length > 0
          ? fill("{reason}", { reason })
          : "خصم إداري";
        const body = Number.isFinite(amount) && amount > 0
          ? `تم خصم ${arabicPointsCount(amount)} بسبب ${reasonText}`
          : `تم خصم نقاطك بسبب ${reasonText}`;
        return { title: "تم خصم من نقاطك", body };
      }
      const titles: Record<string, string> = {
        warning: "تنبيه من إدارة التطبيق",
        mute: "تم إسكاتك من التشجيع",
        pages_reset: "إعادة تقدّم القراءة",
        streak_reset: "تصفير السلسلة",
        group_ban: "حظر من المجموعة",
        app_ban: "حظر من التطبيق",
        suspend: "إيقاف مؤقت للحساب",
      };
      const lines: string[] = [];
      switch (type) {
        case "warning":
          lines.push("تنبيه رسمي من إدارة التطبيق.");
          break;
        case "mute":
          lines.push("تم إسكاتك من إرسال التشجيع.");
          break;
        case "pages_reset":
          lines.push("أُعيد تقدّم قراءتك إلى بداية الورد الحالي.");
          break;
        case "streak_reset":
          lines.push("صُفّرت سلسلتك الحالية.");
          break;
        case "group_ban":
          lines.push("تم حظرك من مجموعتك الحالية.");
          break;
        case "app_ban":
          lines.push("تم حظر حسابك من استخدام التطبيق.");
          break;
        case "suspend":
          lines.push("تم إيقاف حسابك مؤقتاً.");
          break;
        default:
          lines.push("صدر إجراء بخصوص حسابك.");
      }
      if (when.length > 0) lines.push(`المدة: ${when}.`);
      if (reason.length > 0) lines.push(reason);
      return {
        title: titles[type] ?? "إجراء بخصوص حسابك",
        body: lines.join("\n"),
      };
    }
    default:
      return { title: "خطوة", body: "" };
  }
}

// --------------------------------------------------------------------------
// FCM HTTP v1 authentication (a signed JWT exchanged for an access token).
// --------------------------------------------------------------------------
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
  fid: string,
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
          // The FID is the target now; `token` is deprecated and only accepts
          // FIDs as a transition courtesy.
          fid,
          notification: { title, body },
          data,
          android: {
            priority: "high",
            notification: {
              // The app creates this fresh v2 channel at startup («أخبار
              // المجموعة», MAX importance + sound + vibration): a new identity
              // is needed because Android freezes a channel's importance on
              // existing installs, and this is what makes every push a
              // heads-up pop-up. Keep in sync with push_channel.dart.
              channel_id: "khatwa_activity_v2",
              default_sound: true,
              default_vibrate_timings: true,
              notification_priority: "PRIORITY_HIGH",
            },
          },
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
      p_seconds: CLAIM_SECONDS,
    });
    claimed = data === true;
    if (!claimed && attempt < CLAIM_ATTEMPTS - 1) {
      await sleep(CLAIM_DELAY_MS);
    }
  }
  if (!claimed) {
    return json({ ok: true, reason: "already_draining" }, 200);
  }

  try {
    const { data: rows, error: readError } = await admin
      .from("notifications_log")
      .select("id, user_id, group_id, type, day, data, attempts, push_enabled")
      .eq("status", "pending")
      .order("id")
      .limit(SEND_LIMIT);
    if (readError) return json({ error: readError.message }, 500);
    if (!rows || rows.length === 0) {
      return json({
        ok: true,
        sent: 0,
        inApp: 0,
        undelivered: 0,
        skipped: 0,
        reason: "empty",
      });
    }

    const pending = rows as PendingRow[];
    const today = new Date(Date.now() + 3 * 60 * 60 * 1000)
      .toISOString()
      .slice(0, 10);

    const dropped = new Set<string>();
    let sent = 0;
    let inApp = 0;
    // Pushes that could not be delivered. The row still went to the inbox, so
    // this is a diagnostic — never a lost notification.
    let undelivered = 0;
    let skipped = 0;

    const patchRow = (row: PendingRow, fields: Record<string, unknown>) =>
      admin.from("notifications_log").update({
        attempts: row.attempts + 1,
        ...fields,
      }).eq("id", row.id);

    // ------------------------------------------------------------------------
    // 1. In-app only. These rows never touch FCM, so they are delivered even
    // when the Firebase secret is missing or the member has no registered
    // device: the row is rendered and marked sent, and the inbox shows it. This
    // is what lets a big group's friend-finished tail arrive without a push, and
    // it is why it runs before the secret is even read.
    // ------------------------------------------------------------------------
    // The two old server reminders (16:00 afternoon and 22:00 warning) were
    // replaced by the device's own schedule in Stage C. A legacy pending row
    // may still exist; it may enter the inbox, but it must never push a second
    // notification beside the local reminder (owner's report, 2026-12-18).
    const obsoleteReminder = (row: PendingRow) =>
      row.type === "afternoon" || row.type === "warning";
    const inAppOnly = pending.filter((row) =>
      row.push_enabled === false || obsoleteReminder(row)
    );

    await inBatches(inAppOnly, CONCURRENCY, async (row) => {
      // Nothing goes out after midnight, in-app or otherwise.
      if (row.day < today) {
        skipped++;
        await patchRow(row, { status: "skipped", error: "stale_day" });
        return;
      }
      const text = render(row);
      inApp++;
      await patchRow(row, {
        status: "sent",
        title: text.title,
        body: text.body,
        error: null,
        sent_at: new Date().toISOString(),
      });
    });

    // ------------------------------------------------------------------------
    // 2. Everything else goes over FCM.
    // ------------------------------------------------------------------------
    const toPush = pending.filter((row) =>
      row.push_enabled !== false && !obsoleteReminder(row)
    );

    const raw = Deno.env.get("FIREBASE_SERVICE_ACCOUNT");
    if (!raw) {
      // Fail soft: leave every pushable pending row alone so the next run (after
      // the secret is added) still sends it. The in-app rows above are already
      // delivered, and are not held up by it.
      return json({ ok: true, inApp, reason: "not_configured" }, 200);
    }
    if (toPush.length === 0) {
      return json({
        ok: true,
        sent: 0,
        inApp,
        undelivered: 0,
        skipped,
        reason: "in_app_only",
      });
    }
    let sa: ServiceAccount;
    try {
      sa = JSON.parse(raw) as ServiceAccount;
    } catch {
      return json({ ok: false, reason: "bad_service_account" }, 500);
    }

    const userIds = [...new Set(toPush.map((row) => row.user_id))];
    // `token` is the column's historical name; what it holds is a FID (see the
    // migration that documents the table).
    const { data: tokenRows } = await admin
      .from("device_tokens")
      .select("token, user_id")
      .in("user_id", userIds);

    const fidsByUser = new Map<string, string[]>();
    for (const row of tokenRows ?? []) {
      const list = fidsByUser.get(row.user_id) ?? [];
      list.push(row.token);
      fidsByUser.set(row.user_id, list);
    }

    let bearer: string;
    try {
      bearer = await accessToken(sa);
    } catch (error) {
      return json({ ok: false, reason: "auth_failed", error: `${error}` }, 500);
    }

    await inBatches(toPush, CONCURRENCY, async (row) => {
      const patch = (fields: Record<string, unknown>) => patchRow(row, fields);

      // Nothing goes out after midnight: a row from an earlier day is dropped.
      if (row.day < today) {
        skipped++;
        await patch({ status: "skipped", error: "stale_day" });
        return;
      }

      const tokens = fidsByUser.get(row.user_id) ?? [];
      if (tokens.length === 0) {
        // No registered device must not mean no notification. The row is
        // rendered into the inbox and marked sent, with the reason kept for
        // diagnosis — `skipped / no_device` used to delete the notification from
        // the member's world entirely (the inbox only reads `sent`).
        const text = render(row);
        inApp++;
        await patch({
          status: "sent",
          title: text.title,
          body: text.body,
          error: "no_device",
          sent_at: new Date().toISOString(),
        });
        return;
      }

      const text = render(row);
      const data: Record<string, string> = { type: row.type };
      if (row.group_id) data.group_id = row.group_id;
      // Suggestion notices carry their target, so a tap opens that one idea
      // (and, for a reply, the block that holds the answer).
      if (typeof row.data?.suggestion_id === "string") {
        data.suggestion_id = row.data.suggestion_id;
      }
      // The row's own id, so the app can mark exactly this card read when the
      // member opens the notification from the system.
      data.notification_id = String(row.id);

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
      // up so a stuck row cannot block the queue forever — but **never drop the
      // notification**: it is rendered into the inbox exactly like a row with no
      // device, with the reason kept in `error`. A dead token is the member's
      // device being reinstalled, not the member being unreachable, and `failed`
      // rows are invisible to the inbox.
      const transient = outcomes.every((outcome) => outcome.kind === "transient");
      if (transient && row.attempts < MAX_ATTEMPTS) {
        await patch({ status: "pending", error: errors.join(",") });
        return;
      }
      undelivered++;
      inApp++;
      await patch({
        status: "sent",
        title: text.title,
        body: text.body,
        error: errors.join(","),
        sent_at: new Date().toISOString(),
      });
    });

    if (dropped.size > 0) {
      await admin.from("device_tokens").delete().in("token", [...dropped]);
    }

    return json({
      ok: true,
      sent,
      inApp,
      undelivered,
      skipped,
      dropped: dropped.size,
    });
  } finally {
    // Free the slot for the next poke: the drain is over, and the guard exists
    // to stop *concurrent* drains, not to make everybody wait.
    await admin
      .from("notify_state")
      .update({ last_poke_at: new Date(Date.now() - 3600_000).toISOString() })
      .eq("id", true);
  }
});
