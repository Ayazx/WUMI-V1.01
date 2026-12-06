// Scheduler entry point for the automation workers in migration 20261206000259.
//
// POST /functions/v1/run-automation-sweep
//   Authorization: Bearer <AUTOMATION_CRON_SECRET>
//   { "dry_run": false, "job": "all", "facility_id": "<uuid>" }   (job and facility_id are optional)
//
// Deploy with `supabase functions deploy run-automation-sweep --no-verify-jwt`: the caller proves
// itself with the shared cron secret, not a user JWT. With the secret unset (or shorter than 32
// characters) every request is refused with 503. The function calls
// public.api_run_facility_automation_sweep as service_role and returns counts only: no PHI, no logs.

type Env = { get(name: string): string | undefined };
type Fetch = (input: string, init: RequestInit) => Promise<Response>;

type RunSummary = {
  job: string;
  facility_id: string;
  status: string;
  items_scanned: number;
  items_acted: number;
  error_code: string | null;
};

const JOBS = new Set([
  "all",
  "critical_lab_sla",
  "dental_recalls_and_handoffs",
  "consultation_followups",
  "downtime_and_stale_holds",
]);
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const CODE = /^[a-z][a-z0-9_]{2,63}$/;
const MIN_SECRET_LENGTH = 32;

function json(status: number, body: unknown): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json", "cache-control": "no-store" },
  });
}

// HMAC both values under a per-request random key and compare the fixed-length digests, so neither
// the timing nor the length of the presented token says anything about the secret.
export async function secretMatches(presented: string, secret: string): Promise<boolean> {
  const key = await crypto.subtle.importKey(
    "raw",
    crypto.getRandomValues(new Uint8Array(32)),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const encode = (value: string) => crypto.subtle.sign("HMAC", key, new TextEncoder().encode(value));
  const [a, b] = (await Promise.all([encode(presented), encode(secret)])).map((d) => new Uint8Array(d));
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a[i] ^ b[i];
  return diff === 0;
}

export async function handle(req: Request, env: Env, fetchImpl: Fetch = fetch): Promise<Response> {
  const secret = env.get("AUTOMATION_CRON_SECRET") ?? "";
  const supabaseUrl = env.get("SUPABASE_URL") ?? "";
  const serviceKey = env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  if (secret.length < MIN_SECRET_LENGTH || !supabaseUrl || !serviceKey) {
    return json(503, { ok: false, error: "automation_not_configured" });
  }

  const header = req.headers.get("authorization") ?? "";
  const token = header.startsWith("Bearer ") ? header.slice("Bearer ".length) : "";
  if (!token || !(await secretMatches(token, secret))) {
    return json(401, { ok: false, error: "unauthorized" });
  }
  if (req.method !== "POST") {
    return json(405, { ok: false, error: "method_not_allowed" });
  }

  let input: Record<string, unknown>;
  try {
    const parsed: unknown = await req.json();
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) throw new Error();
    input = parsed as Record<string, unknown>;
  } catch {
    return json(400, { ok: false, error: "invalid_body" });
  }
  const job = input.job ?? "all";
  const facilityId = input.facility_id ?? null;
  // No default: a scheduler must say whether it means to write.
  if (typeof input.dry_run !== "boolean" || typeof job !== "string" || !JOBS.has(job)
      || (facilityId !== null && (typeof facilityId !== "string" || !UUID.test(facilityId)))) {
    return json(400, { ok: false, error: "invalid_argument" });
  }

  let rpc: Response;
  try {
    rpc = await fetchImpl(`${supabaseUrl.replace(/\/+$/, "")}/rest/v1/rpc/api_run_facility_automation_sweep`, {
      method: "POST",
      headers: {
        apikey: serviceKey,
        authorization: `Bearer ${serviceKey}`,
        "content-type": "application/json",
      },
      body: JSON.stringify({ p_facility_id: facilityId, p_job: job, p_dry_run: input.dry_run }),
    });
  } catch {
    return json(502, { ok: false, error: "sweep_unreachable" });
  }
  const payload = (await rpc.json().catch(() => null)) as
    | { runs?: RunSummary[]; message?: unknown }
    | null;
  if (!rpc.ok || !payload || !Array.isArray(payload.runs)) {
    const code = typeof payload?.message === "string" && CODE.test(payload.message) ? payload.message : "sweep_failed";
    return json(502, { ok: false, error: code });
  }

  const runs = payload.runs;
  const byStatus: Record<string, number> = {};
  for (const run of runs) byStatus[run.status] = (byStatus[run.status] ?? 0) + 1;
  return json(200, {
    ok: true,
    dry_run: input.dry_run,
    job,
    facilities: new Set(runs.map((run) => run.facility_id)).size,
    runs: runs.length,
    by_status: byStatus,
    items_scanned: runs.reduce((sum, run) => sum + run.items_scanned, 0),
    items_acted: runs.reduce((sum, run) => sum + run.items_acted, 0),
    failures: runs
      .filter((run) => run.status === "failed")
      .map((run) => ({ job: run.job, facility_id: run.facility_id, error_code: run.error_code })),
  });
}

const deno = (globalThis as {
  Deno?: { env: Env; serve(handler: (req: Request) => Promise<Response>): unknown };
}).Deno;
if (deno) {
  deno.serve((req) =>
    handle(req, deno.env).catch(() => json(500, { ok: false, error: "internal_error" })),
  );
}
