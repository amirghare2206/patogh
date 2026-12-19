import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";

function required(name: string): string {
  const value = Deno.env.get(name)?.trim();
  if (!value) throw new Error(`PAYMENT_CONFIG_MISSING_${name}`);
  return value;
}

async function verifyExpiredIntent(intent: {
  id: string; provider: string; provider_reference: string; amount: number;
}) {
  const provider = intent.provider.toLowerCase();
  const environment = (Deno.env.get("PAYMENT_ENVIRONMENT") ?? "staging").toLowerCase();
  const merchantId = required("PAYMENT_MERCHANT_ID");
  if (provider === "zarinpal") {
    const endpoint = Deno.env.get("PAYMENT_PROVIDER_VERIFY_URL") ??
      (environment === "production"
        ? "https://payment.zarinpal.com/pg/v4/payment/verify.json"
        : "https://sandbox.zarinpal.com/pg/v4/payment/verify.json");
    const response = await fetch(endpoint, {
      method: "POST", headers: { "content-type": "application/json" },
      body: JSON.stringify({ merchant_id: merchantId, amount: intent.amount * 10, authority: intent.provider_reference }),
    });
    const body = await response.json();
    const code = Number(body?.data?.code);
    if (!response.ok) return { decision: "retry" as const };
    if ([100, 101].includes(code)) {
      return { decision: "paid" as const, transactionId: body?.data?.ref_id == null ? null : String(body.data.ref_id) };
    }
    return { decision: "failed" as const, reason: `ZARINPAL_VERIFY_CODE_${code}` };
  }
  if (provider !== "generic") return { decision: "retry" as const };
  const endpoint = required("PAYMENT_PROVIDER_VERIFY_URL");
  const apiKey = Deno.env.get("PAYMENT_PROVIDER_API_KEY");
  const response = await fetch(endpoint, {
    method: "POST",
    headers: { "content-type": "application/json", ...(apiKey ? { authorization: `Bearer ${apiKey}` } : {}) },
    body: JSON.stringify({ merchant_id: merchantId, reference: intent.provider_reference,
      amount_toman: intent.amount, amount: intent.amount, currency: "IRT", order_id: intent.id }),
  });
  const body = await response.json();
  if (!response.ok) return { decision: "retry" as const };
  const returnedAmount = body?.amount_toman ?? body?.amount;
  if (returnedAmount != null && Number(returnedAmount) !== intent.amount) {
    return { decision: "failed" as const, reason: "PROVIDER_AMOUNT_MISMATCH" };
  }
  if (body?.verified === true || body?.success === true || body?.status === "verified") {
    return { decision: "paid" as const, transactionId: body?.transaction_id == null ? null : String(body.transaction_id) };
  }
  const providerStatus = String(body?.status ?? "").toLowerCase();
  if (body?.final === true || ["failed", "cancelled", "canceled", "expired", "declined"].includes(providerStatus)) {
    return { decision: "failed" as const, reason: `PROVIDER_${providerStatus || "FINAL_FAILURE"}` };
  }
  // Pending/ambiguous provider results are retried on the next scheduled run.
  return { decision: "retry" as const };
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return new Response(JSON.stringify({ error: "METHOD_NOT_ALLOWED" }), { status: 405 });
  const expected = Deno.env.get("PATOGH_PAYMENT_EXPIRY_SECRET") ?? "";
  const supplied = req.headers.get("x-patogh-payment-expiry-secret") ?? "";
  if (expected.length < 32 || supplied !== expected) {
    return new Response(JSON.stringify({ error: "UNAUTHORIZED" }), { status: 401 });
  }
  const url = Deno.env.get("SUPABASE_URL");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !serviceKey) return new Response(JSON.stringify({ error: "SUPABASE_CONFIG_MISSING" }), { status: 503 });
  const service = createClient(url, serviceKey, { auth: { persistSession: false, autoRefreshToken: false } });
  let verifiedPaid = 0;
  let verifiedFailed = 0;
  let retryPending = 0;
  try {
    const { data: expiredReferenced, error: listError } = await service.from("payment_intents_v14")
      .select("id,provider,provider_reference,amount")
      .eq("status", "pending").not("provider_reference", "is", null)
      .lte("expires_at", new Date().toISOString()).limit(500);
    if (listError) throw listError;
    for (const intent of expiredReferenced ?? []) {
      let decision: Awaited<ReturnType<typeof verifyExpiredIntent>>;
      try {
        decision = await verifyExpiredIntent({
          id: String(intent.id), provider: String(intent.provider),
          provider_reference: String(intent.provider_reference), amount: Number(intent.amount),
        });
      } catch {
        retryPending += 1;
        continue;
      }
      if (decision.decision === "retry") {
        retryPending += 1;
        continue;
      }
      const verified = decision.decision === "paid";
      const { error: finalizeError } = await service.rpc("finalize_payment_intent_v14", {
        p_intent_id: intent.id,
        p_provider_reference: intent.provider_reference,
        p_provider_transaction_id: verified ? decision.transactionId : null,
        p_verified: verified,
        p_failure_reason: verified ? null : decision.reason,
      });
      if (finalizeError) {
        retryPending += 1;
      } else if (verified) {
        verifiedPaid += 1;
      } else {
        verifiedFailed += 1;
      }
    }
    // Intents without a provider reference can be safely expired immediately.
    const { data: expiredUnreferenced, error: expireError } = await service.rpc("expire_payment_intents_v14", { p_limit: 500 });
    if (expireError) throw expireError;
    return new Response(JSON.stringify({
      verified_paid: verifiedPaid,
      verified_failed: verifiedFailed,
      retry_pending: retryPending,
      expired_without_provider_reference: Number(expiredUnreferenced ?? 0),
    }), { headers: { "content-type": "application/json; charset=utf-8", "cache-control": "no-store" } });
  } catch (error) {
    return new Response(JSON.stringify({ error: error instanceof Error ? error.message : String(error) }), {
      status: 500, headers: { "content-type": "application/json; charset=utf-8", "cache-control": "no-store" },
    });
  }
});
