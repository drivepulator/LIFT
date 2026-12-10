# LIFT architecture

How LIFT works and how its code is laid out. Read this before changing code, and update it in the same commit when a change makes it wrong. The product plan is in [`PLAN.md`](PLAN.md). The sister app [FIGHT](https://github.com/drivepulator/FIGHT) has the same kind of file in `docs/ARCHITECTURE.md`.

## In one paragraph

LIFT is an on-device strength coach for kickboxers. It builds a gym week around the kickboxing schedule, keeping leg work away from sparring. It pre-fills every set and progresses weights automatically. It scores readiness each morning and picks today's session from it. All data is JSON files in Application Support. There is no account and no server. Training load and readiness use the same model as FIGHT, so gym and fight work add up.

## Layout

| Path | What lives there |
|---|---|
| `Sources/LiftKit/` | Pure logic with no UI. All the maths and rules, unit-tested. Compiled into both the app and the test target. |
| `Sources/App/` | SwiftUI screens, `Store`, `LiveWorkout`, HealthKit, Bluetooth, notifications, PDF. |
| `Sources/App/Family/` | `FamilyUI.swift` and `HoldCountdown.swift`. **LIFT holds the originals**; copy them to FIGHT and FEAST with `scripts/sync-family-ui.sh ../FIGHT` and `scripts/sync-family-ui.sh ../feast` (`--check` compares). Never edit them there. |
| `Sources/Shared/` | Code shared by the app and the widget: `TodaySnapshot` (widget file in the App Group) and `LiftActivity` (Live Activity attributes and lock-screen intents). |
| `Sources/Widget/` | The home-screen Today widget and the Live Activity. |
| `Config/` | Entitlements for the app and the widget (App Group `group.com.shon.family`, HealthKit). |
| `Tests/LIFTTests/` | XCTest. `LiftKitTests` (core), `ScienceTests`, `FixesTests`, `PlanChangesTests`, `FeatureTests`, `AuditFixesTests`, `WorkoutTests` (stages, warm-up skips, set edits, strap matching, summary), `FamilyPlanTests` (the planned week shared with FEAST, shared weigh-ins). |
| `project.yml` | XcodeGen. Run `xcodegen` to make the Xcode project; the `.xcodeproj` isn't committed. |
| `.github/workflows/build.yml` | macOS CI on every push: unit tests on a simulator, an unsigned Release build, ad-hoc codesign with entitlements, and an `LIFT-IPA` artifact. |

## LiftKit, file by file

| File | Key types and functions | Rules worth knowing |
|---|---|---|
| `Models.swift` | `Profile`, `WorkoutSession`, `LoggedSet`, `MorningCheck`, `FightSession`, `FightLoad` | Everything is stored in kg. Weekday 1 = Monday … 7 = Sunday internally. Remembered swaps: `Profile.swaps` (template pick → your pick, managed by `recordSwap`). `MorningCheck.hrvMethod` is `"rmssd"` (strap) or `"sdnn"` (Watch), and the two are never compared with each other. `FightLoad.load` and `hard` are FIGHT's own values when FIGHT recorded the session. |
| `Exercises.swift` | `ExerciseLibrary`, `Muscle`, `GymSetup`, `Rest` | Rep ranges, increments and gear per exercise. Rest is 2–3 min on compounds. `Rest.earliestHRCue` holds back the strap's "recovered" cue on compounds. |
| `Planner.swift` | `SessionType`, `WeekPlanner.plan`, `Templates`, `SessionMode`, `Weekday` | Rotation: 2 days = Full A/B; 3 = Upper A, Posterior chain, Upper B; 4 adds a short Single-leg + jumps day. `arms` and `zone2` are **extras** (`isExtra`): offered through `SessionType.menu`, never counted toward `gymDays`. The planner tries every placement and scores it. Leg penalty ≥ 1000 means leg work on, or within 48 h before, sparring. Plyo slots use negative set counts. Mode set changes: easy −1 set, deload ×0.6, taper ×0.5. |
| `Progression.swift` | `Progression.target`, `nextWeight`, `startingWeight`, `relatedE1RM`, `warmups`, `isPlateaued`; `Volume` | Double progression. Top of the range on every set, without a grind → one increment up and back to the bottom of the range. Below the range two sessions running → −10 %. Between sets: 3+ reps over → one step up; 2+ short → about −7 %. Hard sets per muscle: 1 for a prime mover, 0.5 for a helper. |
| `Strength.swift` | `e1RM` (Epley, RIR counted, nil past 12 reps), `rating`, `bodyParts`, `weeksToNext`, `balance` | Standards scale with body weight to the 2/3 power. Score 0–100 at 20 points per level. |
| `Load.swift` | `Load.trimp`, `srpe`, `gymLoad`, `isHard`, `fightLoad`, `days`, `acuteChronic`, `monotony`, `fightLoads`; `Readiness.compute`, `Readiness.hrvSignal` | Gym load = average of TRIMP and sRPE (sRPE = RPE × min × 0.25). Default RPE = 6 + hard sets ÷ 6, capped at 9. **Hard gym session = effort 8+.** Fitness 42 d, fatigue 7 d. Readiness: see "Shared model" below. **Must stay identical to FIGHT's.** |
| `Coach.swift` | `Coach.today`, `deloadSuggestion`, `review`, `weekly`, `hoursSinceHard` | The decision ladder is below. Deloads are reactive only. |
| `Session.swift` | `SessionFit.fit` (time limit), `superset`, `canPair`; `Warmup.routine` | Order of cuts: superset first, then trim the last accessories, then drop them. Big lifts and jumps are never cut. |
| `BodyWeight.swift` | `WeighIn` (source manual/health/fight/feast), `BodyWeight.merge/current/weeklyRate/latestOwn`, `CutStatus`, `WeightCut.status` | Merge keeps one reading per source per day. Current weight = 7-day average; rate = 21-day straight-line fit. More than 1 %/week counts as too fast. |
| `FamilyLink.swift` | `FamilyFile`, `FamilyEntry`, `FamilySession`, `FamilyPlannedSession`, `FamilyLink.entry/upcoming/fights/weighIns/importedCheck/newFightDate` | The shared contract with FIGHT and FEAST. **Keep it in step with FIGHT's `Sources/App/FamilyLink.swift` and FEAST's `Sources/FeastKit/FamilyLink.swift`.** |
| `CoachReport.swift` | `CoachReport.build` | Data for the coach PDF; `CoachReportPDF` in App lays it out. |
| `Backup.swift` | `Backup` (app "LIFT", version 1) | Profile, sessions, checks and weigh-ins. `decode` validates the file. |
| `Units.swift` | `WeightUnit`, `Units.current` | Display only. lb users step through real lb plates. |
| `Workout.swift` | `WorkoutItem`, `WorkoutStage`, `WorkoutRules` | A live session's stages: `warmup` → `countdown` → `lifting`; **sets can only be logged while lifting** (`canLog`), from the app or the Lock Screen. "Skip" on the warm-up page drops every warm-up set; "I'm warm" keeps them. `WorkoutRules` also edits and deletes logged sets (a deleted set is planned again and the effort question comes back) and lists what's left (`remaining`). |
| `Sensors.swift` | `StrapCandidate`, `StrapMatch` | Heart-rate device discovery, same approach as FIGHT. Likely sensors (advertise 0x180D, already connected to the phone, or a sensor-like name such as Garmin watch models) come first. `autoPick` connects without asking only to the device paired before (by id, or by name), or, with nothing paired, to the one HR device connected to the phone or the only one advertising HR. |
| `Summary.swift` | `SessionSummary.build` | The after-workout summary: per exercise its working sets, warm-up count, best e1RM vs the best before (new best = +0.5 %), last time's sets and next time's target (`Progression.target` with this session included); totals and tonnage vs the last session of the same type. |

## How today's session is chosen (`Coach.today`)

1. 3 days or fewer to the fight → no lifting.
2. A non-extra session already done today → "Done for today".
3. Take today's planned session, or a session missed earlier this week if legs are allowed today.
4. Legs sore, or a hard session ended less than 18 h ago → swap to an upper day if one is left this week; otherwise keep legs light.
5. Mode: a deload week if one is set. Fight taper within 14 days (half the sets; legs light from 7 days out). Cutting → no push mode; losing weight too fast → easy.
6. Readiness verdict: recover → rest or zone 2. Easy → same weights, one set less. Primed → push. Good → as planned.
7. No gym session today → zone 2 day, kickboxing day, or rest.

## A workout from start to finish (`App/LiveWorkout.swift`, `LoggerView.swift`)

1. `LiveWorkout.init`: `Templates.build` → `SessionFit.fit` → `Progression.target` for each item, plus a warm-up ramp on the first heavy compound and the general warm-up list. It starts in the `warmup` stage (or `countdown` if there's no warm-up list). A draft restored after a crash starts in `lifting`.
2. `finishWarmup(skipAll:)` → a 3 s `countdown` → `beginLifting()`, which starts the clock (`start` is reset, so the warm-up isn't counted) and the heart-rate trace. "Start now" calls `beginLifting()` directly.
3. `doneSet` (guarded by `stage.canLog`): logs the pre-filled weight × reps, sets `nextWeight` (autoregulation), handles the superset partner (no rest after the first half), and starts rest. `skipWarmupSets()` drops the current exercise's remaining ramp; `editSet` / `deleteSet` fix mistakes from the exercise sheet.
4. `tick` every 0.25 s: countdown ticks; while lifting, once a second it records heart rate, takes recovery HR 60 s into rest, saves a crash-safe draft every 30 s (`draft.json`, lifting stage only) and updates the Live Activity.
5. `finish` → a `WorkoutSession` → `Store.add` → `ReviewView` (`Coach.review` + `SessionSummary`, share image via `ImageRenderer`), then Health save, family publish and widget publish.
6. Swaps only offer `swapOptions` (alternatives not already in the session) and are remembered in `Profile.swaps`.
7. The Live Activity (`Shared/LiftActivity.swift`, `Widget/LiftLiveActivityWidget.swift`) follows the stage: warm-up shows "I'm warm" (intent action `warm`), the countdown shows no button, lifting shows "Done set" (`done`; "Done warm-up set" in orange during the ramp). The clock reads `clockStart`, which is nil until lifting.
8. The logger always shows where you are: a stage pill (WARM-UP SETS · DON'T COUNT / WORKING SETS / REST), "Exercise X of Y", working-set progress, an orange banner and an orange button during warm-up sets, and set dots per exercise. Tapping an exercise opens `ExerciseSheet`: logged sets (tap to fix, swipe to delete), what's left, last time, go to / add a set / swap.

## Feedback (`App/Feedback.swift`)

- `Feedback.play(event)` is the one way to confirm anything: a haptic, plus a short synthesised tone (AVAudioEngine, no audio files). Events: set done, warm-up set done, exercise done, weight adjusted, HR recovered, rest over, countdown tick, go, workout saved, celebrate (new best or level), saved, selection, deleted, connected, disconnected, warning.
- The audio session is `.playback` + `.mixWithOthers`: tones play over music and with the phone on silent. Off switch: You › Sounds (`lift.sounds`, default on); haptics stay on. Silent in screenshot mode.
- LIFT only. The shared `Haptics` in `Family/FamilyUI.swift` stays for the shared UI.

## Heart-rate sensors (`App/HeartRateMonitor.swift`)

- `autoConnect()` runs when a workout starts and when the strap screen opens: reconnect the saved device, else scan everything (no service filter, 30 s) plus `retrieveConnectedPeripherals` for watches already connected, and connect when `StrapMatch.autoPick` finds a safe choice.
- Connected only counts once the Heart Rate service is found. A device without it is dropped with a tip (Garmin: turn on Broadcast Heart Rate). The saved id and name are `lift.hr.device` / `lift.hr.name`. Drops reconnect by themselves, with a disconnected/connected sound.

## Store and data (`App/Store.swift`)

- Files in `Application Support/LIFT/`: `profile.json`, `sessions.json`, `checks.json` (last 120), `weighins.json` (last 400), `draft.json`. ISO-8601 dates.
- `read` copies an unreadable file aside (`name.damaged-<date>.json`) before anything can overwrite it.
- Derived values are computed properties, recomputed when read: `plan`, `fights` (FIGHT's sessions, then Health on other days, then the schedule), `loadDays`, `readiness`, `advice`, `cut`, `ratings`.
- After any data change, call `publishFamily()` (shared file) and `publishWidget()` (Today widget snapshot). After a plan change, call `rescheduleReminders()`.
- `familyLinkEnabled` is false in screenshot mode (`Demo`), so sample data never reaches the real shared file.

## Shared model with FIGHT (keep identical)

**Load.** One unit for every session: Banister TRIMP and/or session RPE × min × 0.25. Fitness moves 1/42 of the way to each day's load, fatigue 1/7. Form = fitness − fatigue.

**Readiness** (0–100; weights renormalised over the parts that have data):

| Part | worst → best | Weight |
|---|---|---|
| Form | −30 → +10 | 30 % |
| HRV trend: 7-day mean ln HRV (today included) vs days 7–60, in SDs; changes under 0.5 SD count as 0. Fewer than 7 older checks: today vs the last 14 | −2 → +0.5 | 25 % |
| Resting HR vs the last 30 days | +8 → −2 bpm | 15 % |
| Sleep points (4.5 → 8 h = 1 → 5) + (6 − soreness) | 2 → 10 | 15 % (LIFT splits it 7.5 + 7.5, or gives all 15 to whichever part is known) |
| Hours since the last hard session ended | 12 → 48 | 15 % |
| Morning jump (FIGHT only, AirPods) | 0.85 → 1.02 | 10 % |

Verdicts: 75+ primed, 55–74 good, 35–54 easy, below 35 recover.

**Hard session.** A gym session with effort 8+ (`Load.isHard`). A FIGHT session with ≥ 20 % of its time in zones 4–5 or a load ≥ 90 (`CoachEngine.isHardSession`). Each app sends `hard` with its sessions; the other uses it as sent.

## Family link contract (`family.json` in App Group `group.com.shon.family`)

- `FamilyFile { version, apps: [String: FamilyEntry] }`, with keys `"lift"`, `"fight"` and `"feast"`. Each app rewrites **only its own entry** (`FamilyLink.merged`).
- `FamilyEntry`: `updated`, `readiness`, `check` (today's morning check; HRV only when it's strap RMSSD), `fightDate`, `sessions` (last 28 days, each with `kind`, `rpe`, `averageHR`, `legs`, `load`, `hard`), `bodyWeight` + `bodyWeightDate` (the latest weigh-in **typed into that app**, never an imported one), `upcoming` (optional; LIFT fills it with the next 7 days of its plan: kickboxing classes at their time, technique as moderate and hard/sparring as hard, and gym sessions at the planned time or 19:00, 60 min, moderate).
- LIFT takes from FIGHT: fight sessions (preferred over Health for the same day), the fight date (if new and ahead), today's check if LIFT has none, and weigh-ins (merged as source `.fight`). From FEAST: weigh-ins (source `.feast`).
- FIGHT takes from LIFT: gym loads (`GymLoad`, used in fitness/fatigue, readiness and the camp plan), today's check if FIGHT has none, and a weigh-in for a day FIGHT has none.
- FEAST takes from both: logged sessions, LIFT's `upcoming`, weigh-ins and the fight date, to set each day's food targets. It writes only its weigh-in and fight date. No app owns the body weight.
- Fallback without the App Group: Apple Health. LIFT saves strength workouts with metadata `LiftSession` and `LiftRPE`, and reads kickboxing/martial-arts workouts, body mass, sleep, resting HR and HRV (SDNN).
- Adding a field: make it optional (old files still decode), add it to all three repos' `FamilyLink.swift` (FIGHT rewrites the file through its own struct, so a field it doesn't know is dropped), and add a test in each.

## Conventions

- Design rule: one main action per screen, pre-fill everything, tuck advanced options into `MoreSection` (key prefix `lift.more.`). Brand colour is blue (`Brand.accent`).
- Logic goes in `LiftKit`, with a test; views stay thin. Cite the research in the doc comment when a rule comes from it.
- New persisted fields are optional or defaulted, so old JSON still decodes (see `Profile`'s `…Raw` fields).
- Sundays as the first weekday follow the phone's calendar (`Weekday.first/ordered/position`). Storage stays 1 = Monday.
- CI is the build: there's no Xcode in the cloud environment. Push a branch, check the "Build LIFT IPA" run, then fast-forward `main`.
- Commits: author and committer are the repo owner only, with no attribution trailers.
