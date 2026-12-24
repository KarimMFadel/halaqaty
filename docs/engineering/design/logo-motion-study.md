# Logo motion study

**Status:** waiting for Karim to choose a number. Nothing is built in the app.
**Date:** 2026-12-24, app read at commit `86b5750`.
**Samples:** [logo-motion-samples.html](logo-motion-samples.html) (works offline, on a
phone) and one GIF per option in [previews/logo-motion](previews/logo-motion).

Karim's idea: the logo should look as if it is being drawn. Large when the app opens,
small wherever a page loads, instead of the plain spinning circle.

No part of the logo moves, turns, or leaves its place. All samples use the exact shapes
and colours of `logo.svg` and `logo_dark.svg`.

## 1. What the logo means

Karim chose this mark, "The Andalusian courtyard", for its pointed interwoven arch and
its oval circle. It holds no writing and no religious text.

| Part | What it stands for | How sure |
|---|---|---|
| Interwoven arch | Inspired by the arches of Andalusia; [crossing arches appear in the Great Mosque of Cordoba](https://omeka.library.american.edu/s/infinite-geometries/page/polylobed-arches-of-the-maqsura-area-great-mosque-of-cordoba). It feels like an open door with deep roots | The style is documented. The braid is our own design |
| Ring at the bottom | The halaqa. The word means a circle, and also [students around a teacher](https://wikipedia.com/wiki/Halaqa) | Documented |
| Gold diamonds | Close in shape to the [dot a reed pen leaves in one press](https://www.metmuseum.org/learn/educators/curriculum-resources/art-of-the-islamic-world/unit-two/proportional-scripts), which calligraphers use to measure letters | The dot is documented. Linking it to our diamonds is our reading |
| Two ribbons woven together | Teacher and student holding on to each other | Our reading only |

Overall impression: calm, rooted, and gathered around the Quran. These are design
readings, not religious rulings. A teacher Karim trusts should look at the chosen one.

## 1.1 The seven options

Each starts from a very pale copy of the logo and draws once. After that the logo stays
complete; on a long wait it repeats softly and never goes below half strength.

| No. | Name | What the eye sees | Simple meaning | Islamic basis | Weak side |
|---|---|---|---|---|---|
| 1 | Line, then colour | A thin line goes around each part, then colour fills it | Plan first, then do | Our reading only | Crowded when small |
| **2** | **The pen** | Thick pen strokes from right to left; the gold points come last, like the dots of letters | Knowledge is written, and the pen is its tool | Strong: the pen and its diamond dot are at the heart of [Arabic calligraphy](https://pmc.ncbi.nlm.nih.gov/articles/PMC7255603) | The gold pen tip is shown only at the large size |
| 3 | Stone by stone | The ring, then the pillars, then the arch | Memorising is built step by step on the halaqa | Medium: the arch is Andalusian, the order is our reading | Appears more than it draws |
| 4 | Travelling light | A soft light goes around a pale logo | Light reaching everyone in the circle | Strong but sensitive: the [Verse of Light influenced many artists](https://www.hbku.edu.qa/sites/default/files/2025-05/thedivinelight.pdf), so do not tie it to a loading sign | Not drawing; looks faded |
| 5 | Rising water | Colour rises from the bottom | Knowledge fills the heart gently, like a courtyard fountain | Debated: [some historians read the Alhambra court as Paradise](https://www.wikipedia.org/wiki/Court_of_the_Lions), others do not | Looks like a download bar |
| 6 | The compass | Gold guide lines first: a ring, a base, two arcs. The logo grows out of them | Everything starts from a circle, and the circle is the halaqa | Strongest: patterns were [drawn with compass and ruler, starting from a circle](https://smarthistory.org/the-complex-geometry-of-islamic-design), and a [pointed arch comes from two crossing circles](https://en.wikipedia.org/wiki/Pointed_arch) | Thin lines are crowded when small |
| 7 | From the dot | Gold points first, then colour spreads from them | Every piece of writing starts from a dot | Medium: the dot as a unit is documented, the spreading is ours | Halfway it can look like broken patches |

Sources were read through search summaries, not in full. Scholars disagree on how much
fixed meaning Islamic ornament has, so treat meanings as inspiration. An eight-pointed
star was left out on purpose: it is close to the mark used in the Quran for a quarter.

## 1.2 Size and load

Every option is drawn by code, so nothing like a video is added to the app.

| No. | Option | Added to the app, compressed | Uncompressed | Drawing load, still logo = 1 |
|---|---|---|---|---|
| 1 | Line, then colour | 18 KB | 37 KB | 3.2 |
| 2 | The pen | 24 KB | 49 KB | 2.2 |
| 3 | Stone by stone | 15 KB | 29 KB | 2.0 |
| 4 | Travelling light | 16 KB | 32 KB | 3.7 |
| 5 | Rising water | 13 KB | 26 KB | 2.3 |
| 6 | The compass | 19 KB | 38 KB | 2.4 |
| 7 | From the dot | 14 KB | 28 KB | 2.3 |

- **Size does not decide this.** 1 MB is about 1,000 KB, and the largest option is 24 KB.
  The preview GIFs here are 0.6 to 1 MB each, about 25 to 75 times more.
- **Load:** numbers 2, 3, 5, 6 and 7 are practically equal. Numbers 1 and 4 are heavier.
  All are heavier than today's spinner, and only while the loader is on the screen.
- **How it was measured:** size is the difference in the compiled 32-bit Android library
  of a small test app, against the same app without the drawing; the real app should add
  less. Load was measured on a computer, not a phone, and the readings were noisy.
- **Still to check:** the chosen option on the Galaxy J7 itself. Clipping (2, 5, 7) and
  the sweeping light (4) may cost more on its graphics chip.
- **How it is built:** a plain Flutter `CustomPainter` and one `AnimationController`. No
  new package, so Lottie and Rive are not needed. About 9 source files and 3 to 4 test
  files.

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

**Recommendation: number 2, the pen**, large and small. It is the closest to "being
drawn", it moves the way Arabic is written, and it stays clear when small. If Karim wants
the most Islamic opening, use number 6 large and number 2 small; both belong to the same
family of craft tools, the compass and the pen.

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

| Case | What the person sees |
|---|---|
| Load under 0.3 s | No loader at all, so nothing flashes. The 0.3 s comes from `UI_UX_GOVERNANCE.md` |
| Normal load | Pale logo fades in, draws, with words such as "Loading the circle" |
| Ready in the middle of the drawing | The page opens at once. The drawing is cut with a short fade that does not hold the page back. There is no minimum time |
| After 5 s | The words change to "Slow connection, still trying" |
| Failure | The logo goes away. A clear message and a Retry button take its place. Motion is never the error message |
| Opening the app with no network | The existing behaviour stays: the app leaves the opening screen and shows its own message |

**Accessibility.** With "remove animations" on, the logo is still and complete, with the
same words. The logo is hidden from screen readers; the words are announced once when
the loader appears, and again only when they change. Nothing flashes: one cycle is about
2.6 to 4.3 seconds and changes brightness slowly.

## 4. From Android's launch screen to ours

Android shows its own picture before our app can draw. The plan is that this picture is
the same pale logo, in the same place, at the same 128dp size. Our first frame is
identical, and then the drawing starts on top of it. There is no second logo.

| Phone | Today | Needed |
|---|---|---|
| Android 9 (Galaxy J7) to 11 | `launch_background.xml` shows the logo in full colour, 128dp, centred | Make it pale |
| Android 12 and later | The system ignores that picture and shows its own launch screen, normally with the app icon, so there is a visible change of logo | New `values-v31` and `values-night-v31` styles with the pale logo and the same background |

Details for the build:

- Remove the small growing effect in `HalaqatySplash`; it starts at 98% size.
- The drawing is painted directly, not loaded as an SVG file, so the first frame is ready.
- The system launch screen has its own closing animation; `MainActivity` should remove it.
- The still picture stays until Firebase has started, because `main.dart` waits for it
  before the app draws. On a slow phone the pale logo may stay still for a moment.
- Two shapes in the logo overlap slightly. Joining them carelessly leaves a tiny gap near
  the right join, so the painter must merge them properly.
- To check on real phones: the vertical position on Android 9 and on Android 12 to 14 with
  the button bar (it could sit slightly high), dark mode, and opening from a notification.

## 5. Conflicts with current rules

- `DESIGN.md` allows 0.8 to 1 second for loading motion, and F-019 (FR-016) says
  normally 0.2 to 0.4 seconds with no long opening animation. The samples draw in 1.5
  to 2.6 seconds and repeat. Choosing any option needs an F-019 amendment through
  Spec-Kit and a line in `DESIGN.md`.
- Number 4 also needs an exception to "no effects on the logo" in the UI designer brief.

## 6. Decisions for Karim

1. Which number, 1 to 7?

The rest has a default that applies unless Karim says otherwise:

2. The same motion for large and small (default), or number 6 large with number 2 small.
3. Buttons and the inside of the room keep the plain spinner (default).
4. When to build it: after the closed trial starts (default), because it is polish and
   must not delay the trial.

After the choice: amend F-019 through Spec-Kit, build it, then compare app pictures with
the chosen sample.
