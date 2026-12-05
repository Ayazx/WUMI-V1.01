# Wumi Health — Design System

> **Project-level source of truth for visual design.** This document is prose that mirrors the code in
> `lib/core/theme/*` 1:1; the code is authoritative, this is the readable contract over it. Colors are
> always referenced through tokens, never raw hex.
>
> **Status legend:** 🔒 **LOCKED** (decided + implemented — do not change without an explicit product
> decision) · 🕓 **DEFERRED** (intentionally owned by a later UI phase).

---
## 1. Design language — the north star

Wumi Health's interface is **calm clinical trust × crisp modern product**, rendered
**flat-first** in the active theme (Clinic Paper in light mode and Lagoon Ink in dark mode). It must feel trustworthy to a 60-year-old patient in
Urdu *and* efficient to a doctor seeing 40 patients a day.

**The five principles (in priority order):**

1. **Legible before beautiful.** Healthcare data is the product. Contrast, type size,
   and touch targets are non-negotiable (WCAG AA — [§9](#9-accessibility-bar-wcag-aa--qual-01)).
   No decorative choice may reduce legibility of clinical content.
2. **Calm by default.** Generous whitespace, one clear action per screen, restrained
   color. The `primary` is an *accent of authority*, not a flood (see the 60/30/10 rule, [§2](#2-color)).
3. **Crisp, modern, confident.** Clear hierarchy, real type scale, purposeful motion.
   Modern — not flashy. This is a system of record, not a game.
4. **One source of truth.** Every color/space/radius is a named token. No screen ever
   hardcodes a value. This structurally prevents the prior build's "three competing
   palettes" defect.
5. **Trust is visible.** Consent, audit ("who saw my record"), and data provenance are
   first-class UI, never buried. The design *shows* the patient they're in control.

### 1.1 Modern depth — the moderate-by-default rule 🔒

Modern touches — soft elevation, gentle shadows, a light glass accent, a tasteful
static 3D element — are **welcome and encouraged in moderation**. The one rule:
**depth should never *stand out*.** It quietly supports hierarchy; it doesn't announce
itself or become the first thing you notice.

- **Keep it subtle.** Low elevation, soft/short shadows, light translucency — not loud,
  heavy, or hard-shadowed. If a depth effect draws the eye on its own, dial it back.
  Flat is still a fine default; reach for depth when it genuinely helps.
- **Moderate use across the UI is fine.** Cards, sheets, the health-card, CTA clusters,
  hero/empty states may each carry a little depth — just don't pile heavy effects onto
  one screen or onto dense data where it adds noise.
- **Glassmorphism** (light translucent blur) works well as a subtle accent. Keep
  foreground text/icons readable (WCAG AA ≥ 4.5:1 — add a faint scrim if needed) and the
  blur light so low-end Android stays smooth; degrade to a plain surface under
  reduced-motion. Avoid heavy full-screen blur behind dense clinical data.
- **3D** is best as **static** rendered assets (image / Lottie) on
  hero/onboarding/empty/marketing surfaces. Avoid a live 3D engine on routine clinical
  screens (battery/perf, QUAL-02).
- **Neumorphism remains banned** (ENGINEERING.md §6 / D-21) — its specific double-embossed
  look fails contrast for older patients and costs performance. Subtle modern depth is
  *not* neumorphism; this rule does not reopen that decision.

> The bar is taste, not abstinence: look modern and current, keep it gentle and
> accessible, and never let the styling outshine the content — which here is health data.

### 1.2 Brand identity — logo & wordmark 🔒

Wumi Health's logo is a **fixed brand asset** — never redrawn, recolored, re-typeset, or
regenerated. The canonical files live in the repo at **`assets/brand/`** (source of record:
the company's original brand files). Both are **transparent PNGs (ARGB),
4500×4500**:

| File | What it is | Use |
|---|---|---|
| **`wumi-health-primary.png`** | Primary lockup — the cursive **Wumi** script + arc & navy dot over **HEALTH** | The app's default logo everywhere: splash, login/onboarding, app-bar brand, About, empty-state branding. **Default choice.** |
| **`wumi-health-corporate.png`** | The primary lockup **plus "Private Limited"** | **Legal/corporate surfaces only** — letterhead, invoices, consent/PDF exports, legal "About". *Not* the in-app brand. |

**Logo colors** (sampled from the mark): script green ≈ `#45B0A0`, mark navy-teal ≈ `#0E2E3E`. These
are the **mark's own colors** — the chosen app theme (Sky Clinical, D-57) is *not* logo-derived, so
these are not app tokens. The mark is always rendered from these files; the app never re-creates the
"Wumi" wordmark from fonts or tokens.

**Usage rules 🔒:** preserve aspect ratio (never stretch/skew/rotate); keep clear-space ≥ the
navy-dot's height around the mark; never recolor, add shadows/effects, or place on a
low-contrast background; **never substitute** another "Wumi" graphic, an AI-generated mark, or
a text-only wordmark. Wherever a logo appears — Flutter screens, any design-tool
generations, mockups, docs, app icon, splash — it comes from these files (ENGINEERING.md §6).

**Still to produce (Phase-1 UI build — DF-16) — don't invent before then:** (a) a **reversed / light
variant** for dark-mode surfaces (the navy "HEALTH" + dot lose contrast on dark backgrounds); (b) a
**square monogram / app-icon** (launcher, favicon, compact app-bar) derived from the mark; (c) the
**splash** composition. D-57 settled the color system, not these logo assets — they're produced during
the Phase-1 UI build or founder-provided.

**In-app wiring (when UI is built):** declare `assets/brand/` in `pubspec.yaml`; load via
`Image.asset` behind a small reusable `WumiLogo` widget (size/variant props) — like every
asset, never hard-embed bytes or inline a recolored copy.

### 1.3 Surface-treatment directions — the per-surface visual language 🔒 (D-58 · 2026-06-19)

After the five-tool shotgun on Phase-1 screens (three directions — **Calm Clinical / Warm Depth /
Glass Sky** — all generated on the locked Sky Clinical tokens), the founder locked a **three-treatment
hybrid**. The **palette is unchanged**; these govern only **depth, hero, and density** per surface:

| Treatment | Where it applies | Look |
|---|---|---|
| **A · Calm Clinical** (flat) | **Auth & all forms / data-entry**: sign-in, register (all staff paths), email/phone OTP, password reset + strength, TOTP/MFA enrollment + challenge, re-auth/step-up prompt, "awaiting approval" holding screen, and the **admin** Users-list / User-detail-overrides / Role-catalog screens | Flat (`elevation 0`), airy, optional dot-grid auth bg, left-aligned, one clear action, maximum legibility |
| **C · Glass Sky** (gradient + light frosted accent) | **Hero / "prominent feature" surfaces only**: the **digital health card**, the **Vault step-up gate**, role-home **identity header**, splash/onboarding | Sky-teal gradient (`primary`→`primaryDark`) + a **light, AA-safe, performant** frosted accent — never heavy live blur |
| **B · Warm Depth** (premium cards, soft elevation) | **Everything else — the default**: role-home dashboard bodies, profile, Security Settings shell, lists, quick-actions, stat cards, notifications | White cards, soft/short shadow, a `primaryDark` accent card where it earns it |

**Guardrails (non-negotiable — keep the hybrid inside the locked system):**
- **C's "glass" is an accent, not a material.** It stays **WCAG AA** (dark text or a faint scrim) and
  **performant on low-end Android** (QUAL-02): a gentle/pre-baked frost, **not** heavy `backdrop-filter`
  blur on scrolling content. Honors the §1.1 "depth never stands out" rule; degrades to a flat `primary`
  surface under reduced-motion / low-end.
- **A is the floor for anything the user must read or type into** — no glass/heavy depth on forms or on
  code-entry/toggle controls (even when those sit inside a B/C frame, e.g. the Vault unlock or Security Settings).
- **B is the default.** Reach for **C only on genuine hero moments** — don't glass every card.
- All three are the **same Sky Clinical tokens** ([§2.1](#21-default-theme--sky-clinical-30-)) — treatment
  varies, palette does not. Every generated value still maps to tokens (D-08); no raw hex in Flutter.

---

## 2. Color

**Token home:** `lib/core/theme/app_color_tokens.dart` (the ONLY hex file).
**Applied via:** `Theme.of(context).colorScheme.*` and `context.wumiColors.*`.
**Never** write `Color(0xFF…)` in a screen/widget.

### 2.0 Native appearance

New installations follow system brightness. The Wumi Health palette pairs Clinic Paper in light mode with Lagoon Ink in dark mode. Patients can change brightness on the sign-in screen and choose a palette under Appearance. Existing saved palettes and brightness preferences carry forward.

| # | Theme | Status | Character |
|---|---|---|---|
| — | **Clinic Paper / Lagoon Ink** | Default | Warm paper and dark text in light mode. Deep teal surfaces and lime actions in dark mode. |
| **30** | **Sky Clinical** | Selectable | Sky-teal on pale sky-white + soft pastel-cyan accent — airy, calm, friendly |
| **39** | **Teal · Navy · Gold** | 🔒 selectable alternate | Navy chrome + teal actions + gold accent — institutional, authoritative |
| **60** | **Cyan · Peach** | 🔒 selectable alternate | Cool cyan base + warm peach accent — fresh, modern, human |

The incumbent **Cyprus + Sand palette is retired** as the app theme — it was the baseline, and Theme
30 won the five-tool exploration. §2.1–§2.6 specify **Sky Clinical**; the two alternates
are in **[§2.7](#27-theme-registry--the-three-themes--switching-architecture-)**.

**Architecture (build accordingly — no v2):** the token layer holds **all three themes** as named
variants (each a full light+dark `ColorScheme` + shared `WumiColors`); a persisted
`themeVariantProvider` selects the active theme and drives `MaterialApp.theme`/`darkTheme`,
**orthogonally** to `themeModeProvider` (light/dark/system). **✅ IMPLEMENTED in Phase-1 plan 01-01**
(D-57 / DF-15): `ThemeVariant` enum (`skyClinical`/`tealNavyGold`/`cyanPeach`) + `AppTheme.forVariant()`
+ persisted `themeVariantNotifier` (alias `themeVariantProvider`, backed by `WumiPrefs`/SharedPreferences,
**not** secure storage) + a `kDebugMode`-gated theme switch in the debug jump-menu. The Phase-0
Cyprus/Sand tokens are **retired**. The user-facing **Appearance picker** remains **QUAL-04 / DF-15**
(a later Settings phase). Detail in [§2.7](#27-theme-registry--the-three-themes--switching-architecture-).

### 2.1 Default theme — Sky Clinical (30) 🔒

| Token | Light | Dark | Role |
|---|---|---|---|
| `primary` | `#126E84` | `#46C2D6` | **Primary** — CTAs, app bar, active nav, links, focus (white-on-`#126E84` ≈ 5:1) |
| `primaryDark` | `#0F5A6E` | `#0B2A33` | Pressed, health-card surface, gradient end |
| `onPrimary` | `#FFFFFF` | `#04262E` | Text/icon on `primary` |
| `background` | `#F2FAFC` | `#08222A` | Scaffold / page background |
| `surface` | `#FFFFFF` | `#0F313B` | Cards, input fills, bottom nav |
| `textPrimary` | `#12313A` | `#E7F4F7` | Body & headings |
| `textSecondary` | `#5A767C` 🔧 | `#84A2A9` | Hints, metadata, dividers, disabled — **darkened 2026-07-17** (was `#5F7C83`, which measured **4.47:1** on `surface` / **4.23:1** on `background` = below AA; now **4.86 / 4.60**). See §9. |
| `accent` | `#8FE0E0` | `#46C2D6` | Secondary highlight / status pill (on-accent text `#063C3C`) |
| `accentSoft` | `#E1F6F7` | `#143540` | Icon-tile / chip background. **On-text = `textPrimary`** (DF-124, 2026-09-05 — see §9). Never `textSecondary`: that pairing is sub-AA in all three LIGHT themes (4.34 / 4.40 / 4.25) and is guarded in `scripts/wcag_audit.py`. |
| `border` | `#E2EEF0` | `#1B3B45` | Hairline dividers, card borders |

### 2.2 Semantic — general 🔒

| Token | Hex | Meaning |
|---|---|---|
| `errorRed` | `#EF4444` | Error / danger / destructive |
| `successGreen` | `#22C55E` | Success / normal / confirmed |

### 2.3 The 60 / 30 / 10 discipline 🔒

Maps the 60 / 30 / 10 color rule to our palette so every screen spec inherits it:

| Weight | Token | Used for |
|---|---|---|
| ~60% Dominant | `background` | Background, scaffold, large empty areas |
| ~30% Secondary | `surface` cards / `textSecondary` structure | Cards, nav surfaces, dividers, section frames |
| ~10% Accent | `primary` (+ `accent` for status) | **Reserved for:** primary CTA, active nav item, focus ring, links, key headers. **Not** "all interactive elements." |
| Reserved | `errorRed` | Destructive/error **only** |

### 2.4 `ColorScheme` (per theme) 🔒

Each theme builds `ColorScheme.fromSeed(seedColor: <theme.primary>, brightness: …)` **plus explicit
overrides** (because `fromSeed` doesn't preserve the seed as `primary` — Flutter #98658):
`primary = <theme.primary>`, `onPrimary = <theme.onPrimary>`, `surface = <theme.surface>`,
`error = errorRed`. Scaffold background = `<theme.background>`. For the default, `seedColor = #126E84`
(Sky Clinical). (See `app_color_scheme.dart`.)

### 2.5 Dark mode — 🔒 finalized (per theme)

Dark mode is **real and reachable from day one** (`MaterialApp.darkTheme` is live; `themeMode` comes
from the theme-mode provider, default `ThemeMode.system` — D-07). **Each theme's dark values are now
locked** (Sky Clinical: the Dark column in [§2.1](#21-default-theme--sky-clinical-30-); alternates:
[§2.7](#27-theme-registry--the-three-themes--switching-architecture-)), verified ≥ AA. The old Phase-0
placeholder dark hex (`#0A2526` / `#1C3A3B` / `#94D2BD`) are **superseded** by the per-theme dark columns.

### 2.6 Clinical semantic colors (`WumiColors`) — meaning 🔒, values 🔒 FINALIZED (D3-33, Phase-3 plan 03-09)

Lives in the `WumiColors` `ThemeExtension`; read via `context.wumiColors.*`. The
**meaning of each slot is locked**; the **values are now FINALIZED** (D3-33, Phase-3 — the phase that
first renders lab status). Clinical hues are **THEME-NEUTRAL** — identical across all three themes (a
critical value is never "gold" in one theme) — and vary **only by light vs dark surface**. `labAbnormal`
is now a **real amber**, replacing the too-weak Phase-0 `textSecondary` placeholder. Raw brand
greens/reds do **not** pass 4.5:1 as text-on-white, so each status renders as a **soft-tinted chip**
(tint bg + AA-dark label/icon foreground) or a **chart marker** (shape + AA hue), never color-only.

**Status-chip tokens** (chip = soft tint bg `*Bg` + AA foreground; the primary render of status). In dark
mode the tint bg is the theme `surface` (only the brighter foreground varies):

| Slot (`WumiColors`) | Means | Icon (Material Symbols) + label | Light: fg · tint bg | Dark: fg (on `surface`) |
|---|---|---|---|---|
| `labNormal` | In-range / normal | `check_circle` + "Normal" | `#166534` on `#DCFCE7` (6.49:1) | `#4ADE80` (7.91:1) |
| `labAbnormal` 🆕 | Out-of-range, non-urgent | `warning` + "Out of range" | `#92600A` on `#FEF3C7` (4.84:1) | `#FBBF24` (8.26:1) |
| `labCritical` | Critical / panic value | `error` + "Critical" | `#B91C1C` on `#FEE2E2` (5.30:1) | `#F87171` (4.99:1) |
| `pending` 🆕 | Result pending / not yet available | `schedule` + "Pending" | `#475569` on `#EEF2F4` (6.73:1) | `#84A2A9` (5.07:1) |
| `other` 🆕 | Unclassified / no status | `help` + "Unknown" | `#475569` on `#EEF2F4` (6.73:1) | `#84A2A9` (5.07:1) |
| `consentGranted` | Active consent | `check_circle` + "Active" | mirrors `labNormal` | mirrors `labNormal` |
| `consentRevoked` | Revoked/expired consent | `cancel` + "Revoked" | mirrors `labCritical` | mirrors `labCritical` |

**Chart-marker tokens** (out-of-range points on trend graphs — shape + AA hue, never color-only; ≥3:1
graphics on the plot bg #FFFFFF light / #0F313B dark):

| Slot | Meaning | Marker shape | Light hue | Dark hue |
|---|---|---|---|---|
| `chartMarkerNormal` | Normal point | filled circle (default) | `#15803D` (5.02:1) | `#4ADE80` (7.91:1) |
| `chartMarkerAbnormal` | Out-of-range | filled **triangle**/**square** + on-tap value | `#B45309` (5.02:1) | `#FBBF24` (8.26:1) |
| `chartMarkerCritical` | Critical point | filled **diamond** + on-tap value | `#DC2626` (4.83:1) | `#F87171` (4.99:1) |

Reference band = a translucent 12–16% tint of `chartMarkerNormal` behind the line (decorative context;
the point marker carries the meaning). The Plan-05 trends chart reads `labNormal`/`labAbnormal` **by
name**, so it inherited these finalized values with **zero code change** (the out-of-range SHAPE already
distinguished points accessibility-first; the amber hue simply strengthened on this finalization).

**Hard a11y rule:** clinical status is **never color-only**. Always pair the color with
an icon **and** a text label (chips) or **color + shape (+ on-tap value/date)** (markers) — color-blind
safety + WCAG 1.4.1. This applies wherever lab status or consent status renders.

**Code mirror:** these values are the source of truth in
`lib/core/theme/app_color_tokens.dart` (`status*Fg*`/`status*Bg*` + `chartMarker*` constants) →
`WumiColors.fromVariant` (the `labNormal/labAbnormal/labCritical/pending/other` + `*Bg` + `chartMarker*`
slots) — mirrored here in the same change (living-record rule, plan 03-09). The AA ratios are asserted in
`test/core/theme/clinical_status_tokens_test.dart`.

**Code mirror (plan 01-01):** the `WumiColors` `ThemeExtension` now also carries the per-variant
**brand-semantic** slots `primary` · `accent` · `accentSoft` · `border` · `textSecondary` (set by
`WumiColors.fromVariant(variant, brightness)`), alongside the clinical slots above — so screens read a
variant-correct accent via `context.wumiColors.*` without reaching into the `ColorScheme`. The
optional **`chrome`** app-bar slot (§2.7) is carried as a `tngChrome` token (Teal·Navy·Gold only);
the global `AppBar` uses `primary` in light and a calm `surface` in dark (the bright dark-`primary`
cyan read too loud as a full-width band — founder 2026-06-22; the navy-chrome refinement for
Theme 39 is a later polish, tracked in §2.7).

### 2.7 Theme registry — the three themes & switching architecture 🔒

All three themes are first-class and user-selectable; each is a full light+dark token set. **30 is the
default** ([§2.1](#21-default-theme--sky-clinical-30-)). Alternate specs:

**39 · Teal · Navy · Gold** (institutional — two-tone: navy app-bar `chrome`, teal `primary` actions)

| Token | Light | Dark |
|---|---|---|
| `chrome` (app bar) | `#1E3A5F` | `#122A3A` |
| `primary` (actions/CTA) | `#0F766E` | `#2DD4BF` |
| `onPrimary` | `#FFFFFF` | `#04302B` |
| `background` | `#EEF3F5` | `#0A1822` |
| `surface` | `#FFFFFF` | `#122A3A` |
| `textPrimary` | `#16252C` | `#E6EFF4` |
| `textSecondary` | `#5D707B` 🔧 | `#84979F` |
| `accent` (gold, on-text `#3D2C06`) | `#C8962B` | `#D9A93A` |
| `accentSoft` | `#F6ECD6` | `#2C2A18` |
| `border` | `#DDE6EA` | `#1E3346` |

**60 · Cyan · Peach** (fresh / human)

| Token | Light | Dark |
|---|---|---|
| `primary` | `#0E7490` | `#38BED4` |
| `primaryDark` | `#0B5A70` | `#0A2A33` |
| `onPrimary` | `#FFFFFF` | `#04222A` |
| `background` | `#F0FAFB` | `#07212A` |
| `surface` | `#FFFFFF` | `#0E2F3A` |
| `textPrimary` | `#11313A` | `#E6F4F6` |
| `textSecondary` | `#5B767D` 🔧 | `#82A1A8` |
| `accent` (peach, on-text `#5A2410`) | `#F2A98C` | `#F5C4B3` |
| `accentSoft` | `#FCEDE6` | `#33241E` |
| `border` | `#E2EEF0` | `#1B3A44` |

**Switching architecture (🔒 — from the start, no v2):**
- `app_color_tokens.dart` defines **three** named token sets (Sky Clinical / Teal-Navy-Gold / Cyan-Peach), each light + dark.
- A persisted `themeVariantProvider` (Riverpod) selects the **active theme**, **orthogonal** to `themeModeProvider` (light/dark/system). `WumiHealthApp` builds `theme` + `darkTheme` from the active variant.
- `WumiColors` (clinical) + `WumiDimens` (spacing/radius) are **shared**; only the color set swaps.
- The model carries an optional **`chrome`** slot (app-bar color) that defaults to `primary`; only Theme 39 sets it (navy).
- **Default = Sky Clinical.** All three ship selectable from day one — the **debug jump-menu** exposes the switch in Phase 1; the user-facing **Appearance picker** is **QUAL-04 / DF-15** (auto-surfaced via the deferred-work registry).

---

## 3. Typography

**Source:** `lib/core/theme/app_typography.dart` · **via** `google_fonts`.
**Fonts are a scaffold (🕓 final choice owned by the UI phase — D-24);** the **scale,
weights, and roles below are 🔒.** Externalize all strings (no hardcoded English — FND-08).

| Role | Family (🕓) | Size | Weight | Used for |
|---|---|---|---|---|
| displayLarge | Figtree | 57 | 700 | Marketing/onboarding hero only |
| displayMedium | Figtree | 45 | 700 | Hero |
| displaySmall | Figtree | 36 | 600 | Large stat / number callout |
| headlineLarge | Figtree | 32 | 700 | Screen title (large) |
| headlineMedium | Figtree | 28 | 600 | Screen title |
| headlineSmall | Figtree | 24 | 600 | Section header |
| titleLarge | Figtree | 22 | 600 | App-bar title, card title |
| titleMedium | Figtree | 16 | 600 | Sub-section / list group |
| titleSmall | Figtree | 14 | 600 | Dense label header |
| bodyLarge | Noto Sans | 16 | 400 | Primary reading text |
| bodyMedium | Noto Sans | 14 | 400 | Default body, list content |
| bodySmall | Noto Sans | 12 | 400 | Captions, metadata, timestamps |
| labelLarge | Noto Sans | 14 | 500 | Button text |
| labelMedium | Noto Sans | 12 | 500 | Chips, tags |
| labelSmall | Noto Sans | 11 | 500 | Smallest UI labels (use sparingly) |

- **Minimum body size is 14** for clinical content; **never below 12** for any
  readable text (older-patient legibility).
- **Headings = Figtree, body/labels = Noto Sans.** Don't mix families within a role.
- **Urdu/RTL 🕓:** a Nastaliq-capable face (e.g. Noto Nastaliq Urdu) and taller
  line-height are a later i18n pass (D-22). Build directional now (see UI-CONVENTIONS).

---

## 4. Spacing & radius

**Source:** `WumiDimens.defaults` (`app_theme_extension.dart`) · **via** `context.wumiDimens.*`.
All spacing is a **multiple of 4**. 🔒

### 4.1 Spacing (4-pt grid)

| Token | Value | Usage | Spec name |
|---|---|---|---|
| `xs` | 4 | Icon gaps, inline padding | xs |
| `sm` | 8 | Compact element spacing | sm |
| `md` | 16 | **Default** element spacing, screen padding | md |
| `lg` | 24 | Section padding | lg |
| `xl` | 32 | Layout gaps | xl |
| `xxl` | 48 | Major section breaks | 2xl |

> A `3xl = 64` step is not defined. We have no `xxxl` token yet; if a phase needs
> 64, add it to `WumiDimens` first (do not inline `64`).

### 4.2 Radius

| Token | Value | Usage |
|---|---|---|
| `radiusSm` | 8 | Chips, small controls, input inner |
| `radiusMd` | 12 | **Default** — buttons, inputs, cards |
| `radiusLg` | 16 | Sheets, large cards, dialogs |
| `radiusXl` | 24 | Hero surfaces, bottom-sheet top corners |

### 4.3 Elevation / depth

Surfaces default to **flat** (`elevation: 0`), but subtle depth is welcome in moderation
per [§1.1](#11-modern-depth--the-moderate-by-default-rule-): soft Material elevation
(≈ 1–3) or a light glass accent on cards/sheets/hero/CTA surfaces, as long as it stays
gentle and doesn't stand out. Keep shadows soft and short — no heavy/loud shadow tokens.

---

## 5. Component contracts 🔒

These ship in `lib/core/theme/app_theme.dart` and apply globally. **Use the themed
widget; never wrap a widget in an inline `Theme(...)` or pass per-widget colors.**

| Component | Contract |
|---|---|
| **AppBar** | **Light:** `primary` bg + `onPrimary` fg (Theme 39: navy `chrome`). **Dark:** calm `surface` bg + `textPrimary` fg — the dark `primary` (bright cyan) reads too loud as a full-width band (founder 2026-06-22), and this matches the calm role-home glass headers. `elevation: 0`, centered `titleLarge`. |
| **ElevatedButton** (primary) | `primary` bg, `onPrimary` fg, **min size `(∞, 52)`**, `radiusMd`, `labelLarge`/w600. Full-width by default. |
| **OutlinedButton** (secondary) | `primary` text + `primary` border, min `(∞, 52)`, `radiusMd`. |
| **TextButton** (tertiary) | `primary` text, no fill. |
| **InputDecoration** | Filled `surface`, `contentPadding` md/md, `radiusMd`. Enabled border `textSecondary@~30%`; **focused = `primary` width 2**; error = `errorRed`; `errorMaxLines: 3`. |
| **Card** | `white`, **`elevation: 0`** (flat), `radiusMd`. |
| **Divider** | `textSecondary@~20%`, thickness 1, vertical space `lg`. |
| **BottomNavigationBar** | `surface` bg, **selected `primary`**, unselected `textSecondary`, `fixed`, elevation 8. (Dark variant mirrors with dark tokens.) |

**Touch targets:** the 52-dp button minimum already exceeds the 48-dp floor. Any new
tappable control must be ≥ 48 dp ([§9](#9-accessibility-bar-wcag-aa--qual-01)).

---

## 6. Iconography & imagery

- **Icon library 🕓 (recommend):** standardize on **one** set in Phase 1's UI work (record the choice here) —
  Material Symbols (already available via Flutter) is the zero-dependency default;
  `lucide_icons` is acceptable if a lighter, more modern line set is wanted. **Pick one
  and only one** (no icon-salad). Decide during the design-loop review (DESIGN-TOOLS.md); record here.
- **Icon sizing:** 20 (inline/label), 24 (default/actions), 32+ (feature tiles).
  Inherit color from context (`primary` for active, `textSecondary` for inactive) — no hex.
- **Imagery & illustration:** flat, warm, inclusive of Pakistani patients/providers.
  Static 3D-style renders allowed for hero/onboarding/empty states (garnish rule).
  Keep assets light (split-per-abi, QUAL-02). Provide `cacheWidth/Height` and compress.
- **No stocky/generic clip-art.** Empty states get a small purposeful illustration, not
  a giant graphic.

---

## 7. Motion

- **Purposeful and subtle.** Transitions clarify hierarchy (where did this come from),
  they don't entertain. Default Material durations; avoid long/bouncy choreography.
- **Respect reduced-motion.** Honor `MediaQuery.disableAnimations` — animations and the
  glass/depth garnish degrade to instant/flat. (WCAG 2.3.3 / QUAL-01.)
- **Skeleton loaders** for content load (see UX-PATTERNS §states), not spinners on full
  screens where layout is known.

---

## 8. Dark mode status

🔒 **Wired and shippable** from day one — not a dead theme (fixes the prior
"built-but-disabled dark theme" defect). `themeMode` is driven by Riverpod
(`themeModeNotifierProvider`, default `ThemeMode.system`); both `AppTheme.light` and
`AppTheme.dark` register `WumiColors`/`WumiDimens`. 🔒 **Exact dark values + role tuning** are now
**finalized per theme** ([§2.1](#21-default-theme--sky-clinical-30-) + [§2.7](#27-theme-registry--the-three-themes--switching-architecture-)); the Phase-0 placeholders are superseded.

---

## 9. Accessibility bar (WCAG AA — QUAL-01)

A hard acceptance gate on **every** UI phase, not a retrofit:

- **Contrast:** ≥ 4.5:1 normal text, ≥ 3:1 large text & meaningful UI/icons. (Sky Clinical
  white-on-`#126E84` = 5.85:1 measured; verify any new pairing, esp. on `textSecondary` and in dark mode.)
  ✅ **MEASURED + GUARDED (2026-07-17, Phase-6 UI Design Gate):** all 63 text/pill/banner pairings across the
  **3 themes × light+dark** were measured with a WCAG-2.x calculator self-tested against the §2.6 ratios. One
  failed — **`textSecondary` on the light background in ALL THREE themes** (4.23 / 4.48 / 4.26) and on Sky's
  white cards (4.47). Root cause: this doc had *named* `textSecondary` as the pairing to watch, and three prior
  gates asserted AA without ever measuring it (incident M-042). Tokens darkened the minimum that
  clears AA **with margin** (≥4.55) on the worst surface; dark mode was already passing and is unchanged.
  **Guard:** `test/core/theme/text_secondary_contrast_test.dart` MEASURES the resolved token against the resolved
  surface and asserts ≥4.5 (proven by mutation — revert the token and it goes red at 4.47). Its sibling
  `clinical_status_tokens_test.dart` does the same for the §2.6 clinical slots. **Rule (M-042): a contrast guard
  aimed at one token family is not coverage — point it at every family in the `ThemeExtension`.**
  ✅ **`accentSoft` GAINS AN ON-TEXT COLOUR — `textPrimary` (founder decision, 2026-09-05, DF-124).** The
  2026-07-17 pass fixed `textSecondary` on `surface`/`background`; it never asked what `textSecondary` measures on
  **`accentSoft`**, because §2.1 described that token only as an *"Icon-tile / chip background"* and — alone among
  the fills — **named no on-text colour at all** (`accent` names one in all three themes). Twelve live widgets
  painted body text on it anyway: **4.34 / 4.40 / 4.25 in the three LIGHT themes** (dark was already passing at
  4.79 / 4.76 / 5.39). **Resolution: `textPrimary` on `accentSoft`, in both modes** — measured **12.27 / 11.72 /
  12.05** light and **11.58 / 12.87 / 13.23** dark, worst **11.58**, 2.5× the floor.
  ⚠ **Those are the SHIPPED ratios, which are not the per-variant token's.** A widget reaches this ink by
  *dropping* its colour override and inheriting the default `TextTheme` — and `app_typography.dart` hardcodes
  `AppColorTokens.skyTextPrimary` / `skyDarkTextPrimary` for **every** style, with no per-variant
  `.apply(bodyColor:)`. So under Teal·Navy·Gold and Cyan·Peach the ink on screen is **Sky's**, not that
  variant's `textPrimary` (T·N·G light is 11.72 shipped vs 13.40 for the token). Everything still passes, and
  this Sky-ink-everywhere behaviour is **pre-existing and out of scope for DF-124** — but it is recorded here,
  and the guard measures the shipped ink, so the number in this doc is the one a user actually sees.
  **No palette change** — the locked D-57 hexes are untouched;
  this fixes a *pairing*, and the design gate is not engaged. The founder was shown both modes rendered before
  choosing. **Guard:** `scripts/wcag_audit.py` keeps `textSecondary`-on-`accentSoft` in `KNOWN_BAD_FORMS` (so the
  form stays flagged if it returns) **and now also MEASURES the sanctioned `textPrimary` pairing**, so its green is
  an assertion rather than an absence — the M-042 trap of a guard that passes while measuring nothing.
- **Touch targets:** ≥ 48 dp (buttons are 52).
- **Never color-only:** status always = color + icon + label ([§2.6](#26-clinical-semantic-colors-wumicolors--meaning--values-)).
- **Labels:** every interactive element has a semantic label; inputs have visible
  labels (not placeholder-only); images have alt/semantics.
- **Reduced motion:** honored ([§7](#7-motion)).
- **Text scale:** layouts survive OS font-scaling up to ~1.3× without clipping.
- **RTL-ready:** directional widgets only (so Urdu is a translation pass — UI-CONVENTIONS).

---

## 10. Roles & their shells

Eight role shells route via `RouteNames` (`app_router.dart`). Each gets its own nav
shell; visual system is shared, density differs (patient = calm; clinician/admin =
denser). See UX-PATTERNS §nav-shells.

`patient` · `doctor` · `nurse` (+ head-nurse seniority) · `lab` (technician + lab-admin)
· `pharmacist` · `admin` (clinic/hospital) · `superAdmin` · *(government/public-health —
later)*. Dev-only `debugMenu` is `kDebugMode`-gated and absent from release builds.

---

