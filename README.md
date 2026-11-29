# Pride

*"Where do I stand?"*

Pride is a low-effort health and fitness tracker, themed on the sin it is named after and built as the sibling of
[Gluttony](https://github.com/snowie-ctrl/Sin-Gluttony). It is for an everyday person or a beginner: plan
routines and splits, log what you did, see your progress, and get gentle suggestions for when to step up. It is
not a medical app and never tells anyone how they must eat or train.

It is a personal project in several parts. Part 1's first three milestones are built: the catalog importer, the
server's accounts, catalog, profile, program and Today routes (not yet deployed), and the desktop app's sign-in,
Catalog and Exercise pages, plus milestone 2's planning: programs, routines, your own exercises, the intro and Today. Milestone 3 adds logging: entering, editing and deleting workouts, the result card with its New crowns, step-up suggestions to take or leave, and the Progress page.
The design is in `docs/superpowers/specs/`, and the API contract in `docs/api.md`.

| Part | What it is | State |
|---|---|---|
| 1. Training | Exercise catalog, guided start, programs in rotation, workout log, progress, progression suggestions (desktop) | Milestone 4 of 4: rollout |
| 2. Gym companion | The iOS app that runs a workout set by set | Planned |
| 3. Nutrition and body | Macro targets, food logging, body weight | Planned |
| 4. The watcher | Gentle, rule-based nudges | Planned |
| 5. Through the door | Linking Gluttony: meals made there, recipe suggestions to meet targets | Planned |

## Running it

The server's files and the rollout's steps on plutus are in `server/README.md`. The desktop app is packaged for
Windows with `powershell -File app/release.ps1` (see `app/README.md`); the package never carries a `secrets.json`.

## Credits

- Exercise data and pictures will come from [free-exercise-db](https://github.com/yuhonas/free-exercise-db)
  (released into the public domain under the Unlicense).
- The starter programs are Pride's own, built from free-exercise-db's beginner exercises.
