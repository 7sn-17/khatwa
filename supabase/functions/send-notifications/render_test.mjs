// Regression test for the `render` switch in `send-notifications` (KH-P1-02).
//
// The `referral_joined` kind was allowed by the DB CHECK and enqueued, but had
// no render case, so an accepted invitation landed as an empty «خطوة» row
// (KH-P1-01). The case was added there — but its two `body` `fill()` calls
// omitted the row context, so every role threw inside `fill()`
// ("Cannot use 'in' operator to search for 'points' in undefined") and the
// notification never reached the inbox at all. This test executes the real
// `render` and locks the intended text in place, so neither regression can
// come back unseen.
//
// Run it with Node's built-in test runner (no dependencies):
//
//   node --test supabase/functions/send-notifications/
//
// The Edge Function is Deno/TypeScript and cannot be imported as-is: it imports
// an `npm:` specifier and calls `Deno.serve` at load. The test therefore loads
// the source, drops that one import, strips the TypeScript types with
// `module.stripTypeScriptTypes`, and evaluates the rest against a tiny `Deno`
// stub. The assertions run against the shipped `render`, never a copy of it.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, readdirSync } from "node:fs";
import { stripTypeScriptTypes } from "node:module";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";

const here = dirname(fileURLToPath(import.meta.url));
const source = readFileSync(join(here, "index.ts"), "utf8");

/// Loads the real `render` (and `fill`) out of the Edge Function source.
function loadRender() {
  // The only `npm:` import; nothing under test uses it.
  const withoutDenoImport = source.replace(/^import[^\n]*\n/m, "");
  const js = stripTypeScriptTypes(withoutDenoImport, { mode: "strip" });
  // `Deno` is only used at load (`Deno.serve`) and inside the handler
  // (`Deno.env`), neither of which runs here.
  const Deno = { serve() {}, env: { get: () => undefined } };
  return new Function("Deno", `${js}\n; return { render, fill };`)(Deno);
}

const { render, fill } = loadRender();

const renderRow = (type, data = {}) => render({ type, data });

/// Every notification kind the DB CHECK allows, read from the newest migration
/// that (re)declares it — so a kind added to the schema but not to `render` is
/// caught here instead of silently rendering an empty row in production.
function allowedKinds() {
  const dir = join(here, "..", "..", "migrations");
  let kinds = [];
  for (const file of readdirSync(dir).filter((name) => name.endsWith(".sql")).sort()) {
    const sql = readFileSync(join(dir, file), "utf8");
    const re =
      /notifications_log_type_check[\s\S]*?check\s*\(\s*type\s*=\s*any\s*\(\s*array\[([\s\S]*?)\]/g;
    let match;
    while ((match = re.exec(sql)) !== null) {
      kinds = [...match[1].matchAll(/'([a-z_]+)'/g)].map((m) => m[1]);
    }
  }
  return kinds;
}

/// Kinds the CHECK allows that are deliberately never rendered here: they are
/// inserted with `status = 'sent'` and their own title/body, so the drain never
/// reads them. `app_announcement` is the admin's in-app broadcast modal
/// (20261211160000_stage_d2_admin_dashboard.sql).
const IN_APP_ONLY_KINDS = new Set(["app_announcement", "season_announcement"]);

/// A rich payload so every kind renders on its own (member names, points, the
/// usage metric, the announcement body, …) rather than falling back to empty.
const SAMPLE_DATA = {
  name: "Zaid",
  group: "مجموعة الأمل",
  group_name: "مجموعة الأمل",
  message: "رسالة الإدارة",
  title: "عنوان الإعلان",
  body: "نص الإعلان",
  excerpt: "مقتطف الاقتراح",
  reason: "سبب البلاغ",
  points: 5,
  extra_pages: 3,
  start_page: 1,
  end_page: 5,
  pages: 5,
  time: "05:00 م",
  metric: "db_bytes",
  used: 1024,
  limit: 4096,
  percent: 25,
  milestone: 7,
  balance: 100,
  likes: 2,
  groups: [{ name: "مجموعة الأمل", pages: 10, days: 7 }],
  total_pages: 10,
  total_days: 7,
  badge: "blue",
  previous: "none",
  days: 7,
  required: 7,
  available: 2,
  penalty: 10,
  amount: 10,
  kind: "absence",
};

// ---------------------------------------------------------------------------
// KH-P1-02: the referral_joined text.
// ---------------------------------------------------------------------------

test("referral_joined / inviter — names the invitee and pays the points", () => {
  const out = renderRow("referral_joined", {
    role: "inviter",
    name: "Zaid",
    points: 5,
  });

  assert.ok(out.title.length > 0, "the title must not be empty");
  assert.ok(out.body.length > 0, "the body must not be empty");
  // The invitee is a person's own words, isolated for the bidi run (FSI…PDI).
  assert.ok(
    out.title.includes("\u2068Zaid\u2069"),
    `the title names the invitee, isolated: ${JSON.stringify(out.title)}`,
  );
  assert.ok(
    out.title.includes("انضم عبر كود دعوتك"),
    `the title explains how they joined: ${JSON.stringify(out.title)}`,
  );
  // The filled points, never the literal placeholder.
  assert.ok(
    out.body.includes("5"),
    `the body carries the points value: ${JSON.stringify(out.body)}`,
  );
  assert.ok(
    out.body.includes("نقاط"),
    `the body mentions the points: ${JSON.stringify(out.body)}`,
  );
  assert.ok(
    !out.body.includes("{points}"),
    `the {points} placeholder must be substituted: ${JSON.stringify(out.body)}`,
  );
});

test("referral_joined / invitee — confirms the code and the points added", () => {
  const out = renderRow("referral_joined", { role: "invitee", points: 5 });

  assert.equal(out.title, "تمّ تفعيل كود الدعوة");
  assert.ok(out.body.length > 0, "the body must not be empty");
  assert.ok(
    out.body.includes("5"),
    `the body carries the points value: ${JSON.stringify(out.body)}`,
  );
  assert.ok(
    out.body.includes("رصيدك"),
    `the body says the points were added: ${JSON.stringify(out.body)}`,
  );
  assert.ok(
    !out.body.includes("{points}"),
    `the {points} placeholder must be substituted: ${JSON.stringify(out.body)}`,
  );
});

test("referral_joined / any other role — falls back to the invitee message", () => {
  for (const data of [{ role: "member" }, {}, { role: undefined }]) {
    const out = renderRow("referral_joined", { ...data, points: 5 });
    assert.equal(
      out.title,
      "تمّ تفعيل كود الدعوة",
      `role ${JSON.stringify(data.role)} must read as the invitee`,
    );
  }
});

test("referral_joined never falls through to the empty default row", () => {
  for (const role of ["inviter", "invitee", "member", undefined]) {
    const out = renderRow("referral_joined", { role, name: "Zaid", points: 5 });
    assert.notDeepEqual(out, { title: "خطوة", body: "" });
    assert.ok(out.title.length > 0 && out.body.length > 0);
  }
});

// ---------------------------------------------------------------------------
// The whole switch: every kind the DB CHECK allows must render a real message.
// ---------------------------------------------------------------------------

test("every kind the notifications CHECK allows renders a real message", () => {
  const kinds = allowedKinds();
  assert.ok(
    kinds.length >= 30,
    `expected the notifications CHECK list, parsed ${kinds.length} kinds`,
  );

  for (const kind of kinds) {
    if (IN_APP_ONLY_KINDS.has(kind)) continue;
    const out = renderRow(kind, SAMPLE_DATA);
    assert.ok(
      out.title.length > 0,
      `${kind}: the title is empty — no render case?`,
    );
    assert.ok(
      out.body.length > 0,
      `${kind}: the body is empty — no render case?`,
    );
    assert.notDeepEqual(
      out,
      { title: "خطوة", body: "" },
      `${kind}: fell through to the empty default`,
    );
  }
});

// ---------------------------------------------------------------------------
// `fill` itself — the helper whose missing argument caused the crash.
// ---------------------------------------------------------------------------

test("fill isolates a member's own words and substitutes plain values", () => {
  assert.equal(fill("أهلاً {name}", { name: "Zaid" }), "أهلاً \u2068Zaid\u2069");
  assert.equal(fill("وصلك {points} نقاط", { points: 5 }), "وصلك 5 نقاط");
});

test("report_received names the application administration and the report", () => {
  const group = renderRow("report_received", {
    scope: "group",
    reported: "Zaid",
    group: "مجموعة الأمل",
    reason: "إزعاج",
  });
  assert.equal(group.title, "بلاغ جديد إلى إدارة التطبيق");
  assert.ok(group.body.includes("إدارة التطبيق") || group.body.includes("لوحة الإدارة"));
  assert.ok(group.body.includes("\u2068Zaid\u2069"));
  assert.ok(group.body.includes("مجموعة الأمل"));
  assert.ok(group.body.includes("إزعاج"));
  assert.ok(!group.body.includes("{reported}"));

  const global = renderRow("report_received", {
    scope: "global",
    reported: "Zaid",
    reason: "إساءة",
  });
  assert.equal(global.title, "بلاغ عام جديد إلى إدارة التطبيق");
  assert.ok(global.body.includes("\u2068Zaid\u2069"));
  assert.ok(!global.body.includes("مجموعة الأمل"));
  assert.ok(!global.body.includes("{group}"));
});

test("penalty renders its effect, amount, duration and reason", () => {
  const points = renderRow("penalty", {
    type: "points_deduction",
    amount: 25,
    reason: "خصم بسبب البلاغ",
  });
  assert.equal(points.title, "تم خصم من نقاطك");
  assert.ok(points.body.includes("خمس وعشرين نقطة"));
  assert.ok(points.body.includes("بسبب"));
  assert.ok(points.body.includes("\u2068خصم بسبب البلاغ\u2069"));
  assert.ok(!points.body.includes("مصدر النقاط"));

  const mute = renderRow("penalty", {
    type: "mute",
    preset: "7d",
    ends_at: "2026-12-28T12:00:00Z",
    reason: "إسكات مؤقت",
  });
  assert.equal(mute.title, "تم إسكاتك من التشجيع");
  assert.ok(mute.body.includes("7 أيام"));
  assert.ok(mute.body.includes("إسكات مؤقت"));

  const warning = renderRow("app_warning", { message: "تنبيه مهم" });
  assert.equal(warning.title, "تحذير من إدارة التطبيق");
  assert.equal(warning.body, "تنبيه مهم");
});

test("points_deduction uses the exact title and plain amount/cause copy", () => {
  const absence = renderRow("points_deduction", {
    amount: 10,
    kind: "absence",
    reason: "absence_penalty",
  });
  assert.equal(absence.title, "تم خصم من نقاطك");
  assert.equal(absence.body, "تم خصم عشر نقاط بسبب الغياب عن ورد اليوم");
  assert.ok(!absence.body.includes("absence_penalty"));
  assert.ok(!absence.body.includes("مصدر النقاط"));
  assert.ok(!absence.body.includes("يمكنك"));
  assert.ok(!absence.body.includes("تحديث"));

  const freeze = renderRow("points_deduction", {
    amount: 10,
    kind: "freeze",
    reason: "absence_penalty",
  });
  assert.equal(freeze.title, "تم خصم من نقاطك");
  assert.equal(freeze.body, "تم خصم عشر نقاط بسبب التجميد");

  const admin = renderRow("points_deduction_admin", {
    amount: 25,
    kind: "adjustment",
    reason: "تسوية رصيد",
  });
  assert.equal(admin.title, "تم خصم من نقاطك");
  assert.ok(admin.body.startsWith("تم خصم خمس وعشرين نقطة بسبب "));
  assert.ok(admin.body.includes("\u2068تسوية رصيد\u2069"));
  assert.ok(!admin.body.includes("مصدر النقاط"));

  assert.equal(
    renderRow("points_deduction", { amount: 1, kind: "absence" }).body,
    "تم خصم نقطة واحدة بسبب الغياب عن ورد اليوم",
  );
  assert.equal(
    renderRow("points_deduction", { amount: 2, kind: "freeze" }).body,
    "تم خصم نقطتان بسبب التجميد",
  );
  assert.equal(
    renderRow("points_deduction_admin", {
      amount: 3,
      kind: "adjustment",
      reason: "سبب",
    }).body,
    "تم خصم ثلاث نقاط بسبب \u2068سبب\u2069",
  );
});

test("penalty dates use Gregorian Arabic month names, never Levantine ones", () => {
  const out = renderRow("penalty", {
    type: "warning",
    ends_at: "2026-12-28T12:00:00Z",
    reason: "تنبيه تجريبي",
  });
  assert.ok(out.body.includes("28 ديسمبر 2026"), JSON.stringify(out.body));
  for (const name of ["كانون", "شباط", "آذار", "نيسان", "أيار", "حزيران", "تموز", "أيلول", "تشرين"]) {
    assert.ok(!out.body.includes(name), `unexpected Levantine month: ${name}`);
  }
});

test("verification_badge renders clear grant/removal copy", () => {
  const blue = renderRow("verification_badge", { badge: "blue", previous: "none" });
  assert.equal(blue.title, "شارة توثيق");
  assert.ok(blue.body.includes("شارة التوثيق"));
  const gray = renderRow("verification_badge", { badge: "gray", previous: "blue" });
  assert.equal(gray.title, "شارة الإدارة");
  const removed = renderRow("verification_badge", { badge: "none", previous: "gray" });
  assert.equal(removed.title, "تحديث شارة الحساب");
  assert.ok(removed.body.includes("أُزيلت شارة الإدارة"));
  assert.ok(!blue.body.includes("يدو"));
});

test("friend_bid addition announces only the added pages, naturally", () => {
  const out = renderRow("friend_bid", {
    name: "Zaid",
    extra_pages: 2,
    is_addition: true,
  });
  assert.match(out.title, /فوق مزايدته/);
  assert.match(out.body, /فوق مزايدته بصفحتين/);
  assert.ok(!out.body.includes("+2"), "does not present delta as a total");
  assert.ok(out.body.includes("\u2068Zaid\u2069"));
});

test("friend_bid first bid keeps the total wording", () => {
  const out = renderRow("friend_bid", { name: "Zaid", extra_pages: 5 });
  assert.match(out.title, /زايد اليوم/);
  assert.match(out.body, /\+5 صفحات/);
});
