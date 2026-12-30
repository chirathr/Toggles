# Toggles

One small menu bar app for macOS, instead of several. It looks after your mouse, headphones, battery and fans, and uses
almost nothing while its panel is closed. No network access, no updater, no third-party code.

<img src="docs/toggles.jpg" alt="Toggles: its panel in light mode with Devices open, and in dark mode with the details of the Mac and Network open">

## What it does

- **Mouse wheel:** reverses it but not the trackpad, and makes every tick scroll the same distance
- **MX Master:** the thumb button opens Mission Control
- **Batteries:** Bluetooth devices from any maker, mice on a Logitech Bolt receiver, and Sony INZONE H7 and H9 headsets
- **Keep awake:** for a set time or until you turn it off, and can keep you shown as active
- **This Mac:** battery, temperature, power and memory in the menu bar, and more in the panel
- **Top apps and network:** what uses the most CPU and memory, the network speed and the local IP address
- **Fans:** runs them earlier under heavy work, with an optional helper

[The guide](docs/guide.md) explains each part.

## What you need

- A Mac with Apple silicon and macOS 15 or later. It is only tried on an M3 Pro with macOS 27. On other chips the temperature may show "–", and Cool isn't offered.
- Xcode, or only its Command Line Tools: `xcode-select --install`. It is only tried with Swift 6.4.

## Install

In the folder with the code:

    ./install.sh

This tests, builds, installs and opens the app. It takes a minute or two and needs no password. Most of Toggles works right away. Two things
need your permission:

**The mouse wheel and Stay active**

1. Open System Settings → Privacy & Security → **System & App Protection Override** (called Accessibility before macOS 27).
2. Click **+** and add Toggles. If macOS asks, choose **Override System Protections**, not individual apps.
3. Wait about 15 seconds, or open the panel. If it still asks for permission, quit Toggles and open it again.

**The thumb button over Bluetooth** (not needed with a USB receiver)

1. In the panel, open **Devices** and click **Allow…** under the mouse.
2. Turn on Toggles under Input Monitoring.

Quit other apps that reverse scrolling or control the same mouse, such as Logitech Options+.

**To update,** run `./install.sh` again. If the code has changed, remove the old Toggles entry from the first list and add it again, and turn Input Monitoring
off and on.

**To remove it,** first remove the fan helper in Settings, if you installed it, and turn off Start at login. Then quit, run
`tccutil reset All local.toggles`, and delete the app. Its settings are in `~/Library/Containers/local.toggles`, which you can
delete in Finder. If you deleted the app first, the [guide](docs/guide.md#fans) says how to remove the fan helper.

## Is it safe?

The wheel needs a broad permission, because macOS has no narrower one. So Toggles is sandboxed, has no network access, never asks for keys or clicks,
and is built on your own Mac from code you can read. [Security](docs/security.md) explains what it can and can't do.

## Contributing

    ./build.sh --test

runs all tests, and changes nothing on your Mac. [CONTRIBUTING.md](CONTRIBUTING.md) explains the code, and how to add a device or a feature.

## License

[MIT](LICENSE)
