// Supabase Edge Function: imagekit-auth
//
// Mints a short-lived ImageKit upload signature for a signed-in user. The
// mobile app never holds the ImageKit private key: it calls this function,
// then uploads the file straight to ImageKit's upload API with the returned
// token/signature. See https://docs.imagekit.io/api-reference/upload-file-api/
//
// Secrets are read from the environment when present, otherwise from the
// service-role-only `public.app_secrets` table (RLS on, no policies).
// Deployed as version 1; keep this file in sync with what is deployed.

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

// Environment first, then the locked table.
async function readSecret(
  admin: ReturnType<typeof createClient>,
  name: string,
  envName: string,
): Promise<string | null> {
  const fromEnv = Deno.env.get(envName);
  if (fromEnv) return fromEnv;
  const { data, error } = await admin
    .from("app_secrets")
    .select("secret_value")
    .eq("secret_name", name)
    .maybeSingle();
  if (error || !data) return null;
  return String(data.secret_value);
}

// HMAC-SHA1(token + expire, privateKey) as a lowercase hex digest — that is
// ImageKit's expected signature format (not base64).
async function sign(privateKey: string, payload: string): Promise<string> {
  const key = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(privateKey),
    { name: "HMAC", hash: "SHA-1" },
    false,
    ["sign"],
  );
  const digest = await crypto.subtle.sign(
    "HMAC",
    key,
    new TextEncoder().encode(payload),
  );
  return Array.from(new Uint8Array(digest))
    .map((byte) => byte.toString(16).padStart(2, "0"))
    .join("");
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST") return json({ error: "method_not_allowed" }, 405);

  const url = Deno.env.get("SUPABASE_URL")!;
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  const jwt = (req.headers.get("Authorization") ?? "").replace(
    /^Bearer\s+/i,
    "",
  );
  if (!jwt) return json({ error: "unauthorized" }, 401);

  const admin = createClient(url, serviceKey, {
    auth: { persistSession: false },
  });

  // Only a signed-in user may obtain a signature.
  const { data: { user }, error: userError } = await admin.auth.getUser(jwt);
  if (userError || !user) return json({ error: "unauthorized" }, 401);

  const privateKey = await readSecret(
    admin,
    "imagekit_private_key",
    "IMAGEKIT_PRIVATE_KEY",
  );
  const publicKey = await readSecret(
    admin,
    "imagekit_public_key",
    "IMAGEKIT_PUBLIC_KEY",
  );
  const urlEndpoint = await readSecret(
    admin,
    "imagekit_url_endpoint",
    "IMAGEKIT_URL_ENDPOINT",
  );
  if (!privateKey || !publicKey || !urlEndpoint) {
    return json({ error: "not_configured" }, 503);
  }

  // 30 minutes is plenty for one upload and limits replay.
  const token = crypto.randomUUID();
  const expire = Math.floor(Date.now() / 1000) + 30 * 60;
  const signature = await sign(privateKey, token + String(expire));

  return json({
    token,
    expire,
    signature,
    publicKey,
    urlEndpoint,
    // One folder per user keeps uploads isolated and easy to clean up.
    folder: "/khatwa/users/" + user.id,
  });
});