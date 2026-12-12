// Supabase Edge Function: delete-account (PRD §5.3, §6.5, §16.9)
// Deletes the calling user's account: transfers group admin to the oldest
// remaining member, removes personal data and memberships, then deletes the
// auth user. Deployed to Supabase, not shipped in the app.

import { createClient } from "npm:@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST") return json({ error: "method_not_allowed" }, 405);

  const url = Deno.env.get("SUPABASE_URL")!;
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY")!;
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  const authHeader = req.headers.get("Authorization") ?? "";

  // 1. Identify the caller from their JWT.
  const caller = createClient(url, anonKey, {
    global: { headers: { Authorization: authHeader } },
    auth: { persistSession: false },
  });
  const { data: { user }, error: userError } = await caller.auth.getUser();
  if (userError || !user) return json({ error: "unauthorized" }, 401);

  // 1b. The app admin may name a target. The body is optional, so an empty one
  // (the self-delete path) is not an error.
  const body = await req.json().catch(() => null) as { user_id?: unknown } | null;
  const target = typeof body?.user_id === "string" ? body.user_id : null;
  const deletingOther = target !== null && target !== user.id;

  if (deletingOther) {
    // 2a. The data removal, as the app admin: the RPC's own guard refuses
    // anyone who is not one (`forbidden`), so this function never decides.
    const { error: rpcError } = await caller.rpc("admin_delete_account", {
      p_user: target,
    });
    if (rpcError) return json({ error: rpcError.message }, 403);

    // 3a. The auth user (requires the service role, the only place that holds
    // it). If this step fails the data is already gone, so say so honestly
    // rather than claim success.
    const admin = createClient(url, serviceKey, {
      auth: { persistSession: false },
    });
    const { error: deleteError } = await admin.auth.admin.deleteUser(target);
    if (deleteError) return json({ error: deleteError.message }, 500);

    return json({ ok: true });
  }

  // 2b. The self path: transfer admin + delete profile/memberships as the user
  // (RLS-safe RPC).
  const { error: rpcError } = await caller.rpc("delete_my_account");
  if (rpcError) return json({ error: rpcError.message }, 400);

  // 3b. Delete the auth user (requires the service role).
  const admin = createClient(url, serviceKey, {
    auth: { persistSession: false },
  });
  const { error: deleteError } = await admin.auth.admin.deleteUser(user.id);
  if (deleteError) return json({ error: deleteError.message }, 500);

  return json({ ok: true });
});
