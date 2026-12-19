import { createClient } from "npm:@supabase/supabase-js@2";

Deno.serve(async (req) => {
  if (req.method !== "POST") {
    return new Response("METHOD_NOT_ALLOWED", { status: 405 });
  }

  const expectedSecret = Deno.env.get("PATOGH_REMINDER_CRON_SECRET")?.trim();
  const suppliedSecret = req.headers.get("x-patogh-cron-secret")?.trim();
  if (!expectedSecret || !suppliedSecret || suppliedSecret !== expectedSecret) {
    return new Response("UNAUTHORIZED", { status: 401 });
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseUrl || !serviceRoleKey) {
    return new Response("BACKEND_NOT_CONFIGURED", { status: 503 });
  }

  try {
    const client = createClient(supabaseUrl, serviceRoleKey, {
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const { data, error } = await client.rpc(
      "process_due_occasion_reminders_v14",
      { p_limit: 200 },
    );
    if (error) {
      console.error("REMINDER_WORKER_RPC_FAILED", error.message);
      return new Response("REMINDER_WORKER_FAILED", { status: 502 });
    }

    return new Response(
      JSON.stringify({ processed: Number(data ?? 0) }),
      { headers: { "content-type": "application/json" } },
    );
  } catch (error) {
    console.error("REMINDER_WORKER_ERROR", String(error));
    return new Response("REMINDER_WORKER_FAILED", { status: 500 });
  }
});
