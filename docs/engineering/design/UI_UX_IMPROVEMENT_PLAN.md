# Halaqaty UI/UX Improvement Plan

**Status:** In progress · **Updated:** 2026-12-05

This plan guides a staged review of the existing Flutter app for students, teachers, and supervisors learning and teaching Quran. The Go backend and existing authorization and contracts remain authoritative. It is a planning document and creates no feature specification. Do not edit Spec-Kit artifacts as part of this work. If a proposed improvement needs new behavior, data, permissions, or a contract change, record the dependency and defer it for a separately authorized decision.

The previous 25% figure described sampled evidence, not an assessment that the product is 25% complete or of its overall quality. Establish a fresh, traceable baseline before assigning priorities or progress figures.

## Current progress

- The [v3 screen preview](screen-samples-a-v3.html) presents ten Arabic and English screen views covering Home, Circles, Chats, Profile, live sessions, the recitation queue, and media in light and dark themes. It shows the selected Andalusian courtyard direction beside the Arabic name. Static logo assets have since been generated and implemented; the preview and earlier screenshots remain historical visual references. The [v2 preview](screen-samples-a-v2.html) remains available.
- Karim accepted the v3 dark direction as excellent: neutral charcoal surfaces, near-white text, and restrained green selected states, with the latest minor green accents on queue positions, the live participant initial, and media attachment icons. The Flutter charcoal theme has since been implemented and checked with focused tests; rendered parity and system verification remain pending.
- Independent UX and Flutter reviews informed focused improvements to chat and shared accessible color foregrounds, invitation retry, calendar error recovery, the notification stale-data banner, and preferences load-error and retry handling. On 2026-12-05, the Flutter unit/widget suite passed 841 tests and Flutter analyze passed.
- The preview does not establish visual parity across the app. Representative device, RTL and large-text checks, full integration, and the broader evidence-backed UX audit remain outstanding. Circle invitation names await a backend authorization and data-availability decision; no new name disclosure is assumed.
- Startup logo animation is implemented with focused tests; native handoff, iOS and reduced-motion device checks remain unverified. The preliminary logo similarity screen remains pending before finalizing the asset and release.

## Working references

Use [DESIGN.md](DESIGN.md) for canonical Material 3 tokens, [UI_UX_GOVERNANCE.md](UI_UX_GOVERNANCE.md) for the approved Calm Contemporary direction and review rules, [FUTURE_UI_FOLLOW_UPS.md](FUTURE_UI_FOLLOW_UPS.md) for existing dependencies, and [JOURNEY.md](../../management/product/JOURNEY.md) for intended flows. Check current implementation and contracts before claiming a flow exists; the journey includes planned behavior. Preserve the approved ivory/light palette. Align the Flutter dark theme and design sources with the accepted v3 neutral-charcoal direction and its latest restrained green accents; use the preview as the visual reference, then verify actual component and surface pairings.

## 1. Selected logo direction

- Karim selected **The Andalusian courtyard**: the pointed interwoven arch and oval circle shown in the [selected concept image](C:/Users/karim.fadel/.codex/generated_images/01a24140-b115-7312-ab18-46f2afc86c75/exec-4d0a7737-2f30-4de6-bd69-a77a4012a53b.png). This image is a brainstorming reference, not a production asset. Assess this selected mark against the current assets at realistic sizes, including app-icon treatment and light and dark contexts; the earlier four-lobed concept is not the selected mark.
- Prepare production-ready versions of the selected mark and replace the old brand marks in sign-in, registration, the home header, and relevant branded empty and loading states. Inventory all shared `HalaqatyLogo` usages, including welcome and Flutter splash, and its `assets/brand/logo.svg` and `assets/brand/logo_monochrome.svg` assets; validate appropriate color, monochrome, sizing, and legibility in both themes. Update the v3 preview to use the production-ready treatment when available; its present concept is an image only.
- Assess app icon and native Android/iOS splash branding, including the generated assets and `mobile/tool/generate_brand_assets.py`, and update them where the selected branding applies. Keep startup animation as the final implementation phase. Audit each icon’s meaning and context before changing generic controls; do not substitute the logo for functional icons without a clear semantic reason.
- Treat existing screenshots as historical baseline evidence, not as updated implementation evidence. Recapture affected screens, branded states, app icon, and startup handoff after implementation on available devices and record any checks not run. The preliminary similarity screen remains the last check before finalizing the asset and its release.

## 2. Baseline implemented journeys

- Inventory actual screens, entry and exit points, primary actions, and role-specific paths for student, teacher, and supervisor. Start with sign-in, home, circles/invitations, sessions and queue, chat, notifications, and profile as implemented. Link each finding to code or current device evidence and distinguish unavailable, planned, and implemented behavior.
- For each affected screen record loading, empty, error, success, and offline/degraded states, including recovery and what remains usable. Record missing or unverified states rather than assuming they work.
- Capture representative device evidence in Arabic RTL and English LTR, light and dark, small screens and large text. Check contrast (at least 4.5:1 for normal text and 3:1 for meaningful controls), meaningful semantics and announcements, directional behavior, Quranic text and diacritics, reduced motion, minimum 48dp targets, and offline recovery. Exercise TalkBack and VoiceOver when available, recording each check as pass, fail, or not run with its reason. Note environment, role, screen, state, and date; avoid real personal data in captures.
- Deliver a prioritized evidence-backed gap list with impact, affected roles, dependencies, and proposed batch. Include the unresolved queue reliability issue in the review and track its evidence and dependencies without assuming it is resolved or expanding scope without a decision. Do not use a sample as a product-wide score.

## 3. Small improvement batches

Continue the baseline and remaining work in independently reviewable batches within existing behavior and approved tokens. The completed focused fixes above provide initial evidence; they do not replace the broader audit.

1. **Colors and chat pin:** audit inconsistent color-role use and contrast against approved palettes; inspect the existing chat pin interaction and affordance, then propose the smallest supported corrections. Deliver affected screens, token mapping, before/after evidence, and checks.
2. **Invitation retry and home recovery:** trace current error, retry, and recovery paths, including offline/degraded states and role permissions. Propose accessible, localized recovery within existing APIs and behavior. Deliver state transitions and evidence that retries do not create unintended duplicate actions.
3. **Invitation names — investigation only:** trace which authorized name data is already available to each role, its source, and privacy/authorization constraints. Deliver a data and permissions map and options; do not invent names or expand API responses, contracts, or security scope. Defer any such change for separate approval and the applicable project process.

## 4. Dark-mode review and implementation plan

- Use the accepted v3 direction as the visual reference: neutral charcoal surfaces, near-white text, and restrained green selected states and the latest badge and attachment accents. The earlier green-gray candidate (canvas `#242A28`, surface `#2B332F`, grouped surface `#303B35`) is superseded and was not approved. Preview colors are not yet implemented Flutter tokens.
- Audit all Flutter `ColorScheme` roles, including roles left at framework defaults, component theme overrides and elevation/surface tint, and system bar and theme behavior for both platforms. Resolve dark-theme inconsistencies without changing light-mode appearance.
- Build a role-based contrast matrix for text, muted text, controls, outlines, error, sage/gold accents and their actual surface pairings, including disabled and interactive states. Measure normal text at 4.5:1 and meaningful controls and large text at 3:1, and document exceptions and decisions. Inspect Quranic text and diacritics, focus and selection visibility, elevation, borders, and state distinctions in rendered screens.
- Align the accepted direction by updating [DESIGN.md](DESIGN.md), [UI_UX_GOVERNANCE.md](UI_UX_GOVERNANCE.md) if its approved direction or rules need revision, the Flutter dark theme and affected components, and the v3 preview together. Keep light-mode tokens and appearance unchanged; verify this with before/after evidence. Do not claim Flutter alignment is complete until the work and checks are complete.
- Capture and compare Arabic RTL and English LTR on representative devices, including small screens and large text, for both themes and relevant states. Record contrast measurements, environment, screenshots, results and unavailable device or accessibility checks. Address any regressions before considering the batch complete.

## 5. Design and verification for each approved batch

- Consult UI UX Pro Max using targeted Flutter, accessibility, RTL, and relevant component queries. Apply suggestions only where consistent with project design, governance, actual data, and approved behavior; record useful findings and rejected conflicts.
- Prepare a short UX brief covering role, entry/exit, primary action, all five states, recovery, copy, semantics, directionality, and supported sizes; map visual changes to existing tokens and components.
- Verify affected widget behavior and semantics, Flutter analyze and Dart formatting; run affected integration journeys and capture structural/visual evidence in RTL/LTR and light/dark as relevant. For structural changes, update widget, integration, and visual tests together. Include large text, 48dp targets, contrast, and offline/retry checks where affected. Run only one emulator/integration process at a time.
- Before any Flutter commit, run the repository-required fresh Flutter test, full integration, analyze, and format gates; report an unavailable SDK, device, backend, or skipped gate as a blocker rather than a pass. Apply other repository gates when their changed artifacts require them. Record commands, results, device/environment, screenshots, outstanding issues, and review outcome for the batch.

## 6. Final execution phase: startup logo animation

Plan and implement the startup logo animation as the final implementation phase. Coordinate the native Android and iOS startup screens and their handoff to Flutter so the experience remains visually coherent without delaying app startup or blocking access to the app. Preserve the current auth-gated splash semantics in `mobile/lib/app/router.dart`: transition immediately when auth resolves, with no fixed delay, and handle quick and slow initialization and interruption. Provide a static fallback and honor reduced-motion settings. Validate startup performance, widget behavior, and the native-to-Flutter handoff on Android and iOS devices or emulators, including reduced motion and the static fallback; record unavailable checks as not run.

As the final check, run a documented preliminary similarity screen using reverse-image search and public websites, plus WIPO and relevant trademark registers for **Egypt and Saudi Arabia**. Record queries, date, jurisdictions, comparable marks, and limitations, and address findings before finalizing the asset and its release. This preliminary screen does not establish uniqueness, ownership, or legal clearance; obtain any needed professional trademark advice separately.

## Deliverables and decisions

1. Selected courtyard logo assessment and usable asset, with the preliminary search record for Egypt and Saudi Arabia completed as the final check.
2. Current role-journey inventory, five-state matrix, accessibility and device evidence, and prioritized gap list.
3. A reviewed brief and verification record for each approved small batch, including the unresolved queue reliability issue and its dependencies.
4. A dark-mode comparison, selected token decision, role-based contrast matrix, updated design sources and preview, and RTL/LTR device evidence; light-mode regression evidence remains required.
5. Invitation-name data/authorization investigation with deferred dependencies and decision needed.
6. Final-phase startup animation design and verification record, followed by the logo similarity screen as the last check.

This document records both progress and remaining work; static selected-logo assets are implemented, while device verification and the final similarity screen remain pending. Substantive new API or security scope requires a separate decision and the applicable project gates.

## 7. Evidence update — 2026-12-05

This dated update supersedes earlier status statements where they conflict. The plan was already untracked and contained uncommitted work at the start of this session; its existing material and historical screenshots are retained.

- **Dark theme:** The approved v3 direction is now reflected in an implemented charcoal theme. The focused dark-theme run passed 45 theme tests. A navigation-label contrast regression was measured at 1.10:1 before correction and 13.56:1 after correction. These results do not establish rendered parity, all component contrast, or system-bar behavior; representative device and system verification remain open.
- **Light foregrounds:** Light foreground values `#062B14` and `#3F2E1B` were already modified in the working tree before this session, relative to HEAD. This is a deviation from the plan's unchanged-light-appearance goal. Their rendered impact and before/after light-mode comparison have not been verified; do not describe light appearance as unchanged.
- **Brand:** Static logo assets have been generated. Startup animation, device checks, and the final preliminary trademark/similarity screen remain pending; generated assets alone do not establish suitability or clearance. Earlier screenshots remain historical evidence.
- **Home and notifications:** The initial home failure no longer presents a false empty state; notification failures have a generic error state. The focused checks passed 15 tests. Device, offline and accessibility behavior remain to be verified.
- **Invitations and circles:** Invitation responses provide IDs. Circle details are member-only; existing search is by name, not ID, and available lists depend on role. Names therefore remain deferred pending a supported data and authorization decision; the current evidence does not establish that every recipient can resolve each name.
- **Queue reliability:** Code inspection indicates that when a queue snapshot fails while the room remains connected, there is no retry for that failure, and manager actions may rely on stale queue state. Existing version-gap tests do not establish reconnect recovery. Follow-up is needed to reproduce the condition, assess impact and agree the appropriate scope.
- **Roles and states:** Current source evidence identifies role-limited invitation and circle data, home initial-load failure handling, notification error handling, and the queue snapshot failure path above. This is a partial inventory, not a complete five-state or role-journey audit. Representative device, RTL/LTR, large-text, screen-reader and other accessibility checks remain unknown or not run until recorded with their environment and results.

## 8. Verification update — 2026-12-05

- **Android visual journey:** On emulator-5554, the Flutter drive `ux_visual_journey` run passed 3 tests and produced 32 screenshots in `artifacts/ui-ux-recovery-20261205`, covering RTL/LTR and light/dark. These screenshots precede the final Home green icon correction and final splash changes, so they do not verify those changes.
- **Home icons:** The focused test for green icons and initials passed; their measured contrast is 6.55:1.
- **Startup:** The startup animation implementation phase is complete, and its focused tests passed 2/2. It provides a static reduced-motion indicator and adds no auth delay. Native handoff, iOS, and reduced-motion behavior on a device remain unverified.
- **Independent review:** Review findings concerning navigation-label contrast and generic notification failure were addressed. The full suite and final trademark/similarity screening remain pending.

- **Additional checks:** Flutter analyze passed, and Dart formatting reported 218 files checked with 0 changed. A full suite rerun remains pending.

## 9. Full-suite verification — 2026-12-05

- The fresh Flutter unit/widget suite passed **847 tests**; the log is `artifacts/ui-ux-flutter-tests-verified-20261205.log`. Flutter analyze reported no issues, and formatting was rechecked.
- An earlier suite run exposed stale dark-theme assertions, which were corrected, followed by a realtime test fixed-delay race. Its focused checks passed 7/7 before and after the bounded-wait correction. An independent static reviewer rechecked the fixes.
- A current Android visual rerun is underway. If successful, its screenshots supersede the earlier visual capture for the flows it covers. Full integration, native device handoff, and final trademark/similarity screening are not established by these results.

## 10. Final Android visual recapture — 2026-12-05

The final Flutter drive run on Android emulator-5554 passed 3 tests and recaptured 32 synthetic screenshots in `artifacts/ui-ux-recovery-20261205` after the Home icon fix. The coordinator inspected RTL dark Home and confirmed the green icons and initials. This supersedes the earlier capture and the section 8 statement that the screenshots preceded the Home fix. The visual suite does not verify native splash or a live backend. The affected notification integration run is in progress, and the final trademark/similarity check remains pending.

## 11. Notification integration — 2026-12-05

On Android emulator-5554, `notification_history_flow_test.dart` passed 2/2 using test repository fixtures; see `artifacts/ui-ux-notification-integration-20261205.log`. This does not verify a real backend. The full original integration gate remains unrun, and the final similarity/trademark screening is pending.

## 12. Final preliminary similarity and trademark screening — 2026-12-05

This preliminary screen is **incomplete and is not clearance**. It does not establish uniqueness or the absence of conflicts.

Queries included the image search `islamic mosque arch circle green gold logo education`; `islamic arch circle logo mosque green gold islamic education brand`; `Halaqaty حلقاتي تطبيق تحفيظ مصر السعودية`; `halaqaty quran learning app logo`; and searches for Egypt, SAIP and WIPO trademark registries.

- [PISchools](https://www.pischools.ca/about) provides a public visual example using a green dome, gold outline and book. These are shared motifs; this observation makes no claim of confusing similarity.
- [Halaqaty](https://halaqaty.com/about-us) describes Quran circle management under the same English name **Halaqaty** and Arabic name **حلقاتي**. Ownership, registration, jurisdiction and any relationship are unknown. Review this finding before release; it is not a legal conclusion.
- [WIPO's Global Brand Database FAQ](https://www.wipo.int/en/web/global-brand-database/faqs_branddb) describes reverse-image search. The [database](https://branddb.wipo.int/en/) presented an anti-bot challenge to the web tool, so an uploaded-image similarity search was **not run**.
- [SAIP's trademark service](https://saip.gov.sa/en/services/trademarks/trademark1) identifies the Saudi registry, but the portal was inaccessible to the web tool; an actual register search was **not run**.
- [WIPO's Egypt country profile](https://www.wipo.int/en/web/country-profiles/EG) provides national collection links. An ITDA landing page and gazette were found, but no direct Egyptian register query was performed.

Before finalizing, an authorized operator must conduct actual reverse-image and national mark, name and class searches, followed by legal review.

## Additional verification and open work — 2026-12-05

- The dark FilledButton focus border contrast was corrected from 1.00:1 to 8.51:1, with a focused regression check.
- An earlier off-device 200% text capture produced six PNGs and four failures involving obsolete discovery and notice sentinels; see `artifacts/ui-ux-large-text-current-20261205.log`. Those four older harness failures remain open. Home descriptions and names and joined/public circle names now wrap; 200% text tests cover containment and reachable actions, with 69 focused tests passed. The Android screenshot matrix predates these latest changes.
- The full Flutter pre-commit integration gate remains blocked because backend health is unavailable and the required isolated fixtures are not established.

- At 320dp and 200% text, Home quick-action labels had a layout issue that was fixed; 51 focused widget tests passed. Fresh off-device captures in `artifacts/ui-ux-home-actions-fixed-20261205` show fully readable labels in Arabic/light and English/dark, using a tall viewport and a calendar error fixture. The four older harness sentinel failures remain open, and full integration remains blocked.
- Fresh current-tree verification passed 853 Flutter unit/widget tests (`artifacts/ui-ux-suite-current-20261205.log`); `flutter analyze --no-pub` and `dart format --output=none --set-exit-if-changed` were clean. An independent responsive review found no concrete regression. Full integration was not run because backend health and isolated fixtures were unavailable. The four older off-device wave5 harness failures remain open, as do device, language and large-text coverage limitations.
- On 2026-12-05, a focused Android `circle_join_flow_test` attempt on emulator-5554 stalled during device discovery when ADB `getprop` did not return. The attempt was stopped with no result; it did not pass. The full Flutter unit/widget suite passed 853 tests, while full real-stack integration remains unavailable.
## 13. Final plan task: choose and screen a different project name

The preliminary screen identified an existing Quran-circle management service using Halaqaty / حلقاتي. Choose a different project name with Karim, then screen the proposed English and Arabic names and relevant marks before finalizing. The screening must include the outstanding reverse-image and national mark, name and class searches and legal review described above; the existing finding is not itself a legal conclusion.

After Karim chooses a name, inventory and plan the implications for the GitHub repository and its links, the local workspace folder and tooling paths, mobile app display names and identifiers, backend and integration identifiers, and all documentation and references. Distinguish user-visible branding from identifiers whose changes can affect installations, integrations, releases or stored data. Prepare a staged, safe rename and migration plan with dependencies, verification and rollback considerations for review before execution. Do not rename the repository, folder, identifiers or documentation as part of this task.
