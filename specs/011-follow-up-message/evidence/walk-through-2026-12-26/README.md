# Walk-through, 2026-12-26

Android 15 emulator, a temporary local server, five invented accounts that were deleted afterwards.
One ended session: Layla recited twice, Omar once with "Repeat", Maryam attended, Yusuf was absent.

| Picture | Shows |
|---|---|
| `staff-arabic.png` | The summary, Layla's report, the phone's share list, and the mark after sharing |
| `english-and-dark.png` | The same in English; the summary, the report, and the large picture in dark mode |
| `large-text.png` | Omar's report at 200% text. The report's picture does not change |
| `student.png` | The line on the circle page, and the student's own attendance only |
| `received-arabic.png`, `received-english.png` | The files a second application received |

**Checked (quickstart steps 2 to 5, 7 in part, 8, 11 and 12 in part)**

- The file received by a small test application had the same SHA-256 as the one the app wrote, in both languages. Its name was `halaqaty-report.png`, with no text beside it.
- The stored note on the grades was in neither report.
- Another program without the granted link was refused by the provider.
- With the app open, the files were still there after eight minutes and gone before twelve. A file left by a closed app, with its date set back to stand in for waiting, was gone after the next start. A file less than ten minutes old was gone after signing out.
- The server refused the new request for a student with 403.

**Found and fixed**

- The ended room did not pass the circle when the person had not joined, so staff got the old attendance page. `session_discovery_test.dart` now covers every role.

**Not checked here**

- WhatsApp on a real phone (T027), and an iPhone. The iPhone check waits with the others and includes: the share list opens, has no "Save Image" (the app has no permission text for Photos, so it is left out), and the received picture is whole.
- Deletion while another app is in front: the phone may stop the ten-minute timer, so the file can stay until the person comes back. The app deletes it on return since the review; a test covers that, not this walk-through. If the app is never opened again, the file stays in its private folder until the phone clears it or the app is removed.
- Steps 1 and 6 on the screen (the session was made through the server's own requests; corrections are covered by tests), step 9 (removed student, archived circle), step 10 (no network), and the supervisor in step 7. Automated tests cover the access rules, the missing assignment list, the archived circle, and the failed reads.
- 320 dp on a device; the widget tests cover it at 200% text.

## Gates, same day, before the independent review

| Gate | Result |
|---|---|
| Go unit, contract, integration, and performance in one run | Pass; 82.84% of `internal/` |
| golangci-lint 2.12.2, gofmt on the changed files | No finding |
| Flutter tests, analyze, format | 2632 pass; no finding |
| Kotlin tests of the temporary folder | 6 pass |
| Android debug builds, x64 and 32-bit | Pass |
| `session_summary_flow_test.dart` and `wave2_sessions_visual_test.dart` on the emulator | Pass |
| Spectral, gitleaks | Pass |

Two earlier Go runs, with several packages at once on a busy computer, had failures in packages this
feature does not change. All of them pass in the run above, one package at a time.
