# Vital Courier

An iOS app that exports Apple Health data to a folder you pick, such as one in iCloud Drive or an Obsidian vault, and keeps the files up to date in the background after setup. It has no account and no server. The app is in English and Brazilian Portuguese, following the iPhone's language.

Vital Courier is on the App Store: https://apps.apple.com/br/app/vital-courier/id6822065869.

## What it exports

It exports the Apple Health data you allow, plus cycle data when Cycle tracking is on in Settings. Everything goes into a `Vital Courier` folder inside the folder you pick. Settings has an Export formats section with a switch for JSON, one for Daily Markdown and one for CSV; JSON and Markdown are on by default, and at least one stays on. The folder holds:

```
Vital Courier/
  README.md                     says the app owns this folder and overwrites edits; lists only the formats that are on
  json/<type>/<YYYY-MM>.json    every raw sample of one type for one month
  daily/<YYYY-MM-DD>.md         one note per day, with that day's values as properties
  csv/<type>/<YYYY-MM>.csv      the same samples as the JSON, one row each (off by default)
```

Turning a format on writes it for all your data, without reading Health again. Turning one off stops updating its files and deletes nothing. The app keeps the daily values whatever the formats are.

[SCHEMA.md](SCHEMA.md) documents every exported file: file names, daily note properties, JSON fields, CSV columns, units, category values and the compatibility rules. Daily notes are always metric, so Obsidian Bases or Dataview can query them.

## When it runs

| Trigger | What it does |
|---|---|
| Observer wake | HealthKit tells the app new data arrived. The app reads it and writes the changed days. |
| App open | Reads new data and checks the last 30 days against HealthKit for deletions. |
| Background refresh | The same as App open, when iOS gives the app background time. HealthKit can't be read while the phone is locked, so a locked run only writes days whose daily values are already saved. |
| Export now | An App Intent for Shortcuts. Writes days whose daily values are already saved, without reading HealthKit, so it works on a locked phone. |
| Rebuild all | In Settings. Rereads every enabled data type and rewrites every day and month the app knows about. The phone must be unlocked for the full rebuild. While it is locked, the HealthKit read is skipped, only the saved monthly JSON and CSV files are rewritten (when those formats are on), and the daily notes wait until the phone is unlocked. |

A run that reads HealthKit works month by month, newest first, writing each month's files before it computes the next, so a run cut short keeps the months it finished.

The History screen lists every run with its trigger and result.

## When a type goes silent

Home warns when data that used to arrive has stopped. A type goes silent once the newest day with a saved daily value is 30 or more days old. That can be normal, for example when you stop swimming for the winter. It can also mean the app lost access to that type in Apple Health. HealthKit doesn't tell apps whether read access was denied, so the app can't say which one it is.

When a category has two or more types, Home shows how many are silent, such as "1 silent for 30 days". Inside the category, the type is under Needs attention with "No data received in 30 days" and a link to review access. A type that is alone in its category, such as sleep, shows that message and the link directly on Home.

These don't warn:

- A type with no saved daily value. It says "No data yet", whether access was denied or Health has nothing.
- Types usually added by hand: weight, body fat percentage, lean body mass, body mass index and blood glucose. They show their last day, however old it is.
- The two cycle types, menstrual flow and spotting. They show their latest entry, or "No entries yet".

This warning is per type. Home has separate messages for when the last successful Health read was 24 or more hours ago and for when the app has no health data at all. A silent type doesn't send notifications or change the exported files.

## Privacy

Vital Courier makes no network connections of its own and sends Health data nowhere. It reads HealthKit, keeps a local copy in an SQLite database on the phone (excluded from backups), and writes files only to the folder you picked. If that folder is in iCloud Drive or another synced location, the system or that provider syncs the files, not the app. The only link out is the privacy policy link in Settings, which the system browser opens: [vitalcourier.app/privacy](https://vitalcourier.app/privacy).

## Price

Vital Courier is free, and everything it does today stays free:

- JSON, Daily Markdown and CSV exports.
- Every way an export runs: observer wake, app open, background refresh, the Export now shortcut and Rebuild all.
- Every data type it exports, listed in the Types table in [SCHEMA.md](SCHEMA.md#types).

There's no paid tier and none is planned. The tips in Settings are optional and one-time.

Made by Kleber Kihara ([Musashi IT Solutions](https://musashi.tec.br/en/)).

## Requirements

- iOS 18 or later.
- Xcode 27. The project uses Swift 6 with complete strict concurrency.
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`). `VitalCourier.xcodeproj` isn't committed; it is generated from `project.yml`.

## Building and testing

Run these from the repo root:

```bash
swift test --package-path VitalCourierCore
scripts/generate-project.sh
xcodebuild -project VitalCourier.xcodeproj -scheme VitalCourier \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' \
  -derivedDataPath build/DerivedData -quiet build
xcodebuild test -project VitalCourier.xcodeproj -scheme VitalCourier \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' \
  -derivedDataPath build/DerivedData -only-testing:VitalCourierTests -quiet
scripts/check-translations.sh build/DerivedData
```

`check-translations.sh` fails when a String Catalog entry has no Brazilian Portuguese translation, or when the code uses a string the catalog doesn't list. `scripts/check-migrations.sh` fails when a database migration that is already on `main` was edited, removed or reordered.

`project.yml` sets the author's development team, so building to a real iPhone needs your own team and bundle ID.

## Project layout

```
App/                 The SwiftUI app: screens, models, triggers and the String Catalogs
AppTests/            Unit tests for the app layer (target VitalCourierTests)
VitalCourierCore/    Swift package with the export logic
  VitalCourierCore       Reading, storing (GRDB), and writing the JSON, Markdown and CSV files
  VitalCourierHealthKit  The HealthKit reader
Config/              Info.plist and the entitlements (HealthKit with background delivery)
scripts/             Project generation and the translation and migration checks
project.yml          XcodeGen spec
```

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md). Issues are public, so don't paste health data into one. To report a security problem privately, see [SECURITY.md](SECURITY.md).

## License

The source code is MIT licensed. See [LICENSE](LICENSE).

### Reserved artwork

The MIT license does not grant rights to the Vital Courier app artwork below. Copyright 2026 Kleber Kihara, all rights reserved:

- `App/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png` (the existing icon path, now holding the Circuit icon)
- `App/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-Dark.png`
- `App/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-Tinted.png`
- `App/Resources/Assets.xcassets/LaunchCircuit.imageset/LaunchCircuit@2x.png`
- `App/Resources/Assets.xcassets/LaunchCircuit.imageset/LaunchCircuit@3x.png`
- `App/Resources/Assets.xcassets/LaunchCircuit.imageset/LaunchCircuit-Dark@2x.png`
- `App/Resources/Assets.xcassets/LaunchCircuit.imageset/LaunchCircuit-Dark@3x.png`
