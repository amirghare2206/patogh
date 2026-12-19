import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";

function htmlRedirect(url: string) {
  return new Response(null, { status: 303, headers: { location: url, "cache-control": "no-store" } });
}
function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), { status, headers: { "content-type": "application/json; charset=utf-8", "cache-control": "no-store" } });
}
function required(name: string): string {
  const value = Deno.env.get(name)?.trim();
  if (!value) throw new Error(`PAYMENT_CONFIG_MISSING_${name}`);
  return value;
}
function returnUrl(intentId: string, status: string) {
  const base = Deno.env.get("PATOGH_PAYMENT_RETURN_URL") ?? Deno.env.get("PATOGH_WEB_APP_URL");
  if (!base) return null;
  const url = new URL(base);
  url.searchParams.set("payment_result", status);
  url.searchParams.set("intent_id", intentId);
  return url.toString();
}

async function verifyProvider(provider: string, environment: string, merchantId: string, amountToman: number, reference: string, intentId: string) {
  if (provider === "zarinpal") {
    const endpoint = Deno.env.get("PAYMENT_PROVIDER_VERIFY_URL") ??
      (environment === "production"
        ? "https://payment.zarinpal.com/pg/v4/payment/verify.json"
        : "https://sandbox.zarinpal.com/pg/v4/payment/verify.json");
    const response = await fetch(endpoint, {
      method: "POST", headers: { "content-type": "application/json" },
      body: JSON.stringify({ merchant_id: merchantId, amount: amountToman * 10, authority: reference }),
    });
    const body = await response.json();
    const data = body?.data ?? {};
    const verified = response.ok && [100, 101].includes(Number(data.code));
    return { verified, transactionId: data.ref_id == null ? null : String(data.ref_id), body };
  }
  if (provider !== "generic") throw new Error("UNSUPPORTED_PAYMENT_PROVIDER");
  const endpoint = required("PAYMENT_PROVIDER_VERIFY_URL");
  const apiKey = Deno.env.get("PAYMENT_PROVIDER_API_KEY");
  const response = await fetch(endpoint, {
    method: "POST",
    headers: { "content-type": "application/json", ...(apiKey ? { authorization: `Bearer ${apiKey}` } : {}) },
    body: JSON.stringify({ merchant_id: merchantId, reference, amount_toman: amountToman,
      amount: amountToman, currency: "IRT", order_id: intentId }),
  });
  const body = await response.json();
  const returnedAmount = body?.amount_toman ?? body?.amount;
  const amountMatches = returnedAmount == null || Number(returnedAmount) === amountToman;
  const verified = response.ok && amountMatches && (body?.verified === true || body?.success === true || body?.status === "verified");
  return { verified, transactionId: body?.transaction_id == null ? null : String(body.transaction_id), body };
}

Deno.serve(async (req) => {
  try {
    const url = new URL(req.url);
    const intentId = url.searchParams.get("intent_id") ?? "";
    if (!/^[0-9a-f-]{36}$/i.test(intentId)) return json({ error: "INVALID_INTENT_ID" }, 400);
    const supabaseUrl = required("SUPABASE_URL");
    const serviceKey = required("SUPABASE_SERVICE_ROLE_KEY");
    const service = createClient(supabaseUrl, serviceKey, { auth: { persistSession: false, autoRefreshToken: false } });
    const { data: intent, error } = await service.from("payment_intents_v14")
      .select("id,purpose,amount,provider,provider_reference,status,expires_at")
      .eq("id", intentId).maybeSingle();
    if (error || !intent) return json({ error: "PAYMENT_INTENT_NOT_FOUND" }, 404);
    if (intent.status === "paid") {
      const target = returnUrl(intentId, "paid");
      return target ? htmlRedirect(target) : json({ status: "paid", intent_id: intentId });
    }
    if (intent.status !== "pending") {
      const target = returnUrl(intentId, String(intent.status));
      return target ? htmlRedirect(target) : json({ status: intent.status, intent_id: intentId });
    }
    // Even a late callback is verified against the provider before any expiry decision.
    // The expiry worker verifies referenced intents before releasing their reservations.

    const provider = String(intent.provider);
    const environment = (Deno.env.get("PAYMENT_ENVIRONMENT") ?? "staging").toLowerCase();
    const merchantId = required("PAYMENT_MERCHANT_ID");
    const callbackReference = url.searchParams.get("reference") ?? url.searchParams.get("authority") ??
      url.searchParams.get("Authority") ?? url.searchParams.get("token");
    const reference = String(callbackReference ?? intent.provider_reference ?? "");
    if (!reference || reference !== String(intent.provider_reference)) throw new Error("PAYMENT_REFERENCE_MISMATCH");

    const statusParam = (url.searchParams.get("Status") ?? url.searchParams.get("status") ?? "").toUpperCase();
    let verified = false;
    let transactionId: string | null = null;
    let reason = "PROVIDER_DECLINED_OR_NOT_VERIFIED";
    if (provider === "zarinpal" && statusParam !== "OK") {
      verified = false;
      reason = "PROVIDER_CALLBACK_NOT_OK";
    } else {
      const result = await verifyProvider(provider, environment, merchantId, Number(intent.amount), reference, intentId);
      verified = result.verified;
      transactionId = result.transactionId;
      reason = verified ? "" : "PROVIDER_VERIFY_FAILED";
    }
    const { data: finalized, error: finalizeError } = await service.rpc("finalize_payment_intent_v14", {
      p_intent_id: intentId,
      p_provider_reference: reference,
      p_provider_transaction_id: transactionId,
      p_verified: verified,
      p_failure_reason: reason,
    });
    if (finalizeError) throw new Error(`PAYMENT_FINALIZE_FAILED: ${finalizeError.message}`);
    const finalStatus = String(finalized?.status ?? (verified ? "paid" : "failed"));
    const target = returnUrl(intentId, finalStatus);
    return target ? htmlRedirect(target) : json({ intent_id: intentId, status: finalStatus });
  } catch (error) {
    return json({ error: error instanceof Error ? error.message : String(error) }, 400);
  }
});
