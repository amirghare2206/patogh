export {};

// Trusted calendar-feed synchronizer for Patogh V14.
// Required secrets: SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY,
// PATOGH_CALENDAR_SYNC_SECRET. Optional: TIMESTAMP_IR_API_KEY,
// CALENDAR_FEED_ALLOWED_HOSTS (comma-separated HTTPS host allowlist).
const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, x-patogh-calendar-secret",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });

type Source = {
  id: string;
  source_key: string;
  title: string;
  source_type: string;
  provider_name?: string | null;
  source_version?: string | null;
  feed_provider: string;
  feed_url?: string | null;
  feed_config?: Record<string, unknown> | null;
  feed_enabled: boolean;
  sync_interval_minutes?: number;
  last_synced_at?: string | null;
};

type FeedEvent = {
  external_id: string;
  title: string;
  description: string;
  starts_at: string;
  ends_at: string | null;
  all_day: boolean;
  calendar_system: string;
  certainty: number;
  region_scope: Record<string, unknown>;
  metadata: Record<string, unknown>;
};

function constantTimeEqual(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

function sourceLayer(sourceType: string): string {
  switch (sourceType) {
    case "official": return "iran_official";
    case "religious": return "islamic";
    case "heritage": return "iranian_heritage";
    case "sports": return "sports";
    case "seasonal": return "seasonal";
    case "organization": return "organization";
    default: return "global";
  }
}

function clampCertainty(value: unknown, fallback: number): number {
  const number = Number(value);
  if (!Number.isFinite(number)) return fallback;
  return Math.max(0, Math.min(1, number));
}

function isoAllDay(date: string): string {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(date)) throw new Error("INVALID_FEED_DATE");
  return `${date}T00:00:00.000Z`;
}

function jalaliFromGregorian(date: Date): { year: number; month: number; day: number } {
  const gy = date.getUTCFullYear();
  const gm = date.getUTCMonth() + 1;
  const gd = date.getUTCDate();
  const gdm = [0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334];
  let gy2 = gy - 1600;
  const gm2 = gm - 1;
  const gd2 = gd - 1;
  let dayNo = 365 * gy2
    + Math.floor((gy2 + 3) / 4)
    - Math.floor((gy2 + 99) / 100)
    + Math.floor((gy2 + 399) / 400);
  dayNo += gdm[gm2] + gd2;
  const leap = (gy % 4 === 0 && gy % 100 !== 0) || gy % 400 === 0;
  if (gm2 > 1 && leap) dayNo++;
  let jDayNo = dayNo - 79;
  const jNp = Math.floor(jDayNo / 12053);
  jDayNo %= 12053;
  let jy = 979 + 33 * jNp + 4 * Math.floor(jDayNo / 1461);
  jDayNo %= 1461;
  if (jDayNo >= 366) {
    jy += Math.floor((jDayNo - 1) / 365);
    jDayNo = (jDayNo - 1) % 365;
  }
  const jm = jDayNo < 186
    ? 1 + Math.floor(jDayNo / 31)
    : 7 + Math.floor((jDayNo - 186) / 30);
  const jd = jDayNo < 186
    ? 1 + (jDayNo % 31)
    : 1 + ((jDayNo - 186) % 30);
  return { year: jy, month: jm, day: jd };
}

function addJalaliMonths(year: number, month: number, delta: number) {
  let index = year * 12 + month - 1 + delta;
  return { year: Math.floor(index / 12), month: (index % 12) + 1 };
}

function parseIcsDate(value: string, tzid?: string): { date: string; allDay: boolean } {
  const raw = value.trim();
  if (/^\d{8}$/.test(raw)) {
    return { date: isoAllDay(`${raw.slice(0, 4)}-${raw.slice(4, 6)}-${raw.slice(6, 8)}`), allDay: true };
  }
  const match = raw.match(/^(\d{4})(\d{2})(\d{2})T(\d{2})(\d{2})(\d{2})?(Z)?$/);
  if (!match) throw new Error("UNSUPPORTED_ICS_DATETIME");
  const [, ys, mos, ds, hs, mis, ss = "00", utcFlag] = match;
  const year = Number(ys), month = Number(mos), day = Number(ds);
  const hour = Number(hs), minute = Number(mis), second = Number(ss);
  if (utcFlag === "Z" || !tzid) {
    return {
      date: new Date(Date.UTC(year, month - 1, day, hour, minute, second)).toISOString(),
      allDay: false,
    };
  }
  const guess = Date.UTC(year, month - 1, day, hour, minute, second);
  const formatter = new Intl.DateTimeFormat("en-CA", {
    timeZone: tzid,
    year: "numeric", month: "2-digit", day: "2-digit",
    hour: "2-digit", minute: "2-digit", second: "2-digit",
    hourCycle: "h23",
  });
  const parts = Object.fromEntries(formatter.formatToParts(new Date(guess)).map((part) => [part.type, part.value]));
  const represented = Date.UTC(
    Number(parts.year), Number(parts.month) - 1, Number(parts.day),
    Number(parts.hour), Number(parts.minute), Number(parts.second),
  );
  return { date: new Date(guess - (represented - guess)).toISOString(), allDay: false };
}

function unfoldIcs(text: string): string[] {
  const physical = text.replace(/\r\n/g, "\n").replace(/\r/g, "\n").split("\n");
  const lines: string[] = [];
  for (const line of physical) {
    if ((line.startsWith(" ") || line.startsWith("\t")) && lines.length) {
      lines[lines.length - 1] += line.slice(1);
    } else {
      lines.push(line);
    }
  }
  return lines;
}

function unescapeIcs(value: string): string {
  return value.replace(/\\n/gi, "\n").replace(/\\,/g, ",").replace(/\\;/g, ";").replace(/\\\\/g, "\\").trim();
}

function parseIcs(text: string, certainty: number): FeedEvent[] {
  const lines = unfoldIcs(text);
  const events: FeedEvent[] = [];
  let current: Record<string, { value: string; params: Record<string, string> }> | null = null;
  for (const line of lines) {
    if (line === "BEGIN:VEVENT") { current = {}; continue; }
    if (line === "END:VEVENT" && current) {
      const start = current.DTSTART;
      const uid = current.UID?.value;
      const summary = current.SUMMARY?.value;
      if (start && uid && summary) {
        const parsedStart = parseIcsDate(start.value, start.params.TZID);
        const end = current.DTEND
          ? parseIcsDate(current.DTEND.value, current.DTEND.params.TZID).date
          : null;
        events.push({
          external_id: uid,
          title: unescapeIcs(summary),
          description: unescapeIcs(current.DESCRIPTION?.value ?? ""),
          starts_at: parsedStart.date,
          ends_at: end,
          all_day: parsedStart.allDay,
          calendar_system: "gregorian",
          certainty,
          region_scope: {},
          metadata: { provider: "ics", status: current.STATUS?.value ?? "CONFIRMED" },
        });
      }
      current = null;
      continue;
    }
    if (!current) continue;
    const colon = line.indexOf(":");
    if (colon < 1) continue;
    const left = line.slice(0, colon);
    const value = line.slice(colon + 1);
    const [key, ...rawParams] = left.split(";");
    const params: Record<string, string> = {};
    for (const param of rawParams) {
      const split = param.indexOf("=");
      if (split > 0) params[param.slice(0, split).toUpperCase()] = param.slice(split + 1).replace(/^"|"$/g, "");
    }
    current[key.toUpperCase()] = { value, params };
  }
  return events;
}

async function fetchJson(url: string, headers: Record<string, string> = {}) {
  const response = await fetch(url, {
    headers: { Accept: "application/json", ...headers },
    redirect: "error",
    signal: AbortSignal.timeout(20000),
  });
  if (!response.ok) throw new Error(`FEED_HTTP_${response.status}`);
  return await response.json();
}

function timestampEvents(payload: any, certainty: number): FeedEvent[] {
  const rows = Array.isArray(payload?.events) ? payload.events : [];
  return rows.flatMap((row: any) => {
    const date = String(row.gregorian_date ?? "");
    const title = String(row.title ?? row.name ?? "");
    if (!/^\d{4}-\d{2}-\d{2}$/.test(date) || !title) return [];
    return [{
      external_id: `timestamp:${String(row.id ?? `${date}:${title}`)}`,
      title,
      description: row.description ? String(row.description) : "",
      starts_at: isoAllDay(date),
      ends_at: null,
      all_day: true,
      calendar_system: "jalali/gregorian",
      certainty,
      region_scope: { scope: row.scope ?? null, province: row.province ?? null },
      metadata: {
        provider: "timestamp.ir",
        jalali_date: row.jalali_date ?? null,
        lunar_date: row.lunar_date ?? null,
        category: row.category ?? null,
        is_holiday: row.is_holiday === true,
      },
    }];
  });
}

async function getTimestampFeed(config: Record<string, unknown>, certainty: number): Promise<FeedEvent[]> {
  const apiKey = Deno.env.get("TIMESTAMP_IR_API_KEY") ?? "";
  if (!apiKey) throw new Error("TIMESTAMP_IR_API_KEY_NOT_CONFIGURED");
  const now = new Date();
  const jalali = jalaliFromGregorian(now);
  const monthsAhead = Math.max(1, Math.min(3, Number(config.months_ahead ?? 2)));
  const all: FeedEvent[] = [];
  for (let offset = 0; offset < monthsAhead; offset++) {
    const ym = addJalaliMonths(jalali.year, jalali.month, offset);
    const url = `https://api.timestamp.ir/v1/events?year=${ym.year}&month=${ym.month}`;
    const payload = await fetchJson(url, { "X-API-Key": apiKey });
    all.push(...timestampEvents(payload, certainty));
  }
  return all;
}

async function getNagerFeed(config: Record<string, unknown>, certainty: number): Promise<FeedEvent[]> {
  const country = String(config.country_code ?? "").trim().toUpperCase();
  if (!/^[A-Z]{2}$/.test(country)) throw new Error("NAGER_COUNTRY_CODE_REQUIRED");
  const year = new Date().getUTCFullYear();
  const all: FeedEvent[] = [];
  for (const y of [year, year + 1]) {
    const payload = await fetchJson(`https://nagerholidays.com/api/v4/Holidays/${country}/${y}`);
    if (!Array.isArray(payload)) throw new Error("INVALID_NAGER_RESPONSE");
    for (const row of payload) {
      const date = String(row.date ?? "");
      const title = String(row.name ?? "");
      if (!/^\d{4}-\d{2}-\d{2}$/.test(date) || !title) continue;
      all.push({
        external_id: `nager:${country}:${date}:${title}`,
        title,
        description: (row.holidayTypes ?? []).join(", "),
        starts_at: isoAllDay(date),
        ends_at: null,
        all_day: true,
        calendar_system: "gregorian",
        certainty,
        region_scope: {
          country_code: country,
          national_holiday: row.nationalHoliday === true,
          subdivision_codes: row.subdivisionCodes ?? [],
        },
        metadata: { provider: "Nager.Date v4", holiday_types: row.holidayTypes ?? [] },
      });
    }
  }
  return all;
}

function ddmmyyyyToIso(value: string): string | null {
  const match = value.match(/^(\d{2})-(\d{2})-(\d{4})$/);
  if (!match) return null;
  return `${match[3]}-${match[2]}-${match[1]}`;
}

async function getAladhanFeed(config: Record<string, unknown>, certainty: number): Promise<FeedEvent[]> {
  const method = String(config.calendar_method ?? "HJCoSA");
  if (!['HJCoSA', 'UAQ', 'DIYANET', 'MATHEMATICAL'].includes(method)) {
    throw new Error("INVALID_ALADHAN_CALENDAR_METHOD");
  }
  const now = new Date();
  const all: FeedEvent[] = [];
  for (let offset = 0; offset < 3; offset++) {
    const d = new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth() + offset, 1));
    const month = d.getUTCMonth() + 1;
    const year = d.getUTCFullYear();
    const payload = await fetchJson(
      `https://api.aladhan.com/v1/gToHCalendar/${month}/${year}?calendarMethod=${encodeURIComponent(method)}`,
    );
    const days = Array.isArray(payload?.data) ? payload.data : [];
    for (const item of days) {
      const holidays = Array.isArray(item?.hijri?.holidays) ? item.hijri.holidays : [];
      const date = ddmmyyyyToIso(String(item?.gregorian?.date ?? ""));
      if (!date) continue;
      for (const holiday of holidays) {
        const title = String(holiday ?? "").trim();
        if (!title) continue;
        all.push({
          external_id: `aladhan:${method}:${String(item?.hijri?.date ?? date)}:${title}`,
          title,
          description: "تاریخ محاسباتی قمری؛ ممکن است با رؤیت محلی هلال یک روز اختلاف داشته باشد.",
          starts_at: isoAllDay(date),
          ends_at: null,
          all_day: true,
          calendar_system: "hijri/gregorian",
          certainty,
          region_scope: {},
          metadata: {
            provider: "AlAdhan",
            calendar_method: method,
            hijri_date: item?.hijri?.date ?? null,
            local_moon_sighting_required: true,
          },
        });
      }
    }
  }
  return all;
}

async function getIcsFeed(source: Source, certainty: number): Promise<FeedEvent[]> {
  const urlText = String(source.feed_url ?? "");
  const url = new URL(urlText);
  if (url.protocol !== "https:") throw new Error("ICS_HTTPS_REQUIRED");
  const allow = (Deno.env.get("CALENDAR_FEED_ALLOWED_HOSTS") ?? "")
    .split(",").map((host) => host.trim().toLowerCase()).filter(Boolean);
  if (!allow.length || !allow.includes(url.hostname.toLowerCase())) {
    throw new Error("ICS_HOST_NOT_ALLOWLISTED");
  }
  const response = await fetch(url, {
    headers: { Accept: "text/calendar,text/plain;q=0.9" },
    redirect: "error",
    signal: AbortSignal.timeout(20000),
  });
  if (!response.ok) throw new Error(`ICS_HTTP_${response.status}`);
  const text = await response.text();
  if (text.length > 5_000_000) throw new Error("ICS_FEED_TOO_LARGE");
  return parseIcs(text, certainty);
}

async function rest(base: string, serviceKey: string, path: string, init: RequestInit = {}) {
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

async function upsertRows(
  base: string,
  serviceKey: string,
  table: string,
  rows: Record<string, unknown>[],
  conflict: string,
) {
  let count = 0;
  for (let index = 0; index < rows.length; index += 100) {
    const batch = rows.slice(index, index + 100);
    const response = await rest(
      base,
      serviceKey,
      `${table}?on_conflict=${encodeURIComponent(conflict)}`,
      {
        method: "POST",
        headers: { Prefer: "resolution=merge-duplicates,return=minimal" },
        body: JSON.stringify(batch),
      },
    );
    if (!response.ok) throw new Error(`${table.toUpperCase()}_UPSERT_${response.status}`);
    count += batch.length;
  }
  return count;
}

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (request.method !== "POST") return json({ error: "METHOD_NOT_ALLOWED" }, 405);

  const expected = Deno.env.get("PATOGH_CALENDAR_SYNC_SECRET") ?? "";
  const supplied = request.headers.get("x-patogh-calendar-secret") ?? "";
  if (expected.length < 32 || !constantTimeEqual(expected, supplied)) {
    return json({ error: "UNAUTHORIZED" }, 401);
  }

  const base = Deno.env.get("SUPABASE_URL") ?? "";
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  if (!base || !serviceKey) return json({ error: "SUPABASE_SECRETS_NOT_CONFIGURED" }, 503);

  try {
    const sourceResponse = await rest(
      base,
      serviceKey,
      "calendar_sources?select=*&enabled=eq.true&feed_enabled=eq.true",
    );
    if (!sourceResponse.ok) return json({ error: "SOURCE_LOOKUP_FAILED" }, 502);
    const sources = await sourceResponse.json() as Source[];
    const now = Date.now();
    const due = sources.filter((source) => {
      if (!source.last_synced_at) return true;
      const interval = Math.max(15, Number(source.sync_interval_minutes ?? 1440)) * 60_000;
      return now - new Date(source.last_synced_at).getTime() >= interval;
    }).slice(0, 20);

    const results: Array<Record<string, unknown>> = [];
    for (const source of due) {
      const runInsert = await rest(base, serviceKey, "calendar_feed_sync_runs_v14", {
        method: "POST",
        headers: { Prefer: "return=representation" },
        body: JSON.stringify({
          source_id: source.id,
          provider: source.feed_provider,
          status: "running",
        }),
      });
      const runRows = runInsert.ok ? await runInsert.json().catch(() => []) : [];
      const runId = Array.isArray(runRows) ? runRows[0]?.id : null;
      try {
        const config = source.feed_config ?? {};
        const providerDefaultCertainty: Record<string, number> = {
          nager_date_v4: 0.75,
          timestamp_ir: 0.85,
          aladhan_hijri: 0.65,
          ics: 0.75,
        };
        const certainty = clampCertainty(
          config.certainty,
          providerDefaultCertainty[source.feed_provider] ?? 0.7,
        );
        let events: FeedEvent[] = [];
        switch (source.feed_provider) {
          case "nager_date_v4": events = await getNagerFeed(config, certainty); break;
          case "timestamp_ir": events = await getTimestampFeed(config, certainty); break;
          case "aladhan_hijri": events = await getAladhanFeed(config, certainty); break;
          case "ics": events = await getIcsFeed(source, certainty); break;
          default: throw new Error("UNSUPPORTED_OR_MANUAL_FEED_PROVIDER");
        }
        const layer = sourceLayer(source.source_type);
        const sourceVersion = source.source_version ?? source.feed_provider;
        const calendarRows = events.map((event) => ({
          source_id: source.id,
          external_id: event.external_id,
          title: event.title,
          description: event.description,
          layer,
          calendar_system: event.calendar_system,
          starts_at: event.starts_at,
          ends_at: event.ends_at,
          all_day: event.all_day,
          region_scope: event.region_scope,
          source_version: sourceVersion,
          certainty: event.certainty,
          event_generation_enabled: config.event_generation_enabled === true,
          metadata: { ...event.metadata, source_key: source.source_key },
          last_updated_at: new Date().toISOString(),
        }));
        await upsertRows(base, serviceKey, "calendar_occasions", calendarRows, "source_id,external_id");

        if (source.source_type === "sports" || source.source_type === "seasonal") {
          const sportsRows = events.map((event) => ({
            source_id: source.id,
            external_id: event.external_id,
            title: event.title,
            event_type: source.source_type === "sports" ? "sports" : "seasonal",
            starts_at: event.starts_at,
            ends_at: event.ends_at,
            geography: event.region_scope,
            participants: [],
            status: "scheduled",
            metadata: { ...event.metadata, description: event.description, source_key: source.source_key },
            last_updated_at: new Date().toISOString(),
          }));
          await upsertRows(base, serviceKey, "sports_seasonal_events", sportsRows, "source_id,external_id");
        }

        await rest(base, serviceKey, `calendar_sources?id=eq.${encodeURIComponent(source.id)}`, {
          method: "PATCH",
          body: JSON.stringify({
            last_synced_at: new Date().toISOString(),
            last_sync_status: "success",
            last_sync_error: null,
            last_sync_count: events.length,
          }),
        });
        if (runId) {
          await rest(base, serviceKey, `calendar_feed_sync_runs_v14?id=eq.${encodeURIComponent(String(runId))}`, {
            method: "PATCH",
            body: JSON.stringify({
              status: "success",
              records_count: events.length,
              completed_at: new Date().toISOString(),
            }),
          });
        }
        results.push({ source_key: source.source_key, status: "success", records: events.length });
      } catch (error) {
        const message = String(error).slice(0, 1000);
        await rest(base, serviceKey, `calendar_sources?id=eq.${encodeURIComponent(source.id)}`, {
          method: "PATCH",
          body: JSON.stringify({
            last_sync_status: "failed",
            last_sync_error: message,
          }),
        });
        if (runId) {
          await rest(base, serviceKey, `calendar_feed_sync_runs_v14?id=eq.${encodeURIComponent(String(runId))}`, {
            method: "PATCH",
            body: JSON.stringify({
              status: "failed",
              error_message: message,
              completed_at: new Date().toISOString(),
            }),
          });
        }
        results.push({ source_key: source.source_key, status: "failed", error: message });
      }
    }

    return json({
      scanned: sources.length,
      due: due.length,
      success: results.filter((item) => item.status === "success").length,
      failed: results.filter((item) => item.status === "failed").length,
      results,
    });
  } catch (error) {
    return json({ error: "CALENDAR_SYNC_FAILED", detail: String(error).slice(0, 500) }, 500);
  }
});
