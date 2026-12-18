// Produces test/fixtures/insight_prompt_goldens.json by running the REAL
// prompt code from the two Edge Functions over a fixed set of synthetic
// inputs. test/insight_prompts_test.dart holds the Dart port
// (lib/courtside_iq/insight_prompts.dart) to these, character for character.
//
// Run from the repo root (Node 22+):
//   node --experimental-strip-types scripts/bakeoff/prompt_goldens.ts
//
// NOTE (2026-12-17): the committed goldens and the Dart port are pinned at the
// v3 prompts on purpose, as the on-device bake-off's "what parents saw"
// baseline (ONDEVICE_PROMPT=v3). The Edge Functions moved to v4. Re-running
// this script now writes v4 goldens, so only do that together with porting v4
// to lib/courtside_iq/insight_prompts.dart.
//
// It slices `systemPrompt` and `buildUserPrompt` out of each index.ts rather
// than copying them, so the goldens always reflect what is deployed in git.
import { mkdtempSync, readFileSync, writeFileSync, copyFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

const root = process.cwd();
const dir = mkdtempSync(join(tmpdir(), "prompt-goldens-"));
for (const f of ["metrics.ts", "metrics_config.ts", "insight_summary.ts"]) {
  copyFileSync(join(root, "supabase/functions/_shared", f), join(dir, f));
}
// Type-only names imported without `import type` break under strip-types.
const metricsPath = join(dir, "metrics.ts");
writeFileSync(
  metricsPath,
  readFileSync(metricsPath, "utf8").replace(/,\s*AgeBand,?\s*\n\}/, "\n}")
    .replace(/^import \{/, 'import type { AgeBand } from "./metrics_config.ts";\nimport {'),
);

function slice(file: string): string {
  const src = readFileSync(join(root, "supabase/functions", file, "index.ts"), "utf8");
  const start = src.indexOf("const systemPrompt");
  const end = src.indexOf("async function callClaude");
  if (start < 0 || end < 0) throw new Error(`cannot find prompt code in ${file}`);
  return src.slice(start, end);
}

writeFileSync(join(dir, "game.ts"), `
import { ppsa, ppsaTier, astTovRatio, astTovTier, disruptScore, disruptTier } from "./metrics.ts";
import { SUMMARY_TARGET_CHARS } from "./insight_summary.ts";
${slice("generate-game-insight")}
export function prompts(c: any) {
  const ppsaValue = ppsa(c.fg_attempt, c.ft_attempt, c.points);
  const ppsaTierLabel = ppsaTier(ppsaValue, c.age_band);
  const astTovTierLabel = astTovTier(c.assist, c.turnover);
  const disrupt = disruptScore(c.steal, c.block, c.off_reb, c.def_reb);
  const disruptTierLabel = disruptTier(disrupt);
  return {
    system: systemPrompt,
    user: buildUserPrompt({
      firstName: c.first_name, ageBand: c.age_band, position: c.position, points: c.points,
      ppsaValue, ppsaTierLabel, astTovValue: astTovRatio(c.assist, c.turnover), assists: c.assist,
      turnovers: c.turnover, astTovTierLabel, steals: c.steal, blocks: c.block,
      rebounds: c.off_reb + c.def_reb, disruptTierLabel,
    }),
    highlight_fallback: pickHighlightMetric({ ppsa: ppsaTierLabel, disrupt: disruptTierLabel, ast_tov: astTovTierLabel }),
  };
}
`);
writeFileSync(join(dir, "player.ts"), `
${slice("generate-player-insight")}
export function prompts(c: any) {
  return { system: systemPrompt, user: buildUserPrompt({
    firstName: c.first_name, ageBand: c.age_band, position: c.position,
    totalGames: c.total_games, snapshot: c.snapshot }) };
}
`);

const game = await import(join(dir, "game.ts"));
const player = await import(join(dir, "player.ts"));

const s = (o: object) => ({ points: 0, fg_attempt: 0, ft_attempt: 0, assist: 0, turnover: 0, steal: 0, block: 0, off_reb: 0, def_reb: 0, ...o });
const games = [
  { first_name: "Maya", age_band: "11U-13U", position: "Guard", ...s({ points: 13, fg_attempt: 12, ft_attempt: 4, steal: 1, block: 1, off_reb: 6 }) },
  { first_name: "Sam", age_band: "14U-18U", position: "Combo Guard", ...s({ points: 20, fg_attempt: 18, ft_attempt: 1, assist: 5, turnover: 1, steal: 5, off_reb: 1, def_reb: 6 }) },
  { first_name: "Sam", age_band: "14U-18U", position: null, ...s({ points: 20, fg_attempt: 15, ft_attempt: 3, assist: 4, steal: 7, def_reb: 2 }) },
  { first_name: "Leo", age_band: null, position: "Guard", ...s({ points: 17, fg_attempt: 13, ft_attempt: 2, assist: 4, steal: 6 }) },
  { first_name: "Ana", age_band: "8U-10U", position: "Forward", ...s({ points: 6, fg_attempt: 9, ft_attempt: 2, assist: 3, turnover: 3, def_reb: 4 }) },
  { first_name: "Ana", age_band: "8U-10U", position: "Forward", ...s({ points: 0, fg_attempt: 8, ft_attempt: 1, turnover: 2 }) },
  { first_name: "Kai", age_band: "11U-13U", position: "Center", ...s({ points: 9, fg_attempt: 7, ft_attempt: 6, assist: 3, turnover: 8, block: 3, off_reb: 5, def_reb: 9 }) },
  { first_name: "Kai", age_band: "11U-13U", position: "Center", ...s({ points: 5, fg_attempt: 4, ft_attempt: 4, assist: 7, turnover: 2 }) },
];
const snap = (o: object) => ({ rolling_ppsa: null, rolling_ast_tov_ratio: null, rolling_assists_per_game: null, rolling_disrupt_score: null, rolling_points_per_game: null, ppsa_games_above_solid: null, ppsa_games_above_good: null, ppsa_games_above_elite: null, trend_direction_ppsa: null, ...o });
const players = [
  { first_name: "Maya", age_band: "11U-13U", position: "Guard", total_games: 6, snapshot: snap({ rolling_ppsa: 0.73928571428571428572, rolling_ast_tov_ratio: 2.5, rolling_assists_per_game: 1.0, rolling_disrupt_score: 5.8, rolling_points_per_game: 5.2, ppsa_games_above_solid: 2, ppsa_games_above_good: 1, ppsa_games_above_elite: 1, trend_direction_ppsa: "declining" }) },
  { first_name: "Sam", age_band: "14U-18U", position: "Combo Guard", total_games: 12, snapshot: snap({ rolling_ppsa: 1.11603858130173919004, rolling_ast_tov_ratio: 4.6666666666666667, rolling_assists_per_game: 2.8, rolling_disrupt_score: 12.15, rolling_points_per_game: 18.85, ppsa_games_above_solid: 5, ppsa_games_above_good: 3, ppsa_games_above_elite: 1, trend_direction_ppsa: "improving" }) },
  { first_name: "Leo", age_band: null, position: null, total_games: 20, snapshot: snap({ rolling_ppsa: 1.0625, rolling_points_per_game: 6.8 }) },
];

const out = {
  generated_by: "scripts/bakeoff/prompt_goldens.ts",
  games: games.map((c) => ({ input: c, ...game.prompts(c) })),
  players: players.map((c) => ({ input: c, ...player.prompts(c) })),
};
writeFileSync(join(root, "test/fixtures/insight_prompt_goldens.json"), JSON.stringify(out, null, 2) + "\n");
console.log(`wrote ${out.games.length} game and ${out.players.length} player goldens`);
