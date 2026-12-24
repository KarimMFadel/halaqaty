# Does the app follow the person's own settings? Audit of 2026-12-24

Karim decided on 2026-12-24 that everything a person sees follows their own settings, language first ([decision register](../../management/product/MVP_DECISION_REGISTER.md)). This is what a read of the code found on that day. The language problems marked **Fixed** were fixed in the same change (F-008 T114, T115).

## Fixed

| Where | What was wrong |
|---|---|
| Every push, 19 types (`backend/internal/notifications/`) | Always in English on a locked phone |
| Create account | "Arabic" was preselected on an English form, and the app then turned Arabic |
| App start | The phone's language showed until the profile loaded, and stayed while offline. The profile language is now kept on the device until logout, also when the app starts offline |
| Sign-in, registration, profile and circle forms | Raw English server or Firebase text, also in Arabic |
| Notification settings | Six types showed a technical name such as `circle_join_requested` |
| Chat | "typing" was in English with a technical ID; the pinned-messages limit was in Arabic only |
| Changing the language | Leaving Profile before the server replied kept the old app language |
| Session title nobody wrote | "Circle Session" in English for Arabic readers (home, calendar, schedules, one-off form) |
| A person without a name | "Member" in English in dialogs, the live room, requests, and screen-reader labels |
| Quiet hours of a person who never chose a time zone | They ran on universal time: in Cairo, 22:00–07:00 became about 00:00–09:00. The phone's zone is now saved (F-008 T116, a later change) |
| Logo label and app name in recent apps | Always "Halaqaty" |
| Arabic notification wording | Four awkward sentences and one title that named a "group" instead of a circle |

## Needs Karim

Not language, or a product choice. Nothing here was changed. Item 1, the quiet-hours time zone, has since been fixed and moved to the list above.

| # | Finding | Recommendation |
|---|---|---|
| 2 | Chat read times, notification times, and the closing and ownership dates use the phone's zone, not the profile's | Use the profile zone everywhere, as the calendar does |
| 3 | Schedule forms take "tomorrow" and the earliest date from the phone's zone, and "Joined" shows the server's date | Fix with item 2 |
| 4 | There is no light/dark setting; the app follows the phone, and Profile says it is not built yet | Keep following the phone for the first release |
| 5 | Times are 12-hour in some screens and 24-hour in others; dates have several forms; a few Arabic texts use ٥ while the rest use 5 | Choose one form for each language, then one clean-up |
| 6 | Welcome, sign-in and password reset have no language choice; they follow the phone | Add a small language choice on Welcome |
| 7 | A new circle's language starts as Arabic, also in the English app | Keep: most circles are Arabic, and the teacher can change it |
| 8 | After an owner's account is deleted, the push says so, but the app's list shows only the ordinary archive text to members, teachers and supervisors | Give this notice its own type later |
| 9 | The Arabic app name is «حلقتي» on the phone and the logo, but «حلقاتي» on Welcome and in the age text | Use «حلقتي» everywhere once the name is settled |

## Smaller notes

- The profile language now also selects the push text. List it in the privacy policy and the store data forms (SP-008).
- The name of the Android channel for ordinary pushes comes from Firebase and follows the phone's language. It shows only in the phone's own settings.
- The app name under the icon and the iPhone microphone question follow the phone's language; the systems allow nothing else.
- Foreign cities in the time zone list, and `YYYY-MM-DD` in two Arabic field labels, are in Latin letters.
- If the server refuses a field that a form does not show, the form shows no message. This was so before.
- `ChatDeliveryStatusView` has English-only text, but no screen uses it.

## Fine

- Notification switches are checked before the first push, and quiet hours before each device. Alerts inside the open app follow the switches.
- The password reset email is sent in the app's current language.
- The live-session notification and its channel name come from the app in its language.
- The server sends no other email, and there is no account-deletion web page yet. The planned erasure email (SP-007) must follow the profile language.
- A language change in Profile is saved and applied at once.
- Colours follow light and dark.
