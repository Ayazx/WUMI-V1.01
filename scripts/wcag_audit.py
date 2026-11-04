#!/usr/bin/env python3
# ════════════════════════════════════════════════════════════════════════════
# WCAG-AA CONTRAST AUDITOR — every text/pill/banner pairing, 3 themes x light+dark
#
#   python scripts/wcag_audit.py            # audit; exit 1 if anything fails AA
#   python scripts/wcag_audit.py --verbose  # print every pairing, not just fails
#
# WHY THIS EXISTS (incident M-042, 2026-07-17)
#   Three UI Design Gates certified "WCAG-AA verified in both modes" while
#   `textSecondary` sat BELOW AA on every theme's light background -- in the
#   DEFAULT theme -- and DESIGN-SYSTEM §9 had NAMED it in writing as the pairing
#   to watch. The project already had the right technique
#   (`clinical_status_tokens_test.dart` measures real ratios) and had simply
#   never aimed it at the brand-semantic slots beside the clinical ones.
#   A proven guard that is never generalised READS as coverage.
#
#   So this tool exists to answer ONE question at the UI Design Gate:
#   "does ANY text/surface pairing this theme can produce fail AA?" -- before a
#   design is approved, not after a founder squints at it.
#
# TWO DESIGN RULES, both load-bearing:
#   1. IT PARSES `lib/core/theme/app_color_tokens.dart`. It never hardcodes a
#      hex. A hardcoded copy would drift from the code -- which is the exact
#      duplication failure DF-71 / M-042 are about. Add a theme or change a
#      token and this audits the new value automatically.
#   2. IT SELF-TESTS FIRST against the ratios DESIGN-SYSTEM §2.6 documents, and
#      REFUSES to report if it cannot reproduce them. A calculator nobody
#      validated is not evidence (M-025: never assert a formula against a
#      re-implementation of itself).
#
# The repo-side Flutter guards (`text_secondary_contrast_test.dart`,
# `clinical_status_tokens_test.dart`) protect SHIPPED tokens in CI. This tool is
# for DESIGN TIME -- measuring proposed pairings before they become tokens.
#
# ASCII-only output: the Windows console (cp1252) raises UnicodeEncodeError on
# glyphs and ABORTS the script (incident M-015).
# ════════════════════════════════════════════════════════════════════════════
import re
import sys
from pathlib import Path

TOKENS_DART = Path(__file__).resolve().parent.parent / "lib/core/theme/app_color_tokens.dart"

AA_TEXT = 4.5   # normal text (< 18pt / < 14pt bold) -- the caption register is 11-14
AA_LARGE = 3.0  # large text AND meaningful UI/graphics (borders, chart markers)


# ---------------------------------------------------------------- colour maths
def _lin(c):
    c /= 255.0
    return c / 12.92 if c <= 0.03928 else ((c + 0.055) / 1.055) ** 2.4


def luminance(hex_str):
    h = hex_str.lstrip("#")
    r, g, b = (int(h[i:i + 2], 16) for i in (0, 2, 4))
    return 0.2126 * _lin(r) + 0.7152 * _lin(g) + 0.0722 * _lin(b)


def contrast(fg, bg):
    a, b = luminance(fg), luminance(bg)
    hi, lo = max(a, b), min(a, b)
    return (hi + 0.05) / (lo + 0.05)


def alpha_blend(fg, bg, alpha):
    """Flutter Color.alphaBlend(fg.withValues(alpha:a), bg) for an opaque bg."""
    f = [int(fg.lstrip("#")[i:i + 2], 16) for i in (0, 2, 4)]
    b = [int(bg.lstrip("#")[i:i + 2], 16) for i in (0, 2, 4)]
    return "#%02X%02X%02X" % tuple(
        int(round(alpha * x + (1 - alpha) * y)) for x, y in zip(f, b)
    )


# ---------------------------------------------------------------- token parsing
def load_tokens():
    """Parse `static const <name> = Color(0xFF******);` out of the ONE hex file."""
    if not TOKENS_DART.exists():
        sys.exit("FATAL: token file not found: %s" % TOKENS_DART)
    src = TOKENS_DART.read_text(encoding="utf-8")
    found = re.findall(r"static const (\w+)\s*=\s*Color\(0x[fF][fF]([0-9a-fA-F]{6})\)", src)
    if not found:
        sys.exit("FATAL: parsed 0 tokens -- has the token file's shape changed?")
    return {name: "#" + hexv.upper() for name, hexv in found}


# The three themes, by their token prefix. Adding a 4th here is the ONLY change
# needed to audit it -- the pairings below are generated, not enumerated by hand.
THEMES = {"Sky Clinical": "sky", "Teal.Navy.Gold": "tng", "Cyan.Peach": "cp"}

# Clinical slots are THEME-NEUTRAL (DESIGN-SYSTEM §2.6): identical across all
# three variants, varying only by light vs dark surface.
CLINICAL = ["Normal", "Abnormal", "Critical", "Neutral"]

# StatusPill's dark wash (lib/core/widgets/status_pill.dart). 0.05 keeps
# fg-register text at its rated ratio; 0.14 is AA for onSurface-register text
# but drops fg-text to ~4.19 -- which is why pills stay at 0.05.
PILL_WASH = 0.05
BANNER_WASH = 0.14


def tk(t, prefix, slot, dark):
    """sky + Background -> skyBackground | skyDarkBackground"""
    return t["%s%s%s" % (prefix, "Dark" if dark else "", slot)]


def self_test(t):
    """Reproduce DESIGN-SYSTEM §2.6's documented ratios, or refuse to report."""
    cases = [
        ("light labNormal", t["statusNormalFgLight"], t["statusNormalBgLight"], 6.49),
        ("light labAbnormal", t["statusAbnormalFgLight"], t["statusAbnormalBgLight"], 4.84),
        ("light labCritical", t["statusCriticalFgLight"], t["statusCriticalBgLight"], 5.30),
        ("light pending", t["statusNeutralFgLight"], t["statusNeutralBgLight"], 6.73),
        ("dark labNormal", t["statusNormalFgDark"], t["skyDarkSurface"], 7.91),
        ("dark labAbnormal", t["statusAbnormalFgDark"], t["skyDarkSurface"], 8.26),
        ("dark labCritical", t["statusCriticalFgDark"], t["skyDarkSurface"], 4.99),
        ("dark pending", t["statusNeutralFgDark"], t["skyDarkSurface"], 5.07),
    ]
    print("=== SELF-TEST vs the ratios DESIGN-SYSTEM 2.6 documents ===")
    ok = True
    for label, fg, bg, want in cases:
        got = round(contrast(fg, bg), 2)
        hit = abs(got - want) < 0.005
        ok = ok and hit
        print("  %-18s %s on %s  doc %.2f  got %.2f  %s"
              % (label, fg, bg, want, got, "OK" if hit else "MISMATCH"))
    if not ok:
        print("  RESULT: FAILED -- the calculator or the tokens diverged from the")
        print("          documented ratios. REFUSING to audit. Fix DESIGN-SYSTEM 2.6")
        print("          or the tokens, whichever is actually wrong.")
        return False
    print("  RESULT: 8/8 reproduced -- calculator trustworthy.")
    return True


def pairings(t):
    """EVERY text/pill/banner/graphic pairing the themes can produce (M-042)."""
    out = []  # (theme, mode, element, fg, bg, floor)
    for tname, p in THEMES.items():
        for dark in (False, True):
            mode = "dark" if dark else "light"
            surface = tk(t, p, "Surface", dark)
            background = tk(t, p, "Background", dark)
            on_surface = tk(t, p, "TextPrimary", dark)
            caption = tk(t, p, "TextSecondary", dark)
            primary = tk(t, p, "Primary", dark)
            on_primary = tk(t, p, "OnPrimary", dark)

            # --- brand-semantic text (the family that rotted: M-042) ---
            for surf_name, surf in (("surface", surface), ("background", background)):
                out.append((tname, mode, "body text on %s" % surf_name, on_surface, surf, AA_TEXT))
                out.append((tname, mode, "CAPTION on %s" % surf_name, caption, surf, AA_TEXT))
            out.append((tname, mode, "on-primary text (CTA / app bar)", on_primary, primary, AA_TEXT))

            # NOT AUDITED: the neutral `border` token vs surface (~1.2:1).
            # This is deliberate -- do NOT "fix" it by adding a 3.0 floor here.
            # WCAG 1.4.11 requires 3:1 only where the visual is REQUIRED to
            # identify a component or its state. Our `border` is a decorative
            # hairline: DESIGN-SYSTEM §2.1 defines it as "hairline dividers, card
            # borders", §1.1 forbids depth that "stands out" (a 3:1 hairline would
            # be a heavy line, off-language), and `status_pill.dart` says it in
            # code -- "the fg label + icon carry the status meaning, so this border
            # is decorative". Cards and pills are identified by their content, not
            # their edge. An auditor that fails on all 3 themes x both modes every
            # run is one the next session learns to ignore -- which is the exact
            # alert-fatigue failure RX-02 is designed around. Only alert on what
            # is actually wrong.

            # --- clinical pills: light tint, or StatusPill's 0.05 dark wash ---
            for slot in CLINICAL:
                fg = t["status%sFg%s" % (slot, "Dark" if dark else "Light")]
                bg = (alpha_blend(fg, surface, PILL_WASH) if dark
                      else t["status%sBgLight" % slot])
                out.append((tname, mode, "pill %s (fg-register)" % slot.lower(), fg, bg, AA_TEXT))

                # --- tier banners: onSurface-register over the stronger wash ---
                if slot in ("Abnormal", "Critical"):
                    bbg = (alpha_blend(fg, surface, BANNER_WASH) if dark
                           else t["status%sBgLight" % slot])
                    out.append((tname, mode, "banner %s (onSurface-register)" % slot.lower(),
                                on_surface, bbg, AA_TEXT))
                    # The trap the Phase-6 gate measured: an fg-register PILL sitting
                    # ON a 0.14 banner is 4.19 for critical-dark. Audited so nobody
                    # re-invents that composition. (D6-45: plain surface + tier border.)
                    if dark:
                        out.append((tname, mode,
                                    "pill %s ON a 0.14 banner (KNOWN-BAD)" % slot.lower(),
                                    fg, bbg, AA_TEXT))

            # --- a semantic hue on PLAIN surface (the D6-45 card form) --------
            # The house answer for a tier-coloured card is a plain `surface`
            # card + a 1px semantic border + the hue on the ICON (07-DESIGN-GATE
            # finding 3, because the 0.14-wash form measures 4.19 in dark). That
            # composition paints `status*Fg` DIRECTLY ON `surface` -- a
            # meaningful graphic, WCAG 1.4.11's 3.0 floor -- and it was never
            # generated here, so an "ALL PASS" run measured ZERO of the family
            # while the form was already shipping (M-042/M-025: a gate that
            # generates 0 pairings of a family is an UNRUN check for it).
            # Added by 07-15, whose permission-ladder card is the newest
            # instance. Held to the TEXT floor, not the graphic one: the same
            # hue is also legible as a label in this form, and every measured
            # value clears 4.5 anyway.
            for slot in CLINICAL:
                fg = t["status%sFg%s" % (slot, "Dark" if dark else "Light")]
                out.append((tname, mode, "semantic %s on plain surface" % slot.lower(),
                            fg, surface, AA_TEXT))

            # --- appointment status + marker pills (D7-17 / 07-UI-SPEC Color) --
            # Six of the seven statuses reuse the clinical slots audited above
            # (arrived->Abnormal, fulfilled->Normal, noshow->Critical,
            # cancelled/pending/waitlist->Neutral). `booked` is the ONE
            # brand-semantic pairing in the set: `primary` as a pill FOREGROUND
            # over `accentSoft` in light, and over StatusPill's 0.05 `fg` wash in
            # dark. 07-UI-SPEC flagged it explicitly UNMEASURED -- and it was
            # NOT generated here, so an "ALL PASS" run said nothing about it
            # (M-025: a gate that measures 0 of a family is an UNRUN check).
            soft = tk(t, p, "AccentSoft", dark)
            booked_bg = alpha_blend(primary, surface, PILL_WASH) if dark else soft
            out.append((tname, mode, "pill booked (primary on accentSoft)",
                        primary, booked_bg, AA_TEXT))

            # The `for a dependent` / `moved from` / `moved to` markers carry a
            # `textSecondary` foreground. As a TINTED PILL over `accentSoft`
            # that measures 4.25-4.40 in light -- BELOW AA -- which is why
            # `AppointmentMarker.register` puts them in the INLINE register
            # (accentSoft behind the ICON only; the TEXT sits on `surface`,
            # audited above as "CAPTION on surface"). Recorded KNOWN-BAD, like
            # the D6-45 banner composition, so it is never re-invented.
            cap_bg = alpha_blend(caption, surface, PILL_WASH) if dark else soft
            out.append((tname, mode,
                        "pill textSecondary ON accentSoft (KNOWN-BAD)",
                        caption, cap_bg, AA_TEXT))
            # What the inline register DOES paint: the marker glyph on the
            # accentSoft tile. A meaningful graphic -> WCAG 1.4.11's 3.0 floor;
            # the label beside it carries the meaning in the AA-clean register.
            out.append((tname, mode, "inline marker ICON on accentSoft tile",
                        caption, cap_bg, AA_LARGE))

            # --- DF-124's SANCTIONED REPLACEMENT for the pairing above --------
            # When a caption genuinely sits ON an `accentSoft` fill -- a card
            # whose own `color:` is the tint, a selected row's `Ink`, a
            # StatusPill's `lightTint` -- the founder-approved answer is the
            # `textPrimary` ink rather than the muted one (2026-09-05). This is
            # audited because the KNOWN-BAD scan below detects the co-occurrence
            # of the two TOKEN NAMES: fixing the sites removes that
            # co-occurrence, so the scan goes green whether the replacement is
            # AA-clean or not. A guard that stops measuring a family the moment
            # the family is "fixed" is the M-042 recursion again -- the numbers
            # have to live in the tool, not in the commit message that changed
            # it.
            #
            # ⚠ MEASURE THE INK THAT SHIPS, NOT THE ONE THE TOKEN TABLE IMPLIES.
            # The fixed sites get their colour by DROPPING the override and
            # inheriting the default TextTheme ink -- and `app_typography.dart`
            # hardcodes `AppColorTokens.skyTextPrimary` / `skyDarkTextPrimary`
            # for EVERY style, with no per-variant `.apply(bodyColor:)`. So under
            # Teal-Navy-Gold and Cyan-Peach the ink on screen is SKY'S, not that
            # variant's `*TextPrimary`. Measuring the per-variant token instead
            # would assert a number the app never renders -- T-N-G light is
            # 11.72 shipped vs 13.40 for the token -- which is the same
            # measuring-the-wrong-thing failure this block exists to prevent.
            # (Every shipped value still passes: worst is 11.58, 2.5x the floor.
            # The Sky-ink-everywhere behaviour is PRE-EXISTING and out of scope
            # for DF-124; it is measured here rather than silently inherited.)
            shipped_ink = t["skyDarkTextPrimary" if dark else "skyTextPrimary"]
            out.append((tname, mode, "textPrimary on accentSoft (DF-124 fix)",
                        shipped_ink, soft, AA_TEXT))

            # --- chart markers: graphics floor, on the plot surface ---
            for slot in ("Normal", "Abnormal", "Critical"):
                hue = t["chartMarker%s%s" % (slot, "Dark" if dark else "Light")]
                out.append((tname, mode, "chart marker %s" % slot.lower(), hue, surface, AA_LARGE))
    return out


# ------------------------------------------------- is the KNOWN-BAD form LIVE?
# A composition can only be "deliberately NOT used" if something CHECKS that it
# is not used. Until 2026-07-29 nothing did: this tool measured the colour maths,
# printed "Compositions deliberately NOT used, audited so they are not
# re-invented", and had no idea whether `lib/` contained the form. The Phase-7
# coherency audit found the textSecondary-on-accentSoft pairing LIVE in EIGHT
# widgets, in light mode, in all three themes, at 4.25-4.40 against a 4.5 floor.
#
# That is the M-042 recursion in its purest form: the artifact written to prevent
# the mistake was being read as evidence the mistake was not happening. An
# unverified claim in a guard is worse than no claim, because it launders.
#
# So the claim is now a CHECK. If a live site exists, the run FAILS.
# TOKENS_DART is <repo>/lib/core/theme/app_color_tokens.dart, so three parents
# up IS lib/ -- appending "lib" again would give <repo>/lib/lib.
LIB = TOKENS_DART.parent.parent.parent

# Each entry: (name, tokens that must CO-OCCUR inside one class body).
# Deliberately structural rather than a single regex: the defect is "these two
# tokens meet in one widget", which no single-line needle can express.
KNOWN_BAD_FORMS = [
    ("textSecondary text on an accentSoft fill", ("accentSoft", "textSecondary")),
]

# Sites ADJUDICATED SAFE by opening them (the tokens co-occur inside one painted
# container but are never painted ON each other). Every entry carries the reason
# it survived; an entry with no reason is a silenced alarm, not an allowlist.
#
# Four shapes are legitimate and account for all of these:
#   (a) THE INLINE REGISTER -- `accentSoft` is the fill of a small ICON TILE, and
#       the `textSecondary` label sits beside it on `surface`. That is the form
#       `AppointmentMarkerChip` documents and the auditor already measures as
#       "CAPTION on surface" (4.85 worst) plus "inline marker ICON on accentSoft
#       tile" at the 3.0 graphics floor. This is the house answer, not a dodge.
#   (b) A HALF-ALPHA FILL. `accentSoft.withValues(alpha: 0.5)` blends TOWARD
#       `surface`, so a dark caption gains contrast rather than losing it --
#       measured 4.54 worst, above the floor. Counter-intuitive enough that it
#       was measured rather than reasoned about.
#   (c) A CONDITIONAL THAT ALREADY EXCLUDES THE PAIRING -- the fill is
#       `accentSoft` in one state only, and the SAME condition selects the ink,
#       so `textSecondary` is reachable only in the state whose fill is
#       `surface`. The two tokens co-occur in the span but never in one frame.
#       This is the narrowest exemption in the file and the easiest to break:
#       delete the ternary and the defect is back with the allowlist entry still
#       silencing it. Quote the guard in the reason so the next reader can
#       re-check it in one grep.
#   (d) A DECORATIVE FILL WITH NO TEXT IN IT -- `accentSoft` is the colour of a
#       skeleton/placeholder bar or divider that has no `Text` descendant at
#       all, and the caption is a SIBLING on `surface`. Same wide-scope false
#       red as (a), minus the icon.
#
# (a) and (d) are both artefacts of the scan's scope: `_painted_spans` yields
# the OUTER `Card(`/`Material(` for the whole subtree, so a tint nested anywhere
# inside it co-occurs with every caption anywhere else inside it. That is the
# deliberate too-wide/too-narrow trade this file's `_PAINTERS` comment describes
# -- these entries are where the width is paid for.
ALLOWLIST = {
    # ── FIVE ENTRIES WERE REMOVED FROM HERE ON 2026-07-29 ──────────────────────
    # An adversarial code review read them and they were WRONG: _ComingSoonChip,
    # _EmptyThread, _ThreadNode (when current) and BOTH _AcceptedView heroes all
    # paint `textSecondary` DIRECTLY on an `accentSoft` fill. They were added
    # because a heuristic classifier printed "LIKELY-OK (tint behind an icon
    # only)" and I trusted that label instead of opening the files -- so the
    # allowlist became the new laundering layer, one commit after the unverified
    # claim it replaced. (The heuristic's own bug: its `Text\([^)]{0,400}` needle
    # stops at the first `)`, which is the one in `Theme.of(context)`, so it
    # never saw the style's colour.)
    #
    # All five are now FIXED in code rather than exempted. An allowlist entry is
    # only legitimate when someone READ the span; a classifier's guess is not a
    # reading.
    # ── DF-124 adjudications, 2026-09-05 ──────────────────────────────────────
    # The DF-124 sweep flagged 12 classes. THREE genuinely painted the pairing
    # and were FIXED in code (admin_user_detail::_PendingApprovalCardState,
    # email_delivery::EmailDeliveryScreen, grant_access_sheet::_GranteeResultRow
    # -- all three now inherit the TextTheme's `textPrimary` ink, measured in
    # `pairings()` below). The nine here were opened and read one at a time; for
    # each, the reason names the WIDGET that carries the `accentSoft` fill and
    # the WIDGET the `textSecondary` text actually sits on, because that is the
    # pair of facts the 2026-07-29 removals were missing.
    "lib/features/access_history/presentation/access_history_screen.dart::_ReceiptRow":
        "(a) accentSoft is the 40x40 event-icon tile (Icon child only); the timestamp Text is a sibling in the Expanded, on the Card's `surface` fill (cardTheme.color = colorScheme.surface)",
    "lib/features/clinician/care_thread/presentation/widgets/care_thread_section.dart::_ThreadNode":
        "(c) the node Material is accentSoft only when `item.isCurrent`, and the meta ink is `item.isCurrent ? null : colors.textSecondary` -- the SAME condition, so textSecondary paints only on `cardColor`; `null` inherits textPrimary on the accentSoft branch. The chevron is an Icon (3.0 floor)",
    "lib/features/clinician/lookup/presentation/patient_lookup_screen.dart::LookupResultCard":
        "(a) accentSoft is the r=26 CircleAvatar behind the initials (which are `primary`, the audited booked pairing); the meta line is a sibling in the Expanded, on the Card's `surface`",
    "lib/features/clinician/orders/presentation/widgets/test_picker.dart::_SelectedRow":
        "(a) the row's own fill is `surface` + border; accentSoft is elsewhere in the class",
    "lib/features/clinician/prescribe/presentation/widgets/medicine_picker.dart::_MedicinePickerState":
        "(a) accentSoft is the leading icon tile; the medicine name is on surface",
    "lib/features/clinician/record/presentation/patient_record_screen.dart::_TimelineRow":
        "(a) accentSoft is the padded entry-type icon tile (Icon child only); the date Text is a sibling in the Row, on the Card's `surface`",
    "lib/features/clinician/upload/presentation/upload_file_screen.dart::_UploadRow":
        "(a) accentSoft is the 36dp file-type icon tile; the filename is on surface",
    "lib/features/consent/presentation/consent_list_screen.dart::_ConsentCard":
        "(a) accentSoft is the r=20 CircleAvatar behind the `primary` initials; both textSecondary spans (scope label, expiry row) are siblings on the Card's `surface`",
    "lib/features/consent/presentation/record_sharing_section.dart::_VaultRow":
        "(a) accentSoft is the vault icon tile; the row text is on surface",
    "lib/features/patient/presentation/widgets/complete_profile_prompt.dart::_CompleteProfilePromptState":
        "(a) accentSoft is the padded badge-icon tile (Icon child only); the body Text is a sibling in the Expanded, on the Card's `surface` (the Card sets shape/border, never `color`)",
    "lib/features/profile/presentation/profile_hub_screen.dart::_IdentityCard":
        "(a) accentSoft is the r=28 CircleAvatar fallback behind a `primary` person Icon; the email Text is a sibling in the Expanded, on the Card's `surface`",
    "lib/features/shell/presentation/role_profile_screen.dart::RoleProfileScreen":
        "(a) accentSoft is the r=28 CircleAvatar behind a `primary` person Icon; the email Text is a sibling on the identity Card's `surface`, and the other textSecondary spans are trailing chevron Icons in a SECOND Card that has no accentSoft at all",
    "lib/features/shell/widgets/shell_widgets.dart::ShellPrimaryCard":
        "(d) accentSoft is the `color` of the decorative _SkeletonLine bars -- a 12dp Container with NO Text descendant; the helper Text is a sibling in the Column, on the Card's `surface`",
    "lib/features/trends/presentation/trends_hub_screen.dart::_Stat":
        "(b) fill is accentSoft@0.5, which blends toward surface -- MEASURED 4.54 worst, above the 4.5 floor",
    "lib/features/consent/presentation/grant_access_sheet.dart::_GranteeResultRow":
        "(c) READ 2026-09-05 while making the edit: the sublabel's `textSecondary` override is gated on the "
        "SAME `selected` flag that fills the row's `Ink` with accentSoft -- `selected ? bodySmall : "
        "bodySmall.copyWith(color: textSecondary)`. Selected rows inherit the AA-clean TextTheme ink; only "
        "UNSELECTED rows (fill = plain `surface`, where textSecondary measures 4.86) keep the muted register. "
        "The two tokens co-occur in the source and can never meet on screen. Same shape as _ThreadNode.",
}


def _strip_comments(src):
    """Remove // and /* */ so the gate cannot match its own DOCUMENTATION.

    `priority_chip.dart` explains this exact anti-pattern in prose and names both
    tokens while doing so. A needle that matches the sentence warning against the
    form reports a FALSE RED -- the inverse of the failure this gate exists for
    (ledger M-025). Comments are stripped before anything is measured.
    """
    out = []
    i, n, in_block = 0, len(src), False
    for line in src.split("\n"):
        s = line
        if in_block:
            if "*/" in s:
                s = s.split("*/", 1)[1]
                in_block = False
            else:
                continue
        if "/*" in s:
            head, rest = s.split("/*", 1)
            if "*/" in rest:
                s = head + rest.split("*/", 1)[1]
            else:
                s, in_block = head, True
        idx = s.find("//")
        if idx >= 0:
            s = s[:idx]
        out.append(s)
    return "\n".join(out)


def _class_bodies(src):
    """Yield (class_name, body) for each top-level class. Brace-counted."""
    for m in re.finditer(r"^class\s+(\w+)", src, re.M):
        name = m.group(1)
        i = src.find("{", m.end())
        if i < 0:
            continue
        depth, j = 0, i
        while j < len(src):
            if src[j] == "{":
                depth += 1
            elif src[j] == "}":
                depth -= 1
                if depth == 0:
                    break
            j += 1
        yield name, src[i:j]


# The PAINTED-CONTAINER scope. Scoping the co-occurrence test to a whole class
# body was the first attempt and it is far too wide: it flagged 37 classes when
# 8 were real, including `WumiColors` (the token class itself) and
# `AppointmentMarkerChip` (the CORRECT implementation). A probe wider than its
# claim is a FALSE-RED generator (M-038), and a gate that cries wolf is one the
# next session learns to ignore -- the exact alert-fatigue failure this file's
# own `border` comment argues against.
#
# The defect is narrower than "these tokens appear in one class": it is a small
# filled container that PAINTS text on its own tint. So the unit of scope is one
# container EXPRESSION, extracted by paren-matching.
#
# The list must cover EVERY Flutter parent that can carry a fill, not just the
# obvious three. A code review found a live false negative with the first
# version: `care_thread_section`'s CURRENT node is filled by a **Material**, and
# `Material` was not in this tuple, so the audit passed a sub-AA pairing. A
# scanner's blind spot reads exactly like a clean result -- which is the same
# failure as the unverified claim this whole scan replaced.
_PAINTERS = (
    "Container(",
    "DecoratedBox(",
    "BoxDecoration(",
    "Material(",
    "ColoredBox(",
    "Card(",
    "CircleAvatar(",
    "Ink(",
    "PhysicalModel(",
)


def _painted_spans(body):
    """Yield the source of each Container/DecoratedBox/BoxDecoration expression."""
    for painter in _PAINTERS:
        start = 0
        while True:
            i = body.find(painter, start)
            if i < 0:
                break
            j = i + len(painter) - 1  # at the '('
            depth, k = 0, j
            while k < len(body):
                if body[k] == "(":
                    depth += 1
                elif body[k] == ")":
                    depth -= 1
                    if depth == 0:
                        break
                k += 1
            yield body[i:k]
            start = i + len(painter)


def _without_icons(span):
    """Drop every `Icon(...)` call, paren-matched, from a painted span."""
    out, i = [], 0
    while True:
        j = span.find("Icon(", i)
        if j < 0:
            out.append(span[i:])
            return "".join(out)
        out.append(span[i:j])
        k = j + len("Icon(") - 1
        depth = 0
        while k < len(span):
            if span[k] == "(":
                depth += 1
            elif span[k] == ")":
                depth -= 1
                if depth == 0:
                    break
            k += 1
        i = k + 1


def known_bad_usage_scan():
    """Return [(form, 'path::Class')] for every LIVE instance of a KNOWN-BAD form."""
    hits = []
    if not LIB.is_dir():
        sys.exit("FATAL: lib/ not found at %s -- cannot verify the KNOWN-BAD claim" % LIB)
    files = sorted(LIB.rglob("*.dart"))
    if not files:
        sys.exit("FATAL: scanned 0 dart files -- an empty scan is an UNRUN check, not a pass")
    for path in files:
        if path.name.endswith((".g.dart", ".freezed.dart")):
            continue
        src = _strip_comments(path.read_text(encoding="utf-8"))
        rel = path.relative_to(LIB.parent).as_posix()
        for cname, body in _class_bodies(src):
            key = "%s::%s" % (rel, cname)
            if key in ALLOWLIST:
                continue
            for form, toks in KNOWN_BAD_FORMS:
                # Scope is ONE painted container expression, not the class: the
                # defect is a filled box painting TEXT on its own tint, and a
                # class that merely mentions both tokens is not that.
                #
                # `Icon(...)` spans are removed first. A `textSecondary` ICON on
                # an `accentSoft` tile is the CORRECT inline register -- the
                # meaning is carried by the label beside it, so the glyph answers
                # to WCAG 1.4.11's 3.0 graphics floor, which the pairings above
                # already measure as "inline marker ICON on accentSoft tile".
                # Without this the scan flags the house pattern as the defect,
                # and a gate that flags the correct answer is worse than none.
                if any(all(tok in _without_icons(span) for tok in toks)
                       for span in _painted_spans(body)):
                    hits.append((form, key))
                    break
    return hits, len(files)


def main():
    verbose = "--verbose" in sys.argv
    t = load_tokens()
    print("Parsed %d tokens from %s" % (len(t), TOKENS_DART.name))
    print("")
    if not self_test(t):
        return 1
    print("")

    rows = pairings(t)
    fails, known_bad = [], []
    for tname, mode, el, fg, bg, floor in rows:
        r = contrast(fg, bg)
        ok = r >= floor
        if "KNOWN-BAD" in el:
            known_bad.append((tname, mode, el, r, ok))
            continue
        if not ok:
            fails.append((tname, mode, el, fg, bg, r, floor))
        if verbose:
            print("  %-14s %-5s %-42s %-8s on %-8s %5.2f (floor %.1f) %s"
                  % (tname, mode, el, fg, bg, r, floor, "PASS" if ok else "*** FAIL ***"))

    if verbose:
        print("")
    print("=== RESULT: %d pairings measured across %d themes x light+dark ==="
          % (len(rows) - len(known_bad), len(THEMES)))
    if fails:
        print("  %d FAILURE(S):" % len(fails))
        for tname, mode, el, fg, bg, r, floor in fails:
            print("    FAIL  %-14s %-5s %-40s %s on %s = %.2f (needs %.1f)"
                  % (tname, mode, el, fg, bg, r, floor))
        print("")
        print("  A failing pairing is NOT a design opinion -- it is a token defect.")
        print("  Fix the token (all themes), add/extend the Flutter guard, and record")
        print("  it. Do not design around it per-screen: the caption colour lives in")
        print("  3 constants and reaches every screen, so one fix fixes them all.")
        return 1

    print("  ALL PASS (no pairing below its floor).")
    worst = min(((contrast(f, b), tn, m, e)
                 for tn, m, e, f, b, fl in rows if "KNOWN-BAD" not in e))
    print("  Worst: %s / %s / %s = %.2f" % (worst[1], worst[2], worst[3], worst[0]))
    if known_bad:
        print("")
        print("  Compositions that must NOT be used (measured here so nobody re-invents them):")
        for tname, mode, el, r, ok in known_bad:
            print("    %-14s %-5s %-46s %.2f  %s"
                  % (tname, mode, el, r, "(would pass)" if ok else "<- WOULD FAIL, hence D6-45"))

    # The claim above used to end here, unverified. Now it is checked.
    print("")
    live, scanned = known_bad_usage_scan()
    print("=== KNOWN-BAD USAGE SCAN: %d dart files under lib/ ===" % scanned)
    if live:
        print("  %d LIVE SITE(S) of a composition this tool calls unused:" % len(live))
        for form, where in live:
            print("    LIVE  %-44s %s" % (form, where))
        print("")
        print("  This is the failure the scan exists for. Until 2026-07-29 this tool")
        print("  ASSERTED these compositions were 'deliberately NOT used' and never")
        print("  checked -- while EIGHT widgets painted one of them, sub-AA, in all")
        print("  three light themes. An unverified claim inside a guard is worse than")
        print("  no claim, because it launders (M-042).")
        print("")
        print("  Fix each site by routing it through the shared widget that already")
        print("  handles the pair correctly -- StatusPill(fg:, lightTint:) -- or by")
        print("  following AppointmentMarkerChip's inline register (tint behind the")
        print("  ICON only, text on `surface`). If a hit is a FALSE positive, read it")
        print("  and add it to ALLOWLIST with a reason. Never silence it by renaming.")
        return 1
    print("  No live site of any KNOWN-BAD composition. The claim above is now VERIFIED,")
    print("  not asserted.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
