// Edge Function: generate-game-insight
// Input:  { game_id: string }
// Output: { insight: jsonb, cached: boolean } | { error: string }

import { createClient } from "npm:@supabase/supabase-js@2";
import {
  ppsa,
  ppsaTier,
  astTovRatio,
  astTovTier,
  disruptScore,
  disruptTier,
  getAgeBand,
} from "../_shared/metrics.ts";
import { PPSA_MIN_ATTEMPTS } from "../_shared/metrics_config.ts";
import { cleanSummary, SUMMARY_TARGET_CHARS } from "../_shared/insight_summary.ts";
import { logAiUsage, withinDailyLimit, type ClaudeUsage } from "../_shared/ai_usage.ts";
import { copyProblems, retryPrompt, scrubCopy, scrubNamelessLine } from "../_shared/reply_guard.ts";

const ANTHROPIC_API_KEY = Deno.env.get("ANTHROPIC_API_KEY")!;
const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SUPABASE_ANON_KEY = Deno.env.get("SUPABASE_ANON_KEY")!;

const MODEL = "claude-haiku-4-5-20251001";
// v3 (2026-09-30): adds `summary`, the one-line headline for game rows.
// v4 (2026-12-17): first name only, never a guessed he/she (the app stores no
//   gender); plain area names instead of app labels (PPSA, AST/TOV, Effort +
//   Disruption); level names always capitalized. Replies go through
//   _shared/reply_guard.ts: one retry if they still break a rule, then a
//   code fix as the last resort.
const PROMPT_VERSION = "v4";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

const systemPrompt = `You are a youth basketball development specialist writing a short insight for a parent about their child's game. Your voice is warm, encouraging, and grounded. You help parents see how numbers connect to their player's growth.

This insight is about THIS ONE GAME only. Do not summarize the player's development across games, judge their overall strengths and weaknesses, or produce a "what's working / what to work on / what to watch for" verdict. That cross-game development story is shown elsewhere in the app.

Guidelines:
- 2 to 3 sentences
- Use the player's first name. The app does not know the player's gender, so never use he, she, him, her, his, hers, himself or herself for the player. Repeat the first name or rephrase instead.
- Name each area in plain words a parent knows: scoring, playmaking, and defense and hustle. Never write the app's labels PPSA, AST/TOV, or Effort + Disruption.
- Reference level names (Solid, Good, Elite) only when provided, and always capitalized. Solid is the first level and is a good thing. A level belongs to a whole area, never to one count like rebounds or steals. Never write "solid" or "elite" in lowercase; if you do not mean a level, use a different word.
- You only know the box score. Do not describe where on the court things happened or moments in the game.
- Never list raw stats; always connect them to development
- Never use em dashes ("—"). Use commas, periods, or parentheses instead. This is strict.
- Close with one small, encouraging observation about this game. You may add one small thing to try next time, but only if it is tied to something that happened in this game.
- summary is a separate headline for a list of games, not a shortened insight. At most ${SUMMARY_TARGET_CHARS} characters. Do NOT use the player's name and never use a pronoun (he, she, they, you). Sentence case, no closing period. Say what stood out in THIS game so it reads differently from other games, for example "Scoring efficiency was really impressive this game" or "Made efficient use of shots with 18 points".
- highlight_metric MUST be one of "ppsa", "ast_tov", "disrupt", "effort" whenever any level (Solid/Good/Elite) is provided for that area. Only return null if no level is given.
- Output valid JSON only`;

function buildUserPrompt(args: {
  firstName: string;
  ageBand: string | null;
  position: string | null;
  points: number;
  ppsaValue: number;
  ppsaTierLabel: string | null;
  astTovValue: number | null;
  assists: number;
  turnovers: number;
  astTovTierLabel: string | null;
  steals: number;
  blocks: number;
  rebounds: number;
  disruptTierLabel: string | null;
}): string {
  const level = (label: string | null) => label ? `${label} level` : "not at a level yet";
  const playmakingLine = args.astTovValue === null
    ? `Playmaking: ${args.assists} assists and ${args.turnovers} turnovers, not rated yet (needs at least 3 assists)`
    : `Playmaking: ${args.assists} assists and ${args.turnovers} turnovers (${args.astTovValue.toFixed(2)} assists per turnover): ${level(args.astTovTierLabel)}`;

  return `Generate a game insight for ${args.firstName}'s recent game.

Age band: ${args.ageBand ?? "unknown (no birth date on file)"}
Position: ${args.position ?? "unknown"}

Game stats:
- Scoring: ${args.points} points, ${args.ppsaValue.toFixed(2)} points per shot attempt: ${level(args.ppsaTierLabel)}${args.ageBand ? ` for ${args.ageBand}` : " (age unknown, so no age-relative level)"}
- ${playmakingLine}
- Defense and hustle: ${args.steals} steals, ${args.blocks} blocks, ${args.rebounds} rebounds: ${level(args.disruptTierLabel)}

Return JSON with this exact shape:
{
  "text": "The insight, 2 to 3 sentences",
  "summary": "One-line headline, at most ${SUMMARY_TARGET_CHARS} characters, no name",
  "highlight_metric": "ppsa" | "ast_tov" | "disrupt" | "effort" | null,
  "tier_context": "Solid" | "Good" | "Elite" | null
}`;
}

const TIER_RANK: Record<string, number> = { Elite: 3, Good: 2, Solid: 1 };

function pickHighlightMetric(tiers: {
  ppsa: string | null;
  disrupt: string | null;
  ast_tov: string | null;
}): string | null {
  // Priority order defines the tie-break; scoring leads because it's the
  // most visible dimension for parents.
  const ordered: Array<[string, string | null]> = [
    ["ppsa", tiers.ppsa],
    ["disrupt", tiers.disrupt],
    ["ast_tov", tiers.ast_tov],
  ];
  let best: { key: string; rank: number } | null = null;
  for (const [key, label] of ordered) {
    const rank = label ? (TIER_RANK[label] ?? 0) : 0;
    if (rank > 0 && (best === null || rank > best.rank)) {
      best = { key, rank };
    }
  }
  return best?.key ?? null;
}

type Turn = { role: "user" | "assistant"; content: string };

/** One Messages API call. Returns the raw reply text and its token usage. */
async function callClaude(messages: Turn[]): Promise<{ raw: string; usage: ClaudeUsage | null }> {
  const res = await fetch("https://api.anthropic.com/v1/messages", {
    method: "POST",
    headers: {
      "x-api-key": ANTHROPIC_API_KEY,
      "anthropic-version": "2023-06-01",
      "content-type": "application/json",
    },
    body: JSON.stringify({
      model: MODEL,
      max_tokens: 400,
      system: systemPrompt,
      messages,
    }),
  });

  if (!res.ok) {
    const errText = await res.text();
    throw new Error(`Claude API ${res.status}: ${errText}`);
  }

  const body = await res.json();
  const textBlock = body.content?.[0]?.text;
  if (!textBlock) throw new Error("Claude returned no text block");
  return { raw: textBlock, usage: body.usage ?? null };
}

interface GameReply {
  text: string;
  summary: string | null;
  highlight_metric: string | null;
  tier_context: string | null;
}

function parseReply(raw: string, firstName: string): GameReply {
  // Claude occasionally wraps JSON in ```json ... ``` fences — strip before parse.
  const cleaned = raw
    .trim()
    .replace(/^```(?:json)?\s*/i, "")
    .replace(/\s*```$/i, "")
    .trim();
  const parsed = JSON.parse(cleaned);
  // Em dashes slip past the prompt rule often enough that we strip
  // them defensively. Replace with ", " so sentence flow survives.
  const text = String(parsed.text ?? "").replace(/\s*—\s*/g, ", ");
  return {
    text,
    // Null when over the limit or unusable; the app then derives the row line.
    summary: cleanSummary(parsed.summary, firstName),
    highlight_metric: parsed.highlight_metric ?? null,
    tier_context: parsed.tier_context ?? null,
  };
}

function replyProblems(r: GameReply, firstName: string): string[] {
  return copyProblems(`${r.text} ${r.summary ?? ""}`, firstName);
}

/**
 * Asks Claude, checks the copy (reply_guard.ts), retries once with the
 * problems listed, and as a last resort fixes the copy in code.
 * `calls` holds every API call made, for ai_usage logging.
 */
async function generateReply(userPrompt: string, firstName: string): Promise<{
  reply: GameReply;
  guard: "clean" | "retried" | "scrubbed";
  calls: Array<ClaudeUsage | null>;
}> {
  const first = await callClaude([{ role: "user", content: userPrompt }]);
  const calls = [first.usage];
  let reply = parseReply(first.raw, firstName);
  const problems = replyProblems(reply, firstName);
  if (problems.length === 0) return { reply, guard: "clean", calls };

  try {
    const second = await callClaude([
      { role: "user", content: userPrompt },
      { role: "assistant", content: first.raw },
      { role: "user", content: retryPrompt(problems) },
    ]);
    calls.push(second.usage);
    const retried = parseReply(second.raw, firstName);
    if (retried.text.trim()) reply = retried;
    if (replyProblems(reply, firstName).length === 0) {
      return { reply, guard: "retried", calls };
    }
  } catch (e) {
    // A failed retry must not cost the parent their insight: fall through
    // and fix the first reply in code.
    console.error("guard_retry_failed", e);
  }

  return {
    reply: {
      ...reply,
      text: scrubCopy(reply.text, firstName),
      summary: scrubNamelessLine(reply.summary),
    },
    guard: "scrubbed",
    calls,
  };
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  const authHeader = req.headers.get("Authorization");
  if (!authHeader) return json({ error: "missing_auth" }, 401);

  const supabase = createClient(SUPABASE_URL, SUPABASE_ANON_KEY, {
    global: { headers: { Authorization: authHeader } },
  });

  let gameId: string;
  try {
    const body = await req.json();
    gameId = body.game_id;
    if (!gameId || typeof gameId !== "string") {
      return json({ error: "invalid_input" }, 400);
    }
  } catch {
    return json({ error: "invalid_input" }, 400);
  }

  // Fetch stats + player together (RLS scopes to current user)
  const { data: stats, error: statsErr } = await supabase
    .from("player_game_stats")
    .select(`
      id, game_id, player_id, points,
      fg_attempt, ft_attempt, assist, turnover,
      steal, block, off_reb, def_reb,
      game_insights,
      players:player_id ( id, user_id, first_name, birth_date, player_position )
    `)
    .eq("game_id", gameId)
    .maybeSingle();

  if (statsErr) return json({ error: "db_error", detail: statsErr.message }, 500);
  if (!stats) return json({ error: "not_found" }, 404);

  // Cached path
  if (stats.game_insights && stats.game_insights.text) {
    return json({ insight: stats.game_insights, cached: true });
  }

  const player = Array.isArray(stats.players) ? stats.players[0] : stats.players;
  const firstName = player?.first_name ?? "your player";
  const birthDate: string | null = player?.birth_date ?? null;
  const position: string | null = player?.player_position ?? null;

  const ageBand = getAgeBand(birthDate);
  const fallbackBand = birthDate === null;

  const shotAttempts = (stats.fg_attempt ?? 0) + (stats.ft_attempt ?? 0);
  const nowIso = new Date().toISOString();

  // Below-threshold path — skip Claude
  if (shotAttempts < PPSA_MIN_ATTEMPTS) {
    const insight = {
      version: 1,
      model: null,
      text: null,
      summary: null,
      highlight_metric: null,
      tier_context: null,
      prompt_version: PROMPT_VERSION,
      generated_at: nowIso,
      age_band: ageBand,
      fallback_band: fallbackBand,
      below_threshold: true,
    };
    await supabase
      .from("player_game_stats")
      .update({ game_insights: insight })
      .eq("id", stats.id);
    return json({ insight, cached: false });
  }

  const ppsaValue = ppsa(stats.fg_attempt ?? 0, stats.ft_attempt ?? 0, stats.points ?? 0);
  const ppsaTierLabel = ppsaTier(ppsaValue, ageBand);
  const astTovValue = astTovRatio(stats.assist ?? 0, stats.turnover ?? 0);
  const astTovTierLabel = astTovTier(stats.assist ?? 0, stats.turnover ?? 0);
  const disrupt = disruptScore(
    stats.steal ?? 0,
    stats.block ?? 0,
    stats.off_reb ?? 0,
    stats.def_reb ?? 0,
  );
  const disruptTierLabel = disruptTier(disrupt);

  const userPrompt = buildUserPrompt({
    firstName,
    ageBand,
    position,
    points: stats.points ?? 0,
    ppsaValue,
    ppsaTierLabel,
    astTovValue,
    assists: stats.assist ?? 0,
    turnovers: stats.turnover ?? 0,
    astTovTierLabel,
    steals: stats.steal ?? 0,
    blocks: stats.block ?? 0,
    rebounds: (stats.off_reb ?? 0) + (stats.def_reb ?? 0),
    disruptTierLabel,
  });

  // Circuit breaker: bound the blast radius of a retry loop or client bug.
  if (!(await withinDailyLimit(player?.user_id ?? null))) {
    await logAiUsage({
      function_name: "generate-game-insight",
      model: MODEL,
      prompt_version: PROMPT_VERSION,
      user_id: player?.user_id ?? null,
      player_id: stats.player_id ?? null,
      game_id: stats.game_id ?? null,
      succeeded: false,
      error_kind: "throttled",
    });
    return json({ error: "rate_limited" }, 429);
  }

  let generated;
  try {
    generated = await generateReply(userPrompt, firstName);
  } catch (e) {
    console.error("claude_error", e);
    // Log the failed attempt too, so error rate is visible alongside spend.
    // A failed call still burned input tokens on Anthropic's side in some
    // cases, and a silent absence would read as "no usage" rather than "broke".
    await logAiUsage({
      function_name: "generate-game-insight",
      model: MODEL,
      prompt_version: PROMPT_VERSION,
      user_id: player?.user_id ?? null,
      player_id: stats.player_id ?? null,
      game_id: stats.game_id ?? null,
      succeeded: false,
      error_kind: e instanceof Error ? e.message.slice(0, 120) : "unknown",
    });
    return json({ error: "insight_unavailable" }, 502);
  }

  // One row per API call. The last row carries the guard outcome in
  // error_kind ("guard_retried" / "guard_scrubbed") so how often the guard
  // fires is visible in ai_usage. A clean first reply logs exactly as before.
  const last = generated.calls.length - 1;
  for (const [i, usage] of generated.calls.entries()) {
    await logAiUsage({
      function_name: "generate-game-insight",
      model: MODEL,
      prompt_version: PROMPT_VERSION,
      usage,
      user_id: player?.user_id ?? null,
      player_id: stats.player_id ?? null,
      game_id: stats.game_id ?? null,
      error_kind: i === last && generated.guard !== "clean" ? `guard_${generated.guard}` : null,
    });
  }
  const claudeResp = generated.reply;

  // Deterministic fallback: if Claude omits highlight_metric, pick the
  // metric with the strongest tier so the game-row tag never silently
  // disappears. Ties break ppsa > disrupt > ast_tov (scoring-first).
  const highlightMetric = claudeResp.highlight_metric ?? pickHighlightMetric({
    ppsa: ppsaTierLabel,
    disrupt: disruptTierLabel,
    ast_tov: astTovTierLabel,
  });

  const insight = {
    version: 1,
    model: MODEL,
    text: claudeResp.text,
    summary: claudeResp.summary,
    highlight_metric: highlightMetric,
    tier_context: claudeResp.tier_context,
    prompt_version: PROMPT_VERSION,
    generated_at: nowIso,
    age_band: ageBand,
    fallback_band: fallbackBand,
    below_threshold: false,
  };

  const { error: updateErr } = await supabase
    .from("player_game_stats")
    .update({ game_insights: insight })
    .eq("id", stats.id);

  if (updateErr) return json({ error: "db_error", detail: updateErr.message }, 500);

  return json({ insight, cached: false });
});
