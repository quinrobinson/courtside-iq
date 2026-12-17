# On-device AI test (local-first plan, LF4 and LF5)

Runs 20 real per-game cases and 5 player stories (anonymized, from live
games) through the phone's own model, then puts each answer beside the Claude
insight parents see today.

The case file is **not in git** (this repository is public). You get
`cases.json` separately. Never commit it, or anything in `scripts/bakeoff/out/`.
Both are in `.gitignore`.

## What you need

- **iPhone:** iPhone 15 Pro or newer, on iOS 26, with Apple Intelligence turned
  on (Settings > Apple Intelligence & Siri). A Mac with **Xcode 26**.
- **Android:** Pixel 9 or newer (or another phone Google lists for Gemini Nano).
  The first run downloads the model, which can take several minutes on Wi-Fi.

## Steps (Terminal on your Mac, in the courtside-iq folder)

1. Get this branch:
   `git fetch origin && git checkout lf4-ondevice-bakeoff`
2. Put the `cases.json` you were sent at `scripts/bakeoff/cases.json`.
3. Load the cases into the app on your computer only:
   `python3 scripts/bakeoff/install_cases.py scripts/bakeoff/cases.json`
4. Plug in the phone, unlock it, then run:
   `mkdir -p scripts/bakeoff/out && fvm flutter run --dart-define=ONDEVICE_BAKEOFF=true | tee scripts/bakeoff/out/log.txt`
   The app opens normally. The test runs in the background; wait until the
   Terminal shows `[bakeoff-info] DONE` (a few minutes), then press Ctrl+C.
5. Build the review page:
   `python3 scripts/bakeoff/score.py scripts/bakeoff/out/log.txt scripts/bakeoff/cases.json`
   then `open scripts/bakeoff/out/ios-v7-od/review.html` (or `android-v7-od`).
6. Score each case in `scripts/bakeoff/out/<platform>/scores.csv` (opens in
   Numbers or Excel): tone 1 to 5, basketball sense 1 to 5, would ship y/n.
7. Repeat steps 4 to 6 with the other phone (rename `log.txt` first, or it is
   overwritten).
8. When finished, empty the cases out of the app again:
   `python3 scripts/bakeoff/install_cases.py --remove`

**Pass bar:** per-game insights you would ship as they are. The player story is
graded honestly; it is the harder job for a small model.

## Which prompts it tests

By default the run uses the on-device prompts (`v7-od`, in
`lib/courtside_iq/ondevice_prompts.dart`): the app works out every fact and
label, the model writes only the sentences (and from v7-od the app also writes
the player story's headline). Every reply is then checked
against the facts (`lib/courtside_iq/ondevice_reply_check.dart`). If the check
finds a problem (a wrong number, "without scoring" for a game with points, a
guessed pronoun, a banned stock phrase), the model is asked once more with the
problems listed. A reply that still fails is marked `fallback`: in the app it
would be replaced by a template and never shown. The review page shows both.

To repeat the first run with Claude's live prompts, add
`--dart-define=ONDEVICE_PROMPT=v3` (no checks, no retry). The review page
lands in `scripts/bakeoff/out/<platform>-v7-od/` or `out/<platform>/` for v3.
Earlier on-device versions live in git history (v5-od: commit 40452e9;
v6-od: commit 072b584).

## If something goes wrong

- `model=unavailable (deviceNotEligible)`: the phone can't run Apple's model.
- `appleIntelligenceNotEnabled` / `modelNotReady`: turn Apple Intelligence on,
  wait for its download to finish (Settings shows progress), and run again.
- Android build fails mentioning `overrideLibrary`: add the package name it
  prints to `android/app/src/debug/AndroidManifest.xml`, in the `uses-sdk` line.
- Android `unavailable`: the phone isn't on Google's Gemini Nano list.

## Files

- `lib/courtside_iq/insight_prompts.dart`: the prompts, ported from the Edge
  Functions. `test/insight_prompts_test.dart` proves they match, using goldens
  from `prompt_goldens.ts` (re-run it after any prompt change in TypeScript).
- `lib/backend/ondevice_ai/`: the bridge to the phone's model and the runner.
- `ios/Runner/AppDelegate.swift`: Apple Foundation Models.
- `android/app/src/debug/kotlin/.../OnDeviceAi.kt`: ML Kit Prompt API. Debug
  builds only; release builds get an empty stub and no extra library.
