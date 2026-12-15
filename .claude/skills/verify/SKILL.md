---
name: verify
description: Build and test Vital Courier end to end (a swift-format check, a SwiftLint check, VitalCourierCore package tests, Xcode project regeneration, a simulator build of the app, and the app's unit tests, plus the translation and migration checks). Use before claiming a task is done, before committing, and before the final review.
allowed-tools:
  - Bash(scripts/verify.sh)
  - Bash(VERIFY_DESTINATION=* scripts/verify.sh)
  - Bash(xcrun simctl list devices available)
---

Run `scripts/verify.sh` from the repo root. It runs these nine steps in order and stops at the first failure:

1. Format
2. Lint
3. Package tests
4. Generate project
5. Simulator build
6. App tests
7. Translations
8. Migrations
9. Script tests (the app tests step's helper, with stubs, no simulator)

If the iPhone 18 Pro destination doesn't exist, run `xcrun simctl list devices available`, pick an available iPhone, rerun with `VERIFY_DESTINATION='platform=iOS Simulator,name=<device>' scripts/verify.sh`, and say which one you used.

Report each step as passed or failed, with its time. For a failure, quote the first error lines verbatim (file:line and message) and don't paraphrase them. When the app tests fail, the script prints each failing test after a `---` line, with the file:line and message of each issue that has a source location; when `test-details` fails or none of a test's issues has one, it prints that test's first message alone. Then `Result bundle kept at build/TestResults/…`, which holds every issue. When it fails before any test ran, it prints `No test failures in the result bundle` or `No result bundle was written` instead, after the compiler or xcodebuild error. When the bundle's summary can't be read or parsed, before or after tests ran, it prints `Could not read the test summary` or `Could not parse the test summary`. Quote those lines and the bundle path. Don't claim success for a step you didn't run.
