# Real voice from a locked phone, 2026-12-24

Karim spoke into the phone and listened on the computer. Student: Galaxy J7 Pro, Android 9, 32-bit,
profile build of `main` at `e73e7a7`. Teacher: the Android 15 emulator, playing through the
computer's speakers. Disposable API, database and LiveKit on the same computer, over USB.

| Check | Result |
|---|---|
| Voice with the screen locked | Karim heard it clearly |
| Screen off | 39 samples over four minutes, with the screen on for a few seconds about one minute in. The longest stretch without a break was about three minutes |
| Recording | Never stopped: one recording from 06:48:28 until Karim closed it at 06:56:22 |
| Sound reaching LiveKit | About the same rate with the screen on and off; one of the 39 samples was lower |
| Lock screen | Showed the microphone icon |
| One round without a grade, one with | Turn called, "دورك الآن", grade and note on the student's screen, session ended for both |

The phone was told that it was unplugged (`dumpsys battery unplug`) while the cable stayed in.

## Not tested

- A phone really off its cable, Samsung's battery saver, or more than about three minutes with the screen off.
- Wi-Fi or mobile data for the sound: it went over the USB cable.
- Any other phone.
