// deno test supabase/functions/_shared/reply_guard_test.ts
import { assertEquals } from "jsr:@std/assert@1";
import { copyProblems, retryPrompt, scrubCopy, scrubNamelessLine } from "./reply_guard.ts";

// Real v3 notes from the bake-off sample (names already anonymized there).
const v3Game =
  "Taylor was a force on both ends of the court this game, combining solid scoring efficiency with Elite effort and disruption. Her 13 points came on good shot selection, and she was consistently active defensively.";
const v3Story =
  "Jordan's playmaking has been a steady engine across this window, with an AST/TOV ratio of 2.50. He is consistently putting teammates in good positions. Scoring efficiency is still coming together, with PPSA trending downward.";

Deno.test("flags guessed pronouns, app labels and lowercase levels", () => {
  const p = copyProblems(v3Game, "Taylor");
  assertEquals(p.length, 3);
  assertEquals(p[0].startsWith("Used her, she for the player."), true);
  assertEquals(p[1].includes("effort and disruption"), true);
  assertEquals(p[2].includes('"solid"'), true);

  const s = copyProblems(v3Story, "Jordan");
  assertEquals(s.some((x) => x.includes("AST/TOV") && x.includes("PPSA")), true);
  assertEquals(s.some((x) => x.startsWith("Used he ")), true);
});

Deno.test("clean v4-style copy passes", () => {
  assertEquals(
    copyProblems(
      "Taylor reached a Solid level in scoring with 13 points, and Elite defense and hustle with 6 rebounds. Good shot choices are becoming a habit for Taylor.",
      "Taylor",
    ),
    [],
  );
});

Deno.test("does not flag words that merely contain a pronoun", () => {
  // "the", "there", "where", "hero", "shell", "this" must not match.
  assertEquals(copyProblems("There, where the hero got the shell, this is Sam.", "Sam"), []);
});

Deno.test("scrub swaps pronouns for the name", () => {
  assertEquals(
    scrubCopy("Her 13 points came early, and she kept attacking.", "Taylor"),
    "Taylor's 13 points came early, and Taylor kept attacking.",
  );
  assertEquals(
    scrubCopy("Teammates found her and he passed to him.", "Sam"),
    "Teammates found Sam and Sam passed to Sam.",
  );
  assertEquals(scrubCopy("His defense was steady.", "Chris"), "Chris' defense was steady.");
  assertEquals(scrubCopy("Watch her.", "Ana"), "Watch Ana.");
});

Deno.test("scrub replaces labels and fixes level case", () => {
  assertEquals(
    scrubCopy("A solid PPSA, an AST/TOV of 2.0 and elite Effort + Disruption.", "Kai"),
    "A steady scoring efficiency, an assist-to-turnover ratio of 2.0 and Elite defense and hustle.",
  );
  assertEquals(copyProblems(scrubCopy(v3Game, "Taylor"), "Taylor"), []);
  assertEquals(copyProblems(scrubCopy(v3Story, "Jordan"), "Jordan"), []);
});

Deno.test("a nameless summary with a pronoun is dropped", () => {
  assertEquals(scrubNamelessLine("Made efficient use of her chances"), null);
  assertEquals(scrubNamelessLine("Elite effort and disruption anchored the game"), "Elite defense and hustle anchored the game");
  assertEquals(scrubNamelessLine(null), null);
});

Deno.test("retry prompt lists every problem", () => {
  const r = retryPrompt(["a", "b"]);
  assertEquals(r.includes("- a\n- b"), true);
});
