# LIFT: product plan

LIFT is the gym app in the FIGHT family. FIGHT runs your fight training; LIFT builds strength and muscle around it without wrecking your recovery.

**One line:** put on your heart-rate strap, tap **Start**, tap **Done** after each set, and LIFT tells you how strong you are, what to lift next and whether today is a day to push or back off.

---

## 1. The problem we're solving

You kickbox several times a week and want to:

1. build upper-body muscle,
2. build the posterior chain (hamstrings, glutes, back) on leg days,
3. fit in cardio and plyometrics,
4. **stay recovered for fight training**,
5. log lifts with almost no effort mid-set.

Most gym apps assume the gym is your only training. LIFT counts your kickboxing as training load, plans the gym week around it and adjusts each day by how recovered you are.

---

## 2. Design principles: "dumb simple"

Drawn from Apple's Human Interface Guidelines and from what works in the most-used minimal loggers:

| Rule | What it means in LIFT |
|---|---|
| **One main action per screen** | The Today screen has one big button: *Start*. The logger has one big button: *Done set*. |
| **Pre-fill everything** | Every set opens with last time's weight and reps, or the coach's new target. Usually you just tap *Done*. |
| **No required fields** | Effort, notes and soreness are optional. The app still works if you never fill them in. |
| **Logging faster than resting** | One tap per set. If logging takes longer than the rest, people stop logging. |
| **Defaults over settings** | Smart defaults; settings are tucked under *More* (same `AdvancedSection` pattern as FIGHT). |
| **Big, thumb-reachable controls** | Primary buttons at the bottom, at least 52 pt tall (Apple's minimum touch target is 44 pt). Readable at arm's length with sweaty hands. |
| **Glanceable** | Big rounded numbers (FIGHT's `Theme.number`), one accent colour, dark first. |
| **Three tabs maximum** | **Today**, **Progress**, **You**. |
| **Works locked** | Log a set from the Lock Screen / Dynamic Island without unlocking the phone. |
| **Never lose a set** | Auto-save every set and offer recovery after a crash, as FIGHT does. |

---

## 3. The family: LIFT + FIGHT

Same look, same strap, same brain, different sport.

| Shared | How |
|---|---|
| Design system | Same `Theme` (canvas, card, radius, rounded numbers, primary button). LIFT gets its own accent colour; FIGHT keeps red. |
| Heart-rate strap | Reuse FIGHT's `BLEHeartRateManager` (Heart Rate Service 0x180D, RR intervals, sensor info). |
| Morning readiness | One HRV + resting-HR check per morning, used by both apps (same `HRVMath`, same 0–100 readiness score). |
| Training load | Both apps use the same load model (TRIMP / session-RPE → fitness, fatigue, form). LIFT reads your fight sessions; FIGHT reads your gym sessions. |
| Data exchange | **Phase 1:** both apps write workouts to **Apple Health**, and each reads the other's (`kickboxing` / `martialArts` vs `traditionalStrengthTraining`). Needs no extra setup. **Phase 2:** an **App Group** shared container for richer data (readiness, planned sessions, soreness). |
| Code | Start by copying the shared files into LIFT. When both apps stabilise, move them into a shared Swift package (working name `CornerKit`) used by both repos. |

---

## 4. What data we collect, and how

Everything stays on the phone. No account.

### Logged by you (all one tap or optional)

| Data | How it's captured | Required? |
|---|---|---|
| Exercise, weight, reps per set | Pre-filled row → tap **Done** (or nudge ± first) | Yes, but usually one tap |
| Effort per set | After the last set of an exercise: three buttons, **Easy / Good / Max** (= RIR 3+ / 1–2 / 0) | Optional |
| Session effort (sRPE 1–10) | One slider when you finish | Optional (default from HR) |
| Soreness | Tap sore spots on a body outline, once in the morning | Optional |
| Kickboxing schedule | Set once in onboarding: which days, how hard (technique / bag / sparring) | Once |

### Collected automatically

| Data | Source |
|---|---|
| Heart rate + RR intervals during the session | Bluetooth strap (Polar H10 etc.), same as FIGHT |
| Rest time between sets | Timestamps of each *Done* tap |
| Body weight | Apple Health (or quick entry) |
| Morning HRV, resting HR, sleep | Strap check or Apple Health |
| Kickboxing sessions and their load | FIGHT / Apple Health workouts |
| Steps / other workouts | Apple Health, for total load |

### Calculated (what the data becomes)

| Metric | Formula / method |
|---|---|
| **Estimated 1RM (e1RM)** | Epley, `w × (1 + reps/30)`, only from sets of 10 reps or fewer (accuracy drops above that). Adjusted by RIR when given: `reps + RIR` = reps you could have done. |
| **Strength level per lift** | e1RM ÷ body weight against the standards table (§5). |
| **Body-part strength score** | Best level among the lifts that train that body part (§5). |
| **Hard sets per muscle per week** | Sets within about 4 reps of failure, counted per muscle (compound lifts count fully for prime movers, half for helpers). |
| **Session load** | TRIMP from HR, blended with sRPE × minutes, exactly as FIGHT does, so gym and fight load are on one scale. |
| **Fitness / fatigue / form** | Banister model (CTL 42-day, ATL 7-day, TSB = CTL − ATL), shared with FIGHT. |
| **Readiness** | FIGHT's score (form, HRV z-score, resting HR, sleep, soreness, hours since hard session) plus **leg soreness** and **hours until next sparring**. |
| **Fatigue signal in the gym** | Same weight × reps feels harder (lower RIR) or your heart rate recovers slower between sets than your recent average. |
| **Plateau** | e1RM for a lift has not improved for 3 weeks of normal training. |

---

## 5. Strength levels: "50 kg bench at 90 kg = Beginner"

Levels use **e1RM as a multiple of body weight**. Starting thresholds for men (women: separate table, roughly 60–70 % of these for upper body and 70–80 % for lower body):

| Lift | Beginner | Novice | Intermediate | Advanced | Elite |
|---|---|---|---|---|---|
| Bench press | < 0.75× | 0.75× | 1.0× | 1.5× | 2.0× |
| Squat | < 1.0× | 1.0× | 1.5× | 2.0× | 2.5× |
| Deadlift | < 1.25× | 1.25× | 1.75× | 2.25× | 3.0× |
| Overhead press | < 0.5× | 0.5× | 0.75× | 1.0× | 1.25× |
| Barbell row | < 0.6× | 0.6× | 0.9× | 1.2× | 1.5× |
| Romanian deadlift | < 0.9× | 0.9× | 1.3× | 1.7× | 2.2× |
| Hip thrust | < 1.0× | 1.0× | 1.75× | 2.5× | 3.0× |
| Pull-up (body + added) | < 1.0× | 1.0× (≈5 reps) | 1.25× | 1.5× | 1.75× |

These match the common "bench 1× body weight, squat 1.5×, deadlift 2×" intermediate benchmarks. The **v1 table is a starting point**, to be refined against published percentile data. Strength doesn't scale linearly with body weight (roughly with weight^0.67), so heavier lifters are adjusted slightly upward in their level; this goes in `docs/METHODOLOGY.md` when built.

**Your example:** 50 kg bench at 90 kg = 0.56× → **Beginner**. Next level (Novice) at **≈65 kg** (0.75× scaled for body weight). Screen:

> **Bench press: Beginner** ▓▓▓░░░░░░░ 
> 50 kg · Novice at 65 kg · about 12 weeks at your rate

The estimate comes from your own e1RM trend, falling back to typical beginner rates (≈1–2.5 kg per week on upper-body lifts in the first months).

### Body-part map

| Body part | Lifts that count |
|---|---|
| Chest | Bench, incline bench, dips, DB press |
| Shoulders | Overhead press, DB shoulder press |
| Back (upper) | Rows, pull-ups, lat pulldown |
| Posterior chain | Deadlift, RDL, hip thrust, back extension, Nordic curl |
| Quads | Squat, front squat, leg press, split squat |
| Arms | Curls, close-grip bench, dips |
| Neck / core (fighter extras) | Neck curls/extensions, Pallof press, ab wheel |

The **Progress** tab shows one body outline coloured by level (grey → bronze → silver → gold → red), plus **balance checks** that matter for fighters:

- **Push vs pull:** row e1RM should be ≥ ~70–80 % of bench. Fighters punch a lot and need the back to balance it.
- **Front vs back of the leg:** RDL/hip thrust vs squat. Hamstring strength protects against strains on kicks.
- **Weakest body part** gets a suggestion: "Your back is two levels behind your chest. Add rows to Thursday."

---

## 6. Fitting the gym around kickboxing

This is the core of the app. Scheduling rules, from the research on concurrent (strength + endurance) training:

| Evidence | Rule in LIFT |
|---|---|
| Adding cardio to lifting doesn't measurably hurt muscle growth or max strength, but it does blunt **power**, and more so when both happen in the same session. | Strength and kickboxing on the same day is fine if they are **≥ 6 hours apart** (minimum 3). Lift first when possible. |
| Interference is greater for **lower-body** strength in trained people and with running-based cardio. | Heavy legs go **far from sparring**. Zone-2 cardio defaults to **bike/rower**, not running. |
| Leg soreness ruins kicking and footwork. | **No heavy lower-body work within 48 h before sparring or hard pad rounds.** Upper body can sit 24 h before. |
| Muscle grows best with each muscle trained ~2×/week and ~10–20 hard sets/week. | Upper body **2×/week**. Posterior chain **1–2×/week**, reduced if kickboxing volume is high. |
| Taking sets close to failure matters more for growth than for strength. | Upper-body accessories to 0–2 RIR; heavy compounds and leg work at 2–3 RIR to protect recovery. |
| Kickboxing already contains a lot of jumping and bouncing (skipping, footwork). | Plyometrics: short and fresh, **at the start of a lift session**, counted in **foot contacts** (start ~40–60, max ~100), never before sparring. |
| Hard days hard, easy days easy. | Put gym sessions on kickboxing days where possible, so rest days stay rest days. |

### Example week (kickboxing Mon / Wed / Fri evenings, sparring Fri)

| Day | Morning / lunch | Evening |
|---|---|---|
| Mon | **Upper A** (bench focus) | Kickboxing |
| Tue | **Posterior chain + plyos** (RDL, hip thrust, Nordics, box jumps) | 20–30 min zone-2 bike (optional) |
| Wed | — | Kickboxing (technique) |
| Thu | **Upper B** (row / OHP focus) + neck + core | — |
| Fri | — | **Sparring** (legs 72 h after Tuesday) |
| Sat | Zone-2 cardio 30–45 min, or full rest | — |
| Sun | Rest | — |

LIFT builds this automatically from your kickboxing days in onboarding, and rebuilds it if the schedule changes ("sparring moved to Thursday").

### Daily adjustment

Each morning the coach looks at readiness, soreness and what's coming:

| Situation | Coach says |
|---|---|
| Readiness ≥ 75 | "Primed. Go for the rep target, try +2.5 kg on bench." |
| 55–74 | "Train as planned." |
| 35–54 | "Go easy: same weights, one set less, stop 3 reps short." |
| < 35 or hard sparring yesterday | "Rest or 20 min easy bike. Lifting moved to tomorrow." |
| Sparring within 48 h and today is leg day | "Swap: upper today, legs Saturday." |

---

## 7. The live logger

```
┌─────────────────────────────┐
│  Bench press      Set 2 of 3│
│                             │
│     60 kg   ×   8           │   ← pre-filled; tap a number for ±
│                             │
│  ♥ 142        Rest 2:00     │
│                             │
│  [        DONE SET       ]  │   ← one tap
└─────────────────────────────┘
```

- **Done set** logs the pre-filled numbers and **starts the rest timer**. Changed? Tap the number, spin a wheel, done.
- **Rest timer** defaults by lift type (heavy compound 2–3 min, accessory 60–90 s). With a strap, it shows "ready" when your heart rate has dropped back near your pre-set level, as FIGHT does between rounds.
- **Live Activity** on the Lock Screen / Dynamic Island: current set, rest countdown, HR and a **Done set** button. Log the whole workout without unlocking.
- **Next set preview:** "Next: 60 × 8" so there's no thinking.
- **Plate calculator** under the weight ("20 + 5 + 1.25 each side").
- **Warm-up sets** generated automatically for the first heavy lift (bar, 50 %, 70 %, 85 %), skippable.
- **Supersets** and **swap exercise** (machine taken) under a ••• button.
- Later: **Siri / AirPods / Action Button** "done" (FIGHT already has App Intents), **Apple Watch** app.

---

## 8. The coach

### Progression (what to lift next time)

**Double progression** for beginners and intermediates. It's simple and proven:

- Each exercise has a rep range (e.g. 6–10 for compounds, 10–15 for accessories).
- Hit the top of the range on every set → next time **+2.5 kg** (upper) / **+5 kg** (lower), reps go back to the bottom.
- Miss the bottom of the range two sessions in a row → **−5–10 %**, rebuild.
- Effort "Max" on set 1 → hold the weight next time.

### Post-workout review (one card)

> **Good session.** Bench e1RM 63 → 65 kg (+3 %). New best on rows.
> Chest: 9 hard sets this week (target 10–20); back: 12.
> Your heart rate came down 15 % slower between sets than usual; sleep was 5 h. Take it easy before Friday's sparring.

### Weekly review

- Strength changes per lift and body part, and level-ups.
- Hard sets per muscle vs target band.
- Total load: gym + kickboxing stacked, fitness/fatigue/form.
- **One** focus for next week ("Back is lagging: rows move to the start of Upper B").

### Smart warnings

- **Plateau** (3 weeks flat) → change rep range or swap a variation.
- **Deload** only when it is needed, not on a calendar: when two or more main lifts slip and readiness is down, or readiness stays low all week. One week at ~60 % volume.
- **Overreaching:** acute:chronic load > 1.5 or monotony high → "Lighten the next 3 days."
- **Fight camp mode** (from FIGHT's camp planner): gym volume tapers in the final 2–3 weeks, keeps strength with 2–3 heavy sets, no new soreness-causing exercises, and no gym in fight week.

---

## 9. Graphs (each answers a question)

| Question | Graph |
|---|---|
| Am I getting stronger? | e1RM line per lift, with the **level bands shaded behind it** (Beginner → Elite) and a projection to the next level |
| Which body part is weak? | Body outline coloured by level + bar chart of body-part scores |
| Am I doing enough work? | Weekly hard sets per muscle, with the 10–20 target band |
| Am I overdoing it? | Stacked daily load (gym vs kickboxing) + form line |
| Was today hard? | HR over the session with set markers |
| Is my recovery improving? | Rest-period HR recovery trend and morning HRV |

Swift Charts, no extra libraries.

---

## 10. Building it

Same stack as FIGHT: **SwiftUI, iOS 17, XcodeGen, GitHub Actions build**, local JSON storage in Application Support, HealthKit, CoreBluetooth, ActivityKit (Live Activity), WidgetKit, App Intents.

```
LIFT/
  project.yml
  Sources/App/          screens, logger, coach
  Sources/Shared/       Live Activity attributes (app + widget)
  Sources/Widget/       Live Activity + Home Screen widget
  Sources/LiftKit/      exercises, strength standards, e1RM, progression, scheduler (pure Swift, tested)
  Tests/LIFTTests/
  docs/PLAN.md, docs/METHODOLOGY.md
```

Pure-logic code (standards, e1RM, progression, scheduler) lives in `LiftKit` with unit tests, as FIGHT does with `PlanKit`.

### Phases

| Phase | Delivers |
|---|---|
| **0. Setup** | XcodeGen project, CI build, theme + BLE manager copied from FIGHT, exercise library (~40 lifts with muscle mapping) |
| **1. Logger (MVP)** | Onboarding (body weight, kickboxing days, goal), Today → Start → one-tap sets, rest timer, HR strap, history, Apple Health export, crash recovery |
| **2. Know where you stand** | e1RM, strength levels per lift and body part, Progress tab with charts |
| **3. Coach** | Double progression, kickboxing-aware week planner, readiness + daily adjustment, post-workout review |
| **4. Family** | Read FIGHT sessions from Apple Health, then shared App Group readiness, combined load, camp mode |
| **5. Polish** | Live Activity logging, widgets, Siri/Action Button, weekly review, PDF/share card |
| **Later** | Apple Watch logger, velocity tracking with phone camera or a bar sensor, coach-shared plans (FIGHT's PlanKit format), shared Swift package for both apps |

---

## 11. Ideas for later

- **Bar speed** from the phone camera or a BLE velocity sensor: auto-detect reps and effort, and catch fatigue before you feel it.
- **Grip strength test** with a BLE dynamometer as a daily readiness check.
- **Jump test** (AirPods motion, already in FIGHT) as a leg-freshness check before leg day.
- **Weight-class aware:** in a cut (from FIGHT), the coach protects strength and stops chasing size.
- **Gym equipment profile:** "I only have dumbbells today" swaps the session.
- **Time box:** "I have 35 minutes": the coach trims accessories, keeps the main lifts.
- **Share card:** level-up stickers for Instagram stories (FIGHT's `StoryShare`).

---

## References (to be expanded in METHODOLOGY.md)

- Schumann M. et al. (2022). Compatibility of concurrent aerobic and strength training for skeletal muscle size and function: an updated systematic review and meta-analysis. *Sports Medicine* 52. [link](https://link.springer.com/article/10.1007/s40279-021-01587-7)
- Wilson J.M. et al. (2012). Concurrent training: a meta-analysis examining interference of aerobic and resistance exercises. *J Strength Cond Res* 26(8).
- Schoenfeld B.J., Ogborn D., Krieger J.W. (2017). Dose-response relationship between weekly resistance training volume and increases in muscle mass. *J Sports Sci* 35(11).
- Schoenfeld B.J. et al. (2016). Effects of resistance training frequency on measures of muscle hypertrophy. *Sports Medicine* 46(11).
- Robinson Z.P. et al. (2024). Exploring the dose-response relationship between estimated resistance training proximity to failure, strength gain, and muscle hypertrophy. *Sports Medicine* 54.
- Zourdos M.C. et al. (2016). Novel resistance training-specific RPE scale measuring repetitions in reserve. *J Strength Cond Res* 30(1).
- Foster C. et al. (2001). A new approach to monitoring exercise training. *J Strength Cond Res* 15(1).
- van Dyk N. et al. (2019). Including the Nordic hamstring exercise in injury prevention programmes halves the rate of hamstring injuries. *Br J Sports Med* 53.
- Apple Human Interface Guidelines: [Workouts](https://developer.apple.com/design/human-interface-guidelines/workouts), Layout, Accessibility.
