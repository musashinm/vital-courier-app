# Vital Courier export schema

This describes every file Vital Courier writes into the `Vital Courier/` folder you pick. If a script, Obsidian Bases, Dataview or a spreadsheet reads the export, this is the contract.

## 1. Versioning and compatibility

Version: 1

The version is `vc_schema` in each daily note and `schemaVersion` in each JSON month file. Both always carry the same number. It covers the Markdown and JSON formats only.

CSV is versioned on its own terms. A CSV file carries no version, and it doesn't follow the number above. The header row is the contract, and readers should find a column by its header name, not by its position. A breaking CSV change goes to a new folder, `csv-v2/`, beside `csv/`, so a file in `csv/` never changes meaning. Breaking means removing, renaming or reordering a column, changing what a column means, or changing the timestamp format or zone rules. Appending a column at the end of a header is not breaking.

Not breaking, no version bump (Markdown and JSON):

- A new optional frontmatter key.
- A new JSON field: top level, inside `period`, or inside a sample.
- A new data type: a new folder name, a new JSON `type` or a new `unit` value.
- A new category value string, including a name for a raw value that used to come out as `unknown(<n>)`.
- A new key inside `metadata`.
- New text in the export `README.md`.
- New text after the note's closing `---`, such as the `## Workouts` section.

Breaking, bumps the version (Markdown and JSON):

- Renaming or removing a key or a JSON field.
- Changing a key's unit, precision or rounding.
- Changing what a value means (blood oxygen going from a fraction to a percent, say).
- Changing a path or a file name pattern.
- Changing the timestamp format or the zone rule.
- Changing a documented category value string (the named ones in section 6).

Every bump is listed in section 8 with its date and app version. So is a new `csv-v2/` folder.

Readers should ignore keys and JSON fields they don't know. They should also treat `unknown(<n>)` as a value a later version may name.

## 2. Folder layout and file names

Everything sits under `Vital Courier/` in the folder you picked:

- `README.md`
- `json/<folder>/<YYYY-MM>.json`
- `csv/<folder>/<YYYY-MM>.csv`
- `daily/<YYYY-MM-DD>.md` (the same file name Obsidian's daily notes use)

Only the formats you turned on are written. Turning one off deletes nothing.

### Which day or month a sample lands in

- A sample's zone is the one in its HealthKit metadata (`HKMetadataKeyTimeZone`) when that is present and valid. Otherwise it's the phone's zone at the moment the app first indexes the sample, and that stays frozen.
- A JSON or CSV sample goes in the month of its `start`, in that sample's zone.
- Weight, body fat percentage, lean body mass, body mass index, workouts, menstrual flow and spotting count on the day of the sample's `start`, in that sample's zone.
- Sleep, wrist temperature and breathing disturbances belong to the wake day: for sleep, the day the last asleep sample of the night ends; for wrist temperature and breathing disturbances, the day their sample ends; all in that sample's zone.
- Twenty-four types come from HealthKit's daily statistics instead: steps, exercise minutes, active energy, walking + running distance, cycling distance, swimming distance, resting energy, flights climbed, stand minutes, physical effort, time in daylight, walking speed, walking step length, walking asymmetry, double support time, resting heart rate, walking heart rate average, heart rate, heart rate variability, heart rate recovery, cardio fitness (VO2 max), respiratory rate, blood glucose and blood oxygen. They cover local midnight to midnight in the phone's zone at export time.

### Types

One row per type. The `type` column is the JSON `type` field, `folder` is the folder name under `json/` and `csv/`, and `unit` is the JSON and CSV `unit`.

| `type` | `folder` | `unit` |
|---|---|---|
| `steps` | `steps` | `count` |
| `exerciseMinutes` | `exercise-minutes` | `s` |
| `activeEnergy` | `active-energy` | `J` |
| `walkingRunningDistance` | `walking-running-distance` | `m` |
| `cyclingDistance` | `cycling-distance` | `m` |
| `swimmingDistance` | `swimming-distance` | `m` |
| `workouts` | `workouts` | `category` (the activity name; totals in the `workout` field, section 4) |
| `restingEnergy` | `resting-energy` | `J` |
| `flightsClimbed` | `flights-climbed` | `count` |
| `standMinutes` | `stand-minutes` | `s` |
| `physicalEffort` | `physical-effort` | `kcal/(kg*hr)` |
| `timeInDaylight` | `time-in-daylight` | `s` |
| `walkingSpeed` | `walking-speed` | `m/s` |
| `walkingStepLength` | `walking-step-length` | `m` |
| `walkingAsymmetry` | `walking-asymmetry` | `%` (HealthKit's percent unit, a 0 to 1 fraction) |
| `doubleSupportTime` | `double-support-time` | `%` (HealthKit's percent unit, a 0 to 1 fraction) |
| `restingHeartRate` | `resting-heart-rate` | `count/s` |
| `walkingHeartRateAverage` | `walking-heart-rate-average` | `count/s` |
| `heartRate` | `heart-rate` | `count/s` |
| `heartRateVariability` | `heart-rate-variability` | `s` |
| `heartRateRecovery` | `heart-rate-recovery` | `count/s` |
| `cardioFitness` | `cardio-fitness` | `ml/(kg*min)` |
| `respiratoryRate` | `respiratory-rate` | `count/s` |
| `breathingDisturbances` | `breathing-disturbances` | `count` (an estimated rate per hour of sleep, see section 3) |
| `bloodGlucose` | `blood-glucose` | `g/L` |
| `bloodOxygen` | `blood-oxygen` | `%` (HealthKit's percent unit, a 0 to 1 fraction) |
| `sleep` | `sleep` | `category` |
| `weight` | `weight` | `kg` |
| `bodyFatPercentage` | `body-fat-percentage` | `%` (HealthKit's percent unit, a 0 to 1 fraction) |
| `leanBodyMass` | `lean-body-mass` | `kg` |
| `bodyMassIndex` | `body-mass-index` | `count` (BMI, kg/m²) |
| `wristTemperature` | `wrist-temperature` | `degC` |
| `menstrualFlow` | `menstrual-flow` | `category` |
| `spotting` | `spotting` | `category` |

Menstrual flow and spotting are only exported while Cycle tracking is on.

## 3. Daily Markdown note

The frontmatter is the contract. A day with a kept workout also has a `## Workouts` list after the frontmatter, for reading only (see below). The note is always metric. Decimals use `.` whatever the device language is. `date` and `vc_schema` are always there. A health key is left out when the day has no value for it. The two cycle flags show up only when true.

Keys, in file order:

| Key | Unit | Format |
|---|---|---|
| `date` | `YYYY-MM-DD` | always |
| `vc_steps` | steps | integer, truncated toward zero |
| `vc_exercise_minutes` | minutes | integer, truncated toward zero |
| `vc_active_energy_kcal` | kcal | whole number, rounded |
| `vc_distance_km` | km, walking + running | two decimals |
| `vc_cycling_km` | km, cycling | two decimals |
| `vc_swimming_m` | metres, swimming | whole number, rounded |
| `vc_workouts` | workouts | integer, the day's kept workouts, only when at least 1 |
| `vc_workout_minutes` | minutes, the kept workouts' total duration | integer, truncated toward zero after the sum |
| `vc_workout_kcal` | kcal, the kept workouts' active energy | whole number, rounded, left out when no kept workout has energy |
| `vc_resting_energy_kcal` | kcal | whole number, rounded |
| `vc_flights_climbed` | flights | integer, truncated toward zero |
| `vc_stand_minutes` | minutes | integer, truncated toward zero |
| `vc_physical_effort` | METs (`kcal/(kg*hr)`), physical effort, the day's average | one decimal |
| `vc_physical_effort_min` | METs (`kcal/(kg*hr)`), physical effort, the day's lowest reading | one decimal |
| `vc_physical_effort_max` | METs (`kcal/(kg*hr)`), physical effort, the day's highest reading | one decimal |
| `vc_daylight_minutes` | minutes, time in daylight | integer, truncated toward zero |
| `vc_walking_speed_kmh` | km/h | one decimal |
| `vc_step_length_cm` | cm, walking step length | whole number, rounded |
| `vc_walking_asymmetry_pct` | percent, walking asymmetry | one decimal |
| `vc_double_support_pct` | percent, double support time | one decimal |
| `vc_resting_hr_bpm` | bpm | one decimal |
| `vc_walking_hr_avg` | bpm | one decimal |
| `vc_hr_avg` | bpm | whole number, rounded |
| `vc_hr_min` | bpm | whole number, rounded |
| `vc_hr_max` | bpm | whole number, rounded |
| `vc_hrv_ms` | ms, SDNN | whole number, rounded |
| `vc_hrv_ms_min` | ms, SDNN | whole number, rounded |
| `vc_hrv_ms_max` | ms, SDNN | whole number, rounded |
| `vc_hr_recovery_bpm` | bpm, the drop in heart rate one minute after exercise | whole number, rounded |
| `vc_vo2_max` | ml/(kg·min), cardio fitness | one decimal |
| `vc_respiratory_rate` | breaths/min | one decimal |
| `vc_respiratory_rate_min` | breaths/min | one decimal |
| `vc_respiratory_rate_max` | breaths/min | one decimal |
| `vc_breathing_disturbances` | breathing disturbances per hour of sleep, the night that ends on this day | one decimal |
| `vc_glucose_mg_dl` | mg/dL | whole number, rounded |
| `vc_glucose_mg_dl_min` | mg/dL | whole number, rounded |
| `vc_glucose_mg_dl_max` | mg/dL | whole number, rounded |
| `vc_blood_oxygen_pct_min` | percent, 0 to 100 | whole number, rounded (no average) |
| `vc_blood_oxygen_pct_max` | percent, 0 to 100 | whole number, rounded (no average) |
| `vc_sleep_hours` | hours asleep | two decimals |
| `vc_sleep_deep_hours` | hours | two decimals |
| `vc_sleep_rem_hours` | hours | two decimals |
| `vc_sleep_source` | text | double-quoted YAML string, control characters escaped |
| `vc_weight_kg` | kg | one decimal |
| `vc_body_fat_pct` | percent, 0 to 100, body fat | one decimal |
| `vc_lean_body_mass_kg` | kg, lean body mass | one decimal |
| `vc_bmi` | body mass index, kg/m² | one decimal |
| `vc_wrist_temp_c` | °C, sleeping wrist temperature, absolute | two decimals |
| `vc_menstrual_flow` | category | the day's heaviest flow, see below |
| `vc_period_start` | flag | `true`, only when true |
| `vc_spotting` | flag | `true`, only when true |
| `vc_schema` | integer | always, the schema version |

Each minimum and maximum is written on its own. A missing minimum or maximum never hides the average.

`vc_physical_effort` is Apple's physical effort in METs, which HealthKit stores as `kcal/(kg*hr)`. 1 is sitting at rest, and harder activity reads several times that. Apple Watch writes it all day, not only in workouts. The average is the plain arithmetic mean of the day's samples, not weighted by time, so when the Watch writes more often during activity, active minutes weigh more. The Health app shows the day as the minimum and maximum, and the minimum is often 1.

`vc_breathing_disturbances` is Apple's estimate of breathing disturbances per hour of the sleep recording, which HealthKit stores in its `count` unit. It is a rate (events per hour), not a total count of events, so don't add nights together. Apple classifies a night as elevated at or above 11.0 events per hour (`HKAppleSleepingBreathingDisturbancesClassification.elevated.minimum`, pinned by a test). The note rounds to one decimal, so a value just under the threshold can show as 11.0 there. Compare the raw JSON or CSV sample instead: the one with the latest `end` whose wake day it is. The app exports only the value, not the classification.

`vc_bmi` is a BMI sample stored in Health, written by a scale, another app or entered by hand. The app never computes BMI from weight and height, so a day with weight but no stored BMI sample has no `vc_bmi`.

`vc_workout_minutes` is truncated once, after adding the durations, so it can be one more than the sum of the whole-minute figures in the list below it (45 min and 38 min sit under an 84).

A day with a kept workout also has a list after the closing `---`:

```
---

## Workouts

- 07:12 Running, 45 min, 8.21 km, 512 kcal, avg 152 bpm, max 171 bpm, effort 7
- 18:30 Strength training, 38 min, 219 kcal, avg 118 bpm
```

One line per kept workout in start order: the start time (24-hour, in the workout's own zone), the activity name in English, whole minutes, kilometres with two decimals (whole metres for swimming), whole kilocalories, whole bpm, and last the effort: `effort N` is the rating you gave the workout, or `effort N (estimated)` when only Apple's estimate exists, rounded to a whole number. Each figure is left out when Health has no value for it. An activity this version doesn't name shows as `Unknown activity (<n>)`. The list is for reading, not parsing: the frontmatter and the JSON stay the contract.

`vc_hr_recovery_bpm` is a drop in beats per minute, not a heart rate: how much the heart rate fell in the first minute after exercise. With more than one reading in a day, it is their average.

### How each daily value is built

- Steps, exercise minutes, active energy, walking + running distance, cycling distance, swimming distance, resting energy, flights climbed, stand minutes and time in daylight are the day's sum. Resting and walking heart rate, walking speed, walking step length, walking asymmetry, double support time, heart rate recovery and cardio fitness are the day's average. Heart rate, heart rate variability, respiratory rate, blood glucose and physical effort are the average plus the minimum and maximum. Blood oxygen is the minimum and maximum only.
- Workouts are the ones the note keeps. A workout counts on the day of its `start`, in its zone. A run from 23:40 to 00:20 counts wholly on the first day, so on that day and the next `vc_workout_minutes` and `vc_exercise_minutes` can disagree: exercise minutes come from HealthKit's statistics, which split at midnight. JSON and CSV keep every workout, each with its `source`, but the note drops copies of one workout saved by two sources. Two workouts from different sources are copies when both have `end` after `start` and their `[start, end)` intervals overlap for at least 50% of the shorter one's length. The exported `duration` plays no part in that test, so a workout with little active time still counts as a copy by its interval. The activity type isn't compared. Overlapping workouts form a group, and workouts from the same source never remove each other. One source stays per group: the one chosen in the app's Settings if it has a workout in the group. If not, a source with an Apple Watch workout in it (the device name contains `Watch`), or any source in the group when none has one. Among those, the source with the longest total `duration` (the only place `duration` is used, to rank the candidate sources), with ties going to the alphabetically first source. Groups are built within one start day, so two copies that start on either side of midnight both show, one in each day's note.
- Weight, body fat percentage, lean body mass and body mass index are each the sample on that start day with the latest `end`.
- Wrist temperature is the sample whose wake day it is (the day its `end` falls on, in that sample's zone) with the latest `end`.
- Breathing disturbances is the sample whose wake day it is (the day its `end` falls on, in that sample's zone) with the latest `end`, like wrist temperature.
- Sleep counts only the `asleepUnspecified`, `asleepCore`, `asleepDeep` and `asleepREM` stages. Segments less than 4 hours apart form one night, and overlapping intervals are merged. Each source's longest night per wake day wins. Then one source is picked: the one chosen in the app's Settings if it has that night. If not, a night with an Apple Watch sample (the device name contains `Watch`). If not, the most asleep time, with ties going to the alphabetically first source.
- `vc_menstrual_flow` is the heaviest flow that day, ranked `none` < `unspecified` < `light` < `medium` < `heavy`. A value outside that list, such as `unknown(<n>)`, ranks below `none`.
- `vc_period_start` is `true` when any flow sample that day has `HKMenstrualCycleStart` equal to `1` or `true`.
- `vc_spotting` is `true` when the day has at least one spotting sample.

## 4. JSON month file

One file per type per month. Keys are sorted and slashes aren't escaped.

Top level: `generatedAt`, `period`, `samples`, `schemaVersion`, `type` and `unit`.

`period` has `start`, `end` and `timeZone`. It's the calendar month in the file name, taken in the export run's zone, with `end` exclusive. `period.start`, `period.end` and `generatedAt` are ISO 8601 without fractional seconds.

`period` is separate from which samples the file holds. Those follow each sample's own zone (section 2), so with travel data a sample near a month edge can sit in a file whose `period` doesn't strictly contain it.

Each sample has:

- `uuid`: HealthKit's.
- `start` and `end`: ISO 8601 with fractional seconds, in the sample's own zone.
- `value`: a number in the type's `unit`, or a category string (section 6).
- `source`: the app or device name that wrote the sample.
- `device`: always present, `null` when unknown.
- `metadata`: an object of string to string. HealthKit values are saved as text. Physical effort samples may carry `HKPhysicalEffortEstimationType`: `1` (`activityLookup`) when Apple estimated the effort from an external standard such as a stationary bike, `2` (`deviceSensed`) when the Watch sensed it from movement. It is optional, and the number is kept as text, not decoded.
- `workout`: only on `workouts` samples. An object with seven keys, always all present: `duration` in seconds, `activeEnergy` in joules, `distance` in metres, `heartRateAverage` and `heartRateMaximum` in `count/s`, `effortScore`, the user's effort rating, and `estimatedEffortScore`, Apple's estimate, both unitless (HealthKit's `appleEffortScore`; Fitness shows 1 to 10) and written as HealthKit gives them. When Health holds several ratings for a workout (a re-rating in Fitness keeps the old one), `effortScore` is the one HealthKit reports as most relevant; if HealthKit reports none as most relevant, it is the rating with the latest end date, and the larger sample UUID when the dates are equal. `estimatedEffortScore` comes from the default query only: among Apple's estimates, the one with the latest end date, and the larger sample UUID when the dates are equal. It is never taken from the most-relevant query. A key is `null` when HealthKit has no value for it. `duration` is never `null`.

Samples are sorted by `start`, then `uuid`.

## 5. CSV month file

The same samples as the JSON, in the same order, with the same timestamps.

- The header is exactly `uuid,start,end,value,unit,source,device,metadata` in every folder except `workouts`. The `workouts` header appends seven columns, `uuid,start,end,value,unit,source,device,metadata,duration,activeEnergy,distance,heartRateAverage,heartRateMaximum,effortScore,estimatedEffortScore`, in the same units as the JSON `workout` field. An empty cell is `null`, and numbers use `.` as the decimal.
- Existing workout files with stored workouts are rewritten once, after the first Health sheet that asks about the effort scores is answered (in 0.6.1, or in 0.6.2 for someone who goes straight from 0.6.0), so they gain the two effort columns. The backfill does not target months with no stored workouts, so a legacy empty workout CSV from 0.6.0 may keep its 13-column header until it is rewritten. Either header is compatible with section 1, since the file has no rows.
- RFC 4180 quoting, LF line endings, UTF-8 without a byte order mark, and `.` as the decimal.
- `device` is empty when unknown. `metadata` is a JSON string with sorted keys.
- A `source` or `device` that starts with `=`, `+`, `-`, `@`, a tab or a carriage return gets a leading `'`, so a spreadsheet doesn't run it as a formula.
- Excel in some languages, pt-BR among them, may put everything in one column or garble accents, since the file has no byte order mark. Numbers, Google Sheets and pandas read it fine.

Compatibility is on its own terms (section 1). There's no version in the file, and the header is the contract: read columns by header name. A breaking change goes to `csv-v2/` beside `csv/`.

## 6. Category values

When a type's unit is `category`, `value` is one of these strings.

Sleep: `inBed`, `asleepUnspecified`, `awake`, `asleepCore`, `asleepDeep`, `asleepREM`.

Menstrual flow: `unspecified`, `light`, `medium`, `heavy`, `none`.

Spotting: `notApplicable`.

Workouts: `americanFootball`, `archery`, `australianFootball`, `badminton`, `baseball`, `basketball`, `bowling`, `boxing`, `climbing`, `cricket`, `crossTraining`, `curling`, `cycling`, `dance`, `danceInspiredTraining`, `elliptical`, `equestrianSports`, `fencing`, `fishing`, `functionalStrengthTraining`, `golf`, `gymnastics`, `handball`, `hiking`, `hockey`, `hunting`, `lacrosse`, `martialArts`, `mindAndBody`, `mixedMetabolicCardioTraining`, `paddleSports`, `play`, `preparationAndRecovery`, `racquetball`, `rowing`, `rugby`, `running`, `sailing`, `skatingSports`, `snowSports`, `soccer`, `softball`, `squash`, `stairClimbing`, `surfingSports`, `swimming`, `tableTennis`, `tennis`, `trackAndField`, `traditionalStrengthTraining`, `volleyball`, `walking`, `waterFitness`, `waterPolo`, `waterSports`, `wrestling`, `yoga`, `barre`, `coreTraining`, `crossCountrySkiing`, `downhillSkiing`, `flexibility`, `highIntensityIntervalTraining`, `jumpRope`, `kickboxing`, `pilates`, `snowboarding`, `stairs`, `stepTraining`, `wheelchairWalkPace`, `wheelchairRunPace`, `taiChi`, `mixedCardio`, `handCycling`, `discSports`, `fitnessGaming`, `cardioDance`, `socialDance`, `pickleball`, `cooldown`, `swimBikeRun`, `transition`, `underwaterDiving`, `other`.

HealthKit also has rest (2998) and group (2999), but they are unavailable on iOS, so they come out as unknown(2998) and unknown(2999).

Any value a later iOS adds comes out as `unknown(<n>)`, with HealthKit's raw integer. A later app version may give that value a name, and that isn't a breaking change (section 1). Renaming one of the named values above is.

## 7. Unit differences between the files

The JSON and CSV keep the units in the types table (section 2). The note converts some of them.

- Exercise: seconds (`s`) in JSON and CSV, minutes in the note.
- Active energy: joules (`J`) in JSON and CSV, kilocalories in the note (a whole number).
- Resting energy: joules (`J`) in JSON and CSV, kilocalories in the note (a whole number).
- Walking + running distance: metres (`m`) in JSON and CSV, kilometres in the note (two decimals).
- Cycling distance: metres (`m`) in JSON and CSV, kilometres in the note (two decimals).
- Walking speed: metres per second (`m/s`) in JSON and CSV, km/h in the note (one decimal; multiply by 3.6).
- Walking step length: metres (`m`) in JSON and CSV, centimetres in the note (a whole number; multiply by 100).
- Walking asymmetry and double support time: a 0 to 1 fraction in JSON and CSV, percent in the note (one decimal; 0.284 in the JSON is 28.4 in the note).
- Body fat percentage: a 0 to 1 fraction in JSON and CSV, percent in the note (one decimal; 0.224 in the JSON is 22.4 in the note).
- Stand minutes: seconds (`s`) in JSON and CSV, minutes in the note.
- Time in daylight: seconds (`s`) in JSON and CSV, minutes in the note.
- Heart rate variability: seconds (`s`) in JSON and CSV, milliseconds in the note (a whole number).
- Resting heart rate, walking heart rate average, heart rate, heart rate recovery and respiratory rate: `count/s` in JSON and CSV, per minute in the note (multiply by 60).
- Blood glucose: `g/L` in JSON and CSV, mg/dL in the note (multiply by 100).
- Blood oxygen: a 0 to 1 fraction in JSON and CSV, percent in the note (0.97 in the JSON is 97 in the note).
- Workouts: `duration` in seconds (`s`) in JSON and CSV, minutes in the note (truncated). `activeEnergy` in joules (`J`), kilocalories in the note (1 kcal = 4184 J, rounded). `distance` in metres (`m`), kilometres in the note with two decimals, or metres for swimming. `heartRateAverage` and `heartRateMaximum` in `count/s`, bpm in the note (multiply by 60). `effortScore` and `estimatedEffortScore` are unitless and need no conversion; the note rounds them to a whole number.

## 8. Export README and changelog

The `README.md` in the export folder belongs to the app and is rewritten on every export. It lists only the formats that are on, and ends with a link to this file.

Changelog:

- `1` (2026-11-07, app 0.3.12): first published version. It describes what the app has written since 0.3.11.
- 2026-12-12, app 0.6.0: appending a column at the end of a CSV header is no longer breaking, and readers find CSV columns by header name. The `workouts` type is new, with a `workout` field in its JSON samples and five more CSV columns. The daily note gains `vc_workouts`, `vc_workout_minutes` and `vc_workout_kcal` and, after the frontmatter, a `## Workouts` list. The schema `Version` stays `1`.
- 2026-12-14, app 0.6.1: each `workout` object gains `effortScore` and `estimatedEffortScore`, the `workouts` CSV gains the same two columns at the end, and the note's workout line can end with the effort. Existing workout files are rewritten once. The schema `Version` stays `1`.
- 2026-12-14, app 0.6.2: the `physicalEffort` type is new, and the daily note gains `vc_physical_effort`, `vc_physical_effort_min` and `vc_physical_effort_max`. Someone who goes straight from 0.6.0 also gets the 0.6.1 changes, including the one-time workout rewrite. The schema `Version` stays `1`.
