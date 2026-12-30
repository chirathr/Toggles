# Security

The permission is broad, and macOS has no narrower one for changing scroll events. So the app is limited in other ways:

- **Scroll events only.** That is all it asks macOS for, so keys and clicks are never delivered to it. All it ever does
  itself is move the pointer, if Stay active is on. It has no code for typing.
- **Sandboxed.** macOS blocks network access and your files. The only exceptions are USB and serial devices, the Mac's
  sensor chip, and talking to the fan helper.
- **The headset is only asked questions**, about its battery and volume, and only while Devices is open. No other serial
  port is opened.
- **Only the mouse's control channel is listened to.** On the receiver it is separate, and carries no typing, movement or
  normal clicks. Over Bluetooth it isn't separate, so macOS wants Input Monitoring, which would allow an app to see typing
  too. Toggles asks for the control messages alone. With the receiver, this permission isn't needed, so leave it off.
- **Seeing and quitting other apps is left to a separate helper**, because the sandbox blocks both. It is an XPC service inside
  Toggles, so no other program can connect to it. It isn't sandboxed, but runs as you, not as an administrator, and only
  while Top apps is open. It lists what is running, and quits an app when you click. It is not part of the fan helper, which
  runs as an administrator and which any program can reach.
- **The app only reads the sensor chip.** Just the separate fan helper has code to write to it.
- **Hardened runtime.** Other programs can't inject code into it.
- **Signed ad hoc.** macOS recognises the app by its code hash, so a changed copy of it doesn't inherit the permission, and
  there is no signing key to steal. The hash doesn't cover the helpers inside the app; see below.
- **It stores only its own settings**: what is on, the tick size, how long to stay awake, and what is in the menu bar.
- `build.sh` refuses to produce an app that has unexpected entitlements, non-Apple libraries, or calls to a list of
  sensitive functions. That list is a safety net against mistakes, not a proof.

## What it can't protect against

**Malware that already runs as you.** The app belongs to you, so such a program could replace one of the helpers inside it, and macOS
might let the replacement use the permissions given to Toggles. Toggles therefore checks all of its own code right before it starts
the Top apps helper or Fan Helper Setup, and refuses if anything was changed. A program that swaps the file in the moment after the
check could still get through. Such a program can already read your files, and could also imitate a password prompt.

How the fan helper is kept safe is in the [guide](guide.md#fans).
