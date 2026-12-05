# Stack Research

**Domain:** Multi-sided digital health platform (EHR + HMIS) — Flutter + Supabase, Pakistan-first
**Researched:** 2026-06-07
**Confidence:** HIGH (versions verified against pub.dev API on 2026-06-07; RLS/RBAC patterns verified against official Supabase docs + multiple corroborating sources)

> Scope note: The core stack (Flutter/Riverpod/GoRouter/Material 3/Supabase/Freezed/flutter_secure_storage) is **DECIDED** and is not re-litigated here. This document does two things: (1) pins **current, prescriptive versions** for that stack and its supporting libraries, and (2) gives **concrete, safe implementation patterns** for the six hard parts: RBAC+per-user permissions on RLS, FHIR-in-Postgres, secure file storage, immutable audit, the Flutter package set, and Pakistani realities (low-end Android, offline, Urdu/RTL).

---

## Recommended Stack

### Core Technologies

| Technology | Version | Purpose | Why Recommended |
|------------|---------|---------|-----------------|
| Flutter (Dart SDK) | Dart **≥3.9** (Flutter 3.35+/4.x channel) | Cross-platform UI (Android primary, iOS, web) | Single codebase; required floor for Riverpod 3 / Freezed 3. Pin the exact Flutter version in `.fvmrc`/CI so all builds are reproducible. |
| `supabase_flutter` | **2.14.1** (2026-06-05) | Auth + Postgres (PostgREST) + Storage + Realtime + Edge Functions client | The official, actively-released SDK (last publish 2 days before research). Wraps GoTrue, PostgREST, Realtime, Storage in one package. |
| `flutter_riverpod` | **3.3.1** (2026-03-09) | State management / DI | Decided. v3 is a **major** redesign — see "What NOT to Use" for the legacy-provider trap and the migration notes. |
| `riverpod_annotation` + `riverpod_generator` | annotation **3.x** / generator **4.0.3** (2026-02-03) | Codegen for providers (`@riverpod`) | Use the code-gen approach (not hand-written providers) — it is the v3-blessed path and avoids the moved-to-`legacy.dart` providers entirely. |
| `go_router` | **17.3.0** (2026-06-02) | Declarative routing + deep links + the debug "jump to any screen" backdoor | Decided. v17 is current; routing is stable. Use `redirect` for auth/role gating, `StatefulShellRoute` for the per-role bottom-nav shells. |
| `freezed` + `freezed_annotation` | **3.2.5** (2026-02-03) | Immutable models, unions, `copyWith` | Decided. v3 is a **major** release (sealed-class based); pairs with json_serializable for DTOs. |
| `json_serializable` + `json_annotation` | **6.14.0** (2026-05-15) | JSON (de)serialization for Supabase rows & FHIR DTOs | Standard. Keep `explicitToJson: true` for nested FHIR-aligned objects. |
| `build_runner` | **2.15.0** (2026-04-30) | Runs all codegen (freezed, json, riverpod) | Required dev dependency for the three generators above. |
| `flutter_secure_storage` | **10.3.1** (2026-05-27) | Encrypted token/PHI-at-rest on device | Decided. v10 uses Keystore/Keychain. **Purge on logout** (a named defect from the prior build). On Android set `AndroidOptions(encryptedSharedPreferences: true)`. |
| PostgreSQL (via Supabase) | **15+** (Supabase managed) | ACID relational store; RLS engine; JSONB for FHIR | The whole security model (RLS, SECURITY DEFINER, triggers, generated columns) lives here. |

### Supporting Libraries

| Library | Version | Purpose | When to Use |
|---------|---------|---------|-------------|
| `mobile_scanner` | **7.2.0** (2026-02-18) | QR **scanning** (provider scans patient health card → CNIC/App ID lookup) | Always (this is the primary patient-retrieval flow). MLKit/AVFoundation-backed, actively maintained. **Use this, not `qr_code_scanner`.** |
| `qr_flutter` | **4.1.0** (2023-05-14) | QR **generation** (render the patient's health-card QR) | Always for display. Note: it is stable but old; it only *draws* a QR, so staleness is low-risk. Pair with `mobile_scanner` for the read side. |
| `fl_chart` | **1.2.0** (2026-03-13) | Health trends/graphs (vitals, repeated labs) | **Default choice** — MIT, free, now at a stable 1.x. Line/bar/scatter cover BP, glucose, weight trends. |
| `syncfusion_flutter_charts` | **33.2.10** (2026-06-02) | Richer clinical charts (range bands, annotations, export) | **Only if** fl_chart's styling is insufficient. Requires a Syncfusion **community/commercial license** — gated by budget, so default to fl_chart and treat Syncfusion as an opt-in. |
| `file_picker` | **11.0.2** (2026-04-06) | Pick PDFs/images to upload as reports | Lab/provider report upload. v11 is current. |
| `image_picker` | **1.2.2** (2026-04-28) | Camera/gallery capture of report images | When the source is a photo rather than a stored file. Official Flutter-team plugin. |
| `flutter_image_compress` | **2.4.0** (2025-01-02) | Client-side image compression before upload | **Always** before uploading report images — required by REQ ("compression") and critical for intermittent connectivity. Compress to ~1600px / JPEG q75 client-side; this is the cheapest bandwidth win. |
| `cached_network_image` | **3.4.1** (2024-08-13) | Cache remote images/thumbnails | Viewing report thumbnails and avatars; cuts re-downloads on flaky networks. Stable; low churn. |
| `open_filex` | **4.7.0** (2025-03-06) | Open downloaded PDFs/images in the OS viewer | "View report" after fetching a signed URL to a temp file. |
| `printing` + `pdf` | **5.14.3** / **3.12.0** (2026-03-15) | Generate/print PDFs (prescriptions, lab reports, health-card) | When the app must *produce* a document (e-prescription printout, report export). |
| `intl` | **0.20.2** (2025-01-24) | i18n/l10n + date/number formatting | Required foundation for **Urdu/RTL** later and for locale-correct dates now. Pair with Flutter's `gen_l10n` (ARB files). |
| `connectivity_plus` | **7.1.1** (2026-04-10) | Detect online/offline transitions | Drives the sync/queue UX and "you're offline" banners. **Detection only** — never gate writes on it alone (it reports the radio, not real reachability). |
| `path_provider` | **2.1.5** (2024-10-29) | Temp/app-doc directories for downloaded files & local DB | Needed by file download/open and by any local DB (drift/sqflite). |
| `flutter_form_builder` + `form_builder_validators` | **10.3.0** (2026-02-14) | Declarative clinical forms (intake, encounter, lab result entry) | **Recommended** for the many data-entry forms. Mature, widget-based, pairs with the existing CNIC/phone validators salvaged from prior builds. |

### Offline / local-first (decision pending — see "Stack Patterns by Variant")

| Library | Version | Purpose | Notes |
|---------|---------|---------|-------|
| `drift` | **2.33.0** (2026-05-03) | Typed local SQLite (reactive queries) | **Recommended local DB** if you build a custom offline cache. Type-safe, reactive, works on mobile + web (WASM). |
| `sqflite` | **2.4.3** (2026-06-02) | Raw SQLite (mobile only) | Lower-level alternative to drift; use only if you want hand-written SQL and no web target for the cache. |
| `powersync` | **2.2.0** (2026-05-27) | Turn-key offline-first sync engine for Supabase | **Recommended IF** true offline EHR editing is required. Apache-2.0 client SDK; reads Postgres WAL; handles partial sync + conflict resolution. Has a managed free tier; can self-host. See variant section. |
| `hive_ce` | **2.19.3** (2026-02-03) | Lightweight local key-value cache | Small caches (feature flags, last-synced cursors, draft form state). `hive_ce` is the maintained community fork — **use it, not the original abandoned `hive`.** |

### Development Tools

| Tool | Purpose | Notes |
|------|---------|-------|
| Supabase CLI | Local stack, migrations, edge-function dev, `db diff` | **Every schema change is a migration file** in `supabase/migrations/` (a named defect was a migration that referenced an undefined function and never applied — migrations must apply cleanly and be tested). |
| `pgTAP` (via `supabase test db`) | **Unit-test RLS policies in SQL** | Non-negotiable for this project: test each role can/can't see the right rows. Remember failed SELECT/UPDATE/DELETE under RLS return **0 rows silently** (only INSERT throws), so assert on row counts, not exceptions. |
| FVM (`.fvmrc`) | Pin the Flutter SDK version | Reproducible builds across machines/CI; avoids "works on my channel." |
| `flutter build apk --split-per-abi` / `--obfuscate --split-debug-info` | Smaller, obfuscated release APKs | Smaller download for low-end Android; obfuscation for a PHI app. |
| `custom_lint` + `riverpod_lint` | Lint Riverpod usage | Catches v3 misuse (e.g., reading providers wrong) at analyze time — supports the "0 analyzer errors" DoD. |

---

## The Six Hard Parts (Prescriptive Patterns)

### 1. RBAC + per-user permissions on RLS — **without recursive RLS or privilege escalation**

This is the project's central architectural mandate (two same-role users can differ). Build it in **four layers**, all enforced in Postgres:

```
roles  →  role_permissions (defaults per role)
                 ⊕  user_permissions (per-user GRANT/REVOKE overrides)
                 ⊗  facility_members (which facilities a user is scoped to + role-in-facility)
            all resolved by SECURITY DEFINER plpgsql helpers, surfaced to RLS via authorize()
```

**Tables (extend the official Supabase RBAC pattern with overrides + scoping):**

```sql
create type app_role       as enum ('patient','doctor','nurse','head_nurse','lab_tech','lab_admin','pharmacist','facility_admin','super_admin');
create type app_permission as enum ('encounters.read','encounters.write','billing.manage','labs.publish','rx.dispense', /* ... */);

-- base role grants
create table public.role_permissions (
  role app_role not null, permission app_permission not null,
  primary key (role, permission)
);

-- per-USER overrides (the fine-grained requirement)
create table public.user_permissions (
  user_id uuid references auth.users on delete cascade not null,
  permission app_permission not null,
  effect text not null check (effect in ('grant','revoke')),  -- explicit allow OR deny
  primary key (user_id, permission)
);

-- facility scoping (which org a user acts within + their role there)
create table public.facility_members (
  user_id uuid references auth.users on delete cascade not null,
  facility_id uuid references public.facilities not null,
  role app_role not null,
  primary key (user_id, facility_id)
);
```

**JWT custom claims via the Custom Access Token Auth Hook** — put the *role* (and optionally the list of facility_ids) into the JWT so coarse checks are free, but keep *permissions* in tables so revocation isn't blocked by token lifetime:

```sql
create or replace function public.custom_access_token_hook(event jsonb)
returns jsonb language plpgsql stable as $$
declare claims jsonb; v_role public.app_role;
begin
  select role into v_role from public.user_roles where user_id = (event->>'user_id')::uuid;
  claims := event->'claims';
  claims := jsonb_set(claims, '{user_role}', coalesce(to_jsonb(v_role), 'null'));
  -- (optional) embed facility_ids array here too
  return jsonb_set(event, '{claims}', claims);
end; $$;

-- REQUIRED grants/revokes for the hook (exact, from Supabase docs):
grant usage on schema public to supabase_auth_admin;
grant execute on function public.custom_access_token_hook to supabase_auth_admin;
revoke execute on function public.custom_access_token_hook from authenticated, anon, public;
grant all  on table public.user_roles to supabase_auth_admin;
revoke all on table public.user_roles from authenticated, anon, public;
-- plus an RLS policy letting supabase_auth_admin SELECT user_roles.
```
Then enable the hook in Dashboard → Authentication → Hooks (or `config.toml`).

**The `authorize()` resolver (role default ⊕ per-user override):**

```sql
create or replace function public.authorize(requested public.app_permission)
returns boolean
language plpgsql stable
security definer set search_path = ''   -- DEFINER + empty search_path = no recursion, no shadowing
as $$
declare v_role public.app_role; v_effect text;
begin
  select (auth.jwt() ->> 'user_role')::public.app_role into v_role;
  -- explicit per-user override wins (grant or revoke)
  select effect into v_effect from public.user_permissions
    where user_id = (select auth.uid()) and permission = requested;
  if v_effect = 'revoke' then return false; end if;
  if v_effect = 'grant'  then return true;  end if;
  -- else fall back to the role default
  return exists (select 1 from public.role_permissions
                 where role = v_role and permission = requested);
end; $$;
```

**The TWO non-negotiable safety rules (this is where projects get burned):**

1. **No recursive RLS.** A policy on table `X` must **never** run a sub-select against `X` (or against a table whose policy reads `X`). Move every cross-table/lookup check into a **`SECURITY DEFINER` function written in `LANGUAGE plpgsql`** (the resolver above). The subtle trap: a `LANGUAGE sql` SECURITY DEFINER function **gets inlined by the planner, which discards the DEFINER context and re-applies RLS → recursion returns.** `plpgsql` functions are never inlined, so they keep the elevated context. *(Verified: Supabase discussions #1138/#3328 and two independent write-ups.)*

2. **No privilege escalation.**
   - `user_roles` / `user_permissions` / `facility_members` are writable **only** by `super_admin`/`facility_admin` via SECURITY DEFINER RPCs that re-check the caller's authority — `authenticated` gets **no** direct INSERT/UPDATE on them.
   - Never read role/permission from `user_metadata` (end-users can edit that). Read it from `app_metadata`/the hook-set claim, or from the tables.
   - A facility_admin can only manage members **within their own facility** — the RPC must verify `facility_members(caller, target_facility)` before granting.

**Performance patterns that are mandatory at scale (verified — "3-min → 2ms"):**

- **Wrap auth calls in a sub-select** so the planner caches them once (initPlan), instead of per-row:
  `using ((select auth.uid()) = patient_id)` — *not* `using (auth.uid() = patient_id)`.
- **Always add `TO authenticated`** to every policy (skips evaluation for anon).
- **Index every column used in policies** (`patient_id`, `facility_id`, `user_id`).
- **Separate policies per operation** (SELECT/INSERT/UPDATE/DELETE), not one `FOR ALL` — UPDATE needs both `USING` and `WITH CHECK`, and a single `FOR ALL` can't express that safely.

**Atomic, RLS-safe slot booking** (a named prior defect): do booking inside a **SECURITY DEFINER RPC** with a uniqueness/exclusion constraint (`EXCLUDE USING gist` on `(practitioner_id, tstzrange)`), not via client-side "check then insert" — that race is exactly what let users hijack slots before.

---

### 2. FHIR-aligned schema in Postgres — **pragmatic, not "adopt all of FHIR"**

**Recommendation: hybrid relational-first model, not a FHIR document store.** Model the *core* resources you actually query as **proper relational tables** with typed columns and FKs; keep FHIR alignment at the **field-naming + a stored `fhir_json` projection** level. Do **not** store everything as opaque FHIR JSONB blobs (the fhirbase/Aidbox pure-document approach), because RLS, per-facility scoping, audit triggers, foreign keys, and trend queries all need first-class columns.

Concretely:

- **Tables (relational):** `patients` (Patient), `practitioners` (Practitioner), `organizations`/`facilities` (Organization), `encounters` (Encounter), `observations` (Observation — vitals/labs), `diagnostic_reports` (DiagnosticReport), `consents` (Consent), `provenance`/audit (Provenance), `medication_requests` (MedicationRequest/prescription). These are the resources called out in PROJECT.md — model exactly these, not the full 150-resource spec.
- **Use FHIR's *vocabulary and shapes* for columns** (e.g. Observation → `code` (LOINC), `value_quantity`, `value_unit`, `effective_time`, `status`; Encounter → `class`, `status`, `period_start/end`). This is what makes the data "FHIR-aligned" and exportable later.
- **Add a generated/maintained `fhir` JSONB column per resource table** for (a) round-tripping to true FHIR on export and (b) storing the long tail of optional fields you don't want columns for. Index it with **GIN** only if you actually query into it.
- **Use Postgres ENUMs/lookup tables for FHIR value sets** (status codes, encounter class) instead of free text.
- **Polymorphic `value[x]`**: store as a small set of typed columns (`value_quantity numeric`, `value_string text`, `value_codeable jsonb`) with a `value_type` discriminator — don't try to reproduce FHIR's full choice-type machinery.

**Why hybrid wins here:** you get SQL JOINs, FK integrity, per-row RLS, audit triggers, BRIN/BTREE indexes, and fast longitudinal/trend queries (the patient-record core value), **and** a clean path to emit conformant FHIR resources for interoperability — without paying the "parse-transform-serialize the whole blob to update one field" tax that pure-document FHIR storage incurs. *(Verified against Aidbox/fhirbase guidance and "should you use FHIR resources as your storage format?" — the consensus is hybrid for greenfield Health IT.)*

The existing `../App/updated_er.sql` FHIR-aligned ER design is the right starting point — adopt it, add the four security layers (RLS, override tables, audit triggers, consent gating) on top.

---

### 3. Secure file storage for medical reports/images

**Use private Supabase Storage buckets with RLS on `storage.objects` + path-based ownership + signed URLs. Never public buckets for PHI.**

- **Bucket = private.** Storage allows *no* access without an RLS policy on `storage.objects`. Keep `reports`, `report-images`, etc. private.
- **Path convention encodes ownership/scope:** `patient_id/encounter_id/<uuid>.pdf`. Then gate with `storage.foldername()`:
  ```sql
  -- a provider may read a report only if they have consent-backed access to that patient
  create policy "read patient reports" on storage.objects for select to authenticated
  using (
    bucket_id = 'reports'
    and public.has_patient_access( ((storage.foldername(name))[1])::uuid )  -- SECURITY DEFINER helper
  );
  ```
  Mirror with separate INSERT (lab/provider upload), UPDATE, DELETE policies. INSERT needs only INSERT; an upsert needs INSERT+SELECT+UPDATE.
- **Serve files via short-lived signed URLs** (`createSignedUrl`), not by making objects public; download to a temp dir (`path_provider`) and open with `open_filex`.
- **Compress before upload** with `flutter_image_compress` (REQ requirement); for PDFs, rely on the source. This is both a bandwidth (Pakistani connectivity) and a storage-cost (free-tier) win.
- **Store file *metadata* in a relational `attachments` table** (mime, size, sha256, uploaded_by, patient_id, diagnostic_report_id) so RLS, audit, and "lock/archive" work on rows, and Storage holds only bytes.
- **`has_patient_access()` must fold in consent** (the consent table + expiry) — file access is the highest-stakes path, so the helper is the single chokepoint that checks role/permission **and** patient consent.

---

### 4. Immutable audit logging

**Use a database-side, trigger-driven, append-only audit table — application code can never skip it.** (Don't rely on app-layer logging; it's bypassable and a named prior-build regression.)

- **One `audit.log` table**, JSONB-based (store `old_row`/`new_row`/changed-cols as `jsonb`) so every table's history lives in one place: `id, ts, actor_uid, actor_role, table_name, row_pk, action, old_data jsonb, new_data jsonb`.
- **`AFTER INSERT/UPDATE/DELETE` trigger function**, `SECURITY DEFINER`, attached to every PHI table. DEFINER lets it write to `audit.log` even though the calling role has no direct rights there.
- **Append-only / immutability:** `REVOKE UPDATE, DELETE ON audit.log FROM PUBLIC` (and from `authenticated`, `service_role` for app use); grant only INSERT via the trigger owner. The app role gets at most `SELECT`. Optionally add a `BEFORE UPDATE OR DELETE` trigger that `RAISE EXCEPTION` to make tampering impossible even by mistake.
- **Capture actor identity** via `auth.uid()`/the JWT claim inside the trigger so "who" is always recorded server-side (not trusting a client-supplied user id).
- **Index for scale:** a **BRIN** index on `ts` (append-only ⇒ physically ordered ⇒ BRIN is ~100s× smaller than BTREE) plus BTREE on `(table_name, row_pk)` for "history of this record."
- This trigger pattern doubles as FHIR **Provenance** — derive Provenance resources from `audit.log` on export. *(Verified: Supabase "Postgres Auditing in 150 lines of SQL" + Postgres wiki audit-trigger + healthcare audit guides.)*

---

### 5. Flutter package set (summary of the table above, by job)

- **QR:** `mobile_scanner` (read) + `qr_flutter` (render). *Not* `qr_code_scanner` (effectively unmaintained).
- **Charts/trends:** `fl_chart` default (MIT, free); `syncfusion_flutter_charts` only if needed (license/budget gate).
- **Files:** `file_picker` + `image_picker` (acquire) → `flutter_image_compress` (compress) → Supabase Storage → signed URL → temp file (`path_provider`) → `open_filex` (view); `printing`/`pdf` to generate docs.
- **Forms:** `flutter_form_builder` + `form_builder_validators` + salvaged CNIC/phone validators.
- **Secure storage:** `flutter_secure_storage` v10, purge-on-logout.
- **Connectivity/offline:** `connectivity_plus` (detect) + drift/PowerSync (persist/sync — see variants).

---

### 6. Pakistani realities

**Low-end Android (memory/CPU constrained):**
- **Always test in `--release` / profile mode** — debug perf is meaningless. Impeller is default but **older devices fall back to Skia**, so don't rely on Impeller-only effects.
- **Downsample images** with `cacheWidth`/`cacheHeight` and compress before upload; configure the global `ImageCache` size; lazy-load lists. Avoid large blur/shadow effects (also why neumorphism is out — perf *and* contrast).
- **Ship `--split-per-abi` APKs** (or App Bundle) for smaller downloads; `--obfuscate --split-debug-info` for a PHI app. Consider **deferred loading** for heavy, role-specific modules (admin dashboards) so the patient app stays small.

**Intermittent connectivity (offline/sync) — the real architectural fork:**
- **Baseline (recommended for v1):** online-first with **graceful degradation** — `connectivity_plus` for state, a local **draft/outbox** (drift or hive_ce) for in-progress forms and queued writes, optimistic UI, and idempotent SECURITY DEFINER RPCs so a retried write can't double-book/double-post. This covers "form survives a dropped connection" without the complexity of full bidirectional sync.
- **Full offline EHR (when required):** adopt **PowerSync** — it's the only first-class offline-first sync engine for Supabase, handles partial sync (sync only *this provider's* patients, not the whole DB — essential for PHI scope + device storage), conflict resolution, and consistency. It's Apache-2.0 client SDK with a free managed tier and a self-host option (budget-friendly). **Do not hand-roll bidirectional sync** — conflict resolution + consistency is where homegrown sync dies.
- **Decision rule below in "Stack Patterns by Variant."**

**Urdu / RTL (future, but architect now):**
- Wire `intl` + Flutter `gen_l10n` (ARB files) from day one; **externalize all strings** (no hardcoded English) so Urdu is a translation pass, not a refactor.
- Use **directionality-agnostic widgets** (`EdgeInsetsDirectional`, `start`/`end`, `Alignment.centerStart`) instead of left/right so RTL "just works" when `ur` locale is added.
- Choose a Urdu-capable font via `google_fonts` (e.g. **Noto Nastaliq Urdu** / Noto Naskh) and verify digit shaping; budget for taller line-height in Nastaliq.

---

## Installation

```yaml
# pubspec.yaml — dependencies
dependencies:
  flutter: { sdk: flutter }
  flutter_localizations: { sdk: flutter }   # for Urdu/RTL later

  supabase_flutter: ^2.14.1
  flutter_riverpod: ^3.3.1
  riverpod_annotation: ^3.3.1
  go_router: ^17.3.0
  freezed_annotation: ^3.1.0
  json_annotation: ^4.9.0

  flutter_secure_storage: ^10.3.1

  # QR
  mobile_scanner: ^7.2.0
  qr_flutter: ^4.1.0

  # charts
  fl_chart: ^1.2.0
  # syncfusion_flutter_charts: ^33.2.10   # opt-in, license-gated

  # files
  file_picker: ^11.0.2
  image_picker: ^1.2.2
  flutter_image_compress: ^2.4.0
  cached_network_image: ^3.4.1
  open_filex: ^4.7.0
  printing: ^5.14.3
  pdf: ^3.12.0
  path_provider: ^2.1.5

  # forms
  flutter_form_builder: ^10.3.0
  form_builder_validators: ^11.0.0

  # i18n + connectivity
  intl: ^0.20.2
  connectivity_plus: ^7.1.1

  # offline cache (choose per variant)
  drift: ^2.33.0
  hive_ce: ^2.19.3
  # powersync: ^2.2.0   # only if full offline-first is adopted

dev_dependencies:
  build_runner: ^2.15.0
  freezed: ^3.2.5
  json_serializable: ^6.14.0
  riverpod_generator: ^4.0.3
  custom_lint: any
  riverpod_lint: any
  # drift_dev: ^2.33.0   # if using drift
```

```bash
# codegen (run after any model/provider change)
dart run build_runner build --delete-conflicting-outputs

# Supabase: every schema change is a migration
supabase migration new <name>
supabase db push
supabase test db          # run pgTAP RLS tests
```

---

## Alternatives Considered

| Recommended | Alternative | When to Use Alternative |
|-------------|-------------|-------------------------|
| `mobile_scanner` 7.x | `qr_code_scanner` | Never for new code — it depends on an unmaintained native lib and is effectively abandoned. |
| `fl_chart` 1.x | `syncfusion_flutter_charts` 33.x | When you need range bands, financial-grade annotations, or built-in export **and** have a Syncfusion license. |
| Hybrid relational + `fhir_json` column | Pure FHIR-JSONB document store (Aidbox/fhirbase style) | Only if interop with external FHIR servers is the *primary* workload and you can run a dedicated FHIR engine — overkill and RLS-hostile for this app. |
| Online-first + outbox (baseline) | `powersync` full sync | When clinicians must create/edit records fully offline for extended periods (rural facilities with no connectivity). Adopt at the phase where that's a confirmed requirement. |
| `drift` | `sqflite` | When you want raw SQL, mobile-only, and no reactive/type-safe layer. |
| `flutter_form_builder` | `reactive_forms` 18.x | If you prefer a `FormGroup`/reactive-streams model over widget-centric forms. Both are fine; pick one and standardize. |
| `hive_ce` | `shared_preferences` | Tiny flat prefs only; never for PHI (a prior defect was plaintext-prefs PII). |

---

## What NOT to Use

| Avoid | Why | Use Instead |
|-------|-----|-------------|
| `LANGUAGE sql` SECURITY DEFINER functions in RLS | Planner **inlines** them, dropping the DEFINER context → RLS re-applies → **infinite recursion** returns. | `LANGUAGE plpgsql ... security definer set search_path = ''` |
| Sub-selects against a table inside that table's own RLS policy | Classic Postgres **infinite-recursion** error; also the prior build's RLS booking hole. | A `plpgsql` SECURITY DEFINER helper that does the lookup with elevated rights. |
| `auth.uid()` / `auth.jwt()` called bare in policies | Re-evaluated **per row** → catastrophic at scale (minutes vs ms). | `(select auth.uid())` so the planner caches it (initPlan). |
| Reading role/permissions from `user_metadata` | End-users can **edit** `user_metadata` → privilege escalation. | The auth-hook-set custom claim (`app_metadata`/`user_role`) or the permission tables. |
| Public Storage buckets for reports/images | PHI becomes world-readable; violates PDPB sensitive-data rules. | **Private** buckets + RLS on `storage.objects` + signed URLs. |
| App-layer-only audit logging | Bypassable; the prior build had audit-trigger regressions. | **DB triggers** (AFTER, SECURITY DEFINER) writing an append-only, REVOKE-protected audit table. |
| Client-side "check-then-insert" booking | Race condition = double-booking / slot hijack (named prior defect). | Atomic SECURITY DEFINER RPC + `EXCLUDE`/unique constraint in a transaction. |
| Legacy Riverpod providers (`StateProvider`, `StateNotifierProvider`, `ChangeNotifierProvider`) | Moved to `legacy.dart` in v3; not the supported path. | `@riverpod` codegen with `Notifier`/`AsyncNotifier`. |
| Original `hive` package | Abandoned/unmaintained. | `hive_ce` (community edition). |
| `qr_code_scanner` | Unmaintained native dependency. | `mobile_scanner`. |
| Hand-rolled bidirectional offline sync | Conflict resolution + consistency is extremely hard to get right with PHI. | PowerSync (if full offline) or a simple outbox + idempotent RPCs (baseline). |
| Hardcoded Supabase URL/anon key in source | Named prior defect; leaks credentials. | `--dart-define`/env; never commit secrets. |
| Storing CNIC with dashes / skipping uniqueness | Named prior defect (broke signup→profile linkage). | Raw 13-digit CNIC, `UNIQUE` constraint, checked client **and** DB. |

---

## Stack Patterns by Variant

**If v1 scope = online clinics with usually-available connectivity (most urban facilities):**
- Use **online-first + outbox**: `connectivity_plus` + drift/`hive_ce` draft store + optimistic UI + **idempotent SECURITY DEFINER RPCs**.
- Because: full bidirectional sync is a large, risky subsystem; defer it until a rural/offline facility is a confirmed customer requirement. This still satisfies "form survives a dropped connection."

**If a confirmed requirement = clinicians create/edit records fully offline for hours (rural):**
- Adopt **PowerSync** with **partial sync** scoped to the provider's facility/patients.
- Because: it's the only first-class Supabase offline engine, handles conflicts/consistency, and partial-sync keeps PHI and on-device storage bounded. Self-host to control cost.

**If charting needs stay simple (line/bar trends of vitals & labs):**
- Use **fl_chart** only. Because: MIT, free, zero licensing friction, covers all stated trend use-cases.

**If clinical charts need annotations/range-bands/export AND budget allows a license:**
- Add **syncfusion_flutter_charts**. Because: richer clinical visualization, but it's commercial/community-licensed.

**If/when expanding to Urdu:**
- The app already externalized strings (ARB) and used directional widgets, so it's a **translation + font** task, not a re-architecture. Add `ur` locale, Noto Nastaliq Urdu, verify RTL layouts.

---

## Version Compatibility

| Package A | Compatible With | Notes |
|-----------|-----------------|-------|
| `flutter_riverpod` 3.3.1 | `riverpod_annotation` 3.x + `riverpod_generator` 4.0.3 | v3 is a **major** redesign: legacy providers moved to `legacy.dart`; `valueOrNull`→`value`; all providers filter updates with `==` (watch `StreamProvider`/Freezed-union equality). Prefer codegen. |
| `freezed` 3.2.5 | `freezed_annotation` 3.x + `json_serializable` 6.14.0 + `build_runner` 2.15.0 | Freezed v3 is **major** (sealed classes). Known interaction: `@riverpod` + `Stream<List<Freezed-union>>` had an InvalidTypeException issue — verify codegen builds clean for union return types. |
| Riverpod 3 / Freezed 3 | **Dart ≥3.9** | Both v3 majors require a recent Dart SDK floor — pin Flutter version accordingly. |
| `supabase_flutter` 2.14.1 | Custom Access Token Auth Hook | Custom claims land in the **access token JWT, not the auth response** — decode `session.accessToken` client-side to read `user_role`; refresh token after a role change for the claim to update. |
| `mobile_scanner` 7.x | Android/iOS camera permissions | Requires camera permission entries (AndroidManifest / Info.plist); MLKit increases Android size slightly. |
| `flutter_secure_storage` 10.x | Android Keystore | Set `AndroidOptions(encryptedSharedPreferences: true)`; purge on logout. |
| Supabase Storage RLS | `storage.foldername()` / `storage.objects` | Path-segment indexing is 1-based: `(storage.foldername(name))[1]` is the first folder. |

---

## Sources

- `/supabase/supabase`, `/websites/supabase` (Context7) — RBAC, RLS, Storage, Auth Hooks (HIGH)
- https://supabase.com/docs/guides/database/postgres/custom-claims-and-role-based-access-control-rbac — exact RBAC tables, `custom_access_token_hook`, `authorize()`, grant/revoke statements, JWT-staleness caveat (HIGH)
- https://supabase.com/docs/guides/storage/security/access-control — private buckets, `storage.foldername()`, per-operation permissions, owner matching (HIGH)
- https://makerkit.dev/blog/tutorials/supabase-rls-best-practices — `(select auth.uid())` initPlan optimization, `TO authenticated`, index policy columns, SECURITY DEFINER to avoid recursion, per-operation policies, silent-failure testing note (MEDIUM, multi-source corroborated)
- Supabase discussions #1138 / #3328 + dev.to "Infinite recursion … SECURITY DEFINER gotcha" / "Preventing Infinite Recursion in Admin Policies" — the `sql`-inlining recursion trap; use `plpgsql` (MEDIUM→HIGH, multiple independent sources agree)
- https://supabase.com/blog/postgres-audit + PostgreSQL wiki "Audit trigger 91plus" + oneuptime/EDB audit guides — trigger-based append-only audit, SECURITY DEFINER, BRIN on ts, REVOKE for immutability (MEDIUM, multi-source)
- Aidbox/fhirbase docs + "Should you use FHIR resources as your storage format?" (fhirbase dojo) + SQL-on-FHIR (PMC) — hybrid relational + JSONB recommendation for greenfield Health IT (MEDIUM)
- https://www.powersync.com/blog/offline-first-apps-made-simple-supabase-powersync + https://supabase.com/blog/offline-first-flutter-apps (Brick) + PowerSync pricing/open-source pages — PowerSync as the first-class offline engine (Apache-2.0 client, free tier, self-host); Brick alternative (MEDIUM)
- https://riverpod.dev/docs/3.0_migration + riverpod.dev/docs/whats_new — Riverpod 3 breaking changes (legacy providers, `==` filtering, `valueOrNull`→`value`) (HIGH)
- https://docs.flutter.dev/perf/best-practices + rendering-performance — release-mode testing, image downsampling, Impeller/Skia fallback, split-per-abi, deferred loading (HIGH)
- **pub.dev package API (queried 2026-06-07)** — every version number above is the live `latest` from pub.dev on the research date (HIGH)

---
*Stack research for: multi-sided EHR/HMIS (Flutter + Supabase, Pakistan-first)*
*Researched: 2026-06-07*
