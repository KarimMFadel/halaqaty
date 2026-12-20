# F-007 Progress — UX/UI approval brief

**Purpose.** T032 design brief. Karim approved integrating the agreed progress design into the v3 HTML preview, including four local tabs and a searchable Surah grid that becomes a list at large text. This brief is not a contract amendment. Use the [v3 preview](screen-samples-a-v3.html) as the visual reference in light and dark, Arabic and English. The [standalone progress preview](previews/f007-progress-screens-v2.html) retains the agreed progress study. The F-007 draft is a prior design fixture used only to identify corrections, not visual authority or device evidence. Governance and DESIGN.md govern. The feature-local progress contract is proposed and canonical OpenAPI remains authoritative until merged. No excuse-request screens are in this brief.

## Entry, flows and boundaries

Keep the four-tab app shell: Home, Circles, Chats, Profile. Place **My Progress / تقدمي** in both Home Quick actions and Profile, as the plan requires. Propose the Profile row directly below `profileIdentitySummary` and before Profile details. Student: Home or Profile → My Progress (one tap from the entry screen, two from another shell tab). From My Progress, choose Quran Map then a Surah for a two-tap map-to-detail path. Choose Recitations then a pass for a two-tap log-to-detail path. A grade notification may open the student's recitation directly. Staff enter through Circles → circle → Circle Progress → student → Surah. An eligible current teacher then opens the separate assessment action. A supervisor can review the detail but cannot assess. This deliberate deeper path preserves circle and student context for a consequential decision. Former staff: Profile → Former circles → Circle Progress → Student Progress → Surah or recitation. These are the same screens current staff use, read only and limited to records through the cutoff. They omit the support flag, assessment actions and the all-circles switch. Display cutoff and read-only status. Back returns to the previous scope and scroll position. At the root of student progress, Back returns to the Home or Profile entry. At the root of staff student progress, Back returns to Circle Progress. These are proposed paths, not claims about existing routes. No dead ends. The Home and Profile entries follow the plan. Circle Progress placement and routes require implementation verification.

| Screen | User, entry → primary action / exit | Content and exclusions |
|---|---|---|
| My Progress | Student, Home Quick actions or Profile → choose one of four sections. Back to entry | Shared all-circles/circle filter. Attendance: sessions and effective status, with completed practice separate. Quran Map: search and open a Surah. Choose Surah/Juz/Hizb/Rub'. Recitations: each completed pass opens detail. Statistics: week/month, period and counts. Former membership remains visible read-only. No other student's data. |
| Surah detail | Student or authorized staff, map → review coverage and passes. Back to map | Status, unique covered/uncovered Ayah ranges, recorded coverage, assessment history with teacher/date, paginated passes and stale reminder. Teacher assessment action only when server `can_assess`. No inferred mastery. |
| Recitation detail | Student, list or grade notification → read pass. Back to origin | Surah/range, type, original completion date, circle, grade and teacher note when present. Ungraded is not a zero. Staff review uses the scoped session/Surah data. Do not assume a staff single-record endpoint. |
| Circle Progress | Current or authorized former staff, circle → choose student. Back to circle | Circle-specific last-30-day attendance and practice rates with counts, last practice and current-staff support indicator. Ranked weak-grade insights and distinct student counts. Former window ends at cutoff and excludes withheld grades. No rankings of students or penalties. |
| Student Progress | Authorized staff, Circle Progress → review map and open Surah. Back to circle summary | Own-circle data for current teacher/supervisor. Only current teachers with eligible relationship may switch to cross-circle recitations/map. Other-circle attendance and private reasons never shared. A current teacher may assess a Surah in an unarchived circle. Supervisors cannot. Show assessment choice and confirmation in context. Record returned teacher/date. |
| Former circles | Former teacher/supervisor, Profile → open an authorized former circle. Back to Profile | List name and access cutoff. Open bounded, read-only circle and student views. No records after cutoff, other circles, private excuse or attendance-correction reasons. No support flag or current membership indicator. If either grade or note changed after departure, hide both and show **The grade or note was updated after your access ended. Both are hidden. / حُدّث التقييم أو الملاحظة بعد انتهاء صلاحية وصولك، لذا أُخفي كلاهما.** Denied access reveals no record. |

**Role and assessment rules**

- Students and eligible current teachers may see the combined map. Current supervisors see their own circle. Former staff see only their authorized circle through their cutoff. Students retain their own history and membership-period attendance after leaving.
- A teacher can approve memorization at 35% recorded coverage. Show both **35% recorded coverage** and **Memorized**. No grade or coverage threshold grants or removes mastery. Only show the server's `assessment_suggested` prompt to an eligible teacher when recorded coverage is 100% and the returned flag is true.
- A deferred assessment is recorded without changing the status. The latest non-deferred assessment determines overall status and the latest non-deferred assessment in a circle determines that circle's status. Keep all assessments in history. Needs revision remains until reassessment.
- A 30-day reminder does not change memorized status. Explain it using `last_revision.at` and `last_revision.source`, including the assessment fallback, without inventing a recitation date. A completed test counts in coverage and volume but does not set status.

**Rates and support**

- Attendance numerator is Present, Late and Excused with a completed recitation. The denominator adds Absent and excludes Excused without recitation and ineligible sessions. Practice is attended sessions with a completed recitation divided by attended sessions.
- Show each numerator and denominator. A zero denominator is **Not available / غير متاح**. An Absent session with a recitation remains absent and its pass remains in history. Show the selected period and date range. Student weeks start Saturday and use the student's stored timezone.
- The support flag appears to current staff at seven qualifying attended-without-recitation sessions. Excused without recitation pauses the count. Absent or any completed recitation resets it. Cancelled sessions are ignored. Do not describe these as seven consecutive sessions.

The normal Statistics layout aims to fit without scrolling at standard text size. A **Last week / This month** switch sets the dates for both rates and the attendance breakdown, and the dates are printed under it. Recited-Ayah volume always shows both last week and this month, including repeated passes. The preview uses last week because weeks start on Saturday and its sample day, 19 December 2026, is a Saturday. Use a separate zero-eligible example to demonstrate **Not available / غير متاح**. Preserve true zero values when a valid denominator exists. Allow natural scrolling at larger text sizes or when content requires it.

## Five-state matrix

All errors distinguish retryable failure from access loss: retry preserves filters and scroll. 403/404 offers Back without exposing data. Offline means no implied cache exists: if an authorized cached snapshot is actually available, label it dated and read-only. Otherwise show connection message and Retry. Never fabricate offline data or queue assessment. Loading uses a content-shaped skeleton or branded progress (>300 ms), not a blank screen.

| Screen | Loading | Empty | Error / recovery | Success | Offline / degraded |
|---|---|---|---|---|---|
| My Progress (all four sections) | Skeleton per active section | Attendance/recitations: explain records appear after sessions. Statistics: Not available, not 0%. Map: all 114 not-started Surahs, search no-match has clear search | Retry active section. Retain circle/period/search. Fatal access → Back | Show filtered records. Lists load more on scroll and show Retry if a page fails. Map always complete | Dated authorized snapshot if present. Otherwise Retry. Disable refresh-dependent actions |
| Surah detail | Skeleton ranges/history | Show zero recorded coverage and no assessments/passes. Remain able to return | Retry detail or failed page. Preserve scope | Ranges, status and separate coverage, reminder and history visible | Dated read-only snapshot if present. Assessment unavailable |
| Recitation detail | Skeleton | Missing optional grade/note explicitly “Not graded” / “No note”. Absent record is not empty history | Retry. Unavailable/denied → Back | Pass details and present grade/note remain visible | Dated read-only snapshot if present. Otherwise Retry |
| Circle Progress | Skeleton student rows | No eligible students or insights: explain and return to circle | Retry summary/insights independently. Denied → Back | Last-30-day rates and counts. Eligible supportive flag explained | Dated authorized snapshot if present, otherwise Retry. No mutation |
| Student Progress | Skeleton scoped sections | No passes/assessments: show not-started map and zero coverage. No invented assessment | Retry affected section. Assessment error retains selection and offers retry. Stale/conflict refreshes before new decision. Denied → Back | Assessment result persists in context with outcome, teacher/date and unchanged coverage. Announce update | Dated authorized read-only snapshot if present. Disable assessment and explain reconnect |
| Former circles | Skeleton rows | Explain no accessible former circles and offer Back | Retry. Denied/expired → Back | Names and cutoff. Open only bounded read-only views | Dated authorized snapshot only if access is still safely established. Otherwise Retry. Never infer authorization offline |

## Layout, components and accessibility

Follow v3 in both modes and languages. Keep its four-item shell, compact top bar with the prepared `logo.svg` / `logo_dark.svg` beside the name, 48dp icon controls, rounded cards and rows, green primary actions and quiet secondary actions. The light canvas/card/ink/primary values are `#F8F6F0` / `#FFFFFF` / `#1C1C1E` / `#1B7E3C`. The dark equivalents are `#191B1E` / `#25282C` / `#F4F5F6` / `#75CE8D`. Light navigation selection uses gold and dark selection uses a green pill. Light tabs use a green underline and dark selected tabs use a green pill. Retain Cairo-led Arabic and mirrored English layout. Use shared components and theme roles in implementation, with no hard-coded screen colors. Preserve 48dp controls and visible focus.

**Implementation signoff.** v3 uses 15px cards and quick rows while DESIGN.md specifies 12dp cards. These also have no matching theme value yet: the soft green fill `#E3EFE6` (the theme surface variant is `#F5F5F5`), the dark pill tabs, the scrollbar, and the 12px division buttons. Progress inputs and action buttons use 8px, as the theme does. Do not silently introduce one-off values. Reconcile these visual differences with the design system and obtain the required token or component approval before implementing them. The prepared logo's similarity screening remains a separate release check. The v3 fixture is not proof of rendered Flutter or accessibility behavior.

Karim accepted four local tabs inside My Progress. They do not add shell tabs. Avoid four squeezed fixed labels: use a scrollable labelled tab row with v3 light underline or dark pill and selected semantics, preserving the active section on return. A single shared circle filter sits above section content. Avoid repeating summary cards across tabs. Karim accepted a **searchable lazily built 114-item Surah grid** with readable name, number, status text/icon and coverage. At large text it becomes a single-column list. Use one column at narrow widths when needed for legibility. Search Arabic name, transliteration and number locally against returned map. Juz/Hizb/Rub' are **single-column** lazy rows with number, available Juz name and coverage. Keep 240 Rub' rows usable without nested vertical scrolling. Keep the compact merged logo, back control and title, four primary progress tabs, and bottom navigation outside the single vertical content area on both student and staff progress screens. Remove duplicate subtitle text. The four tabs remain visible in every state and while scrolling all 114 Surahs or any of the 240 quarters. Do not nest vertical scroll areas. At large text, secondary map controls yield space through wrapping or scrolling within the content area. Keep search, tabs and focus usable without clipping. Allow the content area to scroll naturally at 200% text. Do not imply division rows offer drill-down until a destination is specified. At 600dp+ use bounded readable content width and additional grid columns only where text remains legible.

Every interactive target is at least 48×48dp. Provide visible focus, semantic label, role, selected state and progress value. Status needs text/icon as well as color. Announce loading completion, errors and assessment result without repeated announcements. Normal text contrast ≥4.5:1, large text and meaningful controls ≥3:1 in both schemes. Support 200% text without clipping, overlap or forced truncation. Allow wraps and vertical scrolling. RTL-first: mirror directional icons, reading order, tab traversal and progress direction in LTR. Isolate mixed-script numerals/ranges so Ayah order remains intelligible. Reduce motion when requested. Verify Arabic RTL and English LTR, light/dark, compact phone and tablet, keyboard/screen reader, 200% text and all five states with current rendered device evidence.

## Rules the preview settled

- Every sample number comes from one set of sessions, recitations and assessments, using the rules in `data-model.md`. Flutter must read these values from the API and not recalculate them.
- In Arabic, separate a label from a number with a comma, never a middle dot. The dot looks like the Arabic zero, so `· ٢٠٪` reads as 200%.
- Round coverage to a whole percent. Only complete coverage reads 100%, and only zero coverage reads 0%.
- Keep the same control focused after a filter, tab or division change. On Back, restore the tile, filter, search, division and scroll position.
- The teacher opens a Surah from the map to assess it. Any Surah can be assessed, including one at 0%. The decision needs a confirmation, and a deferred decision leaves the status unchanged.
- The whole recitation or student row opens its detail. Rows do not carry a second button.
- A search with no match offers **Clear search / مسح البحث**.
- Circles has one progress entry, named with its circle and shown to current staff only. In Flutter it belongs in circle detail, as the plan says. The v3 preview has no circle detail screen, so the entry sits in the Circles list.
- All six screens use the compact fixed header with Back and the title. They never scroll away.
- The circle filter lists every circle in the student's history, and marks the ones they left.
- An older session with no attendance record reads **Not recorded / غير مسجل** and stays out of both rates.
- Show the Arabic Juz name from the API in both languages. The names in the preview are samples.
- The three assessment choices have equal visual weight.
- The teacher/supervisor and screen-state controls sit outside the phone. They are preview tools, not app features.
- **Switching tabs** starts the new tab at the top. The circle filter, search, division and period are kept. Tabs change by tap and do not swipe, because the Arabic and English swipe directions differ.
- **Paging:** histories load the next page when the student nears the end of the list. If a page fails, keep the loaded rows and show Retry under them. This replaces any separate Load more button. The preview demonstrates this only for the map, since its other lists are short.
- **Large text:** the map becomes one column when the text scale is 1.5 or more, the same threshold Home uses.
- **Bottom navigation labels** grow less than body text, so all four stay visible. In the preview they stop at 16px.
- **Smallest screen:** Statistics fits without scrolling from 360×740 at normal text size. Shorter screens scroll.
- **Test recitations** count in coverage but not in status, so a Surah can read Not started with coverage above 0%.
- Hizb and Rub' coverage in the preview is approximate, because the page holds exact boundaries only for Surahs and Juz.

## Copy and status vocabulary

| Context | Arabic | English |
|---|---|---|
| Four tabs | الحضور · الخريطة · التلاوات · الإحصائيات | Attendance · Quran Map · Recitations · Statistics |
| Existing grades | ممتاز · جيد · مقبول · يحتاج مراجعة · إعادة | Excellent · Good · Acceptable · Needs review · Repeat |
| Existing attendance | حاضر · متأخر · غائب · بعذر | Present · Late · Absent · Excused |
| Proposed map statuses | محفوظة · قيد المراجعة · تحتاج مراجعة · قيد الحفظ · لم تبدأ | Memorized · In revision · Needs recap · In progress · Not started |
| Recovery and state | إعادة المحاولة · غير متاح · للقراءة فقط | Retry · Not available · Read only |
| Assessment | تغطية مسجلة · تقييم الحفظ · تأجيل القرار | Recorded coverage · Memorization assessment · Defer decision |
| Support example | حضر الطالب سبع جلسات مؤهلة دون تلاوة مكتملة. قد يحتاج إلى دعم. | The student attended seven qualifying sessions without a completed recitation. They may benefit from support. |
| Reminder example | مضى ٣٠ يومًا على آخر مراجعة مسجلة. | It has been 30 days since the last recorded review. |

Label a grade of “Needs review” separately from a teacher's memorization decision. Explain the reminder using the returned source and date. Review Arabic phrasing and plurals with a native speaker before release.

## Changes from draft v1 and why

- Add discoverable Profile/circle entries, navigation/back paths and former-circle access: the static draft has no route or cutoff context.
- Replace the map's sample cards with searchable, lazy 114-Surah grid and single-column division coverage. Retain all five named statuses. Add Surah and recitation detail, filters and empty/paging states to make the fixture actionable.
- Replace the draft's “7 consecutive sessions” explanation with the precise pause/reset wording. Add count denominators and reconcile fixture totals before showing sample statistics. The sample can support 17/19 if one Excused session includes a recitation and the other does not, but the draft does not disclose that split.
- Show 35% coverage with an independently approved status and teacher/date. Make assessment possible below 100%, optional at 100%, and available only to an authorized current teacher. Add visible success, recovery and offline treatment.
- Apply v3 in both modes and specify large text, RTL/LTR, semantics and dark/light verification. Preview is illustrative and is not proof of device behavior or accessibility.

## Approval and implementation decisions (2026-12-19)

Karim approved this design as final. It was then checked against `data-model.md` and the feature contract: all six screens, five states, both languages, both modes, normal and large text, teacher and supervisor. No rule conflict was found.

These decisions settle the open implementation points above:

- **Sizes:** cards use the existing theme's 12dp radius from `DESIGN.md`, not the preview's 15px. Buttons and inputs stay at 8dp.
- **Colors:** use existing theme roles. The soft green fill `#E3EFE6` is the only new light value; add it once to the theme and `DESIGN.md`, never in a screen.
- **Offline:** the app keeps no progress cache, so these screens show the connection message and Retry. The dated snapshot banner is not built.
- **Map divisions:** the Surah view comes first. Juz, Hizb and Rub’ appear when phase 6 delivers verified boundaries; until then the switch is not shown.
- **Statistics tab:** it is added with T043. It requests each period with `from_date` and `to_date`, and shows the server's numbers.
- **Excuse requests:** approved separately on 2026-12-20, below.

## Excuse screens: approval and implementation decisions (2026-12-20)

Karim approved [`previews/f007-excuse-screens-v2.html`](previews/f007-excuse-screens-v2.html) with the changes below. Where the preview and this section differ, this section applies. `previews/f007-excuse-screens.html` is the earlier draft.

**Calendar and attendance record**

- Tapping a session card opens the session: the live room when it is live, otherwise the circle page. Calendar cards open nothing today.
- The excuse is an exception. Its action, "اعتذار" / "Excuse", is small text on the date line at the trailing edge. It adds no row of its own and keeps a 48x48 target.
- After a request exists, its status chip replaces the action and opens the request.
- Do not offer the action where the student was Present or Late. An existing request still shows its chip.
- Only students see the action or the chip.
- A cancelled session is labelled cancelled, offers no excuse, and shows an existing request as closed.

**Excuse and review**

- The student sees the reason, when it was sent, each decision with its decider and time, and who can read the reason. They can edit while pending and explain again after a rejection.
- Staff filter by under review, accepted and not accepted. Requests that no longer apply sit under "Closed requests", without decision buttons.
- Accept and Do not accept have the same weight. After a decision, show its effect on attendance and "Change decision". Repeating the decision already in effect announces nothing new.
- A reason that contains only spaces or invisible characters is refused by the app and the server. Both count characters the same way, up to 500.
- When the reason was erased by account closure, show "السبب لم يعد متاحًا" / "The reason is no longer available".
- Late is always shown with its existing label. Notifications show their real date.
- Wording is "غير مقبول" / "Not accepted", never "مرفوض". No reason, name or decision appears in a notification.

The size, color, offline and digit decisions above also apply here.

## Remaining design and contract decisions

Karim approved combining the agreed progress design into the v3 HTML preview. The six screens now open inside it from Home, Profile and Circles, and Back returns to the entry point. The proposed Profile row and staff Circle Progress entry remain design guidance and are not claims about implemented Flutter routes.

The feature contract provides student single-recitation detail but no equivalent staff single-record endpoint. Staff can review data already available from an authorized scoped list. Division coverage does not expose localized English names or a drill-down target. Use the Juz number with the available Arabic name and show coverage without a drill-down. If staff deep links or English division names become necessary, resolve them through the normal contract and Spec-Kit workflow. No additional data is required for this proposal.

**Verification and scope.** This is a design review proposal grounded in the current repository sources, not a Flutter implementation or a claim of runtime, accessibility, network, authorization, or screenshot verification. HTML integration does not establish Flutter implementation or device behavior. Contract reconciliation, implementation and device checks remain outstanding.
