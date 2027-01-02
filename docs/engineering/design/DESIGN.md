# Halaqaty Design System

> **Our Design Philosophy:** *Islamic-first, spiritually-minded, modern, accessible, and purposeful.*

Built on **Material Design 3** with Halaqaty's unique brand for Quran memorization circles (حلقات تحفيظ القرآن).

Cross-screen UX rules, delivery ownership, state requirements, and the staged
modernization roadmap are governed by
[UI_UX_GOVERNANCE.md](UI_UX_GOVERNANCE.md). This file remains the canonical
catalogue for visual tokens and component values.

The current page-by-page gaps and future decisions are tracked in
[FUTURE_UI_FOLLOW_UPS.md](FUTURE_UI_FOLLOW_UPS.md); fresh emulator evidence is
indexed in [README.md](README.md).

---

## 🎨 Brand Identity

### Core Values
- **Spiritual & Respectful** — Honors Islamic education traditions
- **Clear & Purposeful** — Every design decision serves Quran memorization
- **Accessible to All** — Works for Arabic, English; screen readers; low-vision users
- **Culturally Sensitive** — RTL-first, supports Arabic typography
- **Performance-First** — Responsive from 320px phone to 1920px desktop

### Target Audience
- 🧒 **Students** (13 and over for now; younger children later through a parent-managed account, OQ-069) — Learning to memorize Quran
- 👨‍🏫 **Teachers** — Managing circles and tracking progress
- 👥 **Parents** — Monitoring their children's progress
- 🏢 **Institutions** — Managing multiple circles

---

## 🌈 Color Palette

### Primary Colors
| Name | Hex | Usage |
|------|-----|-------|
| **Primary (Islamic Green)** | `#1B7E3C` | Buttons, accents, CTA, progress indicators |
| **Primary Light** | `#4CB368` | Light-mode containers, highlights |
| **Primary Dark** | `#0F5627` | Light-mode focus states |
| **On Primary Container** | `#062B14` | Text on the primary light container |
| **On Primary** | `#FFFFFF` | Text on primary background |

**Rationale:** Green is sacred in Islamic tradition. The shade `#1B7E3C` balances professionalism with cultural significance.

### Secondary Colors
| Name | Hex | Usage |
|------|-----|-------|
| **Secondary (Quranic Gold)** | `#D4A574` | Supporting accents, badges, highlights |
| **Secondary Light** | `#E8C8A0` | Hover states for secondary actions |
| **Secondary Dark** | `#8B6F47` | Original brand-scale dark gold variant |
| **On Secondary** | `#3F2E1B` | Text on secondary background |

**Rationale:** Gold reflects the value of Quran memorization. Used sparingly for achievements, badges, and celebrations.

**Token amendment 2026-09-22 (F-019 Wave 2 UI review):** the Material role tokens
derived from this palette failed WCAG 2.1 AA text-on-fill contrast (4.5:1 floor):
`onSecondaryContainer` on `secondaryContainer` measured **2.96:1** in both schemes,
and dark-mode `onPrimary` on `#4CB368` measured **3.34:1**. The brand colors above
are unchanged; the following role tokens are amended in `halaqaty_theme.dart`:

| Role | Mode | Old | New | Measured contrast |
|------|------|-----|-----|-------------------|
| **onSecondaryContainer** | Light | `#FFFFFF` | `#3F2E1B` | 8.16:1 on `#E8C8A0` |
| **secondaryContainer** | Dark | `#8B6F47` | `#5D4729` | — |
| **onSecondaryContainer** | Dark | `#1B7E3C` | `#F0DDBE` | 6.58:1 on `#5D4729` |
| **onPrimary** | Dark | `#FFFFFF` | `#062B14` | 5.83:1 on `#4CB368` |

**Light role deviation present in the 2026-12-05 working tree:** compared with
`HEAD`, `onPrimaryContainer` changes from `#0F5627` (3.34:1 on `#4CB368`) to
`#062B14` (5.83:1), and `onSecondary` changes from white (2.23:1 on `#D4A574`)
to `#3F2E1B` (5.83:1). These foreground changes were already in the working tree
before the dark-theme alignment. They improve the measured token-pair contrast,
but change light-mode appearance relative to `HEAD` and therefore do not satisfy
a literal unchanged-light baseline. Current Home usages of `onPrimaryContainer`
are dark-only; other Material components may consume either role implicitly.
A rendered light-mode comparison remains necessary to establish actual impact;
the dark-direction acceptance does not itself establish approval of these separate
light-role changes.


**Dark palette amendment 2026-12-05:** Karim accepted the v3 neutral-charcoal direction, superseding Garden dusk. The preview is a visual reference; rendered component and device verification remains required. Light-mode tokens are unchanged by this amendment.

| Dark role | Hex | Usage |
|-----------|-----|-------|
| **Primary / onPrimary** | `#75CE8D` / `#102419` | Green action and selected navigation foreground |
| **Primary container / onPrimaryContainer** | `#383F47` / `#F4F5F6` | Grouped emphasis and text |
| **Secondary / onSecondary** | `#D6C08A` / `#302A1F` | Restrained warm gold accent |
| **Secondary container / onSecondaryContainer** | `#493F2C` / `#E8D8B1` | Small highlights |
| **Surface / onSurface** | `#2A2F35` / `#F4F5F6` | Cards and primary text |
| **Background** | `#191B1E` | App canvas |
| **Surface variant / muted text** | `#383F47` / `#C5C9CE` | Grouped surfaces and secondary text |
| **Outline / outline variant** | `#9AA3AC` / `#6A737D` | Accessible component edges / decorative dividers |

**Calculated opaque color contrast:** primary text on canvas 15.81:1, card 12.36:1 and grouped surface 9.76:1; muted text 10.37:1, 8.11:1 and 6.41:1; green 9.01:1, 7.05:1 and 5.57:1; error 7.71:1, 6.03:1 and 4.76:1; control outline 6.75:1, 5.27:1 and 4.17:1; selected foreground on green 8.51:1. The card line is 3.58:1 on canvas and 2.80:1 on the card, so it outlines groups but must not be the only edge of a control inside a card. These are token calculations; disabled overlays and rendered components need separate checks.

### Semantic Colors
| Purpose | Light Mode | Dark Mode | Usage |
|---------|-----------|----------|-------|
| **Success** | `#2E7D32` | `#A3C58F` | Completed recitations, passed rounds |
| **Warning** | `#F57C00` | `#D6B27B` | Attention needed, incomplete tasks |
| **Error** | `#C62828` | `#F0958C` | Failed attempts, connection issues |
| **Info** | `#0277BD` | `#91B9C2` | Session info, helpful tooltips |
| **Neutral** | `#616161` | `#C5C9CE` | Disabled state, secondary text |
| **Care** | `#955010` | `#E5A55C` | What deserves attention without being an error: a weak grade, a student who has not recited for long (Home, F-024) |

### Home's Session Block (F-024)
From the [approved sample](home-dashboard-sample.html). Text on it is white, or On Surface in dark mode.

| Name | Light | Dark | Usage |
|------|-------|------|-------|
| **Session Fill** | `#0F5627` | web `#20352A`, phone `#1B3426` | The block of the next session |
| **Session Panel** | `#1A6A37` | `#264A36` | What to prepare, inside the block |
| **Gold on Panel** | `#FFE2B8` | web `#E8D8B1`, phone `#FFE2B8` | Small gold text and marks on the panel |

### Neutral Palette
| Name | Light | Dark | Usage |
|------|-------|------|-------|
| **Surface** | `#FFFFFF` | `#2A2F35` | Card backgrounds, main content |
| **Surface Variant** | `#F5F5F5` | `#383F47` | Secondary surfaces, sections |
| **Soft Fill** | `#E3EFE6` | `#383F47` | Quiet fill behind icons, chips, and progress tracks (`ColorScheme.softFill`; approved for F-007 on 2026-12-19) |
| **Background** | `#F8F6F0` | `#191B1E` | App background (light token approved 2026-09-30; dark direction accepted 2026-12-05) |
| **Neutral Fill** | `#E8E6DF` | `#444B54` | Quiet marks of a chart, a switch, loading shapes |
| **Outline** | `#79747E` | `#9AA3AC` | Borders, dividers |
| **Outline Variant** | `#CAC7D0` | `#6A737D` | Secondary borders |

---

## 📝 Typography

### Typefaces
- **Latin text:** bundled `Poppins`
- **Arabic text:** bundled `Cairo`, used as the fallback for Arabic script
- **Weights:** titles and labels 600, everything else 400; line height 1.5 so diacritics are not clipped

The families are declared in `mobile/pubspec.yaml` and applied in `mobile/lib/core/theme/halaqaty_theme.dart`.

### Type Scale

| Role | Size | Weight | Line Height | Letter Spacing | Usage |
|------|------|--------|-------------|----------------|-------|
| **Display Large** | 57px | 400 | 64px | -0.25px | App title, hero sections |
| **Display Medium** | 45px | 400 | 52px | 0px | Feature titles |
| **Display Small** | 36px | 400 | 44px | 0px | Page titles |
| **Headline Large** | 32px | 400 | 40px | 0px | Circle name, section headers |
| **Headline Medium** | 28px | 400 | 36px | 0px | Subsection headers |
| **Headline Small** | 24px | 400 | 32px | 0px | Card titles, modal headers |
| **Title Large** | 22px | 500 | 28px | 0px | Strong emphasis, labels |
| **Title Medium** | 16px | 500 | 24px | 0.15px | Card subtitles, buttons |
| **Title Small** | 14px | 500 | 20px | 0.1px | Small labels, chips |
| **Body Large** | 16px | 400 | 24px | 0.5px | Main body text, descriptions |
| **Body Medium** | 14px | 400 | 20px | 0.25px | Secondary body, form inputs |
| **Body Small** | 12px | 400 | 16px | 0.4px | Captions, helper text, footnotes |
| **Label Large** | 14px | 500 | 20px | 0.1px | Button text, labels |
| **Label Medium** | 12px | 500 | 16px | 0.5px | Tags, badges, small labels |
| **Label Small** | 11px | 500 | 16px | 0.5px | Micro labels, version numbers |

**RTL Considerations:**
- Ensure `letter-spacing` is mirrored for Arabic text
- Use proper font features for Arabic diacritics
- Test with Arabic text at all sizes (diacritics should not clip)

---

## 🎯 Spacing & Layout

### Spacing Scale (8px base unit)
```
4px    → Extra tight (x-small gaps between elements)
8px    → Tight (default padding inside small components)
12px   → Comfortable (padding inside medium components)
16px   → Generous (default padding, card spacing)
24px   → Large (section spacing)
32px   → XL (major section breaks)
48px   → 2XL (top-level screen padding)
```

### Grid System
- **Desktop (1024px+):** 12-column grid, 24px gutters
- **Tablet (600px–1023px):** 8-column grid, 16px gutters
- **Mobile (320px–599px):** 4-column grid, 8px gutters

### Breakpoints
| Device | Width | Breakpoint |
|--------|-------|-----------|
| Mobile | 320–599px | `mobile` |
| Tablet | 600–1023px | `tablet` |
| Desktop | 1024px+ | `desktop` |

---

## 🧩 Component Library

### Button States
- **Enabled** — Full opacity, interactive cursor
- **Hovered** — 8% darker tint, elevation lift
- **Pressed** — Primary color overlay
- **Disabled** — 38% opacity, no interaction
- **Loading** — Spinner overlay, disabled state

### Button Variants
1. **Filled (Primary)** — Main CTA ("Start Recitation", "Save")
2. **Outlined** — Secondary actions ("Cancel", "Skip")
3. **Elevated** — Tertiary actions with subtle depth
4. **Text** — Lowest priority ("Learn More", "Dismiss")
5. **Icon** — For floating action buttons (FAB)

### Card Design
- **Corner Radius:** 12px (Material Design 3 standard)
- **Edge:** 1px `Outline Variant` line in both modes, with no shadow (approved 2026-12-20)
- **Padding:** 16px
- **Divider:** `Outline Variant` color when grouping content

### Input Fields
- **Border Radius:** 8px
- **Fill:** `Surface`, so a field stands out from the page background; its resting edge is `Outline`, the same as outlined buttons
- **Focus State:** Green border (`#1B7E3C`), error red for validation
- **Helper Text:** `Body Small`, `Outline` color
- **Placeholder:** Gray (70% opacity)
- **Label:** Above input, `Title Small` weight

### Session Room Groups
Approved 2026-12-20. The queue, grading, and participants each sit in their own card under the fixed microphone control. The next queue step fills the first line; the other queue actions share two even columns, or one column at large text. Lock and Mute all are outlined. A raised hand shows beside the name.

### Titles, Dialogs, and Row Badges
From the v3 sample; applied once in the theme and `HalaqatyBadge`.
- **Page and dialog titles:** green (`Primary`) in light mode, `On Surface` in dark mode, aligned to the start. The bar keeps the page background while scrolling.
- **Dialog corner radius:** 24px
- **Row badge:** 40px square, 12px radius, `Soft Fill`, with `#0F5627` content in light mode (7.46:1) and `#75CE8D` in dark mode (5.57:1)

### Navigation
- **Bottom Navigation Bar** — Up to 5 items (Mobile)
- **Side Navigation** — Desktop view
- **Tab Bar** — For category switching (e.g., "Waiting", "Reciting", "Completed")

---

## ♿ Accessibility Standards (WCAG 2.1 AA)

### Color Contrast
- **Minimum:** 4.5:1 for normal text (14px+)
- **Minimum:** 3:1 for large text (18px+ or 14px bold+)
- **Minimum:** 3:1 for graphics and UI components

### Touch Targets
- **Minimum:** 48x48dp (Material Design standard)
- **Recommended:** 56x56dp (easier for children)
- **Spacing:** At least 8px between interactive elements

### Text & Readability
- **Minimum Font Size:** 12px (body text)
- **Recommended Font Size:** 14px (optimal for all ages)
- **Line Height:** 1.5 minimum (better for Arabic diacritics)
- **Letter Spacing:** 0.15px minimum for clarity

### RTL Support
- All layouts must work in RTL and LTR
- Directional icons must flip (e.g., back arrow)
- RTL mirrors all horizontal layouts automatically in Flutter
- Test with `Localizations.localeOf(context).languageCode == 'ar'`

### Screen Reader (Semantic)
- All interactive elements must have labels: `Semantics(label: "Add student")`
- Form inputs must have labels (not just placeholders)
- Announce dynamic changes properly

### Motion
- No auto-playing videos
- Animations duration: 200–400ms (respectful pace)
- Exception: the logo drawing on opening and loading takes 1.35s, once, and never delays anyone ([logo motion](logo-motion-study.md))
- Never use strobing or flashing (risk of seizures)

---

## ✨ Animation Guidelines

### Principles
- **Purposeful** — Every animation explains or clarifies interaction
- **Respectful** — No excessive motion; honors Islamic sensibilities
- **Performant** — 60fps minimum; no jank on mid-range devices
- **Consistent** — Same type of animation for similar interactions

### Animation Durations
| Type | Duration | Use Case |
|------|----------|----------|
| **Micro** | 100ms | Button press, checkbox toggle |
| **Short** | 200–300ms | Fade in/out, small transitions |
| **Medium** | 400–500ms | Screen transitions, navigation |
| **Long** | 800ms–1s | Hero animations, loading states |

### Animation Types
1. **Fade In/Out** — Content appearing/disappearing
2. **Slide** — Modal entry/exit, card transitions
3. **Scale** — Button presses, expand/collapse
4. **Rotate** — Loading spinner, icon state change
5. **Hero** — Shared element transition between screens

---

## 🌙 Dark Mode

### Neutral charcoal palette

Use the dark-mode roles above: charcoal surfaces, near-white text, and green for actions and selected states. Keep gold to small accents. Run the RTL and LTR screenshot matrix whenever these tokens change.

---

## 📱 Responsive Breakpoints

### Mobile-First Approach
1. **Design for 320px first** (smallest phones)
2. **Scale up** to 600px (tablet)
3. **Optimize** for 1024px+ (web, desktop)

---

## 🔧 Implementation Rules

### All New Components Must:
- [ ] Pass WCAG contrast check
- [ ] Have minimum 48dp touch target
- [ ] Support RTL (test with Arabic locale)
- [ ] Work on all 3 breakpoints
- [ ] Include semantic labels for screen readers
- [ ] Animate smoothly (no jank) at 60fps

---

## 📚 References

### Material Design 3
- [Material 3 Spec](https://m3.material.io/)
- [Flutter Material Widgets](https://flutter.dev/docs/development/ui/widgets/material)

### Accessibility
- [WCAG 2.1 Guidelines](https://www.w3.org/WAI/WCAG21/quickref/)
- [Flutter Accessibility](https://flutter.dev/docs/development/accessibility-and-localization/accessibility)

