# Study: A Family Account With Child Profiles

**Date:** 2026-12-24. Web pages were read on this date unless a line says otherwise.
**Status:** On hold until after the first launch. Study only; nothing is decided or built. [Why, the screens, the message to Google and the lawyer's questions](family-account/README.md). The rule stays 13 and over ([OQ-069](../product/MVP_DECISION_REGISTER.md)), and the closed trial stays 18 and over.
**Builds on:** [Children under 13](CHILDREN_UNDER_13_STUDY.md), which holds the laws and the first look at other apps.
**Arabic summary:** [FAMILY_ACCOUNT_STUDY_AR.md](../arabic/FAMILY_ACCOUNT_STUDY_AR.md) · **Sample screens:** [family-account-sample.html](../../engineering/design/family-account-sample.html)

This is not legal advice. **Lawyer** marks a point only a lawyer can answer. **Our reading** marks a conclusion of ours, not the words of a source. "Guardian" means the adult who holds the account and has the legal right to agree for the child.

## The answer in short

**The idea works, and it is the right shape. It needs four changes.**

1. **It does not keep us outside Google's children's rules.** Google looks at who the app is made for, not at who owns the login. An "add a child" button makes children part of the audience (our reading). The app must then declare the children's ages and follow the Families policy. Apple is easier: we found no ban on child profiles in an app for 13 and over, but its privacy duties for minors apply.
2. **"The guardian is present" cannot be assumed.** A child may be alone with the phone. The app should ask for the guardian's PIN to open each live session and to leave the child's profile. Even that proves only that the guardian was there at that moment, so the other protections must work without it.
3. **Children need their own kind of circle.** Children only, teachers and supervisors we have approved, joining by approval, never one adult alone with one child, no chat for the child, and no public listing.
4. **A child is a separate person in our records,** not a label on the guardian's account. Attendance and grades then cannot mix.

**Size: large.** About eight pieces of work. Adding a name to a page is small. The cost is in consent, safety, notifications, closing accounts, and making sure that nothing is saved to the wrong child.

**When:** after the closed trial, once a lawyer has answered. **Nothing in the code needs preparing now.** One habit matters today: two people must never share one ordinary account, because their records could not be separated later.

## 1. How other apps do it

"NF" means not found on the pages read. "(s)" means seen only in a search result, because the site refused our reader. Nobody tested these apps.

| App | Who owns the account; how a child is added | Child's login or PIN; switching | What the parent sees | Two children, two devices | Chat and teachers | Consent | Growing up |
|---|---|---|---|---|---|---|---|
| **Hallow** (prayer) [1] | Guardian; up to 12 child profiles | No separate child login found. One 4-digit guardian PIN, to go back to the adult or to buy something. Not needed to enter a child's profile | NF | No device limit | NF | NF | NF |
| **Outschool** (live classes) [2][3][4] | Guardian; learner profiles | Child's login is optional. Leaving the child's space needs a sum, or the password | Schedule, messages, all learners | Same class: enrol each child, separate devices advised | Learners cannot message each other | Checked, for example with a card | Up to 18 in general |
| **Novakid** (live English) [5] | Guardian; one sub-profile per child | PIN: NF | Recordings | NF | NF | By accepting the terms | Made for ages 4 to 12 |
| **All Right** (live English) [6] | Guardian; "family profile" | Tap the child's name. PIN: NF | Lessons and achievements | NF | The guardian writes to the teacher | NF | NF |
| **Preply** (live tutoring) [7] | One account per person | No child profile | NF | The tutor decides (a tutor's answer) | NF | Ages 13 to 17 only with a parent | NF |
| **ChessKid** (chess) [8] | Guardian; up to 25 children added at once | Each child has a username and password | Report card and games | Separate logins | Guardian can turn social features off. A coach can be added | Card for paid accounts (s) | NF |
| **Lichess** (chess) [9] | A teacher can create a class account | Own login | NF | Separate logins | Kid mode turns off all communication | Under 16: kid mode, or a parent's supervision (s) | The account is handed over by adding an email. It cannot be taken back |
| **Khan Academy** [10] | Guardian adds the child (s) | Child has a username and password (s) | Progress (s) | Each child uses their own login (s) | No public posts by children | Guardian creates or approves (s) | Limits end at 13 if the birth date is known (s) |
| **IXL** (maths) [11] | Guardian; one profile per child | Guardian signs in, child picks a profile. Optional secret word | Reports by email | NF | NF | Creating the profile counts | NF |
| **Duolingo** (languages) [12] | One account per person; a family plan holds 6 | Own login | NF | Separate accounts | Limited under 13 (s) | Email to a parent (s) | A parent can ask to lift limits (s) |
| **Netflix** (family profiles) [13] | Account holder; up to 5 profiles | Optional PIN per profile | Viewing history | Allowed; the plan limits the number | None | NF | A child's profile cannot be moved out |
| **Qupil** (live Quran) [14] | Guardian adds family members | NF | Progress and lessons | NF | Live audio groups with a tutor | NF | NF |

**Store labels.** Apple shows 4+ for all of these apps we checked except Khan Academy and Netflix, which show 13+ [15]. This label describes the **content**. It is not the audience that the maker declared to Google, which is not public. A low label therefore proves nothing about an app's duties.

**What we take from them**

- Karim's idea is a known pattern. Hallow is the closest match: child profiles, one guardian PIN, and the adult keeps a normal profile.
- Apps for children normally let the **guardian** talk to the teacher.
- Hallow reopens on the last used profile [1]. That is quick, but on a shared phone the wrong child may be active.
- **No app promised what Karim asks for:** two children, one account, two live lessons at the same time. By reading our code, design A would allow it (section 5), but it must be tested.
- Lichess has the best handover: the same account, with an email added.

**What people say in public reviews.** The evidence on family accounts is **thin**.

| Point | Strength |
|---|---|
| Good, patient teachers matter most. Novakid has 4.2 from 2,622 reviews, Outschool 4.1 from 3,608 [16] | Many reviews. Some were invited or rewarded |
| A child's work was saved in the parent's account and could not be moved (Khan Academy forum) (s) [10] | A few threads, but exactly our main risk |
| It is hard to schedule siblings together (Outschool, 2024) [16] | One review |
| Visitors in a live session could not be muted (Qupil) [14] | One review |

We found almost nothing from teachers about family accounts, and we read no Arabic reviews.

## 2. The stores: does the expectation hold?

### Google Play: no

- If children are one of the audiences, the whole app must follow the Families policy [17].
- Google may check the declared audience itself, and pictures or words inside the app count. A false declaration can lead to removal or suspension [17].
- Neither of the two policy pages has an exemption for an account that a parent holds [17][18].
- **Our reading:** a screen that says "add a child" and a room made for children to recite in show that children are an audience.

| Way to do it | Does it work? |
|---|---|
| Write "13+" and add child profiles quietly | **No. Refuse this.** The app could be removed |
| Declare the children's ages and follow Families | **Yes, by the text.** This is what we recommend |
| Child profiles only for ages 13 to 17 | Easier with Google, but it does not serve the children Karim means. Egypt still asks for a guardian's consent |
| The child recites to the guardian at home, and the guardian writes a private note | Probably needs no change to the audience, but it is not a live circle |

**What declaring children's ages asks of us** [17][18]

1. Choose only the age groups that we really serve. Google's groups are 5 and under, 6 to 8, 9 to 12, 13 to 15, 16 to 17, and 18 and over.
2. An adult action, such as a PIN, before a child can share personal information. We treat the child's live voice this way (our reading).
3. A short reminder about staying safe online before the child shares anything freely.
4. The guardian can switch these features off.
5. Never send advertising or device numbers from children. We have no advertising package today. The final build must be checked.
6. Tools that are not approved for children may be used only behind a neutral age question, or if they collect nothing from children. In our design only the adult signs in. **Not verified** for our sign-in, notification and audio tools.
7. An app mainly for chatting with strangers may not target children. Halaqaty is a class with a known teacher, and children's circles are closed and have no chat (our reading).

**The safe path is a "mixed audience".** Halaqaty is for everyone who memorises, from children to people over 60. Google allows an app to choose adult and child age groups together. For us that means 6 to 8, 9 to 12, 13 to 15, 16 to 17, and 18 and over. The whole app then follows the Families policy, but it does not have to become a children's app.

**One warning remains.** Google's advice says that direct contact between users may not suit ages 9 to 12 [18]. It is advice, not a ban, but a reviewer may raise it. The advice for ages 6 to 8 does not mention this point; that is not permission. A younger child also depends more on the guardian, so the rule that the guardian sits beside the child matters more. It should be written in the terms as well, but the terms alone do not remove our duties. We can ask Google before building. We found no formal approval in advance.

### Apple: mostly yes

- Stay outside the optional Kids Category. Do not write or suggest that the app is mainly for children [19].
- The privacy duties for minors still apply, and a PIN is not legal consent [19].
- "For 13 and over only" in our terms would contradict child profiles. The words must change to: "An adult holds the account. A child takes part only through it."
- Apple offers a 30-minute appointment where we can ask [20].

## 3. The laws, in short

The [earlier study](CHILDREN_UNDER_13_STUDY.md#the-rules) has the detail. What matters for this plan:

- **Consent is needed, and must be proved.** Egypt asks for a guardian's consent up to 18, in writing below 15. The method must be accepted by its Data Protection Center. A tick on a screen may not be enough. **Lawyer.**
- **A child's voice is personal data** when it is recorded [21]. We do not record. We found no clear rule for live sound that is never stored. **Lawyer.**
- **The guardian types the child's data, but the voice comes from the child** [21]. Holding the account does not remove the duty.
- **Egypt's time to comply seems to be over.** On a strict reading it ended on 1 November 2026. One law firm says the Center might count to the end of 2026. We could not confirm that licences are being issued [22]. **Lawyer.**
- **Other countries, from the earlier study.** Saudi Arabia: the legal guardian consents, and the app must check who that is; the text gives no age. European Union: a parent consents below an age between 13 and 16, by country. United States: a parent consents below 13, in a way that can be checked. So start with one country and add each new one by decision.
- **A grandparent may not be able to consent.** Karim's idea lets a grandfather or grandmother open the account. That is fine for daily use, but legal consent may belong to the father or another legal guardian. **Lawyer.**

## 4. Is the guardian really there?

Not always. A family may start with the parent in the room and stop after a week.

| What can happen | Protection |
|---|---|
| The child picks up the phone and joins alone | The guardian's PIN opens **each** live session from the child's profile |
| The guardian opens the session and leaves | The app cannot know. It says so honestly. The other rules must keep the child safe |
| The child opens the guardian's chats or settings | The PIN is needed to leave the child's profile |
| The child goes to a brother's or sister's profile | The PIN is needed here too, because this is how grades reach the wrong child |
| The child picks up the phone while the adult's profile is open | In a family with children, the adult's profile asks for the PIN after a short time away |
| The child knows the PIN | Simple PINs are refused, attempts are limited, and the account password resets it |
| A guardian's chat message appears on the screen while the child uses the phone | Hide the message text while a child's profile is open |

**Leaving a live session never needs the PIN.** A child who feels uncomfortable must be able to leave at once. After a lost connection, returning within about five minutes does not need it either.

**The server must check the PIN,** not only the phone. The server keeps it protected, counts wrong attempts, and refuses to open a child's profile or a live session without a fresh approval. If the adult's own profile is open and unlocked, choosing the child there is enough. The PIN does not protect against a person who has the account password or a changed copy of the app.

**Is a PIN enough?** It is enough to stop a young child from leaving the profile. It is **not** enough for safety. A PIN stops a young child, not a determined one, and it does not control the rest of the phone.

So the child must be safe **even when alone**:

- **Who may teach:** only teachers **and supervisors** whom staff have approved for children. Every way to become staff of a children's circle checks this: invitation, change of role, transfer and takeover. Removing the approval removes the person from children's circles and live rooms at once. The first trial uses one teacher we know. A background check, and who may do it: **Lawyer**.
- **Which circle:** a separate "children's circle". Students are children only, the only adults are its approved teachers and supervisors, joining always needs approval, and it is never listed publicly. A parent and a child who both memorise are in different circles.
- **Never one adult alone with one child.** Both microphones stay closed until a second child or a second approved adult is in the room, and close again if they leave. The server enforces this. A guardian beside the child is good, but the app cannot check it, so it does not count.
- **Messages:** the child has no chat. The teacher writes to the guardian. In the first version there is no group chat in a children's circle.
- **What others see:** a first name or nickname and a letter. No photo, no age, no surname. Teachers and supervisors see "child", the year of birth, and the guardian's name.
- **Reporting:** the child has one large "leave" button. The guardian reports or blocks from their own profile, and the report records which child it is about. **Today's code does not allow this**, because both people must be in the same circle, and the guardian is not in a children's circle. The same is true for messages with the teacher. Both need a new rule, and reporting must work before any child joins.
- **After a report about a child:** the adult is suspended from children's circles until staff finish. Staff read it the same day (our suggestion; other reports keep 48 hours, OQ-073).
- **Grown-ups who listen:** the guardian listens on the child's device. A second hidden listener is not allowed, because other families did not agree to it.

## 5. Who is "the person" in our records?

Today, one sign-in is one user. We compared three designs with the real code.

| Area | A. The child is a user without a login, linked to a guardian | B. A separate "child profile" table | C. A hidden sign-in account for each child |
|---|---|---|---|
| Sign-in | One new check | A new kind of person everywhere | Unchanged, but the phone signs the guardian out |
| Sessions and devices | The child gets their own session on that device | New kind of session | Normal |
| Roles and permissions | Refuse adult actions for a child | Rewrite | Refuse adult actions |
| Membership, queue, live room | Works | Rewrite | Works |
| Attendance, grades, next assignment | Works | Rewrite; about 20 tables change | Works |
| Chat, report, block | Works; needs new rules | Rewrite | Works; needs new rules |
| Notifications, quiet hours | Add "which person" | Rewrite, and add it | Only the active child receives them |
| Staff closing an account (F-022) | Needs a path for a child | A second system | Works |
| Closing, erasing, export | Needs a path for a child | A second system | Must close all together |
| Terms and birth year | Guardian's consent is stored | Same | Same |
| Activity log | Must record both the child and the guardian's account | Same | The guardian is hidden |
| Growing up | Add an email to the same person | Move all the history | Add an email |
| Work | **Large** | **Very large** | Medium to large |

**Recommendation: A.** The database already allows a user without an email or a sign-in ID. A child can join, recite and be graded with the same code as any student. C needs our server to issue a sign-in token for each child. This goes against the boundary in [ADR-009](../../engineering/architecture/adr/ADR-009-firebase-device-sessions.md), which leaves sign-in to Firebase. A also needs a small change to ADR-009: a child's session is opened under the guardian's sign-in, because the child has none.

**One important detail.** Choosing a child must open a **separate session for that child on that device**, and the server must check the guardian's link on every request. Sending only "I am acting for Yusuf" with the guardian's session would break live events and notifications, and would make mistakes easier.

### Two devices at the same time

| Question | Today | With design A |
|---|---|---|
| Can one account be signed in on two devices? | Yes, there is no limit | Same |
| Two family members in two live circles? | Not possible, one account is one person | **Works by reading the code.** Each has their own identity in the audio room. Not tested |
| Two siblings in the **same** circle? | Not possible | Works on two devices, each sibling with their own turn. They should wear headphones, or one device will hear the other |
| The **same** child on two devices? | The second device pushes the first one out | Same, but the app must explain it |
| Two people live on one phone? | One room per phone | Same. The first must leave before the second joins |
| Lock-screen notice | Shows the live session | Safe, if switching person first leaves the room |
| Notifications | They do not say who they are for | They must carry the person. A tap asks to switch, with the PIN |

The limits on requests are counted for each internet address, so a family shares one limit. Test this with three devices.

**A family with one phone** and two children in the same circle is common. In the first version, the children take turns: one leaves, the other joins. This has a cost today: a child who first joins more than 10 minutes after the start is marked late, and a locked room refuses a person who has not joined before. Ask the first teacher whether this is good enough.

### Never save a grade to the wrong child

1. The live session belongs to a chosen person from the first moment. The server saves everything to that person, not to "whoever is active now".
2. The child's name and letter are always at the top of the screen.
3. Before joining, the app says: "Attendance and grades will be saved for **Yusuf**." Nobody is chosen in advance.
4. After the app is closed and opened again, it stays in the last child's profile and asks "Are you Yusuf?". Anyone else needs the guardian's PIN. Only the guardian sees the list of family members.
5. Changing person clears everything on the screen and starts again.
6. The teacher hears the voice and sees the name. If it is the wrong child, the child leaves and the right one joins **before** the grade. The teacher then corrects the attendance of the first child, and opens the room if it was locked.
7. A mistake found later: today a teacher can correct attendance, and can change a grade or note where the session allows it. Nobody can remove a recitation or move it to another child, so it would stay in the wrong record. We recommend a small **"cancel this recitation"** action in the first version, with a reason and a record of who did it. The right child then recites again or is marked by hand. Moving a recitation waits.

## 6. Daily use

- **Joining a circle.** The guardian opens the link or code, chooses which child, and asks to join. The teacher sees "child, born 2016, guardian: Ahmad" and accepts. A child's profile cannot open a link by itself.
- **Limits.** Each child has their own limit of 10 circles. A guardian can add up to five children (our suggestion).
- **Calendar.** The first version shows each child's next session on the family page. A full family calendar comes next. It shows everyone with names and colours, and warns: "Yusuf and Maryam overlap. You need two devices." It never blocks a clash.
- **Notifications.** The guardian receives them on their devices, with the child named inside the app. Showing the child's name on a locked screen is a privacy choice for the guardian. Quiet hours start as a copy of the guardian's.
- **The adult who also memorises** keeps their normal profile, circles and chats. Nothing changes for an adult without children.
- **The relation word** (father, mother, grandfather, grandmother, other guardian) is only shown to the teacher. It gives no rights. Consent is a separate step.

## 7. The life of a child's profile

| Case | First version | Later |
|---|---|---|
| Two guardians | One guardian only | The first guardian invites a second one |
| Separated parents | The app does not judge between parents. Staff may pause a profile when there is a dispute. **Lawyer** | A clear process |
| A wrong adult adds a child | The guardian declares their right, and the known teacher confirms the family before accepting. No one can search for a child by name | A stronger check, as the lawyer advises |
| The child reaches 13 | Nothing happens by itself | The guardian may hand over the profile by adding the child's own email. The history stays, because it is the same person. The full date of birth is asked again and checked to the day, as at sign-up. Egypt's consent up to 18 still counts |
| The child reaches 18 | Staff help by hand; rare in a small trial | The person decides alone |
| Removing a child, or withdrawing consent | The profile stops at once. The name and personal details are erased after 30 days, as for any account. The circle's history stays as "deleted user" (OQ-056). **Lawyer:** is this allowed for a child, and is 30 days too long? | Same |
| The guardian pauses or closes the account, or staff close it (F-022) | The children's profiles pause with it, and return if it is reversed. The app shows this first. After erasure they are erased too. A child's profile never stays open without a guardian | Hand the child to a second guardian first |
| Lost or stolen phone | Signing out ends the children's sessions on that device and stops their notifications there. A new password ends **all** sessions that the guardian opened for children, stops their notifications, and removes them from live audio at once. **None of this happens by itself today** | Same |

Removing or pausing a child's profile, for any reason, also ends all its sessions, stops its notifications, and removes it from live audio at once.

We store only the year of birth. The day is checked once when the child is added, and again at handover. Screens show the year, not an exact age, because a year alone cannot give one.

## 8. How big is it?

**Large.** The facts from the code. Counts are approximate and were taken just before F-022 was merged; it added a few more.

- About 34 tables point to a user. In design A they stay as they are. We add one table for the link, a few columns, and a place for the consent.
- About 124 of 131 server routes need a signed-in person. Each one needs a rule: allowed for a child, or refused. Refused is the default.
- All 9 parts of the phone app depend on who is signed in, and some keep old data when the person changes.
- F-022, merged on 2026-12-24, closes accounts by their sign-in ID. A child has none, so staff **could not close a reported child** without a change.

| Part | Weight |
|---|---|
| Adding a child, family page, choosing who | Small |
| Attendance, grades, queue, next assignment | Small, because they already work per person |
| Sessions, permissions, refusing adult actions | Medium, and sensitive |
| Safe switching on the phone | Medium |
| Notifications that say who they are for | Medium |
| Children's circles, teacher approval, messages to the guardian | Medium |
| Microphone rule in the live room | Medium, and sensitive. Today the server can mute, but cannot take back the permission to speak |
| Consent, closing, erasing, staff actions | Medium to large, and sensitive |
| Lawyer, Google and Apple, policies | Outside the code, and it can take the longest |

## 9. Main risks

| Risk | How serious | What reduces it |
|---|---|---|
| A child is harmed by an adult in a circle | Highest | Approved teachers and supervisors, children-only circles, no chat, microphones closed when one adult and one child are alone, fast reports, start with one known teacher |
| A lost or stolen phone keeps a child's profile open | High | End all children's sessions with the password (section 7) |
| No valid consent or licence | High | Lawyer first. No child's data before that, also in a trial |
| Google rejects or removes the app | High | Declare honestly, ask before building, test with a closed group |
| A grade is saved to the wrong child | Medium | Section 5 |
| A child uses the adult's powers, or one family reaches another family's child | High, but technical | Check on every request, refuse by default, attack review |
| The first release is delayed | Medium | No work on this before the trial ends |
| Few families want it, or parents do not stay | Unknown | Ask during the trial, before building |

## 10. The plan, in small steps

| Step | What | Who | Done when |
|---|---|---|---|
| **0. Now** | No code. Keep one ordinary account per person. Keep children out of the store page | Karim, sessions | It is already so |
| **1. During the closed trial** | Ask the teacher and a few parents five questions (below). Show parents the sample screens. No child uses the app. The teacher may already share a follow-up message with a parent once F-011 is built; see if that alone answers most of the need | Karim | We know if they want it, and which ages |
| **2. Permission** | Ask the lawyer the questions below. Ask Google and Apple in writing | Karim, with drafts from a session | We have answers, a registered body if the lawyer says one is needed, and a lawful place for the data and the sign-in service. If not, stop here |
| **3. Decide** | Change OQ-069, choose ages and rules, then Spec-Kit and an ADR | Karim | Approved specification |
| **4. Build version 1, switched off** | About eight pieces, in the order below | Sessions | Attack review and Karim's review passed |
| **5. Family trial** | One known teacher, 3 to 5 families, one country, written consent, a closed test group | Karim | Four weeks without a safety problem or a wrong grade |
| **6. Open slowly** | New store declarations, policies and terms. Approve teachers one by one | Karim | Stores accept it |
| **7. Later** | Family calendar, second guardian, handover, more countries, dar or mosque | — | One decision each |

**Version 1 contains:** add and remove a child · consent · choose who is using the app · guardian PIN · ask to join a children's circle · live session, attendance, grades and next assignment for the child · approved staff and the microphone rule · cancel a wrong recitation · the guardian can report and block · notifications that name the person · closing and erasing.

**To keep it small:** with one known teacher, staff mark the approved teacher and the children's circle on the server, with no new screens. Messages between teacher and guardian inside the app can also wait, if the families already have a way to talk.

**It does not contain:** family calendar, second guardian, handover to the child, a child's own login, chat for children, photos, public children's circles, or moving a recitation between children.

**Order of building:** (1) the child as a person, with consent; (2) the child's session, the PIN on the server, the refusal rules and the log; (3) closing, erasing, lost phone and staff actions; (4) children's circles, approved staff, the microphone rule, and the guardian's right to report; (5) notifications, and cancelling a recitation; (6) family page, choosing who, and the PIN screens on the phone; (7) join and live room on the phone; (8) test with two and three devices, then attack review.

**Five questions for the teacher and parents**

1. How old are your students, and on whose phone do they recite?
2. Does a parent sit beside the child? For the whole session?
3. Do brothers and sisters recite in the same circle? On one phone?
4. What do you write to parents today, and where?
5. Would you use an app that needs the parent's PIN for every session?

**New questions for the lawyer** (the [earlier list](CHILDREN_UNDER_13_STUDY.md#questions-for-a-lawyer) still stands)

1. Can a grandparent consent, or only the legal guardian?
2. Is a tick with a stored date and text accepted as written consent? If not, what is?
3. Is live sound that is never stored a child's personal data?
4. What must we do when separated parents disagree?
5. What must we do when an adult is reported about a child, and whom must we tell?

## 11. Decisions only Karim can make

None is needed before the trial. The first one opens the others.

| # | Decision | Recommendation |
|---|---|---|
| 1 | **Do we follow Google's Families policy openly, instead of relying on "13+"?** | **Yes.** Without it, the idea does not work on Google Play |
| 2 | Which ages come first? | From 6 years. Changed on 2026-12-24 after Karim's input: children under 9 are the main need, because parents want them to start before school and sports take their time. This study first suggested 9. Under 6 is a separate Google group and waits. The lawyer and Google must accept it first |
| 3 | Are circles for children separate from adults, with the microphones closed when one adult and one child are alone? | Yes to both. The second rule means a session with one child needs a supervisor |
| 4 | Is the guardian's PIN needed for every live session? | Yes in the first version. Look again after the family trial |
| 5 | Who may add a child? | Any adult may hold the account, but consent comes from the legal guardian, as the lawyer explains |
| 6 | Who approves teachers and supervisors of children, and answers reports? | Karim, for one known teacher. A named second person before more teachers join |
| 7 | When does it start? | After the closed trial, and after steps 1 and 2 |

## 12. Not verified

- How Google will judge this exact case. Only Google can say.
- Whether our sign-in, notification and audio tools are acceptable for children. LiveKit's own privacy policy says its services are not directed at children [23]. Our plan is to run it ourselves, but this needs a check.
- Two family members on two devices. This comes from reading the code, not from a test.
- Everything marked (s) in the table, and all other apps in real use.
- The laws: as in the earlier study. We did not read Egypt's regulations in official Arabic.

## 13. A note about today

The store review (SP-010) treats 13 and over as outside Google's Families policy. Google says that "children" can mean different ages in different countries, and asks developers to check local law for users under 21 [17][18]. If Egypt counts people under 18 as children, that sentence is too certain. The closed trial is for adults, so it is safe. Look at this again **before the public release**. This study changes nothing there.

## 14. Review of this study

An attack review ran on the written study on 2026-12-24. Three reviewers who did not write it worked separately. Their scores count checks that passed fully or partly.

| Reviewer | First score | Main findings | After the fixes |
|---|---|---|---|
| Tech lead (security and code) | 68% | Where the PIN is checked; the guardian could not report; access after a lost phone | 95% |
| Team leader (requirements, sources, store rules) | 76% | "No one-to-one" was promised but not enforced; two earlier conditions were missing | 95% |
| UX designer (flows, sample, child safety) | 56% | The sample opened the wrong child; a child needed the PIN to leave | 94% |

All findings marked "must fix" and "should improve" were applied. The reviewers' agreement is advice, not approval.

## Sources

All read on 2026-12-24.

| No. | Source |
|---|---|
| 1 | [Hallow, Kids Profiles](https://help.hallow.com/en/articles/15925276-kids-profiles-overview-faq) |
| 2 | Outschool: [several learners in one class](https://support.outschool.com/en/articles/2186663-enrolling-multiple-learners-in-the-same-class), [learner access](https://support.outschool.com/en/articles/830377-manage-your-outschool-account-login-options-and-learner-access), [learner space](https://support.outschool.com/en/articles/4715673-accessing-the-learner-space-classroom) |
| 3 | Outschool: [using it as a parent](https://support.outschool.com/en/articles/2086860-how-to-use-outschool-as-a-parent), [mobile app](https://support.outschool.com/en/articles/11944008-outschool-mobile-app-support) |
| 4 | [Outschool, privacy](https://outschool.com/privacy) |
| 5 | [Novakid, terms](https://cdn.novakidschool.com/terms_applications/Terms_Global_01_12_2025.pdf) |
| 6 | All Right: [family account](https://help.allright.com/en/articles/5751235-family-account), [personal account](https://help.allright.com/en/articles/5977939-personal-account) |
| 7 | Preply: [several students in one home](https://preply.com/en/question/multiple-students-in-one-household-70224) (about five years old), [terms](https://termsofuse.preply.com/terms_of_use/en_TermsOfService.pdf) |
| 8 | ChessKid: [add a child](https://support.chesskid.com/en/articles/8871815-how-do-i-add-a-kid-to-my-adult-account.md), [social features](https://support.chesskid.com/en/articles/8862982-how-can-i-manage-my-kid-s-friends-and-social-features.md), [progress](https://support.chesskid.com/en/articles/8863301-how-can-i-see-my-kid-s-progress.md), [guardians](https://support.chesskid.com/en/articles/8868085-connecting-with-kids-guardianship); (s) [privacy](https://www.chesskid.com/legal/privacy) |
| 9 | Lichess: [class accounts and handover, the app's own text](https://raw.githubusercontent.com/lichess-org/lila/master/translation/source/class.xml); (s) [terms](https://lichess.org/terms-of-service) |
| 10 | Khan Academy: [children's accounts](https://blog.khanacademy.org/parents-can-now-create-accounts-for-their/) (old post); (s) [create child accounts](https://support.khanacademy.org/hc/en-us/articles/202262994-How-do-I-create-child-accounts-), [turning 13](https://support.khanacademy.org/hc/en-us/articles/115002553431-Does-my-child-account-automatically-update-to-an-adult-account-when-I-turn-13-years-old), [several children](https://support.khanacademy.org/hc/en-us/community/posts/10665167004301-Having-multiple-kids-in-my-account-each-with-his-own-course-track), [moving progress](https://support.khanacademy.org/hc/en-us/community/posts/360060794412-Transfer-progress-to-child-account) |
| 11 | [IXL, children's privacy](https://www.ixl.com/privacypolicy/servicechildrenprivacypolicy) |
| 12 | Duolingo: [family plan](https://blog.duolingo.com/plus-family-plan); (s) [privacy](https://www.duolingo.com/privacy) |
| 13 | Netflix: [profiles](https://help.netflix.com/en/node/10421), [profile lock](https://help.netflix.com/en/node/114277), [viewing history](https://help.netflix.com/en/node/264), [devices](https://help.netflix.com/en/node/24926), [moving a profile](https://help.netflix.com/en/node/124844) |
| 14 | [Qupil on the App Store](https://apps.apple.com/us/app/qupil/id1625563168), with reviews |
| 15 | App Store pages: [ChessKid](https://apps.apple.com/us/app/id629375826), [Lichess](https://apps.apple.com/us/app/id1662361230), [Duolingo](https://apps.apple.com/us/app/id570060128), [Khan Academy](https://apps.apple.com/us/app/id469863705), [IXL](https://apps.apple.com/us/app/id693689912), [Outschool](https://apps.apple.com/us/app/id1594191740), [Novakid](https://apps.apple.com/us/app/id1475232382), [Netflix](https://apps.apple.com/us/app/id363590051), [Hallow](https://apps.apple.com/us/app/hallow-prayer-meditation/id1405323394) |
| 16 | Trustpilot: [Novakid](https://www.trustpilot.com/review/novakidschool.com), [Outschool](https://www.trustpilot.com/review/outschool.com); [Outschool reviews on the App Store](https://apps.apple.com/us/app/outschool/id1594191740) |
| 17 | [Google Play, Families policy](https://support.google.com/googleplay/android-developer/answer/9893335?hl=en) |
| 18 | [Google Play, target audience](https://support.google.com/googleplay/android-developer/answer/9867159?hl=en) |
| 19 | [Apple, App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/) (1.3, 2.3.8, 5.1.4) |
| 20 | [Apple, App Review](https://developer.apple.com/distribute/app-review/) |
| 21 | [US Federal Trade Commission, COPPA questions](https://www.ftc.gov/business-guidance/resources/complying-coppa-frequently-asked-questions) |
| 22 | [CMS law firm, Egypt, 13 January 2026](https://cms.law/en/are/legal-updates/egypt-s-pdpl-executive-regulations-issued-one-year-compliance-countdown-begins) |
| 23 | [LiveKit, privacy policy](https://livekit.com/legal/privacy-policy) |
