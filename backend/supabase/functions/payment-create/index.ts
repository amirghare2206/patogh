import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";

const corsHeaders = {
  "access-control-allow-origin": Deno.env.get("PATOGH_ALLOWED_APP_ORIGIN") ?? "*",
  "access-control-allow-headers": "authorization, x-client-info, apikey, content-type, idempotency-key",
  "access-control-allow-methods": "POST, OPTIONS",
  "content-type": "application/json; charset=utf-8",
};

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), { status, headers: corsHeaders });
}

function required(name: string): string {
  const value = Deno.env.get(name)?.trim();
  if (!value) throw new Error(`PAYMENT_CONFIG_MISSING_${name}`);
  return value;
}

function assertPaymentEnabled() {
  if (Deno.env.get("PAYMENT_ENABLED") !== "true") throw new Error("PAYMENT_DISABLED");
  const environment = (Deno.env.get("PAYMENT_ENVIRONMENT") ?? "staging").toLowerCase();
  if (environment === "production" && Deno.env.get("PAYMENT_PRODUCTION_APPROVED") !== "true") {
    throw new Error("PAYMENT_PRODUCTION_APPROVAL_REQUIRED");
  }
  if (environment === "production" && !Deno.env.get("PATOGH_ALLOWED_APP_ORIGIN")) {
    throw new Error("PATOGH_ALLOWED_APP_ORIGIN_REQUIRED");
  }
  if (!new Set(["staging", "production"]).has(environment)) throw new Error("INVALID_PAYMENT_ENVIRONMENT");
  return environment;
}

function allowedPaymentUrl(raw: string, provider: string, environment: string): string {
  const url = new URL(raw);
  if (url.protocol !== "https:") throw new Error("PAYMENT_REDIRECT_MUST_USE_HTTPS");
  const configured = (Deno.env.get("PAYMENT_PROVIDER_ALLOWED_HOSTS") ?? "")
    .split(",").map((x) => x.trim().toLowerCase()).filter(Boolean);
  const defaults = provider === "zarinpal"
    ? (environment === "production" ? ["payment.zarinpal.com"] : ["sandbox.zarinpal.com", "payment.zarinpal.com"])
    : [];
  const allowed = configured.length ? configured : defaults;
  if (!allowed.includes(url.hostname.toLowerCase())) throw new Error("PAYMENT_REDIRECT_HOST_NOT_ALLOWED");
  return url.toString();
}

async function createProviderPayment(input: {
  provider: string; environment: string; amount: number; intentId: string;
  callbackUrl: string; description: string; phone?: string | null;
}) {
  const merchantId = required("PAYMENT_MERCHANT_ID");
  if (input.provider === "zarinpal") {
    const base = Deno.env.get("PAYMENT_PROVIDER_CREATE_URL") ??
      (input.environment === "production"
        ? "https://payment.zarinpal.com/pg/v4/payment/request.json"
        : "https://sandbox.zarinpal.com/pg/v4/payment/request.json");
    const response = await fetch(base, {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify({
        merchant_id: merchantId,
        amount: input.amount * 10,
        callback_url: input.callbackUrl,
        description: input.description.slice(0, 250),
        metadata: input.phone ? { mobile: input.phone } : {},
      }),
    });
    const body = await response.json();
    const data = body?.data ?? {};
    if (!response.ok || data.code !== 100 || !data.authority) {
      throw new Error(`PAYMENT_PROVIDER_CREATE_FAILED_${data.code ?? response.status}`);
    }
    const startHost = input.environment === "production" ? "payment.zarinpal.com" : "sandbox.zarinpal.com";
    const paymentUrl = `https://${startHost}/pg/StartPay/${encodeURIComponent(String(data.authority))}`;
    return {
      reference: String(data.authority),
      paymentUrl: allowedPaymentUrl(paymentUrl, input.provider, input.environment),
      metadata: { provider_code: data.code, provider_request_id: data.request_id ?? null },
    };
  }

  if (input.provider !== "generic") throw new Error("UNSUPPORTED_PAYMENT_PROVIDER");
  const endpoint = required("PAYMENT_PROVIDER_CREATE_URL");
  const apiKey = Deno.env.get("PAYMENT_PROVIDER_API_KEY");
  const response = await fetch(endpoint, {
    method: "POST",
    headers: {
      "content-type": "application/json",
      ...(apiKey ? { authorization: `Bearer ${apiKey}` } : {}),
    },
    body: JSON.stringify({
      merchant_id: merchantId,
      amount_toman: input.amount,
      amount: input.amount,
      currency: "IRT",
      callback_url: input.callbackUrl,
      order_id: input.intentId,
      description: input.description.slice(0, 250),
      metadata: { intent_id: input.intentId },
    }),
  });
  const body = await response.json();
  const paymentUrl = body?.payment_url ?? body?.redirect_url ?? body?.url;
  const reference = body?.reference ?? body?.authority ?? body?.token ?? body?.id;
  if (!response.ok || !paymentUrl || !reference) throw new Error("PAYMENT_PROVIDER_CREATE_FAILED");
  return {
    reference: String(reference),
    paymentUrl: allowedPaymentUrl(String(paymentUrl), input.provider, input.environment),
    metadata: { provider_code: body?.code ?? null },
  };
}

Deno.serve(async (req) => {
  let serviceClient: ReturnType<typeof createClient> | null = null;
  let activeIntentId: string | null = null;
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json({ error: "METHOD_NOT_ALLOWED" }, 405);

  try {
    const environment = assertPaymentEnabled();
    const supabaseUrl = required("SUPABASE_URL");
    const serviceKey = required("SUPABASE_SERVICE_ROLE_KEY");
    const anonKey = Deno.env.get("SUPABASE_ANON_KEY") ?? Deno.env.get("SUPABASE_PUBLISHABLE_KEY");
    if (!anonKey) throw new Error("SUPABASE_ANON_KEY_REQUIRED");
    const authorization = req.headers.get("authorization") ?? "";
    if (!authorization.startsWith("Bearer ")) return json({ error: "AUTH_REQUIRED" }, 401);

    const userClient = createClient(supabaseUrl, anonKey, { global: { headers: { Authorization: authorization } } });
    const { data: userData, error: userError } = await userClient.auth.getUser();
    if (userError || !userData.user) return json({ error: "AUTH_REQUIRED" }, 401);
    const service = createClient(supabaseUrl, serviceKey, { auth: { persistSession: false, autoRefreshToken: false } });
    serviceClient = service;

    const body = await req.json();
    const purpose = String(body.purpose ?? "");
    if (!new Set(["event_reservation", "golrizon_contribution", "private_event_publication"]).has(purpose)) return json({ error: "INVALID_PAYMENT_PURPOSE" }, 400);
    const provider = (Deno.env.get("PAYMENT_PROVIDER_KIND") ?? "generic").toLowerCase();
    const idempotencyKey = String(req.headers.get("idempotency-key") ?? body.idempotency_key ?? crypto.randomUUID());
    const { data: intent, error: intentError } = await service.rpc("create_payment_intent_v14", {
      p_user_id: userData.user.id,
      p_purpose: purpose,
      p_idempotency_key: idempotencyKey,
      p_event_id: purpose === "event_reservation" || purpose === "private_event_publication" ? String(body.event_id ?? "") : null,
      p_campaign_id: purpose === "golrizon_contribution" ? String(body.campaign_id ?? "") : null,
      p_amount: purpose === "golrizon_contribution" ? Number(body.amount) : null,
      p_seat_count: Number(body.seat_count ?? 1),
      p_provider: provider,
      p_anonymous: body.anonymous === true,
      p_send_sms: body.send_sms === true,
      p_boost: body.boost === true,
      p_premium_template: body.premium_template === true,
    });
    if (intentError || !intent?.intent_id) return json({ error: intentError?.message ?? "PAYMENT_INTENT_CREATE_FAILED" }, 400);
    activeIntentId = String(intent.intent_id);

    if (intent.status === "paid") return json({ intent_id: intent.intent_id, amount: intent.amount, status: "paid" });
    if (intent.status !== "pending") return json({ error: `PAYMENT_INTENT_${String(intent.status).toUpperCase()}` }, 409);
    if (intent.payment_url && intent.provider_reference) {
      return json({ intent_id: intent.intent_id, amount: intent.amount, status: intent.status,
        payment_url: intent.payment_url, reference: intent.provider_reference });
    }

    const callbackUrl = `${supabaseUrl.replace(/\/$/, "")}/functions/v1/payment-callback?intent_id=${encodeURIComponent(intent.intent_id)}`;
    const created = await createProviderPayment({
      provider, environment, amount: Number(intent.amount), intentId: String(intent.intent_id),
      callbackUrl, description: purpose === "event_reservation" ? "رزرو رویداد پاتوق" : purpose === "golrizon_contribution" ? "مشارکت گل‌ریزون پاتوق" : "فعال‌سازی صفحه دعوت خصوصی پاتوق",
      phone: userData.user.phone,
    });
    const { error: attachError } = await service.rpc("attach_payment_provider_v14", {
      p_intent_id: intent.intent_id,
      p_provider_reference: created.reference,
      p_payment_url: created.paymentUrl,
      p_provider_metadata: created.metadata,
    });
    if (attachError) throw new Error(`PAYMENT_PROVIDER_REFERENCE_SAVE_FAILED: ${attachError.message}`);
    return json({ intent_id: intent.intent_id, amount: intent.amount, status: "pending",
      payment_url: created.paymentUrl, reference: created.reference });
  } catch (error) {
    const message = error instanceof Error ? error.message : String(error);
    if (serviceClient && activeIntentId) {
      await serviceClient.rpc("fail_payment_intent_v14", { p_intent_id: activeIntentId, p_failure_reason: message }).catch(() => undefined);
    }
    const status = message.includes("AUTH_REQUIRED") ? 401 : message.includes("PAYMENT_DISABLED") ? 503 : 400;
    return json({ error: message }, status);
  }
});
