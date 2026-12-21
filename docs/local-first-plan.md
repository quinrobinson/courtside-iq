# Courtside IQ: Local-First + On-Device AI Plan

Status: **Decisions made, build in progress** (updated 2026-12-17). Drive this plan with `/next`.

## 0. Runbook (the single source of "what's next")

Build steps (LF7, LF8, ...) stay `[ ]` until their pull request is merged. Type `/next` in any Claude Code session. It reads this table, reports where we are, does the next
Claude step (proposing a plan and waiting for approval before any code), or gives click-by-click
steps for the next step that is yours. When a step is done it ticks the box and moves the arrows.

Legend: `[x]` done, `[ ]` not done, **→** the next step for that owner. Owner is **Claude**, **You**,
or **Both**. "Waits on" must all be `[x]` before a step can start. Tracks B and C run in parallel.

**Track A: decide and measure**
| # | Step | Owner | Waits on | Detail |
|---|---|---|---|---|
| [x] LF1 | Decide D1-D3, D5, D6 | You | | §7 |
| [x] LF2 | Confirm D4: AI insights premium-only (yes) | You | | §7 |
| [ ] LF3 | Pull device mix from App Store Connect and Play Console | You | | §6 L0 S2 |
| [x] LF4 | Write the model bake-off kit (prompts, 20 anonymized test games, scoring sheet). **Built: PR #45.** 20 games + 5 player stories from prod (anonymized, kept out of git: the repo is public). Prompts proven identical to the Edge Functions. Swift/Kotlin not yet compiled (no Xcode here). Prod has no 8U-10U cases. | Claude | | §6 L0 S1 |
| [x] LF5 | Run the bake-off on an iPhone 15 Pro+ and a Pixel 9+. **iPhone done 2026-12-14** (v3, then on-device prompts v5-od, v6-od, v7-od, on PR #45). v7-od: 25/25 ran, median 1.4 s; every reply is checked against the facts in code, retried once, and replaced by the template if it still fails. No wrong fact reached a passing note; stories 5/5 passed the check first try (4/5 judged shippable); about 70% of games got a model note, the rest the template. **Decided 2026-12-15: both the player story and the per-game note run on the phone**, checked, with the template fallback (consistent with D2). v3 findings are in the private testdata repo; the scored v5-v7 review pages are local only (`scripts/bakeoff/out/`, never committed). **Android decided 2026-12-15:** no supported Android phone on hand (the Galaxy A15 5G cannot run Gemini Nano), so Android gets the template notes for both insights, with the on-device model off, until Gemini Nano is tested on a supported phone (Pixel 9+ or Galaxy S24/S25 class) with the same 25 cases. | You | LF4 | §6 L0 S1 |

**Track B: local data layer (parents see no change)**
| # | Step | Owner | Waits on | Detail |
|---|---|---|---|---|
| [x] LF6 | Propose the file-by-file plan for the data layer; you approve it (approved 2026-12-14, see §6 L1) | Both | | §6 L1 |
| [x] LF7 | Local database schema + switch (PR 1, merged 2026-12-17: quinrobinson/courtside-iq#40) | Claude | LF6 | §6 L1 |
| [x] LF8 | Dart ports of the SQL triggers + parity tests (PR 2, merged 2026-12-17: quinrobinson/courtside-iq#41) | Claude | LF7 | §2, §6 L1 |
| [x] LF9 | Repository interfaces + local reading, saving, photos, dev copy-down (PRs 3-5) behind `kLocalFirst`. All 5 PRs merged into main 2026-12-17, in order: #40 schema, #41 math, #42 reading, #43 saving, #44 copy-down. main then equalled the old top of the stack, which passed 1,045 tests | Claude | LF8 | §6 L1 |
| [x] LF10 | Device check with `kLocalFirst` on: every screen looks and behaves the same. **Passed 2026-12-17** on iPhone 18 Pro Max (release build, test account copied down): every screen read correctly; save with undo, add/edit player, photo, team, tournament and delete all survived a close and reopen. Found a pre-existing gap (deleted game stayed on the profile list), fixed separately in PR #47 | You | LF9 | §6 L1 |

**Track C: designs (Figma file `uvHb6`, review area below the flows)**
| # | Step | Owner | Waits on | Detail |
|---|---|---|---|---|
| [x] LF11 | Draft frames: first run with no sign-in, "Bring over your games", export/import + backup reminder, one-option paywall, "You're set for life" message. Done 2026-12-17: 12 screens in the 2.0 Figma file, Screens page, named "(local-first)" in their flow sections and wired with connectors. Added at review: app lock (Face ID) and a Today reminder to cancel the old iOS subscription | Claude | LF2 | §6 L4, §6b |
| [x] LF12 | Review and approve the frames. Approved 2026-12-17 after two rounds (one-line welcome headline "Ready for tip-off"; export named "Save a backup file"; cancel step in the app's warning style with an orange button) | You | LF11 | |

**Track D: on-device insights**
| # | Step | Owner | Waits on | Detail |
|---|---|---|---|---|
| [x] LF13 | Prompt builders + post-processing in Dart, Swift and Kotlin platform channel (most of it exists from LF4: wire it to real games, add templates, release-build Android). On-device generation on iOS only; Android uses templates until its run passes (LF5). **Merged 2026-12-18, PR #46.** Prompts iterated on the iPhone to v10-od and locked: games 9/20 shippable as written, stories 5/5, no wrong fact reaches a passing note | Claude | LF5, LF9 | §3, §6 L2 |
| [x] LF14 | Template fallback library (Claude drafts, you approve the copy). Carries about 30% of per-game notes on supported phones (v7-od), not just unsupported ones, so it needs real variety. **Merged 2026-12-18, PR #48.** Copy in `docs/lf14-template-copy.md`; a test holds 1,000+ combinations to the same fact check as the model's replies | Both | LF9 | §4 |
| [x] LF15 | Device check: insights on a supported iPhone and an unsupported phone (Quin's Galaxy A15 5G: templates appear, no error, no blank space). A supported Android phone only once Android on-device is turned on. **Passed 2026-12-18** on both: AI note and story on the iPhone, template note and story on the A15 | You | LF13, LF14 | §6 L2 |

**Track E: migration, sign-in removal, pricing**
| # | Step | Owner | Waits on | Detail |
|---|---|---|---|---|
| [x] LF16 | Create the $24.99 lifetime product in App Store Connect, Play Console, RevenueCat. **Done 2026-12-20:** `courtside_lifetime` on both stores (App Store: Ready to Submit, review screenshot added; Play: purchase option `lifetime`, Buy, Active); in RevenueCat attached to `premium_users` and a Lifetime package added to the `default` offering. A sandbox purchase on the iPhone completed and turned the app Premium; it also found the Menu not refreshing (fixed in #55) | You | LF12 | §6b |
| [x] LF17 | Build migration, remove sign-in, build new paywall and subscriber message, plus the two screens added in LF12: app lock (Face ID, off by default; needs a biometrics package, ask first) and the Today cancel reminder (shown until RevenueCat says the old plan won't renew). **Done 2026-12-20:** PRs #50 to #54 merged, each checked on the iPhone. Still open: app lock with a fingerprint on an Android phone; buying the lifetime unlock (needs LF16, checked in LF18); the cancel banner clearing after a real cancel (LF18) | Claude | LF10, LF12, LF15 | §6 L3, L4, §6b |
| [x] LF18 | Sandbox test: data copies down intact, a past subscriber stays premium, a new parent can buy. **Done 2026-12-20** on the iPhone (TEST project, fresh sandbox Apple account): a store-app subscriber was moved over automatically by the local-first update, saw set-for-life and the cancel banner; cancelling in Settings cleared the banner before the sandbox period ended (needed a fix, PR #56: RevenueCat's cached answer); a new parent bought lifetime and the Menu flipped to Premium with no restart. Notes: a lifetime unlock follows the Apple account, so it moved onto another app account at sign-in (use a fresh sandbox Apple account per test); one sandbox purchase showed success but Apple kept no record, a retry worked, recheck in LF20. A test subscriber is non-Premium after expiry until LF19 grants lifetime | Both | LF16, LF17 | §6 L3 |
| [x] LF19 | Grant lifetime to every past subscriber in RevenueCat (about 9). **Done 2026-12-20:** promotional `premium_users`, Lifetime, granted in production to all 9 paying customers from the live `subscriptions` table (6 current iPhone monthly, 3 lapsed: 2 iPhone, 1 Android), each checked as having paid. The account-less Android subscriber from July (`$RCAnonymousID:3b111541…`) is the same RevenueCat customer as the Android row, so covered | You | LF18 | §6b |

**Track F: release and sunset**
| # | Step | Owner | Waits on | Detail |
|---|---|---|---|---|
| [x] LF20 | Privacy policy, store privacy labels, store copy. **Done 2026-12-21**, all approved, nothing live yet: on branch `lf20-legal` the new privacy policy and terms (`site/policy.html`, `site/terms.html`), the website's lifetime pricing and support answers (`site/index.html`, `site/support.html`), the store privacy answers (`docs/lf20-store-privacy-labels.md`) and store copy (`docs/lf20-store-copy-2-2.md`); a seventh, privacy screenshot for both stores (Figma Store Screens N7 and P7, exported to `store-assets/2-2/`), the six existing screenshots ship unchanged. Contact stays support@courtsideiq.app (Google Workspace). Going live is part of LF21 | Both | LF18 | §6 L5 |
| [ ] LF21 | **→ (You)** Put the site live (merge `lf20-legal`, then `wrangler pages deploy site --project-name courtsideiq-site --branch main`), enter the privacy answers and store copy, upload the screenshots. Submit, staged rollout, cancel Android subscriptions, remove subscriptions from sale at 100% | You | LF19, LF20 | §6b |
| [ ] LF22 | Supabase read-only | Claude (with your approval for prod) | LF21 at 100% | §6 L5 |
| [ ] LF23 | Shut Supabase down after the 6-month window. First, Claude lists every account that never moved its games and Quin emails those parents from support@courtsideiq.app offering a copy (2.2 needs iOS 16.4, so parents on an iPhone 6s, 7 or first SE stay on 2.1 and can't move; decided 2026-12-21) | Both | LF22 + 6 months | §6 L5 |

## 1. The goal, in one paragraph

Move every parent's data off Supabase and onto their phone, and move AI insights off the Claude API
and onto the phone's built-in model (Apple Foundation Models on iOS, Gemini Nano via ML Kit GenAI on
Android). The experience a parent sees should not change, except where it gets simpler (no account
needed). Data never leaves the device, there is no per-insight API cost, and the app works fully in
a gym with no signal.

## 2. What the codebase audit found

**Good news (makes this tractable):**
- Supabase is mostly behind repository classes: `players_repository`, `games_repository`,
  `game_detail_repository`, `today_repository`, `account_repository`, `teams_events_repository`,
  `player_insight_service`, and the `game_sync/` uploader. 34 files touch Supabase in total, but
  the repositories are the real seam.
- `sqflite` and `hive` are already dependencies, so a local database needs no new package.
- Entitlement is already read from the RevenueCat SDK on-device
  (`lib/features/home/entitlement_status.dart`), not from Supabase.
- The metric math is already mirrored in Dart (`lib/courtside_iq/metrics_config.dart`,
  `game_metrics.dart`, `growth_iq.dart`).
- Both AI prompts are small: a few lines of computed tier labels in, a short structured JSON object
  out. This is the exact task shape on-device models handle best.

**Logic that lives in Postgres today and must be ported to Dart:**
| SQL object | What it does | Port to |
|---|---|---|
| `compute_trend_snapshot` + triggers | Rolling 5-game metrics per player | `lib/courtside_iq/trend_snapshot.dart` |
| `pgs_derive_from_events`, `stat_events_rederive_*` | `stat_events` are the source of truth; box score derived from them | `lib/courtside_iq/stat_event_rollup.dart` |
| `get_age_band` | Age band from birth date | probably already in Dart, verify |
| `player_count`, `game_count`, `free_*_limit`, `is_premium` | Free-tier limits enforced by RLS | client-side gate (already exists in UI) |
| `delete_current_user` | Account deletion cascade | "Delete all my data" = drop local DB |

**Other Supabase surfaces:** Auth (Apple, Google, email), player photos in Storage, the
`feedback` insert, the `revenuecat-webhook`, `ai_usage` logging.

## 3. On-device AI: what is real today

### iOS: Apple Foundation Models  [likely, verify on Apple's page before building]
- Requires iOS 26+ **and** Apple Intelligence hardware (iPhone 15 Pro and newer) **and** Apple
  Intelligence turned on, in a supported language/region, with the model downloaded. The app must
  check `SystemLanguageModel.default.availability` every time.
- Context window 4K tokens (8K on newer chips from 27.2). Our prompts are well under 1K. Fine.
- **Guided generation** (`@Generable` structs) returns typed output, so the JSON-parsing and
  fence-stripping code in the Edge Functions goes away on iOS.
- Our app's minimum is iOS 15. That stays; the AI path is simply gated on availability.

### Android: ML Kit GenAI Prompt API on Gemini Nano (AICore)  [likely]
- The **Prompt API** is the one we need (Summarization/Rewriting are fixed-purpose and don't fit).
  It is listed as **beta**. Expect API churn.
- Device list is short: Pixel 9 / 10 / 11, Galaxy S26 and recent Z foldables, and some OnePlus,
  Xiaomi, Honor, Motorola flagships. Not supported on unlocked bootloaders.
- No guided generation equivalent [likely]: we prompt for JSON and parse defensively, which is what
  the Edge Functions already do. That parsing logic ports to Dart.

### Flutter integration
No official Flutter plugin for either. Recommendation: our own thin platform channel
(`lib/courtside_iq/ondevice_ai/` Dart interface, ~150 lines Swift, ~150 lines Kotlin). The surface
is one call: `generate(prompt, schema) -> json`. Community plugins exist but a beta API on Android
plus a dependency we don't control is two moving parts instead of one.

### The hard truth: most parents' phones probably won't qualify  [guessing, needs data]
Youth-sports parents skew toward phones 2 to 5 years old and mid-range Androids. A realistic guess
is that a minority of current users have a supported device with the feature turned on. So the
fallback is not an edge case; it is likely the majority experience. Section 4 designs for that.

## 4. The insight fallback chain

```
1. On-device model available?      -> generate on device (Foundation Models / Gemini Nano)
2. Not available / failed / slow?  -> deterministic insight from templates (pure Dart)
3. Below data threshold?           -> unchanged: no insight, same "not yet" states as today
```

**Recommended fallback: rules-based templates, not cloud.** The inputs are already reduced to tier
labels, trend direction and a highlight metric before any model sees them. A well-written library
of templates (several variants per metric x tier x trend, picked deterministically per game so the
games list doesn't repeat) gets most of the per-game value. It keeps the privacy promise absolute,
works offline, and costs nothing. It is weaker for the player-level narrative's `growth_edge`
("watch for the read when the ball swings to the weak-side wing"), which is the most
basketball-intelligent thing Sonnet writes today. We can write a curated bank of those per
strength/growth area; that is a content task, and it is honestly where quality will dip.

The alternative is a stateless cloud fallback (Claude via a tiny proxy that stores nothing). It
keeps quality for unsupported phones, but it means keeping a server, an API key and a cost line,
and the "your data never leaves your phone" message becomes "usually never." See decision D2.

Caching rule is unchanged: generate once per new game, store the result in the local DB, never
regenerate on profile open. Store `model` as `apple-fm`, `gemini-nano` or `template` so we can see
the mix.

**Quality expectation [likely]:** the ~3B on-device models will be fine for the per-game insight
(Haiku-level task). They will be noticeably weaker than Sonnet on the narrative. Spike S1 measures
this before we commit.

**What S1 found on iPhone (2026-12-14, LF5):** the opposite of the expectation. With Claude's prompts
the model got facts wrong in both insights. With on-device prompts where code supplies every fact,
label and the story headline, the 5-game story became the stronger of the two (every story passed the
fact check first try), and per-game notes plateaued at about half "would ship as written", with the
misses vague rather than wrong. So the chain gains a step: every on-device reply is checked against the
facts in code, retried once with the problems listed, and replaced by the template if it still fails.

## 5. What changes for parents (and what we protect)

| Area | Today | Local-first | Experience change? |
|---|---|---|---|
| Tracking, stats, Growth IQ | Supabase | SQLite on device | None |
| AI insights | Claude, needs signal | On device or templates, works offline | Faster, offline. Narrative quality may dip on fallback |
| Sign-in | Required | **Not needed** | Simpler. Needs Figma for new onboarding |
| Subscriptions | RevenueCat keyed to Supabase uid | RevenueCat anonymous ID + Restore Purchases; existing users keep old uid | None if done right |
| New phone | Sign in, data is there | iCloud / Google device backup restores it; plus manual export/import | **Real change.** See below |
| Two parents, one kid | Shared login works | Not supported (no sync) | **Real change** for families who do this |
| Delete account | Server cascade | Delete all data on device | Simpler |

**Two genuine losses to accept or solve:**
1. **Device loss without backup = data loss.** iOS includes the app's Documents folder in iCloud
   backups by default [likely]. Android Auto Backup covers up to 25 MB per app if enabled
   [likely]. Our data is tiny, so both should work, but parents who have backups off lose
   everything. Mitigation: an "Export my data" file (and import) in the menu, with a gentle
   reminder after N games.
2. **Shared tracking between parents.** If both parents log games for one kid on two phones today,
   that breaks. Later option: iCloud CloudKit private database sync on iOS (Apple holds it, we
   still run no server). No Android equivalent without a server. Worth checking how many accounts
   share players before deciding (one SQL query on prod, read-only).

## 6. Phased plan

Each item carries the usual three boxes: built, wired, device-verified.

### L0. Decisions and spikes (no app changes)
- [ ] **D1-D4 decided** (section 7)
- [ ] **S1 Model bake-off.** Run both existing prompts through Foundation Models (Xcode playground
      on a 15 Pro+) and Gemini Nano (Pixel 9+) using 20 real anonymized test-env games. Score
      against current Claude output on: follows rules (no em dash, no name in summary, word
      limits), valid structure, tone, basketball sense. Pass bar: per-game >= "would ship";
      narrative graded honestly.
- [ ] **S2 Device mix.** Pull device model distribution (App Store Connect > Analytics, Google Play
      Console > Statistics, grouped by device) to estimate % of users with a supported model.
- [x] **S3 Shared-player check** (done 2026-12-14, see D3). Read-only query on prod: how many players are logged by more
      than one account. Decides whether sync is a must-have.

### L1 approved plan (LF6, 2026-12-14)
Branch `lf-local-data-layer`, five PRs, all behind `kLocalFirst` (off in release builds):
1. Local DB: sqflite schema for players, games, player_game_stats, stat_events, player_teams,
   game_events, player_development_insights, player_trend_snapshots. Reference lists bundled.
2. Dart ports of compute_trend_snapshot and the stat_events rollup, with parity tests built from
   real TEST-project games (read-only queries).
3. Read side: local source behind each of the six repositories (public APIs unchanged).
4. Write side: scattered direct writes consolidated, then given a local path (player CRUD, birth
   date, game save, teams/events, allowance counts, photos to app documents).
5. Dev-only copy-down from TEST Supabase to the local DB (reused by LF17 migration).
Stays on Supabase until later steps: auth, account, feedback, AI insights (insights show their
"not yet" state with the switch on until LF13). Approved new dev dependency: `sqflite_common_ffi`
(tests only).

### L1. Local data layer (invisible to parents)
- [x] Local schema in sqflite mirroring the tables we actually read (players, games,
      player_game_stats, stat_events, game_events, teams, insights, snapshots)
- [x] Repository interfaces extracted; `Supabase*` and `Local*` implementations side by side
- [x] Dart ports of the SQL triggers (table in section 2), pure Dart in `lib/courtside_iq/`
- [x] **Parity tests:** fixture games produce identical snapshots/rollups in Dart and in SQL
- [x] Photos saved to app documents instead of Storage
- [x] Debug flag `kLocalFirst` switches implementations; app behaves identically either way (checked on a phone in LF10, 2026-12-17)

### L2. On-device insights
- [x] Prompt builders ported from the Edge Functions to Dart (`lib/courtside_iq/insights/`)
- [ ] Platform channel: Swift (Foundation Models, guided generation) **done**; Kotlin (ML Kit Prompt API) built in the LF4 kit but off until Android passes a bake-off on a supported phone
- [x] Template fallback library + deterministic picker (LF14)
- [x] Post-processing ported: em-dash strip, `cleanSummary`, highlight-metric fallback
- [x] Availability handling: model downloading, Apple Intelligence off, unsupported device (checked before every generation; any of these gives the template)
- [x] Reply check + one retry + template on failure (`ondevice_reply_check.dart`, from LF5) on both insights

### L3. Migration for existing users (the risky part)
- [x] On first launch of the new version, a signed-in parent's data is downloaded once from
      Supabase into the local DB, including cached insights (so nothing regenerates or changes)
      (LF17 PR 1, iPhone-checked 2026-12-18: 2 players, 34 games)
- [x] Verified by row counts before the flag flips; on failure, stay on Supabase and retry next
      launch. Never delete the cloud copy as part of migration (LF17 PR 1)
- [x] Existing RevenueCat app user ID (the old Supabase uid) stored locally and reused, so
      subscribers stay premium (LF17 PR 2; a sandbox subscriber confirmed in LF18)
- [ ] Parents who haven't opened the app in months: their data stays on Supabase through the
      sunset window

### L4. Remove sign-in (UX change: Figma first)
- [x] Figma: new first-run without auth, export/import in menu, backup reminder, "Restore
      purchases" placement (LF11, approved 2026-12-17)
- [x] App lock: "Lock with Face ID" switch in the menu (off by default) and a lock screen with a
      passcode fallback. Added at review: the phone's own lock already protects the data, so
      this is for parents who want a second lock. Toggle component added to the design system
      (Figma 1430:2491); Android "Lock with fingerprint" screen approved 2026-12-19
- [x] Build after approval (LF17 PRs #51 to #54, merged 2026-12-20; app lock not yet tried with
      a fingerprint on an Android phone)

### L5. Sunset Supabase
- [ ] Supabase goes read-only (insert policies dropped) once L3 has shipped to 100%
- [ ] Sunset window (suggest 6 months) for stragglers to open the app and migrate
- [x] Update privacy policy and store privacy labels (LF20, 2026-12-21; live with LF21). "Data
      not collected" turned out not quite true: purchases and feedback are declared, and email and
      user ID too until the sunset removes the move sign-in
- [ ] Shut down: Edge Functions, webhook, project. Delete everything; keep no final export (Quin,
      2026-12-20: the data covers minors, and the 2.2 privacy policy promises deletion)

### Sequencing with the events/video track
The designed-but-unbuilt work in `docs/video-and-events-plan.md` (Gate 2 surfaces onward) writes to
`stat_events`. Recommendation: do **L0 and L1 first**, then resume that track against the local
repository so it is built once, not built on Supabase and then rebuilt.

## 7. Decisions needed

- **D1. Sign-in: DECIDED 2026-12-14, remove it.** New parents never see an account screen.
  Existing parents keep a sign-in only as the one-time migration step: the update finds their
  saved session (most will still be signed in, so no screen at all), copies their data down, then
  signs out for good. A parent whose session has expired sees one "Bring over your games" sign-in
  screen, with a "Start fresh" option. That screen is the only auth UI left, and it goes away
  at the end of the sunset window.
- **D2. Fallback: DECIDED 2026-12-14, templates.** No cloud fallback. The privacy promise stays
  absolute: nothing leaves the phone. The Claude Edge Functions retire with Supabase.
  **Re-confirmed 2026-12-18** after a side-by-side of the same 20 games and 5 stories written by
  Claude, the iPhone (v10-od) and the templates: the phone is primary, templates secondary, no
  Claude in the local-first app. Claude reads more vividly, but 24 of 25 of its live notes would fail
  the phone's fact check (guessed gendered pronouns, app labels, lowercase "solid"), none on facts.
- **D3. Two-parent sharing: DECIDED 2026-12-14, drop it.** Read-only prod check (aggregates only):
  262 players across 172 accounts, 75 accounts have ever logged a game, 45 had a session in the
  last 180 days. Zero children match on name + birth date across accounts. 3 match on full name;
  in all 3 the second account logged 0 or 1 games, which reads as a parent re-signing up, not two
  parents tracking together. Of 45 recently active accounts, 2 show more than one device type
  (could be an iPad or an app update, cannot be told apart) and 0 span iOS and Android. No sync
  in v1. Export/import covers moving phones. Revisit only if parents ask.
- **D4. AI insights stay premium-only: DECIDED 2026-12-14.** They are the clearest reason to buy
  the unlock. Free parents keep tracking and Growth IQ for 3 games.
- **D7. Two trend-snapshot quirks: OPEN, decide after the move.** Found while porting
  `compute_trend_snapshot` (LF8). (a) Unknown age is scored as age 12 (11U-13U band), though
  everywhere else the app shows no age-relative rating without a birth date. (b) "Games above
  Solid/Good/Elite" count any game with a shot, though rolling PPSA only averages games with 5+
  shots. Both feed the 5-game story. The port keeps both so no parent's numbers move on the day
  their data moves. Recommend fixing both as one small, separate change once local-first ships.
- **D5. Pricing: DECIDED 2026-12-14.** Free download + one-time lifetime unlock in-app purchase,
  starting at $24.99. Not a paid-upfront app: Google Play does not allow a free app to become paid
  without a new listing. Free tier (1 player, 3 games) stays as the try-before-you-buy. Subscriptions
  are retired. Everyone who has ever paid gets lifetime for free.
- **D6. Existing free (never-paid) users: DECIDED 2026-12-14.** No grandfathering. They keep the
  free tier (1 player, 3 games) and buy the lifetime unlock like any new parent. Only parents who
  have ever paid get lifetime for free.

## LF10 device check: how to run it

What it proves: with the switch on, every screen shows the same family the
live app shows, read from and saved to the phone. Run it on a real phone
plugged into the Mac, from Terminal in the repo folder.

1. Merge #40 to #44 in order, then `git checkout main && git pull`.
2. Point the app at TEST: in `lib/backend/supabase/supabase.dart` set
   `_kUseTestSupabase = true`. Do not commit this change.
3. Sign in once with the switch OFF, so the phone holds a test session:
   `fvm flutter run`, sign in with your test account, then stop the app (q).
4. Copy that account onto the phone and run local-first:
   `fvm flutter run --dart-define=LOCAL_FIRST=true --dart-define=LOCAL_FIRST_COPY_DOWN=true`
   The console prints `[copy-down] done: {players: N, games: N, ...}`.
5. Stop, and run once more WITHOUT the copy switch, so your test saves are
   not overwritten on the next launch:
   `fvm flutter run --dart-define=LOCAL_FIRST=true`
6. Walk every screen and compare with the live app (or a screenshot of it):
   Today, Players list, a profile (Averages, Games, Development), Game
   Detail incl. play-by-play, Games list, Edit Player, Teams, Tournaments.
7. Save things: track and save a game with taps (undo one), add a player,
   edit one, set a photo, add/remove a team and tournament, delete a game.
   Each should appear at once and survive closing and reopening the app.
8. Expected differences, not bugs: new games show no AI insight yet (LF13);
   Menu items (account, feedback) still talk to Supabase.
9. Set `_kUseTestSupabase` back to `false` (or `git checkout` the file).

Report anything that looks or behaves differently; LF10 is done when nothing
does.

## 6b. L6. Pricing switch (ships in the same release as local-first)
- [x] One non-consumable product (`courtside_lifetime`) in App Store Connect and Play Console,
      attached to the existing `premium_users` entitlement in RevenueCat (the plan said `premium`;
      the app reads `premium_users`). Done in LF16, 2026-12-20
- [x] Every current and past subscriber granted a lifetime promotional entitlement in RevenueCat
      (9 customers, dashboard by hand; LF19, 2026-12-20)
- [x] Figma: one-option paywall; one-time "You're set for life" message for past subscribers
      (LF11, approved 2026-12-17)
- [x] iOS: a Today banner reminds past subscribers to cancel, with the renewal date, until the
      store reports the old plan won't renew (RevenueCat), then it goes away by itself. Built in
      LF17 PR 4; goes away within seconds of a sandbox cancel since PR #56 (LF18)
- [ ] Android: cancel active subscriptions server-side via Play Console so no one is charged again
- [x] iOS: Apple gives developers no way to cancel a subscription. The message must ask the parent
      to cancel in Settings, with a button that opens the store's subscription page (LF17 PR 4,
      iPhone-checked 2026-12-18)
- [ ] Subscription products removed from sale once the release is at 100%

Draft copy for past subscribers (to be finalized in Figma; no em dashes):
> **You're set for life**
> Courtside IQ is now a one-time purchase, and since you subscribed, it is yours for life at no
> cost. Thank you for being here early.
> iOS: "Apple doesn't let us stop your subscription for you, so please cancel it in Settings.
> You'll keep everything." [Manage subscription] [Got it]
> Android: "We've cancelled your subscription, so you won't be charged again." [Got it]

## 8. Risks

| Risk | Mitigation |
|---|---|
| Migration loses a family's data | Never delete cloud copy during migration; count-verify; sunset window |
| Subscriber shows as not premium after update | Reuse old RevenueCat uid; test with a sandbox subscriber before release |
| Android Prompt API changes (beta) | Thin channel we own; template fallback always works |
| On-device narrative quality disappoints | S1 bake-off before committing; templates as floor |
| Phone lost, no backup | Export/import + reminder |
| Free-tier limits no longer server-enforced | Acceptable for a personal app; client gate already exists |
