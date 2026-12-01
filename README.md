# Etch

A minimalist habit tracker for iPhone (iOS 26+). Black, white and gray only: flat cards with a
faint sheen on their edges, floating on pure black. Tap a habit's circle to fill it with white, for
today or any earlier day; the Log shows each habit's last 26 weeks as a dot grid, and each habit's
page has a month calendar for editing its history. Set the weekdays when each habit is due; rest
days do not break a streak, and neither does a day you skip: long-press a habit to skip it, and it
turns gray. Archive a habit from its page to take it off Check-In, the Log and the widgets and keep
its history; archived habits are in Settings. Each habit can have a reminder at one time of day on
its weekdays; it stays quiet on a day already done or skipped, and its Done button checks in from
the notification. Home Screen widgets in small, medium and large let you
check in without opening the app. Settings picks whether Etch opens on Check-In or the Log; the
Log reopens in the 7 Days or 26 Weeks mode it was left in. Habits and check-ins sync through the
user's private iCloud database. Etch Free keeps up to 3 habits that aren't archived and can't
unarchive; Etch Pro, a one-time lifetime purchase, has no limits. Nothing is ever locked:
someone with more than 3 habits keeps them all and just can't add more. The website source is in
[`website/`](website/).

English is the development language; Traditional Chinese (zh-Hant) is a full translation in
`Shared/Localizable.xcstrings`, shared by the app and the widgets.

## Build and test

Open `Etch.xcodeproj` in Xcode 26 or later and run the **Etch** scheme. Set your team under
Signing & Capabilities before running on a device, for both the **Etch** and **EtchWidgets**
targets. Both need the App Group `group.dev.noky.etch` and CloudKit container
`iCloud.dev.noky.etch`: the habit store lives in the App Group and syncs through CloudKit on
signed devices. The app also needs the Remote notifications and Background fetch background modes; the fetch
tops up habit reminders (`Shared/ReminderPlan.swift` explains why they're scheduled a day at a time). The simulator uses a
local store so unsigned builds and tests work; verify iCloud sync on two signed devices using the
same Apple Account. Before an App Store release, promote the CloudKit development schema to
production in CloudKit Console. On first launch the app copies a store from before the App Group
into it.

```sh
# Unit tests (Day, Stats) and UI tests (all flows), on any iOS 26+ simulator
xcodebuild -project Etch.xcodeproj -scheme Etch \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' test
```

Etch Pro is the non-consumable product `dev.noky.etch.pro`. [`Etch.storekit`](Etch.storekit) is the
local StoreKit configuration the Etch scheme runs with, so buying, refunding and restoring can be
tried in the simulator without App Store Connect. It sits outside `Etch/` so it isn't bundled. The
real product, its price and its localizations are set in App Store Connect and are submitted with
the app version.

`EtchUITests/testLogScrollPerformance` measures scrolling 20 habits × a year of history. The
simulator doesn't report hitch rates, so run it on a device for meaningful numbers.

## Layout

| Folder | |
|---|---|
| `Shared/` | Compiled into both the app and the widgets: `Day` and `Month` (local calendar days as `yyyyMMdd`, week and month layout), the SwiftData models, `Store` (the App Group store), the palette (`Graphite.swift` explains every color), `DotGrid`, `CheckDot` and the string catalog. |
| `Etch/Design/` | The rest of the design system: cards, button styles, the component catalog. |
| `Etch/Core/` | `Stats` (streaks, totals) and `Plan` (what Etch Free allows). Pure, tested. `Purchases` is the StoreKit side. |
| `Etch/Views/` | Check-In, Log, Settings, the detail page and the editor sheet. |
| `EtchWidgets/` | The widget extension: a timeline of today's habits and an App Intent that checks in from the Home Screen. |
| `EtchTests/` | Unit tests (Swift Testing). |
| `EtchUITests/` | End-to-end flows with screenshots attached to the results. |

## Debug launch arguments

Debug builds only; none of this ships. Add them in the scheme's Run → Arguments, or pass them to
`xcrun simctl launch`.

| Argument | Effect |
|---|---|
| `-EtchInMemory` | Throwaway empty store |
| `-EtchSeed 20` | Add 20 habits with up to a year of history (empty store only) |
| `-EtchCatalog` | Show every design component side by side |
| `-EtchTab log` | Start on the Log tab |
| `-EtchOpenFirst` | With `-EtchTab log`, open the first habit's detail page |
| `-EtchRenderIcon` | With `-EtchCatalog`, render `AppIcon.png` into the app's Documents folder |
| `-EtchPlan free` | Pin the plan to `free` or `pro`, ignoring the App Store |
| `-EtchPaywall` | Open the Etch Pro page on Check-In |
| `-EtchPrice '$4.99'` | The price the Etch Pro page shows when the App Store hasn't answered, for screenshots |

The app icon is drawn in `AppIconArt` (`Etch/Design/GraphiteCatalog.swift`). To regenerate it:

```sh
xcrun simctl launch booted dev.noky.etch -EtchCatalog -EtchRenderIcon
cp "$(xcrun simctl get_app_container booted dev.noky.etch data)/Documents/AppIcon.png" \
   Etch/Assets.xcassets/AppIcon.appiconset/AppIcon.png
```
