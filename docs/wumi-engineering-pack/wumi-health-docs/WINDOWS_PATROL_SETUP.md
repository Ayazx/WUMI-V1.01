# Running Patrol E2E tests on Windows (developer setup)

> Applies to: `patrol_cli 4.4.0` (globally-activated Dart CLI) + `patrol 4.6.1`
> (pinned dev dependency, see `pubspec.yaml`). Written during Plan 02-08
> (DF-40 E2E harness) after several hours of hands-on debugging on a
> Windows 11 + Git Bash / native PowerShell machine. If you are a Windows
> developer on this project and `patrol test` hangs, produces invalid
> generated Dart, or never finds `adb`, read this FIRST — you are very
> likely hitting one of the three bugs below, all already diagnosed and
> fixed here.
>
> **None of these three items are changes to this repository.** They are
> patches to the machine-local, globally-cached `patrol_cli` package under
> your own `%LOCALAPPDATA%\Pub\Cache`. Every Windows developer who clones
> this repo and runs `dart pub global activate patrol_cli 4.4.0` starts
> from the same unpatched upstream source and will hit the same three
> walls. CI (Linux, `reactivecircus/android-emulator-runner`) does **not**
> need any of this — see the "Why not just fix upstream / CI" note at the
> bottom.

## Prerequisites recap

- Android emulator booted (e.g. `wumi_dev_api34`, shows as `emulator-5554`
  in `adb devices`).
- Local Supabase stack running (`supabase start` — the app talks to it via
  the emulator's `10.0.2.2:64321` NAT alias, see `config/dev.json`).
- `patrol_cli` activated globally at the pinned version:
  ```
  dart pub global activate patrol_cli 4.4.0
  ```

## Bug 1 — `patrol test` hangs forever with no error ("adb not found" never surfaces)

**Symptom:** `patrol test ...` appears to hang indefinitely. No build
output, no error, nothing — it just sits there.

**Root cause:** `patrol_cli` needs `$ANDROID_HOME` set in the environment
it runs in. Unlike `flutter`, which resolves the Android SDK location from
its own config (`flutter config --android-sdk` / `.android/sdk` cache),
`patrol_cli` shells out to `adb` assuming it is already resolvable, and its
failure path for "can't find adb" does not surface a clear error on
Windows — it just hangs.

**Fix — set `$ANDROID_HOME` (and put `platform-tools` on `PATH`) in every
shell session before running `patrol`:**

Git Bash:
```bash
export ANDROID_HOME="/c/Users/<you>/AppData/Local/Android/Sdk"
export PATH="$ANDROID_HOME/platform-tools:$PATH"
```

PowerShell:
```powershell
$env:ANDROID_HOME = "$env:LOCALAPPDATA\Android\Sdk"
$env:PATH = "$env:ANDROID_HOME\platform-tools;$env:PATH"
```

This does **not** persist across new shell sessions unless you add it to
your shell profile (`.bashrc` / PowerShell `$PROFILE`) — do that once and
forget it.

Also note: the globally-activated CLI executable lives at
`%LOCALAPPDATA%\Pub\Cache\bin\patrol.bat` (Windows) which itself is often
**not** on `PATH` by default either — add
`%LOCALAPPDATA%\Pub\Cache\bin` to `PATH` too, or invoke `patrol.bat`
(not bare `patrol`) explicitly from Git Bash if `which patrol` comes up
empty despite the `.bat` existing (Git Bash's `which`/exec resolution
doesn't always auto-append `.bat`/`PATHEXT` the way `cmd.exe` does).

## Bug 2 — build hangs/deadlocks partway through (Windows-only, large-stdout deadlock)

**Symptom:** `patrol test` starts building, then hangs indefinitely deep
inside the Android build step — no forward progress, no error, no timeout.
Killing and re-running reproduces it every time. Reproduces identically in
both Git Bash and native PowerShell (i.e. **not** a shell-specific
artifact).

**Root cause:** `AndroidTestBackend.build()`
(`lib/src/android/android_test_backend.dart`) unconditionally calls
`detectOrchestratorVersion(options)` at the very start of every build. That
method runs an **unscoped** `:app:dependencies` Gradle task — no
`--configuration` filter. This project has 3 product flavors
(dev/staging/prod) × 3 build types, so the unscoped task dumps 20,000+
lines of dependency-tree text to stdout. Gradle itself finishes the task
successfully (confirmed via the Gradle daemon's own log, ~25s), but the
**parent Dart process never finishes reading past it** — draining that
much stdout through `dart:io Process` with `runInShell: true` deadlocks on
Windows. This is a genuine `patrol_cli`/Windows bug, independent of this
project's code.

The check itself is non-essential: it only exists to warn about an
unrelated `androidx.test.orchestrator 1.5.0` regression that does not even
apply here.

**Fix — comment out the call, file:**
```
%LOCALAPPDATA%\Pub\Cache\hosted\pub.dev\patrol_cli-4.4.0\lib\src\android\android_test_backend.dart
```
Around line 51, inside `build()`, comment out:
```dart
// await detectOrchestratorVersion(options);
```
(Leave the `detectOrchestratorVersion` method definition itself alone —
just don't call it from `build()`.)

## Bug 3 — generated `patrol_test/test_bundle.dart` has invalid Dart syntax (OneDrive path baked in)

**Symptom:** the build fails compiling the auto-generated
`patrol_test/test_bundle.dart` with a syntax error in an `import ... as
...` alias — the alias contains spaces and hyphens, which are not valid
Dart identifier characters.

**Root cause:** `TestBundler._normalizeTestPath()`
(`lib/src/test_bundler.dart`) strips the project-root absolute-path prefix
from each test file's path via a plain string `String.replaceAll(...)`.
That match **silently no-ops** when the two path strings differ in
separator style or drive-letter casing — which can happen on some
Windows setups. When it no-ops, the **full absolute path** (including
any parent folder name that contains spaces and a hyphen, such as a
OneDrive-synced `OneDrive - Company`) gets baked
into the generated bundle's `import` statement and its derived import
alias — producing invalid Dart syntax like
`as C:__Users__<you>__OneDrive - Company__...`.

**Fix — file:**
```
%LOCALAPPDATA%\Pub\Cache\hosted\pub.dev\patrol_cli-4.4.0\lib\src\test_bundler.dart
```
1. Rewrite `_normalizeTestPath()` to compute the relative path via
   `path.relative()` (separator/case-robust) instead of a raw string
   `replaceAll`.
2. Add identifier sanitization to `_createTestName()` as defense-in-depth
   (`replaceAll(RegExp(r'[^a-zA-Z0-9_]'), '_')`, plus a leading-digit
   guard), so that even if `_normalizeTestPath` ever again returns
   something path-like, the derived Dart identifier stays valid.

See the inline `LOCAL WINDOWS WORKAROUND` comments left in both patched
files for the exact diff — they are the living reference, kept in sync
with the actual patched code.

## After patching: always clear the cached snapshot

`patrol.bat`'s primary path is a pre-compiled snapshot at:
```
%LOCALAPPDATA%\Pub\Cache\global_packages\patrol_cli\bin\main.dart-3.12.2.snapshot
```
If you edit the source above, **delete this snapshot** so the next
`patrol` invocation falls back to `dart pub global run patrol_cli:main`
(which reads the edited source) instead of the stale compiled snapshot:
```bash
rm -f "/c/Users/<you>/AppData/Local/Pub/Cache/global_packages/patrol_cli/bin/main.dart-3.12.2.snapshot"
```

**Important:** `dart pub global run` auto-recompiles and **re-caches a
fresh snapshot** the first time it runs after you delete the old one. If
you edit the source again later for any reason, you must delete the
snapshot again afterward, or your edit will silently not take effect.

## Known quirk — a passing run can still exit non-zero (check the JUnit XML, not just the exit code)

**Symptom:** `patrol test` prints `✅ <test name>` and the CLI's own summary
block shows `Successful: 1 / Failed: 0`, but the command still ends with
`✗ Failed to execute tests ... (Gradle test execution failed with code 1)`
and a non-zero exit code — intermittently, not on every run, and with no
correlation to the actual test outcome.

**This is a false negative, not a real failure.** Verify the ground truth
against the JUnit XML Gradle's own instrumentation run writes, independent
of anything `patrol_cli` prints:
```
build/app/outputs/androidTest-results/connected/debug/flavors/dev/TEST-<device>-_app-dev.xml
```
Look at the `<testsuite ... tests="N" failures="0" errors="0" ...>` attributes
— if `failures="0" errors="0"`, the test genuinely passed regardless of what
the wrapping `patrol test` process exit code says. This has been observed to
happen intermittently on this Windows machine when re-running back-to-back
`patrol test` invocations against an already-warm Gradle daemon; the
underlying cause was not fully root-caused (unlike bugs 1-3 above, which
have confirmed fixes) — it may be related to a post-test Gradle
reporting/cleanup step racing with the CLI's own process-exit handling. If
you hit this, re-run once; if the JUnit XML confirms GREEN, treat the run as
passing and move on rather than chasing a phantom failure.

## Known quirk — `patrol test` fails with "Total: 0" or `IOException ... not a regular file` (OneDrive dehydration, DF-07)

**Symptom:** `patrol test` reports `Total: 0 / Successful: 0 / Failed: 0`
with `Gradle test execution failed with code 1`, and `--verbose` shows
`java.io.IOException: Cannot snapshot ...\<something>.pb: not a regular
file` or `Unable to delete directory ...\build\app\...` somewhere under
`build/app/`.

**This is OneDrive re-dehydrating a hot `build/` subdirectory, not a test
or code problem** (known issue DF-07). If the repo root lives under
a OneDrive-synced folder, the "Always keep on this device"
setting stops OneDrive from dehydrating the whole tree, but it does not
fully protect a directory that Gradle/Patrol create-and-delete dozens of
times per hour during an E2E-authoring session — OneDrive's own
indexing/sync worker can still race a build tool's rapid churn on that
exact path.

**Fix:** delete the specific `build/app/...` directory named in the error
and retry:
```bash
rm -rf build/app/outputs/androidTest-results
# or, if the error names a different path (e.g. mergeDevDebugAssets):
rm -rf build/app/intermediates
```
Then re-run `patrol test`. This has been 100% reliable at unblocking the
next run every time it was tried during this project's Plan 02-08
authoring session — no code change is needed, and a failure here should
never be treated as a signal to debug the test file itself.

## Verifying your setup is correct

Run the harness smoke test (fast — proves the harness boots the real app,
does not run the full E2E suite):
```bash
export ANDROID_HOME="/c/Users/<you>/AppData/Local/Android/Sdk"
export PATH="$ANDROID_HOME/platform-tools:/c/Users/<you>/AppData/Local/Pub/Cache/bin:$PATH"
patrol.bat test --target integration_test/_harness_smoke_test.dart \
  --flavor dev --dart-define-from-file=config/dev.json -d emulator-5554
```
Expect `Successful: 1, Failed: 0` in well under two minutes on a warm
Gradle daemon + already-booted emulator.

## Why not just fix this upstream, or route around it in CI?

- **CI is unaffected.** `.github/workflows/ci.yml`'s Patrol job runs on
  `reactivecircus/android-emulator-runner`, which is a **Linux** runner.
  Bug 2 (the Windows stdout-drain deadlock) and Bug 3 (the Windows
  path-separator mismatch) are both Windows-specific — Linux CI does not
  need any of these workarounds, hits neither bug, and runs the stock
  unpatched `patrol_cli`.
- **Upstream angle (optional):** both
  Bug 2 and Bug 3 look like genuine `patrol_cli` bugs independent of this
  project (an unscoped Gradle task that can deadlock large-stdout
  consumers on Windows; a path-normalization routine that assumes
  identical separator/casing conventions between two path strings instead
  of using `package:path`'s `relative()`). Filing upstream issues against
  `leancodepl/patrol` is a reasonable follow-up, but is not required to
  unblock this project — the local patch is sufficient and the CI path
  does not need it at all.
