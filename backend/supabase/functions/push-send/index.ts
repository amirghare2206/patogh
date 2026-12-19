export {};

// FCM HTTP v1 delivery worker. Invoked only by a trusted scheduler.
// Required Edge Function secrets:
// SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY, PATOGH_PUSH_CRON_SECRET,
// FCM_SERVICE_ACCOUNT_JSON (Google service-account JSON).
const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, x-patogh-push-secret",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });

function constantTimeEqual(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

function base64Url(bytes: Uint8Array): string {
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replace(/=/g, "").replace(/\+/g, "-").replace(/\//g, "_");
}

function encodeJson(value: unknown): string {
  return base64Url(new TextEncoder().encode(JSON.stringify(value)));
}

function pemToBytes(pem: string): Uint8Array {
  const clean = pem.replace(/-----BEGIN PRIVATE KEY-----|-----END PRIVATE KEY-----|\s/g, "");
  const binary = atob(clean);
  return Uint8Array.from(binary, (char) => char.charCodeAt(0));
}

async function createFcmAccessToken(serviceAccount: {
  client_email: string;
  private_key: string;
}): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  const unsigned = `${encodeJson({ alg: "RS256", typ: "JWT" })}.${encodeJson({
    iss: serviceAccount.client_email,
    scope: "https://www.googleapis.com/auth/firebase.messaging",
    aud: "https://oauth2.googleapis.com/token",
    iat: now,
    exp: now + 3600,
  })}`;
  const key = await crypto.subtle.importKey(
    "pkcs8",
    pemToBytes(serviceAccount.private_key),
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const signature = new Uint8Array(
    await crypto.subtle.sign("RSASSA-PKCS1-v1_5", key, new TextEncoder().encode(unsigned)),
  );
  const assertion = `${unsigned}.${base64Url(signature)}`;
  const response = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion,
    }),
  });
  const payload = await response.json().catch(() => ({}));
  if (!response.ok || typeof payload.access_token !== "string") {
    throw new Error(`FCM_OAUTH_FAILED_${response.status}`);
  }
  return payload.access_token;
}

function stringifyData(value: unknown): Record<string, string> {
  if (!value || typeof value !== "object" || Array.isArray(value)) return {};
  const out: Record<string, string> = {};
  for (const [key, item] of Object.entries(value as Record<string, unknown>)) {
    if (key === "push") continue;
    if (item === null || item === undefined) continue;
    out[key] = typeof item === "string" ? item : JSON.stringify(item);
  }
  return out;
}

async function rest(
  base: string,
  serviceKey: string,
  path: string,
  init: RequestInit = {},
): Promise<Response> {
  return await fetch(`${base}/rest/v1/${path}`, {
    ...init,
    headers: {
      apikey: serviceKey,
      Authorization: `Bearer ${serviceKey}`,
      "Content-Type": "application/json",
      ...(init.headers ?? {}),
    },
  });
}

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (request.method !== "POST") return json({ error: "METHOD_NOT_ALLOWED" }, 405);

  const expectedSecret = Deno.env.get("PATOGH_PUSH_CRON_SECRET") ?? "";
  const suppliedSecret = request.headers.get("x-patogh-push-secret") ?? "";
  if (expectedSecret.length < 32 || !constantTimeEqual(expectedSecret, suppliedSecret)) {
    return json({ error: "UNAUTHORIZED" }, 401);
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  const rawAccount = Deno.env.get("FCM_SERVICE_ACCOUNT_JSON") ?? "";
  const expectedProjectId = Deno.env.get("FCM_PROJECT_ID") ?? "";
  if (!supabaseUrl || !serviceKey || !rawAccount || !expectedProjectId) {
    return json({ error: "PUSH_SECRETS_NOT_CONFIGURED" }, 503);
  }

  let account: { project_id: string; client_email: string; private_key: string };
  try {
    account = JSON.parse(rawAccount);
    if (!account.project_id || !account.client_email || !account.private_key ||
        account.project_id !== expectedProjectId) {
      throw new Error("service account project mismatch or invalid service account");
    }
  } catch {
    return json({ error: "INVALID_FCM_SERVICE_ACCOUNT_JSON" }, 503);
  }

  const rawWebAppUrl = Deno.env.get("PATOGH_WEB_APP_URL")?.trim();
  let configuredWebAppUrl: string | undefined;
  if (rawWebAppUrl) {
    try {
      const parsedWebAppUrl = new URL(rawWebAppUrl);
      if (parsedWebAppUrl.protocol !== "https:") throw new Error("HTTPS required");
      configuredWebAppUrl = parsedWebAppUrl.toString();
    } catch {
      return json({ error: "INVALID_PATOGH_WEB_APP_URL" }, 503);
    }
  }

  try {
    const accessToken = await createFcmAccessToken(account);
    const claimResponse = await rest(
      supabaseUrl,
      serviceKey,
      "rpc/claim_push_delivery_batch_v14",
      { method: "POST", body: JSON.stringify({ p_limit: 50 }) },
    );
    if (!claimResponse.ok) {
      return json({ error: "PUSH_QUEUE_CLAIM_FAILED", status: claimResponse.status }, 502);
    }
    const jobs = await claimResponse.json() as Array<Record<string, unknown>>;
    let sent = 0;
    let failed = 0;
    let noTokens = 0;

    for (const job of jobs) {
      const queueId = String(job.id ?? "");
      const userId = String(job.user_id ?? "");
      const title = String(job.title ?? "پاتوق");
      const body = String(job.body ?? "");
      const data = {
        ...stringifyData(job.data),
        notification_id: String(job.notification_id ?? ""),
      };
      if (!queueId || !userId) {
        failed++;
        continue;
      }

      const tokenResponse = await rest(
        supabaseUrl,
        serviceKey,
        `device_tokens?select=token,platform&user_id=eq.${encodeURIComponent(userId)}`,
      );
      if (!tokenResponse.ok) {
        failed++;
        await rest(supabaseUrl, serviceKey, "rpc/finish_push_delivery_v14", {
          method: "POST",
          body: JSON.stringify({
            p_queue_id: queueId,
            p_success: false,
            p_error: `DEVICE_TOKEN_LOOKUP_${tokenResponse.status}`,
            p_retry_seconds: 300,
          }),
        });
        continue;
      }
      const tokens = await tokenResponse.json() as Array<{ token: string; platform?: string }>;
      if (!tokens.length) {
        noTokens++;
        await rest(supabaseUrl, serviceKey, "rpc/finish_push_delivery_v14", {
          method: "POST",
          body: JSON.stringify({
            p_queue_id: queueId,
            p_success: false,
            p_error: "NO_REGISTERED_DEVICE_TOKENS",
            p_retry_seconds: 3600,
          }),
        });
        continue;
      }

      let delivered = 0;
      const errors: string[] = [];
      for (const device of tokens) {
        const fcmResponse = await fetch(
          `https://fcm.googleapis.com/v1/projects/${encodeURIComponent(account.project_id)}/messages:send`,
          {
            method: "POST",
            headers: {
              Authorization: `Bearer ${accessToken}`,
              "Content-Type": "application/json",
            },
            body: JSON.stringify({
              message: {
                token: device.token,
                notification: { title, body },
                data,
                android: { priority: "HIGH", notification: { channel_id: "patogh_notifications" } },
                apns: { payload: { aps: { sound: "default" } } },
                webpush: {
                  headers: { Urgency: "high" },
                  notification: { title, body },
                  ...(configuredWebAppUrl ? { fcmOptions: { link: configuredWebAppUrl } } : {}),
                },
              },
            }),
          },
        );

        if (fcmResponse.ok) {
          delivered++;
          continue;
        }

        const fcmError = await fcmResponse.json().catch(() => ({}));
        const errorCode = String(fcmError?.error?.details?.[0]?.errorCode ?? "");
        const errorStatus = String(fcmError?.error?.status ?? "");
        if (errorCode === "UNREGISTERED" || errorStatus === "NOT_FOUND") {
          await rest(
            supabaseUrl,
            serviceKey,
            `device_tokens?user_id=eq.${encodeURIComponent(userId)}&token=eq.${encodeURIComponent(device.token)}`,
            { method: "DELETE" },
          );
        }
        errors.push(`${device.platform ?? "device"}:${fcmResponse.status}:${errorStatus || errorCode || "FCM_ERROR"}`);
      }

      if (delivered > 0) {
        sent++;
        await rest(supabaseUrl, serviceKey, "rpc/finish_push_delivery_v14", {
          method: "POST",
          body: JSON.stringify({ p_queue_id: queueId, p_success: true }),
        });
      } else {
        failed++;
        const attempt = Number(job.attempts ?? 1);
        const retrySeconds = Math.min(21600, 60 * Math.pow(2, Math.min(attempt, 8)));
        await rest(supabaseUrl, serviceKey, "rpc/finish_push_delivery_v14", {
          method: "POST",
          body: JSON.stringify({
            p_queue_id: queueId,
            p_success: false,
            p_error: errors.join("; ").slice(0, 1000) || "FCM_DELIVERY_FAILED",
            p_retry_seconds: retrySeconds,
          }),
        });
      }
    }

    return json({ claimed: jobs.length, sent, failed, no_registered_tokens: noTokens });
  } catch (error) {
    return json({ error: "PUSH_WORKER_FAILED", detail: String(error).slice(0, 500) }, 500);
  }
});
