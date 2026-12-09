<p align="center">
  <img src="docs/assets/logo.svg" alt="LIFT" width="160">
</p>

<p align="center">
  <a href="https://github.com/drivepulator/LIFT/actions/workflows/build.yml"><img src="https://github.com/drivepulator/LIFT/actions/workflows/build.yml/badge.svg" alt="Build status"></a>
  <img src="https://img.shields.io/badge/iOS-17%2B-111111?logo=apple&logoColor=white" alt="iOS 17 or later">
  <img src="https://img.shields.io/badge/data-on--device%20only-111111" alt="Data stays on device">
</p>

LIFT is an iPhone gym app for fighters, the sister app to [FIGHT](https://github.com/drivepulator/FIGHT). It plans your gym week around kickboxing, tells you what to lift, logs each set with one tap and ranks how strong you are.

No account. No subscription. No server.

## What it does

| You ask | LIFT answers with |
|---|---|
| How do I fit the gym around kickboxing? | A week built from your kickboxing days: no heavy legs within 48 h of sparring, 6+ h between lifting and fight training, upper body twice, posterior chain + plyos once, zone 2 on easy days |
| What do I lift today? | One session, pre-filled with your weights. Adjusted each morning by readiness, soreness and what's coming up |
| How strong am I? | A level per lift and per body part (Beginner → Elite) from your estimated max against body-weight standards. 50 kg bench at 90 kg = Beginner, Novice at ≈65 kg |
| What weight next time? | Double progression: beat the top of the rep range on every set and the weight goes up |
| Am I doing enough? | Hard sets per muscle per week against the 10–20 set range that builds muscle |
| Am I overdoing it? | Gym and kickboxing load on one chart, fitness/fatigue/form, and a deload call when you need one |

## Logging

1. Tap **Start**.
2. Each set is pre-filled. Lift, tap **Done set**. Change a number with − / + only if you need to.
3. The rest timer starts by itself. With a heart-rate strap it tells you when your heart rate is back down.
4. After an exercise, one optional tap: **Easy / Good / Max**.
5. Log sets from the **Lock Screen** without unlocking.

Warm-up sets and plates per side are worked out for you. Swap an exercise, add a set or skip from the ••• menu.

## Setup

First launch asks: body weight and age, lifting experience, kickboxing days (technique / hard / sparring, morning or evening), gym days per week (2–4), equipment (full gym, dumbbells, home), optional known lifts and an optional fight date. Change any of it in **You**.

## The family

| | FIGHT | LIFT |
|---|---|---|
| Trains | Rounds, bag, pads, sparring, roadwork | Strength, muscle, plyos, zone 2 |
| Strap | Bluetooth heart-rate strap | Same strap |
| Readiness | Morning HRV, resting HR, sleep, soreness, load | Same model |
| Load | TRIMP + session RPE | Same scale, and reads FIGHT's sessions from Apple Health |

## Install

GitHub Actions builds an unsigned IPA on every push (**Actions → Build LIFT IPA → LIFT-IPA**). Sideload it with Sideloadly, the same way as FIGHT.

## For developers

```
brew install xcodegen
xcodegen generate
open LIFT.xcodeproj
```

- `Sources/LiftKit`: pure logic (exercises, strength standards, progression, week planner, load, readiness, coach), unit-tested in `Tests/LIFTTests`
- `Sources/App`: SwiftUI app
- `Sources/Widget`: Live Activity
- `docs/PLAN.md`: product plan and the research behind it
- `docs/ARCHITECTURE.md`: how the code works, file by file, and what is shared with FIGHT

## Disclaimer

LIFT is a training tool, not medical advice. Stop if something hurts.
