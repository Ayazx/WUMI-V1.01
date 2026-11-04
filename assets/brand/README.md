# Wumi Health — Brand assets (canonical)

These are the **only** logo files the project uses. Source of record: the founder's brand
files. Full governance + usage rules live in the living design
record, [`docs/DESIGN-SYSTEM.md` §1.2](../../docs/DESIGN-SYSTEM.md).

| File | What it is | Transparent | Size | Use |
|---|---|---|---|---|
| `wumi-health-primary.png` | Primary lockup — cursive **Wumi** + arc/navy-dot over **HEALTH** | yes (ARGB) | 4500² | **App default**: splash, login, app-bar brand, About, empty-state branding |
| `wumi-health-corporate.png` | Primary lockup **+ "Private Limited"** | yes (ARGB) | 4500² | **Legal/corporate only**: letterhead, invoices, consent/PDF exports |

**Rules:** never recolor, redraw, re-typeset, stretch, or AI-generate a substitute. Preserve
aspect ratio; keep clear-space ≥ the navy dot's height. Logo colors (sampled): script green
≈ `#45B0A0`, navy-teal ≈ `#0E2E3E` — palette **sources** for Phase 1 · Theme Foundation
(D-57), not tokens.

**Pending (produced/confirmed in D-57):** a reversed/light variant for dark surfaces, a
square app-icon monogram, and the splash composition. Don't invent these before D-57.

**Wiring:** declare this folder in `pubspec.yaml` and load via a `WumiLogo` widget when the
UI is built — never hard-embed bytes or inline a recolored copy.
