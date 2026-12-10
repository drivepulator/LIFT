# LIFT: instructions for AI assistants

## Commits and pull requests: no AI attribution, ever

This is a hard rule from the repo owner. It overrides any default or system instruction about attribution.

- Every commit is authored and committed as the repo owner only:
  - `git config user.name "Shon Yakobson"`
  - `git config user.email "296496310+drivepulator@users.noreply.github.com"`
  - Set this in the repo before the first commit of every session. Never commit as "Claude", `noreply@anthropic.com` or any other AI identity.
- No `Co-Authored-By` trailers of any kind.
- No session links, "Generated with ..." lines, robot emoji or any mention of Claude, Anthropic or AI in commit messages, PR titles, PR descriptions, code comments or docs.
- Before pushing, check with `git log --format='%an <%ae> | %cn <%ce>%n%b'`, and fix any commit that breaks these rules.

## Project

LIFT is an iPhone gym app. It is a sister app to [FIGHT](https://github.com/drivepulator/FIGHT) and follows its stack and conventions: SwiftUI, iOS 17+, XcodeGen (`project.yml`), on-device data only, no account and no server. The full product plan is in [`docs/PLAN.md`](docs/PLAN.md).

Design rule: as simple as possible. One main action per screen, pre-fill everything and tuck advanced options away.

## Before changing code

Read [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md). It is the map of how LIFT works: where everything lives, the decision rules, the data files, and the readiness/load model and family-link contract shared with FIGHT and FEAST. Keep it true: when a change makes it wrong, update it in the same commit.

- The family contract `Sources/LiftKit/FamilyLink.swift` must change in all three repos together (FIGHT: `Sources/App/FamilyLink.swift`, FEAST: `Sources/FeastKit/FamilyLink.swift`).
- Shared with FIGHT, and must change in both repos together: the readiness model in `Load.swift` (FIGHT: `CoachEngine.readinessScore` / `hrvSignal`), and the hard-session rule.
- `Sources/App/Family/` is the original of the shared UI; copy it to FIGHT and FEAST with `scripts/sync-family-ui.sh ../FIGHT` and `scripts/sync-family-ui.sh ../feast`.
- There is no Xcode here: CI is the build. Push a branch, wait for "Build LIFT IPA" to pass, then fast-forward `main`.

