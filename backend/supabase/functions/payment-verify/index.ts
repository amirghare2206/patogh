// Legacy compatibility endpoint. Client-supplied amount/reference verification is intentionally removed.
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";

Deno.serve(async (req) => {
  if (req.method !== "POST") return new Response(JSON.stringify({ error: "METHOD_NOT_ALLOWED" }), { status: 405 });
  const authorization = req.headers.get("authorization") ?? "";
  if (!authorization.startsWith("Bearer ")) return new Response(JSON.stringify({ error: "AUTH_REQUIRED" }), { status: 401 });
  try {
    const url = Deno.env.get("SUPABASE_URL")!;
    const anon = Deno.env.get("SUPABASE_ANON_KEY") ?? Deno.env.get("SUPABASE_PUBLISHABLE_KEY")!;
    const client = createClient(url, anon, { global: { headers: { Authorization: authorization } } });
    const { data, error } = await client.auth.getUser();
    if (error || !data.user) return new Response(JSON.stringify({ error: "AUTH_REQUIRED" }), { status: 401 });
    return new Response(JSON.stringify({ error: "CLIENT_VERIFICATION_REMOVED", next: "Use payment-callback and payment-status with intent_id." }), {
      status: 410, headers: { "content-type": "application/json; charset=utf-8" },
    });
  } catch {
    return new Response(JSON.stringify({ error: "PAYMENT_STATUS_UNAVAILABLE" }), { status: 503 });
  }
});
