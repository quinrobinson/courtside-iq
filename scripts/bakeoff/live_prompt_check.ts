// Before/after check for the LIVE Claude prompts (Edge Functions, v4).
//
// Runs the real prompt + guard code from both Edge Functions over the bake-off
// cases (scripts/bakeoff/cases.json, not in git) and writes a side-by-side of
// the v3 note parents saw ("claude" in each case) and the v4 note, with the
// copy problems reply_guard.ts finds in each.
//
// Calls the Anthropic API directly (no database), about 25 to 30 calls.
// Run from the repo root, with the key read silently, never pasted:
//   read -s ANTHROPIC_API_KEY && export ANTHROPIC_API_KEY
//   deno run --allow-read --allow-write --allow-env --allow-net \
//     scripts/bakeoff/live_prompt_check.ts scripts/bakeoff/cases.json
// Output: scripts/bakeoff/out/live-v4/before_after.md (gitignored).
import { copyProblems } from "../../supabase/functions/_shared/reply_guard.ts";

const root = Deno.cwd();
const casesPath = Deno.args[0] ?? "scripts/bakeoff/cases.json";
const cases = JSON.parse(await Deno.readTextFile(casesPath));
const shared = `${root}/supabase/functions/_shared`;

/** Slices prompt + call + guard code out of an index.ts (everything before
 * Deno.serve), so this runs exactly what the function runs. */
async function load(fn: string, model: string, imports: string) {
  const src = await Deno.readTextFile(`${root}/supabase/functions/${fn}/index.ts`);
  const body = src.slice(src.indexOf("const systemPrompt"), src.indexOf("Deno.serve("));
  const version = /const PROMPT_VERSION = "(\w+)"/.exec(src)![1];
  const mod = `${imports}
import { copyProblems, retryPrompt, scrubCopy, scrubNamelessLine } from "file://${shared}/reply_guard.ts";
import type { ClaudeUsage } from "file://${shared}/ai_usage.ts";
const ANTHROPIC_API_KEY = Deno.env.get("ANTHROPIC_API_KEY")!;
const MODEL = "${model}";
${body}
export { buildUserPrompt, generateReply };
export const PROMPT_VERSION = "${version}";`;
  const path = await Deno.makeTempFile({ suffix: ".ts" });
  await Deno.writeTextFile(path, mod);
  return await import(`file://${path}`);
}

const game = await load(
  "generate-game-insight",
  "claude-haiku-4-5-20251001",
  `import { ppsa, ppsaTier, astTovRatio, astTovTier, disruptScore, disruptTier } from "file://${shared}/metrics.ts";
import { cleanSummary, SUMMARY_TARGET_CHARS } from "file://${shared}/insight_summary.ts";`,
);
const story = await load("generate-player-insight", "claude-sonnet-4-6", "");
const m = await import(`file://${shared}/metrics.ts`);

const out: string[] = [`# Live prompt ${game.PROMPT_VERSION}: before (v3, what parents saw) and after\n`];
const tally = { before: 0, after: 0, guard: {} as Record<string, number> };
const count = (g: string) => (tally.guard[g] = (tally.guard[g] ?? 0) + 1);

for (const c of cases.games) {
  const s = c.stats;
  const ppsaValue = m.ppsa(s.fg_attempt, s.ft_attempt, s.points);
  const disrupt = m.disruptScore(s.steal, s.block, s.off_reb, s.def_reb);
  const prompt = game.buildUserPrompt({
    firstName: c.name, ageBand: c.age_band, position: c.position, points: s.points,
    ppsaValue, ppsaTierLabel: m.ppsaTier(ppsaValue, c.age_band),
    astTovValue: m.astTovRatio(s.assist, s.turnover), assists: s.assist, turnovers: s.turnover,
    astTovTierLabel: m.astTovTier(s.assist, s.turnover), steals: s.steal, blocks: s.block,
    rebounds: s.off_reb + s.def_reb, disruptTierLabel: m.disruptTier(disrupt),
  });
  const before = `${c.claude?.text ?? ""} ${c.claude?.summary ?? ""}`;
  const r = await game.generateReply(prompt, c.name);
  const after = `${r.reply.text} ${r.reply.summary ?? ""}`;
  const pb = copyProblems(before, c.name), pa = copyProblems(after, c.name);
  tally.before += pb.length ? 1 : 0;
  tally.after += pa.length ? 1 : 0;
  count(r.guard);
  out.push(`## ${c.id} ${c.name} (game)\n\n**Before (v3):** ${c.claude?.text}\n*Summary:* ${c.claude?.summary}\n${pb.map((p) => `- ⚠ ${p}`).join("\n")}\n\n**After (${game.PROMPT_VERSION}, guard: ${r.guard}):** ${r.reply.text}\n*Summary:* ${r.reply.summary}\n${pa.map((p) => `- ⚠ ${p}`).join("\n")}\n`);
  console.log(c.id, r.guard, pb.length, "->", pa.length);
}

for (const c of cases.players) {
  const prompt = story.buildUserPrompt({
    firstName: c.name, ageBand: c.age_band, position: c.position,
    totalGames: c.total_games, snapshot: c.snapshot,
  });
  const f = (x: any) => [x?.headline, x?.whats_working, x?.needs_development, x?.growth_edge].join(" ");
  const r = await story.generateReply(prompt, c.name);
  const pb = copyProblems(f(c.claude), c.name), pa = copyProblems(f(r.reply), c.name);
  tally.before += pb.length ? 1 : 0;
  tally.after += pa.length ? 1 : 0;
  count(r.guard);
  const show = (x: any) =>
    `*${x?.headline}*\n- whats_working: ${x?.whats_working}\n- needs_development: ${x?.needs_development}\n- growth_edge: ${x?.growth_edge}`;
  out.push(`## ${c.id} ${c.name} (story)\n\n**Before (v3):**\n${show(c.claude)}\n${pb.map((p) => `- ⚠ ${p}`).join("\n")}\n\n**After (${story.PROMPT_VERSION}, guard: ${r.guard}):**\n${show(r.reply)}\n${pa.map((p) => `- ⚠ ${p}`).join("\n")}\n`);
  console.log(c.id, r.guard, pb.length, "->", pa.length);
}

const n = cases.games.length + cases.players.length;
out.splice(1, 0, `Notes with a copy problem: **${tally.before} of ${n} before, ${tally.after} of ${n} after.** Guard: ${JSON.stringify(tally.guard)}.\n`);
await Deno.mkdir(`${root}/scripts/bakeoff/out/live-v4`, { recursive: true });
await Deno.writeTextFile(`${root}/scripts/bakeoff/out/live-v4/before_after.md`, out.join("\n"));
console.log(out[1]);
