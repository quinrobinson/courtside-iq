// Copy guard for Claude-written insights (prompt v4, 2026-12-17).
//
// Why: the v3 notes parents see today guessed the child's gender ("Her 13
// points", "his defense": about 25 pronouns across 25 notes in the on-device
// bake-off sample), used app labels parents do not know (PPSA, AST/TOV,
// "effort and disruption"), and wrote the level name "solid" in lowercase.
// The app stores no gender, so every he/she is a guess.
//
// The v4 prompts ask for the right thing; this file makes sure of it:
//   1. copyProblems() lists what is wrong, in plain words the model can act on.
//      The caller retries ONCE with that list (one extra Haiku/Sonnet call,
//      only when a reply fails).
//   2. If the retry still fails, scrubCopy() fixes what it can in code, so a
//      guessed pronoun never reaches a parent.
//
// The wording and rules mirror the on-device check
// (lib/courtside_iq/ondevice_reply_check.dart). Pure: no Deno, no Supabase.

/** Gendered words only. "they" is left alone: in these notes it nearly
 * always means the numbers ("the 6 rebounds ... they show"). */
const GENDERED = /\b(he|she|him|her|his|hers|himself|herself)\b/gi;

/** App labels a parent has never been taught, with the plain words to use. */
const APP_LABELS: Array<{ re: RegExp; label: string; plain: string }> = [
  { re: /\bPPSA\b/gi, label: "PPSA", plain: "scoring efficiency" },
  {
    re: /\bAST\s*\/\s*TOV\b/gi,
    label: "AST/TOV",
    plain: "assist-to-turnover ratio",
  },
  {
    re: /\beffort\s*(?:\+|&|and)\s*disruption\b/gi,
    label: "effort and disruption",
    plain: "defense and hustle",
  },
  {
    re: /\bdisrupt(?:ion)? score\b/gi,
    label: "disrupt score",
    plain: "defense and hustle",
  },
];

/** Level names that must be capitalized. "good" is not checked: it is an
 * everyday word and lowercase "good" never reads as a level claim. */
const LOWERCASE_LEVEL = /\b(solid|elite)\b/g;

/** Problems in [prose], in plain words for the retry. Empty = fine.
 * [firstName] is used in the advice only. */
export function copyProblems(prose: string, firstName: string): string[] {
  const problems: string[] = [];
  const name = firstName && firstName !== "your player" ? firstName : "the first name";

  const pron = new Set(
    [...prose.matchAll(GENDERED)].map((m) => m[0].toLowerCase()),
  );
  if (pron.size > 0) {
    problems.push(
      `Used ${[...pron].join(", ")} for the player. The app does not know the player's gender: use ${name} instead, or rephrase.`,
    );
  }

  const labels = APP_LABELS.filter((l) => new RegExp(l.re.source, "i").test(prose));
  if (labels.length > 0) {
    problems.push(
      `Used app labels a parent does not know (${labels.map((l) => l.label).join(", ")}). Name the area in plain words: scoring, playmaking, or defense and hustle.`,
    );
  }

  const lower = new Set([...prose.matchAll(LOWERCASE_LEVEL)].map((m) => m[0]));
  if (lower.size > 0) {
    problems.push(
      `Wrote ${[...lower].map((w) => `"${w}"`).join(", ")} in lowercase. Solid, Good and Elite are level names: capitalize them when naming a level, and use a different word otherwise.`,
    );
  }
  return problems;
}

/** Words after "her" that mean it is an object ("passed to her and"),
 * not a possessive ("her shots"). */
const OBJECT_FOLLOWERS = new Set([
  "a", "an", "the", "and", "or", "but", "so", "to", "on", "in", "at", "with",
  "for", "from", "into", "as", "if", "when", "again", "more", "up", "down",
  "off", "out", "back", "this", "that", "every", "each", "is", "was",
]);

function possessive(name: string): string {
  return name.endsWith("s") ? `${name}'` : `${name}'s`;
}

/** Last resort after a failed retry: fix in code what the model would not.
 * Clunky beats wrong: "Jamie's 13 points" for "Her 13 points". */
export function scrubCopy(prose: string, firstName: string): string {
  const name = firstName && firstName !== "your player" ? firstName : "your player";
  let s = prose;

  for (const l of APP_LABELS) s = s.replace(l.re, l.plain);
  s = s.replace(/\bsolid\b/g, "steady").replace(/\belite\b/g, "Elite");

  s = s.replace(GENDERED, (word: string, _w: string, offset: number, all: string) => {
    const w = word.toLowerCase();
    if (w === "his" || w === "hers") return possessive(name);
    if (w === "her") {
      const next = /^\s+([A-Za-z0-9']+)/.exec(all.slice(offset + word.length));
      const isObject = !next || OBJECT_FOLLOWERS.has(next[1].toLowerCase());
      return isObject ? name : possessive(name);
    }
    return name;
  });
  // "your player" at a sentence start after a pronoun swap.
  s = s.replace(/(^|[.!?]\s+)your player/g, "$1Your player");
  return s;
}

/** Applies scrubCopy to a summary-style line that must NOT name the player:
 * if a pronoun is left, the line is dropped (null) and the app derives one. */
export function scrubNamelessLine(line: string | null): string | null {
  if (line === null) return null;
  if (new RegExp(GENDERED.source, "i").test(line)) return null;
  return scrubCopy(line, "");
}

/** The follow-up message for the one retry, sent after the model's own reply:
 * what was wrong, in its terms. Mirrors retryPrompt() in
 * ondevice_reply_check.dart. */
export function retryPrompt(problems: string[]): string {
  return `Your last reply had these problems:\n${problems.map((p) => `- ${p}`).join("\n")}\nWrite it again in the same JSON shape, fixing every one of them. Use only the facts above.`;
}
