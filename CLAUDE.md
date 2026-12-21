# Courtside IQ — Claude Code Context

## What this project is

Courtside IQ is a youth basketball player development app for parents of players ages 8–18. It is positioned as a **development tool, not a stat tracker**. Every feature, metric, and piece of copy should connect numbers to player growth. Parents are the primary user; players themselves are not.

The app is live on the App Store and Google Play. Primary audience: parents tracking 1–3 players.

## How the codebase is structured

This is a Flutter/Dart app with a Supabase backend.

**FlutterFlow is RETIRED (as of 2026-07-19).** It is no longer used and there are no plans to return
to it. Nothing regenerates, so **every file in this repo is editable**. The old "do NOT edit" list
existed only because FlutterFlow would overwrite those files; that risk is gone.

What this changes in practice:
- `pubspec.yaml` is ours. Adding a dependency is a normal decision (still flag it first).
- `lib/main.dart`, `lib/backend/supabase/`, `ios/`, `android/` are editable.
- `lib/pages/` was **deleted in roadmap 4.24 (2026-07-26)** - every v1 FlutterFlow screen is gone
  and 2.0 is the only path. `lib/index.dart` still defines the v1 route names/paths as abstract
  holder classes (same class names, e.g. `HomeWidget.routeName`) because the route table, every
  `goNamed`, and shipped deep links depend on them. They are not widgets; never construct them.

**Where new code goes:**
- `lib/features/` — new screens and widgets
- `lib/courtside_iq/` — shared config, metrics, and pure-Dart logic (`metrics_config.dart`,
  `growth_iq.dart`, `game_sync/`). Prefer this for anything that must survive the 2.0 rebuild:
  keep it free of Flutter widgets and Supabase imports so it stays testable.
- `scripts/` — one-off operational scripts, not part of the app build
- `assets/` — images, fonts, static files

**Supabase:**
- `supabase/functions/` — Edge Functions (TypeScript, Deno runtime)
- `supabase/migrations/` — SQL migrations for schema changes
- Secrets live in the Supabase dashboard, never in the repo

## Tech stack

- Flutter 3.44.6 / Dart 3.12.2 (client) — pinned in `.fvmrc`, run via `fvm`
- Supabase (database, auth, Edge Functions)
- Supabase Edge Functions in TypeScript (Deno runtime)
- Claude API (AI-powered insights — Haiku for per-game, Sonnet for player-level narrative)
- RevenueCat (subscriptions: weekly and monthly plans)
- Firebase Crashlytics (error monitoring)

## The roadmap

The full phased plan for current work is at `docs/courtside-iq-roadmap-v2.md`. Always read it at the start of a session. It covers:
- Phase 0: foundation cleanup (tier thresholds, jsonb migration, PPSA edge case) — **done**
- Phase 1: Buildship → Supabase Edge Functions migration + age data + metric improvements — **done**
- Phase 2: player-level development narrative — **done**
- Phase 3: deferred items
- **2.0 Rebuild (items 4.x)** — shipped as 2.0.0. New UI + Growth IQ. Sub-items: 4.0 screen
  audit, 4A foundations, 4B design system, 4C screens by journey, 4D verification, 4E cutover.

**NUMBERING DECODER.** Three documents use overlapping numbers. `4.11d` in a file header means an
item of the **2.0 Rebuild**, not a phase of anything:
| Number you see | What it means |
|---|---|
| Phase 0-3 | Feature roadmap, this file's roadmap doc |
| 4.x / 4A-4E | **2.0 Rebuild** (was "Phase 4"; renamed 2026-09-13, numbers deliberately unchanged) |
| Phase 0-7 in `docs/overhaul-plan.md` | Design system overhaul only. Its Phase 4 is spacing. |
| G0.x-G4.x | `docs/video-and-events-plan.md` gates (paused) |
| LF1-LF23, L0-L6, D1-D6 | `docs/local-first-plan.md` runbook steps, phases, decisions (the active track) |

**`main` is current** as of 2026-10-06 (PR #27 merged `release/2.1.0` into it), so the roadmap
path above is right on every branch. It was 354 commits behind before that and pointed at a
`docs/roadmap.md` that does not exist. Keep `main` current after each release.

## Current work

**Active track (2026-12-14): local-first + on-device AI + one-time pricing.** Plan and runbook:
`docs/local-first-plan.md`. Run `/next` to see where it stands and do the next step. Runbook
steps are numbered `LF1`-`LF23`. Supabase, sign-in and subscriptions are being retired by this
track, so do not build new features against them.

**Paused until the local data layer (LF9) lands:** roadmap item 3.2, event-level pattern analysis.
Plan: `docs/video-and-events-plan.md`  (gates and task IDs)
Spec: `docs/event-model-spec.md`
Read both before touching stats, schema, or the tracker.

**NAMING:** `game_events` already exists and means TOURNAMENTS.
The new per-play table is `stat_events`. Never conflate them.

**SEQUENCING:** Chat before Figma, Figma before Code. No migration
for `stat_events` until the game timeline design is approved.

**Companion docs:**
- `docs/design-inventory.md` — every Figma page and frame mapped to code, palette resolution,
  component coverage, gaps, design-to-data mismatches
- `docs/2-0-screen-coverage.md` — every v1 screen mapped to its approved 2.0 Figma frame
- `docs/entitlement-audit-findings.md` — why free-tier enforcement is safe (audited against prod)

When starting a session, the user will tell you which roadmap item to work on. Stay scoped to that item unless explicitly asked to expand.

## Design references

- **TWO Figma files, distinct roles — confirm which one the user has open before authoring.** All **2.0 work lives in `uvHb6HXvIVFwzSSXPtEVoc`** ("Courtside IQ 2.0"), on its **Screens page** (`65:6`), which has NO "Claude Code" page. The older **`E8n8IE9ZnPRs6vykzINIyg`** ("CourtsideIQ — Performance Analytics") is the v1 reference file and the only one with a "Claude Code" page. For anything 2.0, author in `uvHb6` — do not place 2.0 drafts in the E8n8 Claude Code page (a parent drafting there wrongly on 2026-07-23 wasted a rebuild). To read a file's real page list use `use_figma` → `figma.root.children`; `get_metadata` with no nodeId has under-reported pages (returned 2 of 5 for `uvHb6`, hiding the Screens page). Always land on an approved variant before writing UI code.
- **The "Claude Code page" rule below applies to E8n8 (legacy) work only.** For E8n8: Claude-authored frames go on its "Claude Code" page (not "Inspiration" or any page the desktop app happens to be focused on) — find it via `/claude\s*code/i.test(p.name)`, `await page.loadAsync()`, and place beside the relevant section. For 2.0 (`uvHb6`), the equivalent rule is the Screens-page flow rule below: new screens go into their flow section; draft variants go in a clearly-labeled review area below the flow.
- **LOCAL-FIRST SCREENS HAVE THEIR OWN PAGE: "Local-first (2.2)" (`1412:6874`), right after Screens.** Since 2026-12-18 the Screens page holds only the 2.0 app as it ships today. Every screen, dialog or copy change that exists only in the local-first build (LF17 onward) goes on the Local-first page, in its sections (1 · Getting in, 2 · Today, 3 · Menu & your data, 4 · Premium), with the same entry-label + dashed-arrow conventions. Never edit a live Screens frame for local-first work: clone it onto the Local-first page and change the clone (the live "Thanks, we've got it" sheet was edited in place once and had to be restored). Flows that leave the page get a short "→ Today (Screens › 2 · Home)" label instead of a cross-page arrow. Quin asked for this because mixed-in changes were impossible to track.
- **Organize the 2.0 Screens page as a FLOW, not a scatter.** The design-refresh file (`uvHb6HXvIVFwzSSXPtEVoc`) holds the high-fidelity screens, and they must be laid out so the user journey is legible: group each flow into a labeled Figma **Section** (Entry/Auth, Home/Today, Players, Games, New Game, Menu/Account, Premium/Paywall, Dialogs & States, etc.), arrange the screens left-to-right in journey order within each section, and draw **connector arrows** (lines + a small triangle head — FigJam Connectors are blocked in design mode) between screens to show what click leads where (including cross-section jumps like First-Run → Today, Menu Subscription → Paywall, Create → Setup → Live → Complete → Game Detail). Every NEW screen must be placed into its flow section and wired with a connector from its entry point, not just dropped on the canvas. The connectors/markings live in the gutters between frames, leaving the high-fi screens themselves untouched.

## Product constraints and rules

These apply to every change, every session:

**Copy and voice:**
- Never use em dashes in user-facing copy
- Tier hierarchy is **Solid → Good → Elite** (Solid is the entry level, not a strong rating — this has been misread before)
- Use "app store" (lowercase, generic) rather than "App Store" or "Google Play" in cross-platform strings
- Voice is warm, parent-friendly, development-focused
- Every rating level should feel acceptable — labels should encourage, not discourage
- Use player's first name for personalization when possible
- FAQ answers in paragraph form, not bullet points

**Metrics:**
- PPSA, AST/TOV, and Effort + Disruption have minimum-data thresholds before ratings activate (5 shot attempts for PPSA, 3 assists for AST/TOV, specific disrupt score minimums)
- Tier thresholds live in `lib/courtside_iq/metrics_config.dart` (created in Phase 0.1) and a mirrored TypeScript file in `supabase/functions/_shared/`. Never hardcode thresholds elsewhere.
- Zero-performance games should return no rating and display nothing (not a "zero" rating)

**AI insights:**
- Per-game insights use Claude Haiku
- Player-level development narratives use Claude Sonnet
- All insights return structured JSON, never free text alone
- Prompts live in version-controlled TypeScript, not external services
- Insights are cached per new game logged — never regenerated on every profile open

## Workflow preferences

- **When the user asks "which option?" or "should I do A or B?" — state a recommendation, give the one-line reason, then act.** Don't serve up a menu and wait. The user has said they prefer to understand the judgment call and move forward, not to pick from a checklist. If the decision is truly reversible and low-stakes, just make it.
- **Definition of Done for phase items = built + wired + device-verified.** Don't mark a `docs/courtside-iq-roadmap-v2.md` item complete until all three are true. A component built in `lib/features/` but not wired into call sites is **not done** — this is how the AddPlayerSheet got lost between Phase 1.2 and Phase 1.12. Every phase item in the roadmap should carry three checkboxes so gaps are visible.
- **UX must be designed and approved in Figma before any code is written.** No exceptions for new screens, modals, sheets, banners, badges, empty states, or copy-visible surfaces. If a feature has a user-facing visual component, pause and ask for the Figma link (or a design pass) before implementing. Code-first UX produces throwaway work and mis-scoped PRs.
- **Design with the `design-taste-frontend` ("Taste") skill in mind on every design pass.** Whenever designing or reviewing any user-facing surface (Figma frames or built UI), apply its transferable anti-slop lenses: reach past templated defaults, off-black not pure black, one earned accent used with intent (never decorative), control hierarchy with weight + color over raw scale, label-above inputs (no placeholder-as-label), one label per CTA intent, shape-consistency lock (bind radius tokens), full interactive state cycles, and the AI-tell bans (no neon/oversaturated glow by default, ration the middle-dot to 1 per line, zero em-dashes). It is a web/landing rubric, so skip the web-only rules (GSAP/scroll-hijack, hero-viewport, bento, image-gen). The lens for this system specifically: the real risk is "safe/templated/under-designed," not slop — lean into the brand motif (dot-burst) and let accent color carry meaning rather than shouting with full-bleed color. Skill lives at `~/.claude/.agents/skills/design-taste-frontend/SKILL.md`.
- **Always propose a plan before writing code.** State which files you'll touch, the order of changes, and what tests or verification you'll run. Wait for approval before executing.
- **Work on feature branches, never directly on main.** Branch naming: `phase-N-short-description` (e.g., `phase-0-tier-thresholds`).
- **Open pull requests for review** rather than merging to main directly. Keep PRs scoped to one roadmap item where possible.
- **Run `flutter analyze` before committing** any Dart changes. Fix warnings unless there's a reason not to.
- **For Edge Function work, test locally with `supabase functions serve`** before deploying. Deploy only when explicitly asked.
- **Show me new Edge Function files before deploying** until we've established a rhythm.

## Pending work (picked up next session)

**4.20a backfill: DONE 2026-07-27.** Prod now has the `subscriptions` table, `is_premium()`, the
live `revenuecat-webhook` (deployed `--no-verify-jwt`, secret set, fail-closed verified), and 9
backfilled rows: **7 active subscribers (is_premium true), 2 expired**. RevenueCat webhooks are
split: sandbox events -> test project, production events -> prod. The backfill script is
`scripts/subscriptions_backfill.py` (RevenueCat API v2 - the scoped customer-read key cannot call
v1). Key handling rule stands: `read -s`, never pasted into chat.

**4.20b: DONE 2026-07-27.** All remaining schema promoted to prod (incl. three discovered
test-only dependencies: ai_usage, insight_json_nullable, insight_delete_policy) and the
**entitlement RLS is LIVE** - proven by rolled-back probes: free-at-limit DENIED, active
subscriber ALLOWED. Zero paying customers affected (7 premium all pass; 35 free over-limit keep
every player, INSERT-only).

**4.21: DONE 2026-07-27.** Both insight functions live on prod (JWT verification on, shared
modules bundled, 401-probed). Live v1.4.0 users now receive the v2 per-game prompt and the
claim-row narrative.

**4.22: DONE 2026-07-29 — 2.0.0 IS SUBMITTED TO BOTH STORES, AWAITING REVIEW.** Cutover commit
`ba78e6d`: `_kUseTestSupabase = false`, version 2.0.0+300, 699 tests green. Android aab signed and
verified (build with JDK 17 from `/opt/homebrew/opt/openjdk@17` - system Java is 25), Play staged
at 24%. iOS distributed via the Xcode Organizer, which minted the missing distribution certificate
(Transporter not needed; ignore the stale June v1.4.0 ipa in `build/ios/ipa/`). Prod redirect URLs
added. Full detail incl. the upload gotchas is in the roadmap's 4.22 entry.

**ONLY 4.25 REMAINS: the staged rollout watch.** On iOS approval, click **Release** (Manual Release
is on). Then watch Crashlytics, the support inbox ("it says I am not premium" = backfill trouble,
treat as urgent), and prod Edge Function logs. **First real webhook renewal ~Aug 4** - confirm a
row's `last_event_type` stops being 'BACKFILL'. Hold the ramp on any bad signal; both stores allow
pausing and neither allows un-shipping.

**Branding: Dot-burst C, 2026-09-28 (Release 2.1, PR #29).** REPLACES the half-disc + quarters mark.
Two rings of dots forming a C; along each ring the dots grow (45%->100%) and fade in (30%->100%)
from the bottom tip to the top tip. Chosen through icon round 4 (brand-mark skill).
- **One geometry:** `lib/courtside_iq/brand/dot_c_mark_geometry.dart` is the only copy. Change Figma
  first, then this file, then re-run `scripts/build_dot_c_icon.dart` (a test holds the icon to it).
- **In-app:** `CiLogoMark` paints it. Tone `primary` (default) uses the `CiColors.mark` token: LIME
  on ink, INK on light. `mono` = the ground's text colour. No colour override; screens above any
  CiSurface (Splash) wrap themselves in one. The fade stays at EVERY size (Quin, over a solid
  small-size cut), even though it can read like a spinner at 20-26 px.
- **No DotBurst behind the mark:** the mark is itself a burst and the two competed. Hero screens show
  the mark alone at 96 in the burst's old slot. `DotBurst` survives only in the dev token gallery.
- **App icon:** three versions - Primary lime fade on black (default), Mono white on black
  (greyscale, iOS dark/tinted source), Mono ink on white. iOS `.icon` = one `Mark.svg` layer, no
  layer fill (it would flatten the fade), glass off. Android/web via build_dot_c_icon ->
  rsvg-convert -> build_app_icon.dart -> flutter_launcher_icons.
- **Figma:** `LogoMark` `1066:364` rebuilt in place (Tone = Primary `1066:356` | Mono on black `25:5` |
  Mono on white `1066:360`); the fade lives on each ellipse's LAYER opacity (paint opacity on a
  variable-bound fill does not reach instances). AppIcon (Dot C) `1084:7034`. Onboarding/paywall
  slide art is exported PNG: re-export it when the mark changes.

**Resolved 2026-07-19:** `20260615000001_backfill_trend_snapshots.sql` is applied to test and
recorded in `schema_migrations`. It was a **no-op on current data** - every game already had its
snapshot, since test holds no games predating the trigger. The point was closing the drift, not the
rows: an unapplied migration sitting in the repo is the pattern that broke the Games tab (4.6).

## Supabase environments

There are two Supabase projects. **Never mix them up.**

- **Test** — `yihmccmyijtyrffpzstb` (Courtside IQ Test 1)
- **Prod** — `ejwgxsszmfabujdqxxdz` (Courtside IQ v1, the live App Store / Play Store app)

**Rules:**
- All in-progress dev work targets **test**. Migrations, schema changes, and Edge Function deploys go to test first and stay there until the feature ships.
- **Never apply migrations, raw SQL, or Edge Function deploys to prod** without explicit user approval in the current message. Treat prod as read-only from Claude's side.
- The test-env switch lives in `lib/backend/supabase/supabase.dart` as `const bool _kUseTestSupabase = true;` (introduced on `infra-setup`, commit `3d3ad50`). Must be flipped to `false` before app store submission.
- **At the start of any session that touches Supabase — or anytime a device test is about to run — verify `_kUseTestSupabase` exists in `lib/backend/supabase/supabase.dart`.** If the current branch predates `infra-setup` (i.e. the flag isn't there), the app will hit prod and writes to new schema will silently fail. Flag this to the user before running; don't propose applying migrations to prod to "fix" it.
- When the user reports a save/fetch failing on a new feature, check the env flag and migration target before anything else.

## Schema and data model notes

Current Supabase tables relevant to insight work:
- `players` — player records (birth_date column added in Phase 1.1)
- `games` — match metadata
- `player_game_stats` — per-game stat rows; will hold `game_insights jsonb` after Phase 0
- `player_game_insights` — legacy table, merged into `player_game_stats` in Phase 0.3
- `v_player_game_stats` — view joining games + stats + insights
- `player_profile_view` — lifetime aggregate per player
- `player_development_insights` — new in Phase 2 (player-level narratives)
- `player_trend_snapshots` — new in Phase 2 (rolling 5-game metrics)

Never edit the database directly through the Supabase dashboard for schema changes. All schema changes go through `supabase/migrations/` files so they're version-controlled and reproducible.

**NEVER LEAVE A `USING (true)` POLICY ON A TABLE HOLDING USER DATA.** PostgreSQL unions PERMISSIVE
policies with OR, so a blanket policy does not add access beside a stricter one - it becomes the
ceiling and silently voids it. On 2026-07-29 `game_events` had exactly that next to a correct
per-owner policy, so every signed-in parent could read every family's events (56 rows across 38
players). Fixed in `20260729000001_game_events_policy_and_anon_grants.sql`. The only legitimate
`true` policies here are on `event_types_list` and `player_positions_list` - pure reference data.

**EVERY VIEW MUST BE CREATED `WITH (security_invoker = on)`.** A Postgres view runs as its OWNER
unless marked otherwise, which bypasses RLS on the underlying tables completely - policies on those
tables are simply not consulted. On 2026-07-29 `player_profile_view` and `v_player_game_stats` were
found without it on prod: any caller holding the anon key (which ships inside every copy of the
app) could read 255 player rows across 165 families and 389 game-stat rows - names, birth dates,
photos, full game histories. Fixed in `20260729000000_views_security_invoker.sql`. The Supabase
dashboard flags this as an **"Unrestricted"** badge on the view; treat that badge as a data leak
until proven otherwise. Adding policies to a view does NOT fix it - only `security_invoker` does.

**NO DATABASE WEBHOOK MAY POINT AT A SERVICE WE DO NOT OWN AND RUN.** A Supabase database webhook
(`supabase_functions.http_request` trigger) POSTs the whole inserted row. On 2026-09-27
`player_game_stats` was found with two dashboard-made AFTER INSERT webhooks still posting every
child's stat row to the retired Buildship (`nni3ua.buildship.run`), on test AND prod, since at least
2026-01-09 (349 firings each on prod). Recent attempts failed at TLS, but earlier delivery cannot be
ruled out. Dropped in `20260927000100_drop_buildship_webhooks.sql` (test and prod 2026-09-27,
probe-verified on both). Audit with `select tgrelid::regclass, tgname from pg_trigger where tgfoid =
'supabase_functions.http_request'::regproc;` - the correct answer is zero rows.

## Things to flag before doing

Pause and check with me before:
- Introducing a new package or dependency
- Reaching for a different state management library (stay with the existing `FFAppState` / provider setup)
- Editing any file outside the custom-code surfaces listed above
- Making schema changes that aren't a migration file
- Deploying Edge Functions to production
- Changing RevenueCat, Firebase, or auth configuration
- Any change that affects currently-live features (v1.3.2 behavior) without a feature flag

## Known tech debt worth knowing

- `lib/environment_values.dart` loads JSON but doesn't assign the decoded data. Dead code or latent bug.
- ~~`test/widget_test.dart` permanently red~~ — **deleted 2026-07-19.** It was the default Flutter
  scaffold test: it pumped `MyApp()`, asserted nothing, and was named "Counter increments smoke
  test" in an app with no counter. Fixing it would have meant mocking Supabase startup to verify
  nothing. The suite is now fully green, so a red run means something is actually broken.
- `player_game_insights` still exists on **prod**. Phase 0.3 said to drop it after the merge; test
  dropped it, prod did not. Needs its own reviewed migration.
- iOS builds are now **hybrid SPM + CocoaPods** (Flutter 3.44 migrated automatically). Five plugins
  have no SPM support and Flutter warns this will eventually become an error.
- NOT a bug (was logged as one, note stayed stale): a game queued offline DOES get its AI insight
  when it syncs. `uploadPendingGame` upserts the rows then calls `generateGameInsight`, and the
  queue runs that same uploader on both the immediate save and the delayed flush. Closed 2026-07-22,
  device-verified 2026-07-26. Do not re-log this.
- ~~The paywall bypass~~ **CLOSED 2026-07-27 (4.20b)**: the entitlement RLS limit is live on prod,
  backed by the backfilled `subscriptions` table and the webhook. Probe-verified in both
  directions. The one soft edge: the anonymous Android subscriber (no auth account) meets the
  add-player gate until a renewal writes their row - documented in the roadmap.

## A note on the user

The user is a solo designer-developer who owns both product and code. They value clear plans, direct feedback, and working in small reviewable chunks. They prefer iterative refinement over big unreviewed drops. When in doubt, ship smaller and check in more often.
