# Quran Memorization Apps — Competitor Investigation

**Date:** 2026-04-21  
**Scope:** Existing software/competitors for Quran memorization (hifz), their strengths/weaknesses, and implementation methodology for Halaqaty.

All market studies are listed in the [business index](README.md#market-and-similar-app-studies).

## Update 2027-01-02: more circle applications

Twenty-two more applications were read from public pages only. Facts, sources and confidence grades are in sections 3.22 to 3.24 of the [detailed study](../arabic/SIMILAR_APPS_STUDY_AR.md) (Arabic).

- None of the five products named حلقتي, حلقاتي or Halakaty describes live audio. They record attendance and recitation.
- Ruwaq Al-Huffaz, new in December 2026, is the closest in lesson tools: live lessons with a shared Mushaf, mistakes marked on the words, and a check of sound and connection before the lesson. It sells to academies and does not describe recitation turns in a group circle.
- Ertaq, new in November 2026, is the closest to recitation turns: its privacy policy describes a class room inside the application and a turn for each student. So turns in a live class are rare but no longer only ours. It can record the class and check it with automatic tools; Halaqaty does not record.
- Watein (وتين) sells associations online circles in which, it says, every student recites in turn inside the application: SAR 2,999 for the first year below 500 students, plus SAR 1,000 for the online circles. Its claim of 600 people and 40 circles at once is not explained.
- Haramain Halaqat, the official application for circles in the Two Holy Mosques, has group calls. Its site showed 238 circles and 4,243 students. No turns are described.
- Rawaa sells private lessons, not circles. It names Agora for video and records every lesson for its administration.
- Haffathum (حفّتهم) picks the next reciter by a fair draw, and records each mistake by word and type. It describes no live audio.
- Ruwaq Al-Huffaz states that it runs its own media server and does not name the software. No cost was published.
- Halakaty states that it runs on Firebase. Taj Al-Waqar names Supabase in Frankfurt, and Haffathum states servers in Saudi Arabia. For most of the others the technology and hosting are unknown.
- The Jeddah association's حلقاتي was last updated in 2016, and a 2025 review says it closes suddenly.

## Update 2026-12-23: what users and teachers say

The text after this section is from April 2026. Its AI-first roadmap no longer applies ([FEATURES.md](../product/FEATURES.md)).
Evidence is thin: applications built for circles have few public reviews, and no Arabic study of remote teaching was found. Ask real teachers before relying on it.

| Finding | Kind of evidence | Source |
|---|---|---|
| Reports to parents took mentors in one Indonesian unit an estimated 4 to 7 hours a month, about 85 WhatsApp messages by hand | Study, ten mentors | [JICAI](https://ejournal.unuja.ac.id/index.php/jicai/article/download/17749/6758) |
| Users ask for a plan they can share before the work, and for new memorisation and revision kept apart | Store reviews, about 90 read | [Mofassal](https://play.google.com/store/apps/details?id=com.mofassal.app&hl=ar) |
| A redesign that crashed and lost plans brought many one-star reviews | Store reviews | Same |
| Sound cuts hid mistakes, and turns overran the session | Interviews in 27 Malaysian institutions during Covid | [Turath](https://ukm.my/turath/wp-content/uploads/2024/05/turath_2022_vol.7_no.1_56-64.pdf) |
| Late voice notes took teachers' time, and some students read instead of reciting from memory | Interviews with 27 Indonesian teachers | [UIN Antasari](https://idr.uin-antasari.ac.id/20427/7/BAB%20IV.pdf) |
| Some demand for marking mistakes on the text; none found for a shared live page | One feature request, 7 votes | [Quran.com](https://feedback.quran.com/feature-requests/p/highlighting-mistakes-option) |
| No review asking for certificates was found | Absence in the reviews read | — |

### Circle applications compared with Halaqaty

Read on 2026-12-23 from the vendors' own pages and store pages; no application was tried. "Others" counts eight circle applications: Qurtas, Hifz, Motqin, Mosaed Almohafez, Maarij, Misbah, Halaqat (Trip3apps) and Mofassal. A page that does not mention something is not proof that the application lacks it, so each count is a minimum.

| Feature | Others | Halaqaty |
|---|---|---|
| Live audio inside the application | 1 (Motqin); Misbah links to Zoom or Meet | Built |
| Recitation turns | 1 names it (Qurtas), without explaining | Built |
| Chat inside the circle | None stated; one has private messages | Built |
| Attendance | 8 | Built, with excuse requests |
| New memorisation and revision apart | 6 or more | Built, with near and far revision |
| Plan or next portion | 7 | Approved, F-021 |
| Message or view for parents | 8, mostly by WhatsApp | Approved, F-011 |
| Recording mistakes, as a count or on the text | 7 | Not built; F-009, after the trial. Today the teacher writes a note |
| PDF | 7; Maarij mentions certificates only | Not approved; later part of F-011 |
| Points or ranking | 6, plus streaks in Mofassal | Left out on purpose: no ranking |
| Exams | 4 | A test round only, with no score sheet |
| Certificates | 4 | F-015, after the trial |
| Recording without internet | 4 | No |
| Many circles under one body | 6 or more | F-017, after the trial |

**Signs of use.** Installs come from Google Play. Vendor counts are marketing and were not checked.

| Application | Signs | Lesson |
|---|---|---|
| [Mofassal](https://play.google.com/store/apps/details?id=com.mofassal.app&hl=ar) | 100K+ installs, 3.2 stars, 1.5K reviews | Personal plans draw people; an unstable rewrite drove them away |
| [Qurtas](https://qurtas.abukm.com/) | 5K+ installs; vendor says 631 mosques | Free recording with quick news for parents |
| [Halaqat, Trip3apps](https://play.google.com/store/apps/details?id=solutions.tripapps.halaqat) | 5K+ installs; vendor says 3,500 circles | Free for a small teacher |
| [Maarij](https://maarij.sa/ar) | Vendor says 241 complexes | Its [guide](https://maarij.sa/ar/guides/parent-reports) advises parents' reports weekly or every two weeks, because daily ones get ignored. Opinion, no data |
| [Misbah](https://misbah.pro/) | 500+ installs | Priced per seat |
| [Motqin](https://www.motqinsystem.com/) | 100+ installs; vendor says 121 circles | Closest to live circles, still small |
| [Hifz](https://hifzplatform.com/) | Calls itself new | A weekly private link for parents |
| [Mosaed Almohafez](https://mosaedalmohafez.com/) | Too few ratings | A button to send one student's report |
| [Maqraa](https://play.google.com/store/apps/details?id=sa.maqraa.student&hl=ar) (remote recitation) | 10K+ installs, 4.9 stars, 282 reviews | One user asked for turn numbers to come back; others report echo and a back button that leaves the room |
| [Haramain Maqraa](https://play.google.com/store/apps/details?id=com.eqrra.muqra.macca&hl=ar) (remote recitation) | 50K+ installs, 4.0 stars, 314 reviews | Complaints of no sound and slow entry |

**What this suggests.** Halaqaty differs by joining live audio, recitation turns, chat and progress in one place; none of the pages read describes that whole set. Live sound and simple steps matter more than extra features. Recording mistakes is the most common thing Halaqaty lacks, so ask the first teacher about it.

**Useful template.** A [printed follow-up record](https://www.id4arab.com/2026/12/quran-memorization-tracking-record-pdf.html) has, for each session, the date, new memorisation, near revision, far revision, grade, teacher's note and the parent's signature. Its monthly parent report adds pages memorised, attendance days, one positive note and one instruction for home.

**Not checked:** the Syrian ministry's Halakat page did not open. Etqan wa Bayan sells private lessons and is not circle software.

### Where they run and what it costs

Read on 2026-12-23. "Stated" is the vendor's own words. "Seen" is the public address of the website only; the application's data may be elsewhere.

| Product | Hosting | Live audio and WhatsApp |
|---|---|---|
| Motqin | Stated: application and database at CranL in Riyadh; backups outside Saudi Arabia ([privacy](https://motqinsystem.com/privacy)) | Stated: audio through Meem Meeting over Cloudflare Realtime, not recorded. Each institution chooses its WhatsApp gateway |
| Hifz | Stated: servers in Europe, daily backups kept 30 days ([FAQ](https://hifzplatform.com/faq)). Seen: Hostup, Sweden | Stated: opens a ready message on the staff member's phone; no WhatsApp connection ([privacy](https://hifzplatform.com/privacy)) |
| Misbah | Seen: Railway | Stated: the user's own Zoom or Google Meet. WhatsApp is linked unofficially, and the [manual](https://manual.misbah.pro/llms-full.txt) warns of a very high ban risk |
| Maarij | Seen: Vercel. Suppliers not named | Not stated |
| Mosaed Almohafez | Seen: Firebase | Not stated |
| Qurtas | Seen: behind Cloudflare, real host hidden | Not stated |
| Moddakir | Stated: cloud servers, and voice calls recorded on its servers ([privacy](https://moddakir.com/privacy-policy/)) | Call supplier not named |

**One published budget.** The Maqraa association's [2026 plan](https://dev.maqraa.sa/images/hwqama/1770803664.pdf) (planned amounts, not actual spending) lists 108,000 SAR for servers and hosting out of 9,815,228 SAR in total, about 1%. Teachers' pay in its main project is 1,976,250 SAR. It is linked to the Maqraa application by the shared domain.

**What this suggests**

- Messages can cost more than servers. The planned way for F-011, a ready message the teacher sends from their own phone, avoids both the cost and the ban risk.
- Audio is the part to size separately; Motqin runs it apart from its database. No page named LiveKit or gave its cost.
- Not recording audio saves storage and avoids holding voices. Halaqaty does not record.
- Say publicly which country holds the data and the backups, and who the suppliers are. Motqin does this best.

The server choice for Halaqaty stays postponed. This section is evidence for that day, not a decision.

## Key answer (April 2026)

1. **Not all apps provide live online halaqa (teacher-student) workflows.**  
2. **Not all apps depend on AI recitation scanning.**  
3. The market is fragmented across three buckets:
   - AI-first self-learning apps
   - non-AI memorization/audio apps
   - tracking/coaching products with weak or no live-session operations

## Deep comparison matrix (Live Halaqa vs AI)

| Competitor | Live online teacher-student halaqa inside product | Teacher workflow (assign/review/exam) | AI recitation scan/correction | Overall dependence on AI |
|---|---|---|---|---|
| **Tarteel AI** | No clear evidence | Limited | **Core** | High |
| **Quran Companion** | No clear evidence in app stores; similar-name service exists separately (**Needs verification**) | Limited social accountability | Limited/absent in official app descriptions | Low |
| **Quran by Quran.com** | **Partial (via connected ecosystem):** Quran Foundation apps mention real-time teacher/student/peer sessions | Limited in core app | Absent in core app | Low |
| **Quran Majeed** | No clear evidence | Limited | Absent | Low |
| **Ayat (KSU)** | No clear evidence | Limited | Absent | Low |
| **Ayah** | No clear evidence | Limited | Limited at most (not full correction engine) | Low |
| **iQuran (Guided Ways)** | No clear evidence | Limited | Absent | Low |
| **Hifz AI** | No clear evidence | Limited | **Core** (on-device AI positioning) | High |
| **Retain Quran** | No clear evidence | Basic progress workflow | Limited / beta / unclear | Low-Medium |
| **Hifz Tracker** | No clear evidence of built-in live class | **Strong** tracking/exam/parent-teacher style operations | Absent | Low |
| **Muhaffidh** | No clear evidence | Basic memorization/review workflow | Absent | Low |
| **Quranly** | No clear evidence | Habit tracking only | Absent | Low |

## Consolidated competitor landscape

| Competitor | Platforms | Powerful points | Weakness points | Pricing model |
|---|---|---|---|---|
| **Tarteel AI** | iOS, Android, Web | Strong AI correction, hidden-ayah recall, large user base | Core value heavily paywalled; AI can struggle in noise/accent edge cases | Freemium + subscription |
| **Quran Companion** | iOS, Android, Web | Gamification and motivation loops, social accountability | Domain/app ecosystem ambiguity; value-for-money complaints in some feedback | Freemium + subscription |
| **Quran by Quran.com** | iOS, Android, Web | Highly trusted, ad-free, strong reciter/audio ecosystem | Core app is not a full hifz correction + teacher operations suite | Free / donation-supported |
| **Quran Majeed** | iOS, Android, Web | Rich feature set, multi-language, mature ecosystem | Feature overload for focused hifz, upsell/ad friction complaints | Free + IAP/subscription |
| **Ayat (KSU)** | iOS, Android, Web | Strong Arabic credibility, repeat and recitation tools | Older UX feel, limited modern hifz analytics/coaching loop | Free |
| **Ayah** | iOS, Android | Clean, lightweight repetition experience | Limited advanced analytics/teacher workflows | Mostly free (+ optional IAP) |
| **iQuran (Guided Ways)** | iOS, Android | Excellent repeat playback controls, good solo memorization flow | Dated UX, weak group/teacher features, no deep AI correction | Paid/freemium (store-dependent) |
| **Hifz AI** | iOS, Android, Web | AI correction with privacy/on-device positioning, offline-friendly messaging | Newer brand with smaller trust footprint vs incumbents | Freemium + subscription/IAP |
| **Retain Quran** | Android | Free all-in-one offer, SRS/flashcard direction | Tajweed depth limitations are explicitly noted; maturity still emerging | Free (**Needs verification** for paid tiers) |
| **Hifz Tracker** | iOS, Android, Web | Good teacher/parent/school tracking and reporting orientation | Limited evidence of advanced automated correction engine | Free + IAP + institutional plans |
| **Muhaffidh (المصحف المحفظ)** | iOS, Android, Web/PWA | Arabic-first memorization UX, focused review mechanics | Less mature coaching/community + occasional UX friction reports | Appears free (**Needs verification**) |
| **Quranly** (adjacent) | iOS, Android | Strong habit/streak engine for consistency | Not a full correction-first hifz product | Freemium (**Needs verification**) |

## What this means for Halaqaty

The biggest strategic gap is clear: **very few competitors combine all three in one product**:
1. High-quality memorization experience
2. Teacher-led halaqa operations
3. Trustworthy AI correction with transparent limits

This is the strongest differentiation path for Halaqaty.

## Study methodology you requested

## Plan 1 — Quick scan of all apps (breadth-first)

**Goal:** map the whole market quickly without over-investing in weak competitors.

1. Build one standard scorecard for all 12 apps:
   - AI correction quality
   - live halaqa support
   - teacher workflow depth
   - revision science clarity
   - script support (Madani/Indo-Pak)
   - pricing clarity
   - UX focus (hifz mode vs clutter)
2. Do short, consistent walkthroughs for each app using the same 3 tasks:
   - start a memorization session
   - review previous memorization
   - inspect progress/reporting
3. Assign each app a final label:
   - **Leader**
   - **Useful reference**
   - **Low relevance**

**Output from Plan 1:** shortlist top 5–6 apps for deep benchmark.

## Plan 2 — Deep study of top apps (depth-first)

**Goal:** extract product-level patterns you can directly convert into backlog items.

1. Run scenario-based testing on shortlisted apps:
   - new student onboarding
   - daily hifz + muraja'a loop
   - teacher/parent supervision flow
2. Capture friction logs:
   - where users get confused
   - where paywall blocks value
   - where AI mistakes break trust
3. Convert every weakness into a Halaqaty advantage statement:
   - “Competitor weakness X → Halaqaty feature Y”
4. Prioritize into:
   - **Now** (must-have MVP differentiation)
   - **Next** (growth and retention)
   - **Later** (institutional scale features)

## Exercises (practical)

1. **Memorization benchmark exercise:** test same 5 ayat in each top app and compare correction quality, revision suggestions, and session friction.  
2. **Teacher workflow exercise:** simulate one halaqa day (assign, listen, evaluate, follow-up) and score each step.  
3. **Pricing clarity exercise:** evaluate whether a first-time user understands free vs paid value in less than one onboarding pass.  
4. **Trust exercise:** compare privacy messaging, voice-data handling, and transparency of AI limits.

## Strategy: turn competitor weaknesses into Halaqaty advantages

| Priority | Weakness to exploit | Halaqaty recommendation | User value | Complexity |
|---|---|---|---|---|
| **High** | Core correction behind hard paywall | Offer a meaningful free daily correction quota; monetize advanced analytics/institutional tools | Users feel value before purchase, better conversion trust | Medium |
| **High** | AI uncertainty/black-box behavior | Confidence-scored feedback + explicit “uncertain” state + replay evidence | Reduces false confidence and increases trust | High |
| **High** | Weak teacher operations | Build a real halaqa OS: teacher dashboard, tasmee queue, attendance, assignment flow | Differentiates beyond solo apps | High |
| **High** | Weak revision science | Explainable SRS-based revision planner with teacher override | Better long-term retention and accountability | Medium |
| **High** | Privacy skepticism | Privacy-first voice architecture (on-device where possible, clear data controls, audit log) | Strong adoption with families/schools | High |
| **Medium** | Script mismatch frustrations | First-class script profiles (Indo-Pak/Madani/Warsh where feasible) + migration wizard | Removes a top memorizer friction point | Medium |
| **Medium** | Coaching/community split from correction | Integrated group challenges tied to verified recitation progress | Motivation + measurable progress in one place | Medium |
| **Medium** | Overloaded UX in all-in-one apps | Dual experience: “Hifz mode” (minimal) and “Study mode” (advanced) | Lower cognitive load during memorization sessions | Low |
| **Medium** | Limited parent visibility | Guardian companion view with controlled access to child progress | Better home support without extra teacher burden | Medium |
| **Later** | No progress portability | Learner “Hifz Passport” export/import across teachers/centers | Reduces churn when students switch circles | High |

## Recommended phased roadmap

### Now
1. Hifz mode UX + script profile parity.
2. Free correction quota + simple pricing model.
3. Explainable revision planner (v1) with manual override.

### Next
1. Confidence-scored AI feedback with uncertainty handling.
2. Halaqa teacher workflow core (queue, attendance, assignments).
3. Parent/guardian companion visibility.

### Later
1. Privacy-grade on-device optimization at larger scale.
2. Full institutional analytics (group heatmaps, trend clustering).
3. Hifz Passport portability across circles and centers.

## Source set used in research (deepened)

- Quran Foundation apps hub (includes note about real-time teacher/student/peer sessions in connected ecosystem): https://quran.com/apps  
- Tarteel official site (AI positioning): https://tarteel.ai/  
- Hifz AI official site (AI correction and on-device claims): https://hifzai.app/  
- Hifz Tracker official site (teacher/parent/institution workflows): https://hifztracker.com/  
- Muhaffidh app reference in Quran ecosystem: https://quran.com/apps  
- Quran Companion domain status (needs caution): https://www.qurancompanion.com/lander  
- Similar-name teacher service (separate from app identity): https://alqurancompanion.com/  
- Quran Majeed official site: https://quranmajeed.com/  
- Ayat (KSU): https://quran.ksu.edu.sa/  
- Ayah: https://ayahapp.com/  
- iQuran listing: https://apps.apple.com/us/app/iquran/id285944183  
- Retain Quran listing: https://play.google.com/store/apps/details?id=com.retainquranapp  
- Quranly listing: https://play.google.com/store/apps/details?id=com.quranly.app

> Notes: Some claims are region-sensitive or ecosystem-ambiguous and are marked **Needs verification**.
