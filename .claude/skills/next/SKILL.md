---
name: next
description: Report where the local-first migration stands and do the next step. Use when Quin types /next, or asks "what's next", "where are we", or "what should I do now" about the local-first / on-device AI / one-time pricing work.
---

# /next: drive the local-first runbook

The runbook is section 0 of `docs/local-first-plan.md`. It is the only source of truth for what
comes next. Do not keep a second list anywhere else.

## Every time

1. `git pull` the current branch, then read section 0 of `docs/local-first-plan.md` and the plan
   sections the next steps point to.
2. Work out:
   - **Done:** steps marked `[x]`.
   - **Ready:** `[ ]` steps whose "Waits on" steps are all `[x]`.
   - **Next for Claude:** the first ready step owned by Claude or Both.
   - **Next for You:** every ready step owned by You.
3. Report in this shape, short, no preamble:
   > **Where we are:** N of 23 done. One sentence on what just finished.
   > **I'm doing now:** LFx, one line.
   > **Waiting on you:** LFy, one line each, with the steps to do it (see below).
4. Then start the Claude step in the same turn.

## Doing a Claude step

- **Code steps:** follow CLAUDE.md. Propose the plan first (files you will touch, order, how you
  will verify), and stop for approval. After approval: build, `flutter analyze`, run tests, commit
  on a feature branch, push. A code step is only `[x]` when built, wired, and device-verified; if
  device verification is Quin's, mark the step done only when the matching device-check step passes.
- **Design steps:** Figma file `uvHb6HXvIVFwzSSXPtEVoc`, Screens page, labeled review area below
  the flows. Load the figma-use skill first. Apply the design-taste lenses from CLAUDE.md.
- **Prod:** read-only unless Quin approves the specific action in the current message.

## Giving Quin a step

Assume Quin has never used the tool. Name the tool and the website, then numbered clicks:
what to open, what to click, what to type, what to send back. Example: "App Store Connect
(appstoreconnect.apple.com) > Apps > Courtside IQ > Analytics > ...". Ask for exactly what you
need back (a screenshot, a number, "done").

## Closing a step

When a step is finished (or Quin says his step is done and gives the result):
1. Change its `[ ]` to `[x]`, and record any result in the plan section it points to.
2. Move the **→** markers to the new next steps for Claude and for You.
3. Commit with a message like `runbook: LF7 done` and push.

## Rules

- Never skip a "Waits on". If Claude has nothing ready, say so and say which of Quin's steps
  unblocks it.
- If a decision comes up that is not in §7, add it to §7 with a recommendation, then ask once.
- If the plan itself is wrong (a missing step, a wrong dependency), fix the runbook in the same
  commit and say what changed.
