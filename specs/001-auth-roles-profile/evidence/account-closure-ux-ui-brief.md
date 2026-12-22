# Account closure: UX and UI brief (T092)

**Status:** Approved by Karim on 2026-12-20.

**Sample:** open [account-closure-screens.html](account-closure-screens.html) in a browser. It shows every screen and its main states in Arabic and English, light and dark, at normal and 200% text. The tables below also cover states that the sample leaves out. The sample shows the planned look; it is not evidence that the app works. All names and dates in it are invented.

The rules come from [spec.md](../spec.md) (US4–US8, FR-014–FR-059) and the [contract](../contracts/account-closure.openapi.yaml). Colors, type, and spacing come from [DESIGN.md](../../../docs/engineering/design/DESIGN.md), and screen rules from [UI_UX_GOVERNANCE.md](../../../docs/engineering/design/UI_UX_GOVERNANCE.md). This brief adds no rule, endpoint, or design token.

## Choices Karim approved

The spec left room for these choices.

1. **Wording.** Arabic uses «إيقاف مؤقت» for deactivate and «حذف الحساب» for delete. English uses "Deactivate" and "Delete".
2. **Both choices look the same.** Two cards of equal size and weight. Only the last delete button is red.
3. **The name question is on the delete screen**, above the password, as two full sentences. Neither is marked as recommended.
4. **The new owner is picked from a small floating menu**, not a popup. A separate button sends the request, so a wrong tap sends nothing.
5. **"Archive when I close" is remembered only while the closure screens are open.** Nothing is archived before the last step. If the owner leaves, they mark it again. Transfer requests are saved at once.
6. **Closing ends on a full screen**, not a short message at the bottom, and it shows the erasure date and time.
7. **Accepting or declining a circle has no second popup.** The request screen already states both effects.

## Who sees what

| Person | Path | Taps from the Profile tab |
|---|---|---|
| Student, deactivate | Profile → Choose → Confirm → Closed | 3, plus the password |
| Student, delete | Profile → Choose → Confirm → Closed | 3, plus the password |
| Person who graded others, delete | The same, with the name question | 4, plus the password |
| Owner of active circles | Profile → Choose → Settle circles → Confirm → Closed | Depends on the circles. It passes three taps because each circle needs its own decision |
| Person asked to own a circle | Notification, or Circles → invitations → Request → Accept | 2 from the notification list |
| Person returning after "delete" | Sign in → Restore | 1 after signing in |
| Person returning after "deactivate" | Sign in | 0. The server restores the account and sends no sign that it did, so there is no welcome-back screen |

Back is available on every screen before the last tap, and leaving changes nothing except a transfer request already sent. The closed screen has no Back, because the account is closed.

## Screens

### 1. Profile entry

One row at the end of "Account & support", replacing "Delete account". It keeps the key `deleteAccountTile` and is not red, because it opens a choice and deletes nothing.

### 2. Choose

Shows two cards and one note. Opening it reads `GET /auth/me/closure`.

- **Not on this screen:** the password, the circle list, or any claim about what most people choose.
- If `available` is false, both cards are disabled and the reason is shown above them. Back still works.
- If `in_live_session` is true, the person can read on. The confirm screen says to leave the session first.
- The owner opens this screen from a notification about a transfer answer. It then shows the current state of their circles.

### 3. Settle circles

Only for an owner of active circles. One card for each circle, with its state and two options: hand over, or archive when I close.

| State | What the card shows | What the owner can do |
|---|---|---|
| Nothing chosen | Two options | Choose one |
| Hand over chosen | Menu of current teachers and supervisors, with their role | Pick a person, then send the request |
| Nobody can take it | A sentence that says so | Archive |
| Waiting for an answer | Name and last day | Cancel the request |
| Declined, expired, or no longer possible | What happened, without a reason or anything about the other person's account | Choose again |
| Marked for archiving | Selected option and what archiving means | Change it |
| Active session | A warning | Go to the session, or wait. Closing is refused until it ends |

An accepted circle leaves the list, because it is no longer theirs. When the list is empty, the flow continues to the confirm screen.

"Continue" works only when every circle in the list is marked for archiving. Otherwise a line above the button says what is missing. The owner may leave while waiting, and their account stays open.

### 4. Confirm deactivation

What happens, the circles that will be archived, the password, and the final button.

### 5. Confirm deletion

In this order: erasure date, what is erased, what is kept and why, circles to archive, the name question if `ask_keep_name` is true, the password, and the final button.

- The date here is calculated on the phone, so it says "if you confirm today". The exact date and time come from the server after closing.
- If the name question is unanswered, the button stays enabled. Tapping it moves to the question and shows the error there, so a screen reader user learns what is missing.

### 6. Closed

Full screen, outside the app's tabs. After deactivation it says how to come back. After a delete request it shows the date and time. "Done" opens the welcome screen. The app clears the local session and the sign-in before showing it.

It never says "deleted" about the account (FR-020).

### 7. Restore

Shown when sign-in returns `ERR_ACCOUNT_PENDING_DELETION`. It shows the date, what comes back, and what does not. "Restore account" is the main button, and "Sign out" is the second. The app keeps the sign-in until the person chooses. Success stays on the screen until they tap "Continue".

The server sends only the date before restoring, so this screen uses the phone's time zone.

### 8. Ownership request

A card in "Circle invitations", above the invitations, and its own screen with the circle, the sender, the last day, both effects, and the two answers.

- It does not say why the owner is asking.
- After accepting, the screen shows the result with a button to the circle.
- If the request is no longer in the list, it says so and offers Back.
- For a person who is already a teacher, the sentence about their role changes (see Text).

### 9. Sign-up notice

One short paragraph above the Register button, always visible, with no checkbox.

### 10. "Deleted user" label

Replaces the name of an erased person in chat, sessions, queue, attendance, grades, assessments, and progress. It uses the muted text color with a plain person icon, never an initial or picture, and it cannot be tapped. During the 30 days the real name stays, so this label also never reveals that an account is closing.

## States

Nothing here is saved for offline use. An action is never queued: a closure sent hours later would surprise the person.

| Screen | Loading | Empty | Error | Success | Offline |
|---|---|---|---|---|---|
| Choose | Skeleton of two cards | Not applicable | Message and Retry | Cards enabled | Cards disabled, message and Retry |
| Settle | Skeleton cards. Progress inside the tapped button only | No circles: go straight to Confirm | The error stays in its card. The list is read again after every refusal | The card changes to "Waiting" and is announced | Choices disabled, message and Retry |
| Confirm (both) | Progress inside the button. Fields and Back locked | Not applicable | Table below | Opens Closed | Button disabled, message. Nothing typed is lost |
| Closed | Not applicable | Not applicable | If local sign-out fails: ask to restart the app | The screen itself | Works. Needs no connection |
| Restore | Progress inside the button | Not applicable | Message and Retry. After the date: cannot restore | Stays until "Continue" | Button disabled, message. The date stays visible |
| Request | Skeleton | No longer available, and Back | Message and Retry | Result stays, with the next step | Answers disabled, message and Retry |

### When closing is refused

Every refusal leaves the account open, and the text says so.

| Answer | What the person sees | Next step |
|---|---|---|
| Wrong password | Error under the password field | Type it again |
| `401`, sign-in too old | Error under the password field | Type it again |
| `ERR_ACCOUNT_IN_SESSION` | You are in a live session | Leave it, then try again |
| `ERR_CIRCLE_SESSION_ACTIVE` | One of your circles has a live session | Return to Settle, which names the circle |
| `ERR_CIRCLES_UNSETTLED` | Your circles changed | Return to Settle with the new list |
| `ERR_CONFLICT` | Not available for this account yet | Back |
| `400`, missing answer | Error at the name question | Answer it |
| `503` or no connection before sending | Could not complete | Try again |
| Connection lost after sending | We do not know if it finished | Try again. If the server then says the session has ended, show "Check your account" |

The last case matters for deactivation, because signing in to check would restore the account. The text says so.

## Text

The text says data is erased "after" the date, because the job may finish up to 24 hours later (SC-008). Dates use the existing `localizedDayMonth` style with the year, and the same digits as the rest of the app. `{…}` marks a value.

### Choose

| Use | Arabic | English |
|---|---|---|
| Profile row and title | إيقاف الحساب أو حذفه | Deactivate or delete account |
| Card 1 title | إيقاف مؤقت | Deactivate |
| Card 1 text | خذ استراحة للمدة التي تريدها. لن يُمحى شيء، وتعود بتسجيل الدخول. | Take a break for as long as you like. Nothing is erased, and you come back by signing in. |
| Card 2 title | حذف الحساب | Delete |
| Card 2 text | يُغلق حسابك الآن، وأمامك 30 يومًا للتراجع. بعدها تُمحى بياناتك الشخصية. | Your account closes now. You have 30 days to change your mind. After that, your personal data is erased. |
| Note | إزالة التطبيق من هاتفك لا توقف حسابك ولا تحذفه. | Removing the app from your phone does not deactivate or delete your account. |
| Not available | إغلاق الحساب غير متاح حاليًا للمعلمين والمشرفين. | Closing an account is not available to teachers and supervisors yet. |

### Settle circles

| Use | Arabic | English |
|---|---|---|
| Title | حلقاتك أولًا | Your circles first |
| Intro | أنت مالك هذه الحلقات. اختر لكل حلقة ما يحدث لها قبل إغلاق حسابك. | You own these circles. Choose what happens to each one before your account closes. |
| Group label | ماذا يحدث للحلقة؟ | What happens to this circle? |
| Option 1 | نقلها إلى مالك آخر | Hand it over |
| Option 2 | أرشفتها عند إغلاق حسابي | Archive it when I close |
| Archive help | تبقى سجلاتها محفوظة، ولا تقبل نشاطًا جديدًا، ويصل إشعار إلى أعضائها. ولن تعود نشطة إذا رجعت. | Its records stay, it accepts no new activity, and its members are notified. It does not become active again if you return. |
| Menu label, empty value | المالك الجديد / اختر شخصًا | New owner / Choose a person |
| Send | إرسال الطلب | Send request |
| Send help | أمامه 7 أيام للرد، وتبقى الحلقة لك حتى يوافق. | They have 7 days to answer. The circle stays yours until they accept. |
| Nobody | لا يوجد معلم أو مشرف آخر في هذه الحلقة. يمكنك أرشفتها. | There is no other teacher or supervisor in this circle. You can archive it. |
| Waiting | في انتظار رد {الاسم} حتى {التاريخ} | Waiting for {name} to answer, until {date} |
| Cancel | إلغاء الطلب | Cancel request |
| Declined | لم يُقبل الطلب. اختر من جديد. | The request was declined. Choose again. |
| Expired | انتهت مهلة الطلب دون رد. اختر من جديد. | The request expired without an answer. Choose again. |
| No longer possible | لم يعد هذا الطلب ممكنًا. اختر من جديد. | This request is no longer possible. Choose again. |
| Active session | توجد جلسة نشطة في هذه الحلقة. لا يمكن إغلاق حسابك قبل انتهائها. | This circle has a live session. Your account cannot close until it ends. |
| Go to session | الانتقال إلى الجلسة | Go to session |
| Still waiting | بقيت حلقات لم يُحسم أمرها: {العدد} | Circles still to settle: {count} |
| May leave | يمكنك الخروج والعودة لاحقًا. سيبقى حسابك مفتوحًا، ويصلك إشعار عند الرد. | You can leave and come back later. Your account stays open, and we will notify you of the answer. |
| Continue | متابعة | Continue |

### Confirm

| Use | Arabic | English |
|---|---|---|
| Deactivation title | إيقاف الحساب مؤقتًا | Deactivate account |
| Deactivation facts | ستخرج من حسابك على كل الأجهزة. · لن تظهر في قوائم الأعضاء ولا في البحث. · لن تصلك إشعارات. · لن يُمحى شيء من بياناتك. · تعود في أي وقت بتسجيل الدخول. | You are signed out on every device. · You do not appear in member lists or search. · You get no notifications. · None of your data is erased. · Come back at any time by signing in. |
| Deactivation button | إيقاف الحساب | Deactivate account |
| Deletion title | حذف الحساب | Delete account |
| Deletion date | إذا أكدت اليوم، يُغلق حسابك الآن وتُمحى بياناتك الشخصية بعد {التاريخ}. يمكنك التراجع قبل ذلك بتسجيل الدخول. | If you confirm today, your account closes now and your personal data is erased after {date}. You can change your mind before then by signing in. |
| Erased, heading | ما سيُمحى | What is erased |
| Erased, list | اسمك وبريدك وهاتفك وبقية ملفك الشخصي · نصوص رسائلك وملفاتك ورسائلك الصوتية · أسباب أعذارك وإشعاراتك · ملاحظات المعلمين عنك | Your name, email, phone, and the rest of your profile · The text of your messages, your files, and your voice notes · Your excuse reasons and notifications · Teachers' notes about you |
| Kept, heading | ما سيبقى | What is kept |
| Kept, list | سجلات التلاوة والتقييم والحضور، دون اسمك، حتى تبقى سجلات الحلقة صحيحة · ما كتبته لطلابك من تقييمات وملاحظات، لأنه جزء من سجلهم | Recitation, grade, and attendance records, without your name, so that the circle's records stay correct · Grades and notes you wrote for your students, because they are part of their record |
| Archive heading | حلقات ستُؤرشف | Circles that will be archived |
| Password | كلمة المرور | Password |
| Password help | نطلبها للتأكد من أنك صاحب الحساب. | We ask for it to make sure this is your account. |
| Deletion button | حذف الحساب | Delete account |

The second "kept" line appears only when `ask_keep_name` is true. "Without your name" and "Teachers' notes about you" follow the answer to the name question: if the person keeps their name, the first becomes «ومعها اسمك» / "with your name", and the second moves to the kept list. The change is announced.

### Name question

| Use | Arabic | English |
|---|---|---|
| Heading | هل يبقى اسمك على سجلات طلابك؟ | May your name stay on your students' records? |
| Reason | اسم من علّم وقيّم جزء من إسناد الطالب. القرار لك، ويمكنك حذف حسابك في الحالتين. | The name of the person who taught and graded is part of a student's isnad. It is your decision, and you can delete your account either way. |
| Answer 1 | نعم، يبقى اسمي: «{الاسم}». وتبقى معه ملاحظات المعلمين عني. | Yes, keep my name: "{name}". Teachers' notes about me stay with it. |
| Answer 2 | لا، يُحذف اسمي. ويظهر بدلًا منه «مستخدم محذوف». | No, remove my name. "Deleted user" is shown instead. |
| Later | إذا أبقيته، يمكنك أن تطلب منا إزالته لاحقًا، حتى بعد محو حسابك، بالبريد الإلكتروني أو من صفحة حذف الحساب على الويب. | If you keep it, you can ask us to remove it later, even after your account is erased, by email or through the web deletion page. |
| Missing | اختر إجابة للمتابعة. | Choose an answer to continue. |

### Closed and errors

| Use | Arabic | English |
|---|---|---|
| Deactivated, title | حسابك متوقف مؤقتًا | Your account is deactivated |
| Deactivated, text | لم يُمحَ شيء. سجّل الدخول متى أردت العودة. | Nothing was erased. Sign in whenever you want to come back. |
| Closed, title | أُغلق حسابك | Your account is closed |
| Closed, text | ستُمحى بياناتك الشخصية بعد {التاريخ}، الساعة {الوقت}. للتراجع، سجّل الدخول قبل هذا الموعد. | Your personal data will be erased after {date} at {time}. To change your mind, sign in before then. |
| Done | تم | Done |
| Wrong password | كلمة المرور غير صحيحة. | The password is not correct. |
| Sign-in too old | انتهت مهلة التأكيد. أدخل كلمة المرور مرة أخرى. | The confirmation timed out. Enter your password again. |
| In a session | أنت الآن في جلسة مباشرة. غادرها ثم حاول مرة أخرى. لم يتغير شيء. | You are in a live session. Leave it, then try again. Nothing changed. |
| Circle session | توجد جلسة نشطة في إحدى حلقاتك. لم يتغير شيء. | One of your circles has a live session. Nothing changed. |
| Circles changed | تغيّرت حلقاتك. راجع القائمة ثم أكد مرة أخرى. لم يتغير شيء. | Your circles changed. Check the list, then confirm again. Nothing changed. |
| Button after a change or a live session | مراجعة الحلقات (**pending Karim's approval**) | Review circles (**pending Karim's approval**) |
| Try again | تعذر إكمال الطلب. لم يتغير شيء. حاول مرة أخرى. | We could not complete this. Nothing changed. Try again. |
| Not sure | انقطع الاتصال ولا نعرف هل اكتمل الطلب. حاول مرة أخرى. | The connection was lost, and we do not know if this finished. Try again. |
| Check, delete | ربما أُغلق حسابك. سجّل الدخول لمعرفة ذلك. | Your account may be closed. Sign in to find out. |
| Check, deactivate | ربما توقف حسابك بالفعل. إذا سجّلت الدخول فسيعود للعمل. | Your account may already be deactivated. Signing in makes it active again. |
| Offline | لا يوجد اتصال بالإنترنت. | There is no internet connection. |

### Restore

| Use | Arabic | English |
|---|---|---|
| Title | حسابك مغلق | Your account is closed |
| Text | طلبت حذف حسابك. ستُمحى بياناتك الشخصية بعد {التاريخ}، الساعة {الوقت}. يمكنك استرجاع حسابك قبل هذا الموعد. | You asked to delete your account. Your personal data will be erased after {date} at {time}. You can restore your account before then. |
| Comes back | يعود إليك ملفك ورسائلك وإعداداتك وعضوياتك الباقية. | Your profile, messages, settings, and remaining memberships come back. |
| Does not | لا تعود ملكية الحلقات التي نقلتها، ولا تنشط الحلقات التي أُرشفت. | Circles you handed over stay with their new owner, and archived circles stay archived. |
| Main button | استرجاع الحساب | Restore account |
| Second button | تسجيل الخروج | Sign out |
| Success | عاد حسابك، وأُلغي موعد المحو. | Your account is back, and the erasure date is cancelled. |
| Failed | تعذر استرجاع الحساب. إذا مر الموعد فلا يمكن استرجاعه. وإلا فسجّل الدخول مرة أخرى. | We could not restore your account. If the date has passed, it cannot be restored. Otherwise, sign in again. |

### Ownership request and notifications

| Use | Arabic | English |
|---|---|---|
| List card and title | طلب نقل ملكية حلقة | Circle ownership request |
| Request | يطلب منك {الاسم} أن تصبح مالك حلقة «{الحلقة}». | {name} is asking you to become the owner of "{circle}". |
| Last day | يمكنك الرد حتى {التاريخ}. | You can answer until {date}. |
| Effects heading | إذا وافقت | If you accept |
| Effect 1 | تصبح مالك الحلقة ومسؤولًا عنها فورًا. | You own the circle and are responsible for it at once. |
| Effect 2, supervisor | يتغير دورك من مشرف إلى معلم. | Your role changes from supervisor to teacher. |
| Effect 2, teacher | يبقى دورك معلمًا. | You stay a teacher. |
| Sender | يبقى {الاسم} معلمًا في الحلقة. | {name} stays a teacher in the circle. |
| Accept / decline | قبول الملكية / رفض | Accept ownership / Decline |
| Accepted | أصبحت مالك حلقة «{الحلقة}». | You now own "{circle}". |
| Accepted, button | فتح الحلقة | Open circle |
| Declined | رفضت الطلب. لم يتغير شيء في الحلقة. | You declined. Nothing changed in the circle. |
| Gone | لم يعد هذا الطلب متاحًا. | This request is no longer available. |
| Notice, request | طلب جديد بخصوص حلقة / افتح الإشعار للاطلاع عليه والرد. | New circle request / Open it to read and answer. |
| Notice, answer | رد على طلبك / افتح الإشعار لمعرفة التفاصيل. | Answer to your request / Open it for details. |

The phone's lock screen shows the server's generic text, which follows the same rule: no circle, no person, and nothing about closing (FR-039).

### Sign-up and label

| Use | Arabic | English |
|---|---|---|
| Sign-up notice | إذا علّمت غيرك في حلقتي، فاسمك جزء من إسناد طلابك. وإذا حذفت حسابك يومًا، فسنسألك هل يبقى اسمك على سجلاتهم. | If you teach others here, your name is part of your students' isnad. If you ever delete your account, we will ask whether it may stay on their records. |
| Label | مستخدم محذوف | Deleted user |

## Visual treatment

| Part | Component | Theme roles |
|---|---|---|
| Choice, circle, and request cards | Material `Card`, 12dp corners, 16dp padding. The whole choice card is one tap target | `surface`, `onSurface`, `outlineVariant` |
| Options and the name question | `RadioListTile` inside a card, with the group title as its label | Selected: `primary` mark and border. Never by color alone |
| New owner menu | Small floating menu that scrolls inside and closes with a tap outside, as in the v3 range screens | `surface`, `primary` check on the chosen row |
| Main button | `FilledButton`, full width, 48dp or more | `primary` / `onPrimary` |
| Final delete button | The same shape | `error` / `onError`. The only red button in the flow |
| Second button | `OutlinedButton` or `TextButton` | `primary` |
| Date block | Soft block with a calendar icon | `softFill`, `onSurface`. Not red and not gold |
| Erased and kept lists | Two headed lists with different icons, so the difference is not only color | `onSurface`, icons in `onSurfaceVariant` |
| Messages | Inline block beside its cause, with an icon and Retry | `errorContainer` / `onErrorContainer` |
| Closed, restored, and accepted results | `HalaqatyLogo`, title, text, one button | `headlineSmall`, `bodyLarge` |
| Deleted user | Text with a plain person icon | `onSurfaceVariant` |

No new shared component is needed. Section titles use `SectionHeader`.

- **Layout:** one column. Screens scroll, and the main button comes after the content, so nobody reaches "Delete" without passing what is kept. From 600dp wide, the content stays within the width the sign-in screens use.
- **Motion:** only the standard page change and the menu, 200–300ms, removed when the phone asks for reduced motion. Nothing celebrates or mourns.
- **Dark mode:** the dark roles of DESIGN.md. Check `error` with `onError` on the delete button in a screenshot.

## Accessibility and direction

- Arabic right-to-left first. Back arrow, menus, and radio marks mirror in English. Names and dates are isolated, so mixed text keeps its order.
- Targets are at least 48dp. Text grows to 200% without cutting, and long buttons wrap.
- Screen reader order follows the reading order. Titles are headings. Each circle card is read with its circle's name, for example "Cancel request, Al-Noor circle".
- A disabled Continue button is explained by the line above it.
- After an error, focus moves to the message or field. Loading, results, and changed lists are announced once.
- The password field has a show/hide button and accepts a password manager.
- No countdown, guilt, or repeated "are you sure".

## Checks before a screen is accepted

- [ ] Arabic and English, light and dark, compact phone, and 200% text, with screenshots
- [ ] Every row of the States table and of the refusal table has a widget test
- [ ] Neither name answer is selected at first, and both cards have the same size
- [ ] No text says "deleted" about an account that is only closed
- [ ] The date after closing is the server's date
- [ ] Notifications and errors name no closing account
- [ ] A screen reader can finish each path

## Open points

- **Support contact:** the "Later" sentence names the two routes, email and the web deletion page, without an address (SP-009, Karim 2026-12-22; shipped in T152). The address comes with the app name and domain; the web page is T153.
- **Teachers and supervisors:** until T140 they see "not available yet" with no other way to ask for deletion. The phases ship together, so users should not meet this, but a release without T140 would need a contact here too.
- **Closed accounts in private chat:** the message box must be off without saying why. Proposed text: «لا يمكن إرسال رسائل في هذه المحادثة.» / "You cannot send messages in this chat." T100 and T103 cover the behavior.
