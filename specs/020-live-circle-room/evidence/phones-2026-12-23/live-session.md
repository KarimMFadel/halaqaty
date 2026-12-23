# Live session on two phones, 2026-12-23

Karim ran it by hand. Teacher: Galaxy A52, Android 14, dark. Student: Galaxy J7 Pro, Android 9,
light. App in Arabic. A real LiveKit server (v1.8.3, development settings) and a test API built
from `1dc23a7`, which is older than the apps.

## Passed

| Check | Result |
|---|---|
| Join | Both rooms showed 2 present. The microphone started closed |
| Student speaks | Heard clearly on the teacher's phone; the queue did not change |
| Teacher mutes the student | The student's button showed closed, with the reason; the student reopened |
| Server-side unmute through the LiveKit admin API | Refused: `412`, "remote unmute not enabled". The track stayed muted |
| Chat opened with the microphone on | It stayed on |
| Voice message | Recording closed the microphone first and said so. It stayed closed after recording and after listening, and reopened when pressed |
| Mobile call ringing, then declined (A52) | The microphone closed with the reason and never reopened by itself |
| Connection lost (J7) | The room ended at "تعذر الاتصال" with "إعادة المحاولة". The microphone and chat were unavailable. Try again brought the room back with the microphone closed |
| A graded turn | Next, start, recitation of Al-Fatiha, finish, grade and note. Each step reached the student's phone |
| TalkBack, teacher's room, Arabic | The microphone button read its name and state and worked by double tap. A swipe through the room read the queue, the round and every button Karim noticed |

## Findings

1. **Live chat stops 60 seconds after the room opens.** See the cause below.
2. **Locking the phone closes the microphone.** This follows FR-017. Karim decided on 2026-12-23 that
   a lock must not close it. Switching to another app was not discussed.
3. **A listener cannot record a voice message in another app.** The room holds Android's call mode
   (`MODE_IN_COMMUNICATION`, from Android's audio log), so WhatsApp refused with "during the phone call".
4. The keyboard stays open after confirming a round and after saving a grade (A52).
5. TalkBack announces the app as "halaqaty_mobile" (`android:label`).
6. With the phone's speech set to English, TalkBack does not speak the app's Arabic text.
7. The header says "1 حاضرون" and "2 حاضرون".
8. The session card showed 12:15 for a session made at about 14:15 phone time. Cause not checked.
9. Karim still saw "مباشر" about 2 minutes after the link dropped. The time the message appeared was not recorded.

## Cause of finding 1

The server checks the realtime ticket again before every circle chat delivery, and a ticket lives
60 seconds (`authorizeCircleDelivery` in `backend/internal/chat/realtime_projector.go`; the same call
is on `main` at `b3c8768`). After that the delivery is dropped without an error, while the connection
and the push notification keep working.

Checked against the test API with one open socket: a message sent at 5 s arrived, a message sent at
70 s did not, and `notification.updated` and the ping reply still arrived. The typing check validates
the ticket the same way and was not tried. The direct-message path uses another check and was not tried.

## Not tested

- iPhone: none available.
- Calls answered, ringing silently, or from an internet calling app, and any call on the J7. Karim accepted this.
- Two teachers pressing Finish round 1 and start round 2 together; three students.
- TalkBack: the student's room, sign-in, home, account closure, progress, the English app, and large text.
- The Android audio source comparison, and QS 24, 28, 29, 31 and 64–70 except 65, in part.
- Server-side unmute on the release LiveKit configuration.

## Rerun after the session

`main` at `b3c8768`, J7, 200% text: `chat_group_flow_test`, `chat_presence_flow_test`, and
`wave2_sessions_visual_test` (320 dp, 48 pictures) pass.
