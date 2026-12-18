// Edge Function: generate-player-insight
// Input:  { player_id: string }
// Output: { insight: jsonb, cached: boolean, games_until_unlock: number | null } | { error: string }

import { createClient } from "npm:@supabase/supabase-js@2";
import { getAgeBand } from "../_shared/metrics.ts";
import { logAiUsage, withinDailyLimit, type ClaudeUsage } from "../_shared/ai_usage.ts";
import { copyProblems, retryPrompt, scrubCopy } from "../_shared/reply_guard.ts";

const ANTHROPIC_API_KEY = Deno.env.get("ANTHROPIC_API_KEY")!;
const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SUPABASE_ANON_KEY = Deno.env.get("SUPABASE_ANON_KEY")!;

const MODEL = "claude-sonnet-4-6";
// v4 (2026-12-17): first name only, never a guessed he/she (the app stores no
//   gender); plain area names instead of app labels (PPSA, AST/TOV, Effort +
//   Disruption); level names always capitalized. Replies go through
//   _shared/reply_guard.ts: one retry if they still break a rule, then a code
//   fix as the last resort.
const PROMPT_VERSION = "v4";
const MIN_GAMES = 5;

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

const systemPrompt = `You are a youth basketball development specialist writing a short development story for a parent about their child's growth across their last 5 games. Your voice is warm, encouraging, and grounded. You connect rolling trends to development, not raw stats.

The story has three distinct sections. Each stands on its own and must not restate the others.

Section 1 — "whats_working" (BRIGHT SPOTS):
- 1 to 2 sentences, max 40 words
- Identify one clear strength anchored to a rolling trend signal (improving scoring efficiency, Solid or better scoring in most games, steady playmaking, defense and hustle across the window, etc.), not a single good game
- Reference tier language (Solid, Good, Elite) only when it strengthens the point
- Use the player's first name at least once
- Must be specific. Do not generalize ("is doing well")

Section 2 — "needs_development" (ROOM TO GROW):
- 1 to 2 sentences, max 40 words
- Name one real gap or volatile area visible in the rolling metrics
- Frame positively as a developmental opportunity, never deficit-coded. "Still building", "the next layer", "coming together" are the register. Banned: "weak", "poor", "struggling", "bad at"
- Must connect to an underlying skill or decision, not a stat to chase

Section 3 — "growth_edge" (WATCH FOR NEXT):
- One concrete in-game moment plus the micro-decision to watch for (e.g. "when the ball gets swung to the weak-side wing", "after a defensive rebound in transition")
- Tied to the same growth area as "needs_development" but NOT a restatement of it; this is the observable moment, not the theme
- Describes a read or micro-decision, not a volume goal ("shoot more threes" is banned)
- Max 22 words. Encouraging, not prescriptive

Global rules:
- Use the player's first name. The app does not know the player's gender, so never use he, she, him, her, his, hers, himself or herself for the player. Repeat the first name or rephrase instead. This applies to every field, including the headline and growth_edge.
- Name each area in plain words a parent knows: scoring, playmaking, and defense and hustle. Never write the app's labels PPSA, AST/TOV, or Effort + Disruption.
- Level hierarchy is Solid then Good then Elite. Solid is the entry level, not weak. Level names are always capitalized: never write "solid" or "elite" in lowercase; if you do not mean a level, use a different word.
- Reference trend direction (improving, stable, declining) honestly but gently
- Never list raw stat lines; always connect patterns to growth
- Never use em dashes ("—"). Use commas, periods, or parentheses instead. This is strict.
- Output valid JSON only`;

interface TrendSnapshot {
  rolling_ppsa: number | null;
  rolling_ast_tov_ratio: number | null;
  rolling_assists_per_game: number | null;
  rolling_disrupt_score: number | null;
  rolling_points_per_game: number | null;
  ppsa_games_above_solid: number | null;
  ppsa_games_above_good: number | null;
  ppsa_games_above_elite: number | null;
  trend_direction_ppsa: "improving" | "stable" | "declining" | null;
}

function buildUserPrompt(args: {
  firstName: string;
  ageBand: string | null;
  position: string | null;
  totalGames: number;
  snapshot: TrendSnapshot;
}): string {
  const s = args.snapshot;
  return `Generate a 5-game development story for ${args.firstName}.

Age band: ${args.ageBand ?? "unknown (no birth date on file)"}
Position: ${args.position ?? "unknown"}
Games logged overall: ${args.totalGames}

Rolling 5-game metrics:
- Points per game: ${s.rolling_points_per_game?.toFixed(1) ?? "n/a"}
- Scoring efficiency (points per shot attempt): ${s.rolling_ppsa?.toFixed(2) ?? "n/a"}
- Games with scoring at Solid level or better: ${s.ppsa_games_above_solid ?? 0} of 5
- Games with scoring at Good level or better: ${s.ppsa_games_above_good ?? 0} of 5
- Games with scoring at Elite level: ${s.ppsa_games_above_elite ?? 0} of 5
- Playmaking (assists per turnover): ${s.rolling_ast_tov_ratio?.toFixed(2) ?? "n/a"}
- Assists per game: ${s.rolling_assists_per_game?.toFixed(1) ?? "n/a"}
- Defense and hustle (steals, blocks and rebounds, average score): ${s.rolling_disrupt_score?.toFixed(1) ?? "n/a"}
- Scoring efficiency trend vs prior 5 games: ${s.trend_direction_ppsa ?? "stable"}

Return JSON with this exact shape:
{
  "headline": "2 to 6 word title",
  "whats_working": "1 to 2 sentences on the clearest strength, anchored to a trend. Max 40 words.",
  "needs_development": "1 to 2 sentences on one real growth area, framed positively. Max 40 words.",
  "trend_direction": "improving" | "stable" | "declining",
  "strength_focus": "scoring" | "playmaking" | "disruption" | "consistency",
  "growth_edge": "One concrete in-game moment + the read to watch for. Anchored to the same area as needs_development. Max 22 words."
}`;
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
      max_tokens: 800,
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

interface StoryReply {
  headline: string;
  whats_working: string;
  needs_development: string;
  trend_direction: string | null;
  strength_focus: string | null;
  growth_edge: string | null;
}

function parseReply(raw: string): StoryReply {
  const cleaned = raw
    .trim()
    .replace(/^```(?:json)?\s*/i, "")
    .replace(/\s*```$/i, "")
    .trim();
  const parsed = JSON.parse(cleaned);
  const stripDash = (v: unknown) => String(v ?? "").replace(/\s*—\s*/g, ", ");
  return {
    headline: stripDash(parsed.headline),
    whats_working: stripDash(parsed.whats_working),
    needs_development: stripDash(parsed.needs_development),
    trend_direction: parsed.trend_direction ?? null,
    strength_focus: parsed.strength_focus ?? null,
    growth_edge: parsed.growth_edge ? stripDash(parsed.growth_edge) : null,
  };
}

function replyProblems(r: StoryReply, firstName: string): string[] {
  return copyProblems(
    [r.headline, r.whats_working, r.needs_development, r.growth_edge ?? ""].join(" "),
    firstName,
  );
}

/**
 * Asks Claude, checks the copy (reply_guard.ts), retries once with the
 * problems listed, and as a last resort fixes the copy in code.
 * `calls` holds every API call made, for ai_usage logging.
 */
async function generateReply(userPrompt: string, firstName: string): Promise<{
  reply: StoryReply;
  guard: "clean" | "retried" | "scrubbed";
  calls: Array<ClaudeUsage | null>;
}> {
  const first = await callClaude([{ role: "user", content: userPrompt }]);
  const calls = [first.usage];
  let reply = parseReply(first.raw);
  const problems = replyProblems(reply, firstName);
  if (problems.length === 0) return { reply, guard: "clean", calls };

  try {
    const second = await callClaude([
      { role: "user", content: userPrompt },
      { role: "assistant", content: first.raw },
      { role: "user", content: retryPrompt(problems) },
    ]);
    calls.push(second.usage);
    const retried = parseReply(second.raw);
    if (retried.whats_working.trim()) reply = retried;
    if (replyProblems(reply, firstName).length === 0) {
      return { reply, guard: "retried", calls };
    }
  } catch (e) {
    // A failed retry must not cost the parent their story: fall through and
    // fix the first reply in code.
    console.error("guard_retry_failed", e);
  }

  return {
    reply: {
      ...reply,
      headline: scrubCopy(reply.headline, firstName),
      whats_working: scrubCopy(reply.whats_working, firstName),
      needs_development: scrubCopy(reply.needs_development, firstName),
      growth_edge: reply.growth_edge === null ? null : scrubCopy(reply.growth_edge, firstName),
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

  let playerId: string;
  try {
    const body = await req.json();
    playerId = body.player_id;
    if (!playerId || typeof playerId !== "string") {
      return json({ error: "invalid_input" }, 400);
    }
  } catch {
    return json({ error: "invalid_input" }, 400);
  }

  // Fetch player (RLS scopes to current user)
  const { data: player, error: playerErr } = await supabase
    .from("players")
    .select("id, user_id, first_name, birth_date, player_position")
    .eq("id", playerId)
    .maybeSingle();

  if (playerErr) return json({ error: "db_error", detail: playerErr.message }, 500);
  if (!player) return json({ error: "not_found" }, 404);

  const firstName = player.first_name ?? "your player";
  const ageBand = getAgeBand(player.birth_date);
  const nowIso = new Date().toISOString();

  const { count: totalGames } = await supabase
    .from("player_game_stats")
    .select("id", { count: "exact", head: true })
    .eq("player_id", playerId);

  const gamesLogged = totalGames ?? 0;

  // Below-threshold placeholder
  if (gamesLogged < MIN_GAMES) {
    const placeholder = {
      version: 2,
      model: null,
      headline: null,
      whats_working: null,
      needs_development: null,
      trend_direction: null,
      strength_focus: null,
      growth_edge: null,
      prompt_version: PROMPT_VERSION,
      generated_at: nowIso,
      age_band: ageBand,
      games_included_count: gamesLogged,
      below_threshold: true,
    };
    return json({
      insight: placeholder,
      cached: false,
      games_until_unlock: MIN_GAMES - gamesLogged,
    });
  }

  // Latest snapshot (cache key aligns with the trigger's as_of_game_id).
  const { data: snapshot, error: snapErr } = await supabase
    .from("player_trend_snapshots")
    .select(
      "as_of_game_id, rolling_ppsa, rolling_ast_tov_ratio, rolling_assists_per_game, rolling_disrupt_score, rolling_points_per_game, ppsa_games_above_solid, ppsa_games_above_good, ppsa_games_above_elite, trend_direction_ppsa",
    )
    .eq("player_id", playerId)
    .order("created_at", { ascending: false })
    .limit(1)
    .maybeSingle();

  if (snapErr) return json({ error: "db_error", detail: snapErr.message }, 500);
  if (!snapshot) return json({ error: "snapshot_missing" }, 500);

  const latestGameId = snapshot.as_of_game_id;

  // Cache check.
  //
  // This is a read-then-write, so two requests landing inside the same
  // generation window both miss and both call Claude — a duplicate paid
  // generation. Observed in production telemetry: two Sonnet calls 5s apart
  // from a single profile open.
  //
  // Guard it with a Postgres advisory lock keyed on (player, game). The second
  // caller blocks until the first finishes writing, then re-checks and serves
  // the cache. The lock is transaction-free and released explicitly below, so a
  // crashed request cannot hold it past its connection.
  const readCache = async () => {
    const { data } = await supabase
      .from("player_development_insights")
      .select("insight_json")
      .eq("player_id", playerId)
      .eq("generated_at_game_id", latestGameId)
      .maybeSingle();
    return data?.insight_json ?? null;
  };

  const firstLook = await readCache();
  if (firstLook) {
    return json({ insight: firstLook, cached: true, games_until_unlock: null });
  }

  // Claim the generation by inserting a placeholder row. The existing unique
  // constraint on (player_id, generated_at_game_id) makes this atomic, so
  // exactly one concurrent request wins.
  //
  // Advisory locks were the obvious alternative but are unsafe here: Edge
  // Functions reach Postgres through PostgREST on pooled connections, so a
  // session-level lock can be acquired on one connection and "released" on
  // another, leaking the lock. The claim row needs no connection affinity.
  const { error: claimErr } = await supabase
    .from("player_development_insights")
    .insert({
      player_id: playerId,
      user_id: player.user_id,
      generated_at_game_id: latestGameId,
      games_included_count: MIN_GAMES,
      insight_json: null,
      model: MODEL,
      prompt_version: PROMPT_VERSION,
    });

  // 23505 = unique_violation: another request already claimed this generation.
  const lostClaim = claimErr !== null && claimErr.code === "23505";

  // Only the request that won the insert may clean up the claim row. A request
  // that lost and fell through must never delete the winner's in-flight claim.
  let ownsClaim = !claimErr;

  /** Remove OUR claim row so the next attempt is not blocked by a dead placeholder. */
  const releaseClaim = async () => {
    if (!ownsClaim) return;
    ownsClaim = false;
    await supabase
      .from("player_development_insights")
      .delete()
      .eq("player_id", playerId)
      .eq("generated_at_game_id", latestGameId)
      .is("insight_json", null);
  };

  if (claimErr && !lostClaim) {
    return json({ error: "db_error", detail: claimErr.message }, 500);
  }

  if (lostClaim) {
    // Wait for the winner to finish rather than paying for an identical
    // generation. Their UPDATE fills insight_json.
    for (let i = 0; i < 10; i++) {
      await new Promise((r) => setTimeout(r, 750));
      const later = await readCache();
      if (later) {
        return json({
          insight: later,
          cached: true,
          games_until_unlock: null,
        });
      }
    }
    // ~7.5s with no result: the winner probably died and left a null-insight
    // claim row. Fall through and generate; the upsert below reclaims it.
  }

  const userPrompt = buildUserPrompt({
    firstName,
    ageBand,
    position: player.player_position ?? null,
    totalGames: gamesLogged,
    snapshot: snapshot as TrendSnapshot,
  });

  // Circuit breaker: bound the blast radius of a retry loop or client bug.
  if (!(await withinDailyLimit(player.user_id ?? null))) {
    await logAiUsage({
      function_name: "generate-player-insight",
      model: MODEL,
      prompt_version: PROMPT_VERSION,
      user_id: player.user_id ?? null,
      player_id: playerId,
      game_id: latestGameId ?? null,
      succeeded: false,
      error_kind: "throttled",
    });
    await releaseClaim();
    return json({ error: "rate_limited" }, 429);
  }

  let generated;
  try {
    generated = await generateReply(userPrompt, firstName);
  } catch (e) {
    console.error("claude_error", e);
    // Log failures too, so error rate is visible alongside spend.
    await logAiUsage({
      function_name: "generate-player-insight",
      model: MODEL,
      prompt_version: PROMPT_VERSION,
      user_id: player.user_id ?? null,
      player_id: playerId,
      game_id: latestGameId ?? null,
      succeeded: false,
      error_kind: e instanceof Error ? e.message.slice(0, 120) : "unknown",
    });
    await releaseClaim();
    return json({ error: "insight_unavailable" }, 502);
  }

  // One row per API call. The last row carries the guard outcome in
  // error_kind ("guard_retried" / "guard_scrubbed") so how often the guard
  // fires is visible in ai_usage. A clean first reply logs exactly as before.
  const last = generated.calls.length - 1;
  for (const [i, usage] of generated.calls.entries()) {
    await logAiUsage({
      function_name: "generate-player-insight",
      model: MODEL,
      prompt_version: PROMPT_VERSION,
      usage,
      user_id: player.user_id ?? null,
      player_id: playerId,
      game_id: latestGameId ?? null,
      error_kind: i === last && generated.guard !== "clean" ? `guard_${generated.guard}` : null,
    });
  }
  const claudeResp = generated.reply;

  const insight = {
    version: 2,
    model: MODEL,
    headline: claudeResp.headline,
    whats_working: claudeResp.whats_working,
    needs_development: claudeResp.needs_development,
    trend_direction: claudeResp.trend_direction ?? (snapshot as TrendSnapshot).trend_direction_ppsa,
    strength_focus: claudeResp.strength_focus,
    growth_edge: claudeResp.growth_edge,
    prompt_version: PROMPT_VERSION,
    generated_at: nowIso,
    age_band: ageBand,
    games_included_count: MIN_GAMES,
    below_threshold: false,
  };

  const { error: upsertErr } = await supabase
    .from("player_development_insights")
    .upsert(
      {
        player_id: playerId,
        user_id: player.user_id,
        generated_at_game_id: latestGameId,
        games_included_count: MIN_GAMES,
        insight_json: insight,
        model: MODEL,
        prompt_version: PROMPT_VERSION,
      },
      { onConflict: "player_id,generated_at_game_id" },
    );

  ownsClaim = false; // the row now holds a real insight, nothing to clean up

  if (upsertErr) return json({ error: "db_error", detail: upsertErr.message }, 500);

  return json({ insight, cached: false, games_until_unlock: null });
});
