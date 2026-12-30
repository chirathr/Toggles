# Contributing

You need no Logitech mouse, Sony headset or fan helper to work on Toggles: the tests use pretend ones.

## Set up

1. Install Xcode, or only its Command Line Tools with `xcode-select --install`.
2. Get the code, and run `./build.sh --test` in its folder. Every suite should end with "All passed".

There are no packages to download and no project file. Any editor will do.

## Work on it

| Command | What it does | Changes your Mac |
|---|---|---|
| `./build.sh --test` | Runs all tests | No |
| `./build.sh` | Tests, builds and checks `build/Toggles.app` | No |
| `Tests/pictures.sh <folder>` | Draws the panel with made-up data | No |
| `./install.sh` | All of `build.sh`, then replaces the app in Applications and opens it | Yes |

After installing a change, macOS asks for the permissions again, because each covers one exact build. So use the tests for as long as you can,
and install at the end.

**If you change how something looks,** or want to be sure that you didn't, compare pictures from before and after:

    Tests/pictures.sh /tmp/before        # before your change
    Tests/pictures.sh --compare /tmp/before /tmp/after

Pictures depend on the Mac and its macOS version, so none are kept here. This needs a screen, so `build.sh` doesn't do it.

## Tests

Each folder in `Tests` is a suite: a plain program that prints what it checked. `build.sh` lists the files each one needs, and refuses to
build if a suite isn't listed. `Hidden`, `Features`, `Devices` and `MenuBar` run the real features with the pretend hardware in `Fakes.swift`.

Real hardware can't be tested that way. If you change `Receiver.swift`, `BluetoothMouse.swift`, `HeadsetLink.swift`, `Sensors.swift` or
`Wheel.swift`, try it with the real thing, and say in your change what you tried.

## Rules

1. **Security comes first.** No new entitlements, network access, libraries or loaded code. `build.sh` refuses most of these. Don't loosen
   its checks. See [Security](docs/security.md).
2. **Do nothing while hidden.** Say so in `visibilityChanged`, and test it in `Tests/Hidden`.
3. **Change a device only when the user asks**, only if it is known to support it, and put everything back on quitting.
4. **Every change of behaviour gets a test.** Break the code once to see the test fail.
5. **Keep it simple.** Short functions, and comments in plain English that say why. Warnings are errors.

## How it fits together

- **`Model`** creates everything and passes on events: the app starts, something else can be seen, a second has passed, the Mac woke,
  the app quits. It also keeps which parts of the panel are open.
- **A `Feature`** is one part of Toggles, such as the wheel or Top apps. It keeps its own state and settings, and doesn't know the others.
- **`Visibility`** says what can be seen: the menu bar, the panel, and which parts of it are open. Every feature is told when that
  changes, and has to say what it does while hidden.
- **`DeviceCenter`** is the feature for devices. It joins what its drivers know into one list, without knowing any device itself.
- **A driver** knows one family of devices. It describes each device as data (name, battery, switches, problem), and changes what the
  user changes. The part that really talks to the hardware is separate, so that tests can use a pretend one.
- **The panel and the menu bar** draw what the features say, and call them when something is clicked.

## Adding a device

A family of devices is one new driver, and one line for it. The panel shows whatever the driver says, so it needs no change.

1. **Find out how the device talks**, and whether the sandbox allows that. USB and serial devices are allowed. Don't add
   entitlements: `build.sh` refuses them.
2. **Write `Sources/Devices/<Family>/<Family>Driver.swift`**, with an `@Observable` class that is a `DeviceDriver`. `InzoneDriver.swift` is the
   shortest example.
   - Do nothing while hidden: open, watch or ask only when `visibilityChanged` says that Devices can be seen, and stop when it can't.
   - Fill `devices` with what it knows. Leave `product` nil if you don't know the numbers.
   - If macOS already lists the device, set `isAddition`. Then your controls and problem are added to its row.
   - If its battery is read only while Devices is open, set `isAlwaysCurrent` to false.
3. **For something that can be changed**, add a `DeviceControl` (a switch, choice or slider) and do it in `set(_:of:)`. Keep messages
   that change the device apart from those that only ask, and send them only from there.
4. **Add the driver** to the list in `DeviceCenter.swift`.
5. **Test it** in `Tests/Devices`, with a pretend connection that is passed to the driver's `init`. Give what the device says a file
   and tests of its own if there is much of it, as in `Headset.swift`, and add those tests to `build.sh`.
6. Run `./build.sh`, and then `./install.sh`.

A new control on a device that is already known needs only steps 3, 5 and 6, in its own driver. If it has to be remembered, add it
to `Settings.swift` as well.

### Adding a feature to a Logitech mouse

1. **Find it** in Logitech's HID++ documentation: the number of the feature, and its functions.
2. **Take two tags** in `HIDPP.swift`, by renaming free ones. They tell the replies apart.
3. **Write `Sources/Devices/Logitech/<Name>.swift`**, with a struct that is a `MouseFeature`. `ThumbButton.swift` is an example. `MouseLookup` finds the feature
   on each mouse, and says when a mouse has to be set up again.
   - Use `HIDPP.ask` for what only reads, and `HIDPP.change` for the rest.
   - `release` has to put back everything that it has changed.
4. **Add it to the table** in `MouseModel.swift`, for each model that has it. No other mouse is ever sent its messages.
5. **If it has to be remembered**, add it to `Settings.swift`.
6. **Test it** as in `Tests/ThumbButton`, and add the test to `build.sh`. `Tests/Devices` already checks that no two features share a tag.

The driver and the panel need no change, on the receiver or over Bluetooth.

## Adding a feature

For anything that isn't a device:

1. **Write `Sources/Features/<Name>Feature.swift`**, with an `@Observable` class that is a `Feature`. In `visibilityChanged`, say what it does
   while it can't be seen, which should be nothing. Use `secondPassed` rather than a timer of its own.
2. **Create it in `Model.swift`**, and add it to `features` there, or it is never told anything.
3. **Show it**: a row in `PanelRows.swift` or a section in `PanelLists.swift`, and its place in `Panel.swift`. Something that opens
   also needs a `PanelPart` in `Visibility.swift`.
4. **If it remembers something**, add that to `Settings.swift`. If it needs a permission, use one from `Permission.swift`.
5. **Test it** in `Tests/Features`, and in `Tests/Hidden` that it rests. Add it to `FakeMac` in `Tests/Fakes.swift`, with pretend hardware.
6. Add a picture of it to `Tests/Panel`, and compare the others with `Tests/pictures.sh`.

## Where everything is

`Sources/App`: starting up, and what everything else uses.

| File | What it does |
|---|---|
| `main.swift` | Starting up |
| `Model.swift` | Creates the features, and tells all of them what happens (tested) |
| `Feature.swift` | What every feature is told |
| `Visibility.swift` | What can be seen, so that nothing else has to work (tested) |
| `Settings.swift` | Everything that is remembered (tested) |
| `Permission.swift` | Checks and asks for the two permissions, and says when one is given (tested) |
| `OwnCode.swift` | Checks that the app and its helpers weren't changed, before a helper is started |
| `Timers.swift` | Starts timers, or lets tests do without waiting |

`Sources/Features`: everything except devices. The state of a feature, and when it works, are in `<Name>Feature.swift`, or else in
`TopApps.swift` and `NetworkWatch.swift`.

| File | What it does |
|---|---|
| `WheelFeature.swift` | The mouse wheel (tested) |
| `Wheel.swift` | Gets scroll events from macOS, which needs the permission |
| `Flip.swift` | Reverses one scroll event (tested) |
| `AwakeFeature.swift` | Keep Mac awake and Stay active (tested) |
| `Awake.swift` | Keeps the Mac awake (tested) |
| `StayActive.swift` | Moves the pointer when nobody is there (partly tested) |
| `ReadingsFeature.swift` | The readings, and which are in the menu bar (tested) |
| `Readings.swift` | What the sensors said, and how to show it (tested) |
| `Sensors.swift` | Reads temperature, power, fans, memory and the Mac's battery |
| `SensorMessage.swift`, `SensorChip.swift` | Talk to the sensor chip. Also part of the fan helper (tested) |
| `FanFeature.swift` | Auto or Cool (tested) |
| `FanLink.swift` | Holds the connection to the fan helper |
| `TopApps.swift`, `AppUsage.swift` | The apps using the most. `AppUsage.swift` is also part of the helper for it (partly tested) |
| `NetworkWatch.swift`, `NetworkReadings.swift` | Network speeds and address (partly tested) |
| `LoginFeature.swift` | Start at login (tested) |

`Sources/Devices`: the list of devices, and a folder for each family.

| File | What it does |
|---|---|
| `Device.swift` | What the panel shows about any device: its battery, controls and problem (tested) |
| `DeviceCenter.swift` | Joins the devices of all drivers into one list, and says what a driver has to do (tested) |
| `Logitech/LogitechDriver.swift` | Mice on a Logitech receiver, and what can be changed on some of them (tested) |
| `Logitech/HIDPP.swift` | Builds and reads all messages to and from Logitech mice (tested) |
| `Logitech/Mice.swift` | Names, batteries and connections of mice on the receiver. Only asks (tested) |
| `Logitech/MouseModel.swift` | The table of Logitech mice that can be changed, and their features (tested) |
| `Logitech/MouseFeature.swift` | What such a feature has to do, and how it finds its place on a mouse (tested) |
| `Logitech/ThumbButton.swift` | The first feature: the thumb button (tested) |
| `Logitech/Receiver.swift` | Talks to the USB receiver |
| `Logitech/BluetoothMouse.swift` | Talks to a mouse from that table over Bluetooth |
| `Logitech/Outbox.swift` | Sends messages over Bluetooth one at a time, and again if needed (tested) |
| `Inzone/InzoneDriver.swift` | The Sony INZONE headset (tested) |
| `Inzone/Headset.swift` | What the headset says about its battery and volume (tested) |
| `Inzone/HeadsetLink.swift` | Talks to the headset's USB dongle |
| `Bluetooth/BluetoothBatteryDriver.swift` | Bluetooth devices from any maker (tested) |
| `Bluetooth/Accessories.swift`, `Bluetooth/AccessoryWatch.swift` | What macOS says about them and their batteries (partly tested) |

`Sources/Panel`: everything that is drawn.

| File | What it does |
|---|---|
| `Panel.swift` | The panel, and the order of its parts |
| `PanelRows.swift`, `PanelLists.swift` | The rows at the top, and what the sections show |
| `PanelPieces.swift` | The pieces that they are built from, such as a row, a switch and a warning |
| `BarContent.swift`, `Watcher.swift` | What the menu bar shows, and updating it only when that changes (tested) |
| `MenuBar.swift`, `Icon.swift` | The menu bar items and their pictures |

`Activity` holds the helper for Top apps: `UsageCounter.swift` adds up what each app uses (tested), and `main.swift` runs it.
`Fans/Helper` holds the fan helper: `FanControl.swift` decides (tested), `FanWriter.swift` writes (tested), and `main.swift` runs
it. `Fans/Setup` installs and removes it (tested, except as an administrator).
`Icon/make.swift` draws the app icon, `Icon/Toggles.icns`.
