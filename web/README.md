# web/ — Flutter Web Static Assets

## Drift WASM artifacts

`flutter build web` (and `flutter run -d chrome`) require two binary files
in this directory for the drift offline outbox to persist data across page
reloads:

| File | Purpose |
|------|---------|
| `sqlite3.wasm` | Pre-compiled WebAssembly build of SQLite 3 |
| `drift_worker.js` | Drift shared/service worker for background DB I/O |

These files are **not tracked in git** (binary artifacts — see `.gitignore`).

Run the download script once before any web build:

```bash
bash scripts/download_drift_web.sh
```

If these files are missing, drift falls back to an in-memory SQLite database.
Data will NOT persist across page reloads.  The `DriftWebOptions.onResult`
callback in `OutboxDatabase` logs a `debugPrint` warning when this happens.
