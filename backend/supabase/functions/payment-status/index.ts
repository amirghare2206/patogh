import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";

const corsHeaders = {
  "access-control-allow-origin": Deno.env.get("PATOGH_ALLOWED_APP_ORIGIN") ?? "*",
  "access-control-allow-headers": "authorization, x-client-info, apikey, content-type",
  "access-control-allow-methods": "POST, OPTIONS",
  "content-type": "application/json; charset=utf-8",
  "cache-control": "no-store",
};
function json(body: unknown, status = 200) { return new Response(JSON.stringify(body), { status, headers: corsHeaders }); }
Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json({ error: "METHOD_NOT_ALLOWED" }, 405);
  try {
    const authorization = req.headers.get("authorization") ?? "";
    if (!authorization.startsWith("Bearer ")) return json({ error: "AUTH_REQUIRED" }, 401);
    if ((Deno.env.get("PAYMENT_ENVIRONMENT") ?? "staging").toLowerCase() === "production" && !Deno.env.get("PATOGH_ALLOWED_APP_ORIGIN")) {
      return json({ error: "PATOGH_ALLOWED_APP_ORIGIN_REQUIRED" }, 503);
    }
    const url = Deno.env.get("SUPABASE_URL");
    const anon = Deno.env.get("SUPABASE_ANON_KEY") ?? Deno.env.get("SUPABASE_PUBLISHABLE_KEY");
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    if (!url || !anon || !serviceKey) return json({ error: "SUPABASE_CONFIG_MISSING" }, 503);
    const userClient = createClient(url, anon, { global: { headers: { Authorization: authorization } } });
    const { data: userData, error: authError } = await userClient.auth.getUser();
    if (authError || !userData.user) return json({ error: "AUTH_REQUIRED" }, 401);
    const body = await req.json();
    const intentId = String(body.intent_id ?? "");
    if (!/^[0-9a-f-]{36}$/i.test(intentId)) return json({ error: "INVALID_INTENT_ID" }, 400);
    const service = createClient(url, serviceKey, { auth: { persistSession: false, autoRefreshToken: false } });
    const { data, error } = await service.from("payment_intents_v14")
      .select("id,purpose,amount,currency,status,event_id,campaign_id,created_at,verified_at,failure_reason,expires_at,provider_reference")
      .eq("id", intentId).eq("user_id", userData.user.id).maybeSingle();
    if (error || !data) return json({ error: "PAYMENT_INTENT_NOT_FOUND" }, 404);
    if (data.status === "pending" && new Date(data.expires_at).getTime() <= Date.now() && !data.provider_reference) {
      await service.rpc("expire_payment_intents_v14", { p_limit: 200 });
      const { data: refreshed } = await service.from("payment_intents_v14")
        .select("id,purpose,amount,currency,status,event_id,campaign_id,created_at,verified_at,failure_reason")
        .eq("id", intentId).eq("user_id", userData.user.id).maybeSingle();
      if (refreshed) return json({ intent_id: refreshed.id, purpose: refreshed.purpose, amount: refreshed.amount, currency: refreshed.currency,
        status: refreshed.status, event_id: refreshed.event_id, campaign_id: refreshed.campaign_id,
        created_at: refreshed.created_at, verified_at: refreshed.verified_at, failure_reason: refreshed.failure_reason });
    }
    return json({ intent_id: data.id, purpose: data.purpose, amount: data.amount, currency: data.currency,
      status: data.status, event_id: data.event_id, campaign_id: data.campaign_id,
      created_at: data.created_at, verified_at: data.verified_at, failure_reason: data.failure_reason });
  } catch (error) {
    return json({ error: error instanceof Error ? error.message : String(error) }, 400);
  }
});
