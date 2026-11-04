# Wumi Health

A multi-sided digital health platform for Pakistan. Patients, doctors, nurses,
labs, pharmacies and clinic/hospital admins work inside **one** consent-governed
electronic health record, anchored to the patient's CNIC and a QR health card.

- **App:** Flutter (Dart), Riverpod, GoRouter, Material 3. Android is the primary,
  tested target.
- **Backend:** Supabase (PostgreSQL, Auth, Storage, Realtime). Row-level security
  on every table, authorization enforced in the database, an immutable audit log.
- **Records:** FHIR-aligned data model (Patient, Practitioner, Organization,
  Encounter, DiagnosticReport, Observation, Consent, Provenance).

This repository is the whole thing: the app, 129 database migrations, the seed
data, and the test suites. It runs entirely on your machine against a local
Supabase stack; no cloud account or API key is needed.

## What is in here

| Area | Where |
|---|---|
| Patient app: timeline, medical info, health card (QR), consent, access history, trends, reports, appointments, a PIN-gated vault | `lib/features/patient`, `timeline`, `medical_info`, `health_card`, `consent`, `access_history`, `trends`, `reports`, `appointments`, `vault` |
| Clinician workflow (doctor, nurse): patient lookup, encounters, orders, prescribing, schedule | `lib/features/doctor`, `nurse`, `clinician`, `appointments` |
| Labs: orders inbox, result entry, publishing | `lib/features/lab` |
| Pharmacy: prescription inbox, dispensing, medication-safety checks | `lib/features/pharmacist` |
| Admin and super-admin shells | `lib/features/admin`, `super_admin` |
| Offline outbox and encrypted local drafts | `lib/features/offline`, `lib/core/outbox` |
| Database: schema, RLS, RPCs, seed data | `supabase/migrations`, `supabase/seed.sql` |
| Database tests (pgTAP) | `supabase/tests` |
| App tests: unit/widget, and device E2E | `test`, `integration_test` |

Design and engineering notes are in `docs/` and [ENGINEERING.md](ENGINEERING.md):
[requirements](docs/REQUIREMENTS.md), [design system](docs/DESIGN-SYSTEM.md),
[UX patterns](docs/UX-PATTERNS.md) and the [stack rationale](docs/STACK.md).

## Run it locally

### Prerequisites

- [Flutter](https://docs.flutter.dev/get-started/install) **3.44.2** (stable; the
  version in `.fvmrc`, so [FVM](https://fvm.app) works too)
- [Docker](https://docs.docker.com/get-docker/), running
- [Node.js](https://nodejs.org) (only to run the Supabase CLI through `npx`; skip it
  if you install the [Supabase CLI](https://supabase.com/docs/guides/local-development/cli/getting-started)
  yourself)
- Android Studio with an Android emulator

### 1. Start the backend

```bash
npx supabase@3.0.0 start
```

The first run pulls the Docker images, applies all 129 migrations and loads
`supabase/seed.sql`. This was tested with Supabase CLI **3.0.0**. Version 3.x
renamed the `[inbucket]` section of `supabase/config.toml` to `[local_smtp]` and
this repo uses the new name, so a 2.x CLI may not accept the config.

The local stack listens on ports `64320`-`64324`:

| Service | URL |
|---|---|
| API | http://127.0.0.1:64321 |
| Postgres | `postgresql://postgres:postgres@127.0.0.1:64322/postgres` |
| Studio | http://127.0.0.1:64323 |
| Mailpit (auth emails and OTP codes) | http://127.0.0.1:64324 |

To wipe the database back to the seed at any time:

```bash
npx supabase@3.0.0 db reset
```

### 2. Point the app at it

```bash
cp config/example.json config/dev.json
```

Set `config/dev.json` to:

```json
{
  "SUPABASE_URL": "http://10.0.2.2:64321",
  "SUPABASE_ANON_KEY": "sb_publishable_ACJWlzQHlZjBrEguHvfOxg_3BJgxAaH"
}
```

- `10.0.2.2` is the Android emulator's alias for your computer's `localhost`. On a
  physical phone use your computer's LAN address instead.
- That key is Supabase's standard local-development publishable key, identical for
  every local stack; `npx supabase@3.0.0 status` prints it. `config/*.json` is
  gitignored, so nothing you put there is committed.

### 3. Run the app

Start an Android emulator, then:

```bash
flutter pub get
flutter run --flavor dev --target lib/main_dev.dart --dart-define-from-file=config/dev.json
```

### 4. Sign in

Every role has a seeded account. They all share one password and exist **only** in
the local database:

| Role | Email | Password |
|---|---|---|
| Patient | `patient@wumihealth.dev` | `Wumi@DevTest2026` |
| Doctor | `doctor@wumihealth.dev` | `Wumi@DevTest2026` |
| Nurse | `nurse@wumihealth.dev` | `Wumi@DevTest2026` |
| Lab technician | `lab.tech@wumihealth.dev` | `Wumi@DevTest2026` |
| Lab admin | `lab.admin@wumihealth.dev` | `Wumi@DevTest2026` |
| Pharmacist | `pharmacist@wumihealth.dev` | `Wumi@DevTest2026` |
| Clinic admin | `clinic.admin@wumihealth.dev` | `Wumi@DevTest2026` |
| Hospital admin | `hospital.admin@wumihealth.dev` | `Wumi@DevTest2026` |
| Super admin | `superadmin@wumihealth.dev` | `Wumi@DevTest2026` |

- **Staff roles require two-factor sign-in** (every role above except patient). On
  first sign-in the app walks you through enrolling an authenticator app. To compute
  a code without a phone, `python scripts/uat_totp.py <BASE32_SECRET>` prints the
  current 6-digit code; the secret of an enrolled factor is in `auth.mfa_factors`.
- **Debug menu:** in debug builds, `/debug` is a jump-to-screen menu that skips the
  full flows. It is compiled out of release builds.
- Emails the app sends (confirmation links, one-time codes) arrive in Mailpit at
  http://127.0.0.1:64324.

## Tests

```bash
flutter analyze
flutter test
npx supabase@3.0.0 test db
```

Last run on 2026-11-03 (Flutter 3.44.2, Supabase CLI 3.0.0, Windows 11):

| Check | Result |
|---|---|
| `flutter analyze` | 0 errors, 0 warnings, 4 info-level lints |
| `flutter test` | 999 passed, 1 skipped |
| `supabase test db` | 49 files, 1,192 assertions, all passing |

The device-level end-to-end suite in `integration_test/` uses
[Patrol](https://patrol.leancode.co) and needs an emulator and the local stack
running. It was not re-run for this publication. Windows-specific Patrol setup notes
are in [docs/WINDOWS_PATROL_SETUP.md](docs/WINDOWS_PATROL_SETUP.md).

## Good to know

- **Seed data is for local development only.** `supabase/seed.sql` creates the
  accounts above with a shared password; never apply it to a hosted project.
- **Secrets stay out of the repo.** The app reads `SUPABASE_URL` and
  `SUPABASE_ANON_KEY` from `--dart-define`; `config/*.json` is gitignored.
- **Code comments cite internal identifiers** (`D4-32`, `DF-91`, `M-044`, `UI-SPEC`,
  and similar). They point into the original planning records, which are not part of
  this repository. The code and tests stand on their own.
- **iOS and web:** the project scaffolding is present but neither has been built or
  tested here.
