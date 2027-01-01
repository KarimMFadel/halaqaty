# Home: the words of every card

Both apps copy their Home sentences from here, so that they say the same thing (F-024). The
look is in the [approved sample](home-dashboard-sample.html) and the facts are in the
[contract](../../contracts/openapi.yaml) (`getMyHome`). Change a sentence here first, then in both apps.

- `{…}` is a value. Surah names and dates follow the app's existing helpers, with digits as elsewhere in the app.
- Counted words follow the table of [counts](#counts).
- No sentence needs the gender of a student (FR-008). The signed-in person is addressed as in the rest of the app.

## Page

| Where | Arabic | English |
|---|---|---|
| Greeting | أهلاً، {name} (no name: أهلاً بك) | Hello, {name} (no name: Welcome) |
| Sides, both roles | حفظي / حلقاتي | My learning / My circles |
| The hidden side has a live session | الآن | Now |
| Loading | جارٍ التحميل | Loading |
| Failed, title | تعذّر تحميل الرئيسية | Home could not load |
| Failed, text | تحقق من الاتصال، ثم حاول مرة أخرى. | Check your connection, then try again. |
| Failed, button | إعادة المحاولة | Try again |
| Old data after a failure | قد لا تكون هذه البيانات محدّثة | This may be out of date |

## Session block (`session`)

| State | Arabic | English |
|---|---|---|
| Coming | بعد {count} | In {count} |
| Less than a minute | بعد أقل من دقيقة | In less than a minute |
| Circle and time | {circle}، {day} {time} | {circle} · {day} {time} |
| Day, when near | اليوم / غدًا | today / tomorrow |
| Day, within a week | {weekday} | {weekday} |
| Day, later | {weekday} {date} {time} | {weekday}, {date}, {time} |
| Time reached, not started | حان الموعد، ولم تبدأ الجلسة بعد | It is time. The session has not started yet |
| Time reached, staff button | افتح التقويم | Open calendar |
| Live | الآن، الجلسة مباشرة | Now, session is live |
| Live, button | انضمام | Join |
| Nothing in 60 days | لا جلسة مقررة | No session is planned |
| Excuse waiting | عذرك بانتظار الرد | Your excuse awaits an answer |
| Excuse accepted | قُبل عذرك عن هذه الجلسة | Your excuse for this session was accepted |
| Seven days (web), read aloud | التقويم. أيام الجلسات في 7 أيام: {weekdays} | Calendar. Days with sessions in 7 days: {weekdays} |
| The same without sessions | التقويم. لا جلسات في 7 أيام | Calendar. No sessions in 7 days |

The count is in days from 48 hours, then in hours from one hour, then in minutes, rounded down.

## Learning

| Card | Arabic | English |
|---|---|---|
| Part (`assignment`) | {range} حفظ جديد / مراجعة قريبة / مراجعة بعيدة | {range}, new / near revision / far revision |
| Next parts | و{range} … | and {range} … |
| Part begun (`rest`) | بقي {range} | {range} left |
| `completes_surah_id` | بها تكتمل تلاوتك لسورة {surah} | This completes Surah {surah} |
| Button | افتح الواجب | Open assignment |
| No assignment | لم يُحدّد واجب بعد | No assignment yet |
| No assignment, text | يظهر هنا عندما يحدده معلمك | It appears here when your teacher sets it |
| Milestone, title | أقرب إنجاز | Closest milestone (tile: Milestone) |
| Half or more recited | بقي {ayahs} وتكمل سورة {surah} | {ayahs} left to complete {surah} |
| Less than half | تلوت {ayahs} من سورة {surah} | {ayahs} recited of {surah} |
| Under it | تلوت {covered} من {total} آية (total 3 to 10: آيات) | {covered} of {total} Ayahs recited |
| Weak grade, title | راجعه قبل جلسة الغد / قبل جلسة اليوم / قبل الجلسة القادمة / راجعه | Review before tomorrow's session / before today's session / before the next session / Review it |
| Weak grade | {range} تحتاج إلى مراجعة | {range} needs review |
| Improvement, title | أداؤك في الموضع نفسه (tile: أداؤك) | The same passage over time (tile: Your grades) |
| Improvement | تحسّنت في سورة {surah} {ayahs} (tile: without the Ayahs) | You improved in {range} (tile: {surah}) |
| Note | معلمك: {note} | Teacher: {note} |
| Proof | {range} بدأتها بدرجة «{first}»، وأصبحت «{last}» | {range}: from “{first}” to “{last}” |
| Steady | سمّعت في آخر {sessions} حضرتها | You recited in your last {sessions} |
| Revision, title | محفوظك | Memorized |
| Revision due | {surahs} لم تراجعها منذ 30 يومًا (two: لم تراجعهما) | {surahs} due for revision |
| Nothing due | راجعت كل محفوظك خلال 30 يومًا | All revised within 30 days |
| Revision, under the chart | سور، حسب أيام آخر مراجعة | Surahs, by days since revision |
| Journey, title | رحلتك في القرآن | Your journey |
| Complete and started | أتممت تلاوة {complete}، وبدأت في {started} | {complete} complete, {started} more started |
| Only complete | أتممت تلاوة {complete} | {complete} complete |
| Only started | بدأت في {started} | {started} started |
| Under the title (wide web) | الأجزاء الثلاثون | The 30 Juz' |
| Nothing recited | أول تلاوة تلوّن أول جزء هنا | Your first recitation colours your first Juz' here |

One complete Juz' is named (30: جزء عمّ, Juz Amma; any other: الجزء {n}, Juz' {n}); more are counted. A proof over a whole Surah
says only "سورة {surah}", "Surah {surah}".

## Circles

| Card | Arabic | English |
|---|---|---|
| All ready (`readiness`) | كل الطلاب لهم واجب | Every student has an assignment |
| Some ready | {ready} من {students} لهم واجب | {ready} of {students} have an assignment |
| Those left | الباقي: {names} | Left: {names} |
| Button | حدّد الواجب | Set assignments |
| Waiting, title | بانتظارك في كل حلقاتك | Waiting for you in all circles |
| Waiting | {things} تحتاج إلى ردك (one: يحتاج، two: يحتاجان) | {things} need your answer (one: needs) |
| Join requests | طلب انضمام / طلبا انضمام / طلبات انضمام | join request / join requests |
| Excuses | عذر / عذران / أعذار | excuse / excuses |
| Assessments | سورة بانتظار تقييمك / سورتان / سور | Surah to assess / Surahs to assess |
| Nothing waiting | لا شيء بانتظارك | Nothing is waiting for you |
| Nothing waiting, text | رددت على كل الطلبات والأعذار، وقيّمت كل السور. | Requests and excuses are answered, and Surahs are assessed. |
| The same, when `can_assess` is false | رددت على كل الطلبات والأعذار. | Requests and excuses are answered. |
| Needs you, title | من يحتاج إليك | Who needs you |
| Has recited | آخر تلاوة: {name}، قبل {days} | {name}: last recitation {days} ago |
| Never recited | {name}: لا تلاوة منذ الانضمام قبل {days} | {name}: no recitation since joining {days} ago |
| Others, tile | أيضًا: {names} | Also {names} |
| Last sessions, title (tile, or one session: {circle}) | {circle}، آخر {n} جلسات | {circle}, last {n} |
| Last sessions | تلا {recited} من {students} | {recited} of {students} recited |
| Higher than every other session shown | …، أعلى عدد | …, a new high |
| Legend | تلا / حضر فقط | Recited / Attended only |
| Good news, title | خبر جيد | Good news |
| Good news | {students} أتموا سورة هذا الأسبوع (two: أتمّا) | {students} completed a Surah this week |
| One student | إتمام سورة {surah} هذا الأسبوع: {name} | {name} completed {surah} this week |
| Surah to watch, title | سورة تحتاج إلى عناية | A Surah needing attention |
| Surah to watch | {surah} صعبة على {students} | {surah} is hard for {students} |
| Surah to watch, text | {grades} في 30 يومًا. اقترحها لجولة مراجعة. | {grades} in 30 days. Consider a revision round. |

## New account

| Where | Arabic | English |
|---|---|---|
| Waiting invitations | لديك {invitations} | You have {invitations} |
| Own join requests | {requests} بانتظار الرد | {requests} waiting for an answer |
| Discover | اكتشاف حلقة: ابحث في الحلقات العامة | Discover a circle: Search public circles |
| Invite link | لديّ رابط دعوة: افتح الرابط أو اكتب الرمز | I have an invite link: Open the link or type the code |
| Create | إنشاء حلقة: إن كنت معلمًا | Create a circle: If you teach |

## News

| Type | Arabic | English |
|---|---|---|
| `grade_posted` | وصلت درجة {range} | Grade for {range} |
| `excuse_decided` | قُبل عذرك / لم يُقبل عذرك + عن جلسة {day} | {day}'s excuse accepted / not accepted |
| `group_message` | {messages} في {circle} | {messages} in {circle} |
| `private_message` | {messages} من {person} | {messages} from {person} |
| `student_joined_circle` | عضو جديد في {circle} | New member in {circle} |
| A type above whose circle, range or decision the answer leaves out | the text of the notification list | the text of the notification list |
| Others | the text of the notification list | the text of the notification list |
| A type the app does not know | إشعار جديد | New notification |

## Charts, read aloud

A chart that only repeats its card's sentence has no text of its own.

| Chart | Arabic | English |
|---|---|---|
| Revision | عدد السور حسب الأيام منذ آخر مراجعة: {n} حتى 7، {n} حتى 14، {n} حتى 21، {n} حتى 30، {n} بعد 30 | Surahs by days since last revision: {n} up to 7, … {n} over 30 |
| Journey | الجزء {n} مكتمل / الجزء {n} بنسبة {percent} | Juz' {n} complete / Juz' {n} at {percent} |
| Last sessions | من تلا ممن حضر، من الأقدم: {recited} من {attended}، … | Recited of those who attended, oldest first: {recited} of {attended}, … |

## Counts

Where three names are not enough, the rest are a number: "{a}، {b}، {c}، +{n}".


| Word | 1 | 2 | 3 to 10 | 11 to 99 | English |
|---|---|---|---|---|---|
| Day | يوم | يومين | {n} أيام | {n} يومًا | 1 day, {n} days |
| Hour | ساعة | ساعتين | {n} ساعات | {n} ساعة | 1 hour, {n} hours |
| Minute | دقيقة | دقيقتين | {n} دقائق | {n} دقيقة | 1 minute, {n} minutes |
| Ayah | آية واحدة | آيتان (after تلوت: آيتين) | {n} آيات | {n} آية | 1 Ayah, {n} Ayahs |
| Surah | سورة | سورتان | {n} سور | {n} سورة | 1 Surah, {n} Surahs |
| Juz' | جزء | جزآن (after في or تلاوة: جزأين) | {n} أجزاء | {n} جزءًا | 1 Juz', {n} Juz' |
| Session | جلسة واحدة | جلستان (after آخر: جلستين) | {n} جلسات | {n} جلسة | 1 session, {n} sessions |
| Student | طالب واحد | طالبان (after على or من: طالبين) | {n} طلاب | {n} طالبًا | 1 student, {n} students |
| Thing | أمر واحد | أمران | {n} أمور | {n} أمرًا | 1 thing, {n} things |
| Message | رسالة | رسالتان | {n} رسائل | {n} رسالة | 1 message, {n} messages |
| Invitation | دعوة | دعوتان | {n} دعوات | {n} دعوة | 1 invitation, {n} invitations |
| Join request | طلب انضمام | طلبا انضمام | {n} طلبات انضمام | {n} طلب انضمام | 1 join request, {n} join requests |
| Excuse | عذر | عذران | {n} أعذار | {n} عذرًا | 1 excuse, {n} excuses |
| Weak grade | درجة ضعيفة | درجتان ضعيفتان | {n} درجات ضعيفة | {n} درجة ضعيفة | 1 weak grade, {n} weak grades |

## Different from the sample

The [list in the specification](../../../specs/024-home-dashboard/spec.md#differences-from-the-sample) gives the reasons.

- "Who needs you" and the new member are written without a gender.
- Nothing speaks of a recitation without a grade.
- Layan shows 14 days, not 12, because the list starts at 14.
- "And with him Omar" became "Also Omar", for the same reason of gender.
