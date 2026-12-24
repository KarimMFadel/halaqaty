# Logo motion study

**Status:** Karim chose **number 2, the pen**, on 2026-12-24, with the "draw once, then
rest" improvement suggested by Codex, and approved the final sample the same day. Nothing is built in the app. F-019 must be amended
through Spec-Kit before any code.
**Date:** 2026-12-24, app read at commit `86b5750`.
**Target to build:** [logo-motion-final.html](logo-motion-final.html).
**Record of the comparison:** [logo-motion-samples.html](logo-motion-samples.html) and one
GIF per option in [previews/logo-motion](previews/logo-motion).

**In short:** when the app opens or a page loads, a pen draws the logo once, from right to
left. Then the logo stays complete, and its three gold points swell softly in turn until
the page is ready. Nobody ever waits for the drawing, so on a fast phone people may see
only part of it. Size is not a concern. It still has to be proved on real phones.

## 0. The final design

| Moment | What happens |
|---|---|
| Start | The pale logo is there: 28% strength in light, 32% in dark, 35% in the room's seat |
| Drawing, 1.35 s, once | One pen, one stroke at a time: the arch from right to left, the right side, the left side, then once around the ring, so the circle of the halaqa closes last. The pen glides between strokes; it never jumps. At 96dp or larger its tip is a small gold diamond |
| End of drawing | The gold points appear: right, top, left |
| Long wait | The green logo stays complete and still. One gold point at a time swells softly, 1.2 s each. Below 96dp the swell is stronger so it can be seen |
| A second load right after the first | If the pen had already started, the logo shows at once, complete, with its words, and does not draw again. This covers opening the app and then Home, and a circle and then its sessions. The limit is 2 seconds between the two |
| Ready | The page opens at once, even in the middle of the drawing. The new page may fade in over 0.2 s |
| "Remove animations" | The complete logo, still, with the same words |

Once it is shown, the logo never fades during a wait and never draws itself twice.

**From Codex** (an independent review by another AI tool; it gave the first study 76 of 100,
mainly because nothing was proved on phones): draw once and keep the logo,
the diamond pen tip, the faster 1.35 s, and the gold points as the only repeat.

**Changed after trying it:** Codex used a pale tint for the points, which on the light
theme looked like fading, so they now swell in their own gold, with no still gap between
them. English and large-text samples were added.

**Changed after five more reviews:**

| Reviewer (AI) | First score | Last score | Main problem found | Fix |
|---|---|---|---|---|
| Technical (Flutter) | 70% | 88% | The logo could draw twice in one wait | Second load starts complete |
| UI designer | 75% | 97% | The pen tip jumped between strokes; the pale logo was too faint | Continuous pen path; stronger pale logo |
| UX designer | 70% | 92.5% | A long wait had no end | New steps at 15 and 30 seconds |
| Project manager | 45% | 95% | No small steps, no owners or limits | Sections 0.1 and 0.2 |
| Team leader | 62.5% | 100% | The study contradicted itself | Text corrected |

The scores judge the design and this document, not a phone. The technical score is from
before its last three points were fixed; those were not scored again.

### 0.1 Delivery in small steps

| Step | What | Size | Why separate |
|---|---|---|---|
| 1 | The painter, and the shared loader used in 12 places. One general text, "Loading", which exists today | Small: about 2 source files | The most benefit for the least change |
| 2 | The opening screen with its 5 second message, and Android's launch screens | Medium: about 6 source files, and phone checks | A launch problem cannot hold back step 1 |
| 3 | Connecting to the live room, with its 5, 15 and 30 second steps | Medium | It adds a time limit the app does not have today |
| 4 | The 8 bare pages, the 5 page parts where 72dp fits, words for each page, and the long-wait steps for pages | Large: many screens and tests | Can stop at any point without looking unfinished |

### 0.2 Conditions before it can ship

The limits are proposals for the Spec-Kit plan.

| Condition | Steps | Passes when | Who |
|---|---|---|---|
| Rules amended | Before step 1 | F-019 changed through Spec-Kit (section 5), with the UX brief and UI spec that `UI_UX_GOVERNANCE.md` asks for, and the choice recorded in the MVP decision register | Agents draft, Karim approves |
| Right for a Quran circle | Before step 1 | A teacher Karim trusts has watched `logo-motion-final.html` and said yes. Best done before building | Karim |
| Light on the Galaxy J7 | Each step | Real 32-bit release build against today's app: at most 100 KB more to download, start no more than 0.1 s slower, no more late frames than with today's spinner | Flutter engineer |
| No jump at launch | Step 2 | Screen recordings on Android 9 and on 12 or later show no visible change of size or place, in light and dark. With "remove animations", only the strength of the colour changes | Flutter engineer |
| Accessible | Each step, for what it adds | Tests for "remove animations", one announcement per change of words, failures, the 0.3, 0.6, 5, 15 and 30 second steps, the 2 second rule for a second load, English, and 200% text, in all three test layers | Flutter engineer, checked by UX |
| Same as the sample | Each step | App pictures are compared side by side with the sample, and no visible difference is found | UI designer |

Karim's idea: the logo should look as if it is being drawn. Large when the app opens,
small wherever a page loads, instead of the plain spinning circle.

Nothing in the logo turns or leaves its place; in the final version only the gold points
swell. All samples use the exact shapes
and colours of `logo.svg` and `logo_dark.svg`.

## 1. What the logo means

Karim chose this mark, "The Andalusian courtyard", for its pointed interwoven arch and
its oval circle. It holds no writing and no religious text.

| Part | What it stands for | How sure |
|---|---|---|
| Interwoven arch | Inspired by the arches of Andalusia; [crossing arches appear in the Great Mosque of Cordoba](https://omeka.library.american.edu/s/infinite-geometries/page/polylobed-arches-of-the-maqsura-area-great-mosque-of-cordoba). It feels like an open door with deep roots | The style is documented. The braid is our own design |
| Ring at the bottom | The halaqa. The word means a circle, and also [students around a teacher](https://en.wikipedia.org/wiki/Halaqa) | Documented |
| Gold diamonds | Close in shape to the [dot a reed pen leaves in one press](https://www.metmuseum.org/learn/educators/curriculum-resources/art-of-the-islamic-world/unit-two/proportional-scripts), which calligraphers use to measure letters | The dot is documented. Linking it to our diamonds is our reading |
| Two ribbons woven together | Teacher and student holding on to each other | Our reading only |

Overall impression: calm, rooted, and gathered around the Quran. These are design
readings, not religious rulings. A teacher Karim trusts should look at the chosen one.

## 1.1 The seven options

Each starts from a very pale copy of the logo and draws once. After that the logo stays
complete; on a long wait it repeats softly and never goes below half strength. The final
version of number 2 no longer repeats the drawing; see section 0.

| No. | Name | What the eye sees | Simple meaning | Islamic basis | Weak side |
|---|---|---|---|---|---|
| 1 | Line, then colour | A thin line goes around each part, then colour fills it | Plan first, then do | Our reading only | Crowded when small |
| **2** | **The pen** | Thick pen strokes from right to left; the gold points come last, like the dots of letters | Knowledge is written, and the pen is its tool | Documented inspiration: the pen and its diamond dot in [Arabic calligraphy](https://pmc.ncbi.nlm.nih.gov/articles/PMC7255603) | The gold pen tip is shown only at the large size |
| 3 | Stone by stone | The ring, then the pillars, then the arch | Memorising is built step by step on the halaqa | Our reading; the arch is inspired by Andalusia | Appears more than it draws |
| 4 | Travelling light | A soft light goes around a pale logo | Light reaching everyone in the circle | Our reading. The [Verse of Light influenced artists](https://www.hbku.edu.qa/sites/default/files/2025-05/thedivinelight.pdf), but it must not be tied to a loading sign | Not drawing; looks faded |
| 5 | Rising water | Colour rises from the bottom | Knowledge fills the heart gently, like a courtyard fountain | Our reading. Some historians link the four water channels of the [Court of the Lions](https://en.wikipedia.org/wiki/Court_of_the_Lions) to Paradise; that says nothing about a rising fill | Looks like a download bar |
| 6 | The compass | Gold guide lines first: a ring, a base, two arcs. The logo grows out of them | Many patterns start from a circle, and the circle is the halaqa | Documented inspiration: many geometric patterns are [built with compass and ruler from a circle](https://smarthistory.org/the-complex-geometry-of-islamic-design), and one kind of [pointed arch comes from two circles](https://en.wikipedia.org/wiki/Pointed_arch), also outside Islamic building | Thin lines are crowded when small |
| 7 | From the dot | Gold points first, then colour spreads from them | The dot calligraphers measure letters with | Documented inspiration for the dot; the spreading is our reading | Halfway it can look like broken patches |

The study was written from search summaries. Codex then opened the sources it could and
corrected several claims; some pages could not be opened. Scholars disagree on how much
fixed meaning Islamic ornament has, so treat meanings as inspiration. An eight-pointed
star was left out on purpose: it is close to the mark used in the Quran for a quarter.

## 1.2 Size and load

Every option is drawn by code, so nothing like a video is added to the app. The table and
the team scores below are from the comparison round, before the final version.

| No. | Option | Added to the app, compressed | Uncompressed | Drawing load, still logo = 1 |
|---|---|---|---|---|
| 1 | Line, then colour | 18 KB | 37 KB | 3.2 |
| 2 | The pen | 24 KB | 49 KB | 2.2 |
| 3 | Stone by stone | 15 KB | 29 KB | 2.0 |
| 4 | Travelling light | 16 KB | 32 KB | 3.7 |
| 5 | Rising water | 13 KB | 26 KB | 2.3 |
| 6 | The compass | 19 KB | 38 KB | 2.4 |
| 7 | From the dot | 14 KB | 28 KB | 2.3 |

- **These are estimates from a small test app, not from Halaqaty.** The largest is 24 KB,
  so size does not decide this.
  The preview GIFs here are 0.6 to 1 MB each, about 25 to 75 times more.
- **Load:** numbers 2, 3, 5, 6 and 7 are practically equal. Numbers 1 and 4 are heavier.
  All are expected to be heavier than today's spinner, only while the loader shows.
- **How it was measured:** size is the difference in the compiled 32-bit Android library
  of a small test app, against the same app without the drawing. Load was measured on a
  computer that was busy, not on a phone, and the ranges overlapped. 
- **Final version, long wait:** redrawing the whole logo for each frame costs about the
  same as one still logo. Keeping the finished logo as a picture made once, and drawing
  only the points, cut that to about a quarter in the same rough test. The build must do
  this.
- **Still to check:** the chosen option on the Galaxy J7 itself. Clipping (2, 5, 7) and
  the sweeping light (4) may cost more on its graphics chip.
- **How it is built:** a plain Flutter `CustomPainter` and one `AnimationController`. No
  new package, so Lottie and Rive are not needed. The painter, launch screens and shared
  loader touch about 9 source files. The 8 bare pages, their words and their tests are
  extra and are counted in the Spec-Kit plan.

## 1.3 What the team thinks

The reviewers are AI agents in these roles, not people. Two scored each option 1 to 5 on four points, so the best possible is 20. They
judged from still pictures. The UX designer ranked them after opening the page.

| No. | Option | Project manager | Team leader | Average of 20 | UX rank |
|---|---|---|---|---|---|
| **2** | **The pen** | 17 | 18 | **17.5** | **1** |
| 6 | The compass | 15 | 15 | 15 | 3 |
| 3 | Stone by stone | 12 | 14 | 13 | 2 |
| 1 | Line, then colour | 13 | 11 | 12 | 4 |
| 4 | Travelling light | 11 | 10 | 10.5 | 7 |
| 5 | Rising water | 10 | 10 | 10 | 6 |
| 7 | From the dot | 9 | 10 | 9.5 | 5 |

The four points: feels like drawing, Islamic character, appeal, and calm on a long wait
and clear when small. All three put number 2 first.

What the reviews changed: in number 6 the arcs crossed at the top and could look like a
small cross, so they now stop at the point; the repeat was tiring and is now softer;
claims about meaning were toned down. Karim allowed more than five options, so the
suggestion to cut to five was not followed. The team leader also wanted the "teacher and
student" reading removed; it stays, marked as our own, because Karim asked for meanings.

Codex, scoring before it read this study, also put number 2 first (19 of 20), then 3 (17),
1 (15), 7 (14), 4 (14), 5 (12) and 6 (12). It disagrees most on number 6.

The direction stays right to left in the English app too, because the logo is not
mirrored.

## 2. Where it goes

The app has 43 progress indicators in code. The shared page loader, `HalaqatyLoading`,
counts once but is used in 12 places.

| Kind | Count | Proposal |
|---|---|---|
| Opening screen (`HalaqatySplash`) | 1 | Large, 128dp. The spinner under the logo goes. New visible words: "Opening the app". Today the words are only for screen readers |
| Shared page loader (`HalaqatyLoading`) | 1, used in 12 places | Small, 72dp, with words. Today it shows a grey logo above a spinner. One change brings the drawing to all 12; words for each page need a small addition |
| Full pages with a bare spinner (chat, invitations, circle settings, archive, notification settings) | 8 | Use the shared page loader |
| Part of a page (blocked people, chat search, pending invitations, members, progress) | 5 | Shared page loader where there is room for 72dp; otherwise the plain spinner |
| Entering the live room (`room_layout.dart`) | 1 | 60dp inside the existing 96dp seat, in the dark logo's colours on both themes |
| Reconnecting inside the room (24dp) and the leaving bar | 2 | **Keep plain.** The recitation is going on; nothing should pull the eye |
| Inside buttons (16 to 20dp) | 20 | **Keep plain.** The logo cannot be read at that size |
| Thin loading bars (search and account pages) | 4 | **Keep plain** |
| Memorisation percentage bar | 1 | Not a loader. Do not touch |

Rule: the drawn logo is used at 56dp or larger, and only one at a time on a screen.

**Beside the live room.** The room shows people's initials in a large circle. The loader
is one logo in one seat in the centre, and it is gone before the circle appears, so
they never share the screen.

**Waiting for a teacher who has not come yet is not loading.** It can take minutes.
Before a session starts the room page shows a still icon and words, and that should stay.

## 3. Behaviour

These times are for loading inside the app. The opening screen shows the logo from its
first moment, because Android already shows it.

| Case | What the person sees |
|---|---|
| Under 0.3 s | No loader at all, so nothing flashes |
| 0.3 to 0.6 s | Only the pale logo, fading in. No pen and no words yet |
| After 0.6 s | The pen draws, with words |
| "Remove animations" is on | The complete logo from 0.3 s, and words at 0.6 s. At opening, the pale picture changes to the complete logo at once (proposed, section 6) |
| Ready at any moment | The page opens at once. There is no minimum time |
| After 5 s | The words change (below) |
| After 15 s | "Still trying" with a Back button. Not on the opening screen or the main tabs, where there is nowhere to go back to |
| After 30 s | It stops and shows a failure with Retry. Not on the opening screen, which keeps its existing recovery. Today the app sets no such limit on connecting to the live room, so this is new behaviour for the plan |
| Failure, cause unknown | "Something went wrong" and Retry. The internet is named only when the app knows it is the cause |
| Final failure, such as lost access | A clear message and a way back, without Retry |
| Refreshing a page that already has content | The content stays. No logo |
| Opening with no network | The existing sign-in recovery stays. A failure while Firebase starts, before the app draws, has no handler in `main.dart`; it must be tested on a phone |

| Words | Arabic | English |
|---|---|---|
| Opening | جارٍ فتح التطبيق... | Opening the app... |
| Loading Home | جارٍ تحميل حلقاتك... | Loading your circles... |
| Loading a circle | جارٍ تحميل الحلقة... | Loading the circle... |
| Entering the room (exists) | جارٍ دخول الحلقة... | Entering the circle... |
| 5 s, opening | يستغرق فتح التطبيق وقتًا أطول من المعتاد... | Opening is taking longer than usual... |
| 5 s, page | يستغرق التحميل وقتًا أطول من المعتاد... | This is taking longer than usual... |
| 5 s, room | يستغرق الدخول وقتًا أطول من المعتاد... | Entering is taking longer than usual... |
| 15 s | ما زلنا نحاول. يمكنك الانتظار أو الرجوع. | Still trying. You can wait or go back. |
| Failure | حدث خطأ. حاول مرة أخرى بعد قليل. | Something went wrong. Try again in a moment. |
| Final failure | انتهى وصولك إلى الحلقة. تواصل مع معلم الحلقة. | You no longer have access to this circle. Contact the circle teacher. |

Words follow the language the person chose in the app. Buttons stay at the bottom of the
screen, so large text never pushes them out of sight.

**Accessibility.** With "remove animations" on, the logo is still and complete, with the
same words. The logo is hidden from screen readers; the words are announced once when
they appear, and again only when they change. Failures are announced too. Nothing flashes: each gold point swells
and settles over 1.2 seconds.

## 4. From Android's launch screen to ours

Android shows its own picture before our app can draw. The plan is that this picture is
the same pale logo, in the same place, at the same 128dp size. Our first frame is
meant to be identical, and then the drawing starts on top of it.

| Phone | Today | Needed |
|---|---|---|
| Android 9 (Galaxy J7) to 11 | `launch_background.xml` shows the logo in full colour, 128dp, centred | Make it pale |
| Android 12 and later | The system ignores that picture and shows its own launch screen, normally with the app icon, so there is a visible change of logo | New `values-v31` and `values-night-v31` styles with the pale logo and the same background |

Details for the build:

- The pale logo uses solid mixed colours, because see-through shapes darken where they
  overlap.
- Remove the small growing effect in `HalaqatySplash`; it starts at 98% size.
- The drawing is painted directly, not loaded as an SVG file, so the first frame is ready.
- The system launch screen has its own closing animation; `MainActivity` should remove it.
- The still picture stays until Firebase has started, because `main.dart` waits for it
  before the app draws. On a slow phone the pale logo may stay still for a moment.
- Android 12 draws the icon on a 288dp square and shows only a 192dp circle in the middle.
  The logo needs its own padded drawable so that the visible logo is 128dp, not the file.
- To check on real phones: cold, warm and notification starts; the vertical position on Android 9 and on Android 12 to 14 with
  the button bar (it could sit slightly high), dark mode, and opening from a notification.

**For the build plan.** Keep the animation controller in the loader's State, so a rebuild
never restarts the drawing, and cancel its timers on dispose. Move the pen tip with
`getTangentForOffset`. These existing tests will need changes: `startup_logo_test.dart`,
`session_room_start_join_test.dart`, `group_chat_screen_test.dart`,
`notification_preferences_controller_test.dart`, and maybe `widget_test.dart`.

## 5. Conflicts with current rules

- **Motion time.** `DESIGN.md` says 0.2 to 0.4 s, and up to 1 s for loading;
  `UI_UX_GOVERNANCE.md` and F-019 (FR-016) say normally 0.2 to 0.4 s; and an F-019
  clarification says no new long or hero animation. The pen draws in 1.35 s, once. All of
  these need an approved exception.
- **Other F-019 rules the amendment must cover:** FR-007 loading, FR-009 failures, FR-010
  English, FR-012 contrast, FR-014 announcements, FR-015 large text, FR-017 theme colours,
  FR-019 test keys. Plain spinners that remain still need clear words
  beside them. The 30 second limit is new and belongs in the amendment too.
- The gold on the light background has a contrast of 2.92 to 1, just under the 3 to 1
  asked for useful graphics. It is decoration, and the words carry the meaning.
- F-019 is marked done in `FEATURES.md`, so changing it needs Karim's approval again.

## 6. Decisions

| Decision | Answer |
|---|---|
| Which number | 2, with the improvement (Karim, 2026-12-24) |
| Large and small | The same motion, without the pen tip below 96dp |
| Buttons, thin bars, reconnecting inside the room | Proposed: keep the plain spinner |
| "Remove animations" at opening | Proposed: the pale logo changes to the complete one at once, with no movement. Karim decides |
| Final sample | Approved (Karim, 2026-12-24) |
| Long waits | A Back button at 15 s, and a failure with Retry at 30 s (Karim, 2026-12-24) |
| When to build | Proposed: after the closed trial starts. Karim decides |

Next: a Quran teacher sees the sample, F-019 is amended through Spec-Kit, then step 1.
