#!/usr/bin/env python3
"""Turn an on-device AI test run into a side-by-side review page.

    python3 scripts/bakeoff/score.py run-log.txt scripts/bakeoff/cases.json

run-log.txt is the saved output of `flutter run` with ONDEVICE_BAKEOFF on.
Writes into scripts/bakeoff/out/<platform>/:
  review.html  Claude (what parents see today) beside the phone's model, with
               the automatic checks marked on each case
  scores.csv   one row per case for your 1 to 5 scores on tone and
               basketball sense, and whether you would ship it
"""
import base64
import csv
import html
import json
import re
import sys
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SUMMARY_MAX = 52
BANNED = ["weak", "poor", "struggling", "bad at"]
PRONOUN_START = re.compile(r"^(he|she|they|you)\b", re.I)
# The app stores no gender, so any pronoun for the player is a guess.
PRONOUNS = re.compile(r"\b(he|she|him|her|his|hers|they|them|their)\b", re.I)
# The model only has a box score, so these describe things it cannot know.
INVENTED = re.compile(r"\b(fast ?breaks?|final (minutes?|moments?|seconds?)|in the paint|perimeter|transition|moved|movement|stayed focused|attitude|under pressure|late in the game)\b", re.I)
# Notes are written to the parent, never to the child.
TO_CHILD = re.compile(r"[\"\u201c\u201d]|\byou(r|rs)?\b", re.I)
STAT_SHEET = re.compile(r"\bachieved\b.*\blevel\b", re.I)
NUMBER_WORDS = re.compile(r"\b(\d+|one|two|three|four|five|six|seven|eight|nine|ten|zero)\b", re.I)
RISING = re.compile(r"\b(improv\w*|rising|rise|climb\w*|upward)\b", re.I)


def read_log(path):
    parts = defaultdict(dict)
    for line in Path(path).read_text(errors="replace").splitlines():
        m = re.search(r"\[bakeoff\] (\S+) (\d+)/(\d+) (\S+)", line)
        if m:
            cid, i, n, chunk = m.group(1), int(m.group(2)), int(m.group(3)), m.group(4)
            parts[cid][i] = (n, chunk)
    results = {}
    for cid, chunks in parts.items():
        n = next(iter(chunks.values()))[0]
        if len(chunks) != n:
            results[cid] = {"id": cid, "error": f"log incomplete: {len(chunks)} of {n} parts"}
            continue
        b64 = "".join(chunks[i][1] for i in range(1, n + 1))
        results[cid] = json.loads(base64.b64decode(b64).decode("utf-8"))
    return results


def words(s):
    return len((s or "").split())


def sentences(s):
    return len([x for x in re.split(r"(?<=[.!?])\s+", (s or "").strip()) if x])


def check_game(case, res):
    out = []
    raw, p = res.get("raw") or "", res.get("parsed")
    if res.get("error") or not p:
        return [("fail", f"no usable reply: {res.get('error')}")]
    name = case["name"]
    out.append(("ok" if "—" not in raw else "warn", "no em dash in the raw reply (they are stripped anyway)"))
    n = sentences(p["text"])
    out.append(("ok" if 2 <= n <= 3 else "warn", f"2 to 3 sentences (has {n})"))
    out.append(("ok" if name.lower() in p["text"].lower() else "warn", "uses the first name"))
    prons = sorted({m.lower() for m in PRONOUNS.findall(p["text"])})
    out.append(("ok" if not prons else "warn", "no guessed pronouns" + (f" ({', '.join(prons)})" if prons else "")))
    out.append(("ok" if NUMBER_WORDS.search(p["text"]) else "warn", "mentions a real number"))
    inv = sorted({m[0].lower() for m in INVENTED.findall(p["text"])})
    out.append(("ok" if not inv else "warn", "no invented game context" + (f" ({', '.join(inv)})" if inv else "")))
    out.append(("ok" if not TO_CHILD.search(p["text"]) else "warn", "written to the parent (no quotes, no 'you')"))
    out.append(("ok" if not STAT_SHEET.search(p["text"]) else "warn", "not stat-sheet phrasing ('achieved ... level')"))
    s = p.get("summary")
    if s is None:
        out.append(("warn", "summary missing or over 52 characters (the app derives one)"))
    else:
        out.append(("ok" if name.lower() not in s.lower() else "fail", "summary has no name"))
        out.append(("ok" if not PRONOUN_START.match(s) else "warn", "summary does not start with a pronoun"))
    hm = p.get("highlight_metric")
    out.append(("ok" if hm in ("ppsa", "ast_tov", "disrupt", "effort", None) else "fail", f"highlight_metric valid ({hm})"))
    tc = p.get("tier_context")
    out.append(("ok" if tc in ("Solid", "Good", "Elite", None) else "fail", f"tier_context valid ({tc})"))
    return out


def check_player(case, res):
    out = []
    raw, p = res.get("raw") or "", res.get("parsed")
    if res.get("error") or not p:
        return [("fail", f"no usable reply: {res.get('error')}")]
    out.append(("ok" if "—" not in raw else "warn", "no em dash in the raw reply (they are stripped anyway)"))
    hw = words(p["headline"])
    out.append(("ok" if 2 <= hw <= 6 else "warn", f"headline 2 to 6 words (has {hw})"))
    for key, cap in (("whats_working", 40), ("needs_development", 40), ("growth_edge", 22)):
        w = words(p.get(key))
        out.append(("ok" if 0 < w <= cap else "warn", f"{key} at most {cap} words (has {w})"))
    out.append(("ok" if case["name"].lower() in (p["whats_working"] or "").lower() else "warn", "whats_working uses the first name"))
    text = " ".join(str(p.get(k) or "") for k in ("whats_working", "needs_development", "growth_edge")).lower()
    # "weak-side" is a basketball term, not a deficit word.
    hits = [b for b in BANNED if re.search(rf"\b{b}\b(?!-side)", text)]
    out.append(("ok" if not hits else "fail", "no banned deficit words" + (f" ({', '.join(hits)})" if hits else "")))
    prose = " ".join(str(p.get(k) or "") for k in ("headline", "whats_working", "needs_development", "growth_edge"))
    prons = sorted({m.lower() for m in PRONOUNS.findall(prose)})
    out.append(("ok" if not prons else "warn", "no guessed pronouns" + (f" ({', '.join(prons)})" if prons else "")))
    want = case["snapshot"].get("trend_direction_ppsa") or "stable"
    rising = RISING.findall(prose) if want != "improving" else []
    out.append(("ok" if not rising else "fail", f"prose does not contradict a {want} trend" + (f" ({', '.join(sorted(set(r.lower() for r in rising)))})" if rising else "")))
    got = p.get("trend_direction")
    out.append(("ok" if got == want else "warn", f"trend_direction matches the data ({got}, data says {want})"))
    return out


CSS = """body{font:15px/1.5 -apple-system,Segoe UI,sans-serif;margin:24px;color:#16181d;background:#f6f6f3}
h1{font-size:22px}.case{background:#fff;border:1px solid #ddd;border-radius:10px;padding:16px;margin:16px 0}
.cols{display:grid;grid-template-columns:1fr 1fr;gap:16px}.col h3{margin:4px 0;font-size:14px;color:#555}
.meta{color:#555;font-size:13px}.ok{color:#2f7a3a}.warn{color:#a86b00}.fail{color:#b3261e;font-weight:600}
dt{font-weight:600;margin-top:6px}dd{margin:0}ul{padding-left:18px;margin:6px 0}"""


def retry_note(res):
    """v6-od and later: what the app's own reply check found, and whether the
    reply would have been replaced by a template (fallback) in the app."""
    if "attempts" not in res:
        return ""
    parts = []
    if res.get("first_problems"):
        parts.append("<p class=warn>First reply refused by the app's check, retried: "
                     + html.escape("; ".join(res["first_problems"])) + "</p>")
    if res.get("fallback"):
        parts.append("<p class=fail>Still failing after the retry, so the app would show "
                     "the template instead: " + html.escape("; ".join(res.get("problems") or [])) + "</p>")
    elif res.get("attempts", 1) > 1:
        parts.append("<p class=ok>Second reply passed the app's check.</p>")
    return "".join(parts)


def block(d, keys):
    if not d:
        return "<p class=fail>no reply</p>"
    return "<dl>" + "".join(
        f"<dt>{k}</dt><dd>{html.escape(str(d.get(k)))}</dd>" for k in keys) + "</dl>"


def main():
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    results = read_log(sys.argv[1])
    cases = json.loads(Path(sys.argv[2]).read_text())
    meta = results.get("meta", {})
    platform = meta.get("platform", "unknown")
    prompt = meta.get("prompt", "v3")
    platform = platform if prompt == "v3" else f"{platform}-{prompt}"
    out = ROOT / "scripts/bakeoff/out" / platform
    out.mkdir(parents=True, exist_ok=True)

    rows, cards, totals = [], [], defaultdict(int)
    for kind, key_list, checker in (
        ("game", ["text", "summary", "highlight_metric", "tier_context"], check_game),
        ("player", ["headline", "whats_working", "needs_development", "growth_edge", "trend_direction", "strength_focus"], check_player),
    ):
        for case in cases["games" if kind == "game" else "players"]:
            res = results.get(case["id"], {"error": "not in the log (did the run finish?)"})
            checks = checker(case, res)
            for level, _ in checks:
                totals[level] += 1
            inputs = case.get("stats") or case.get("snapshot")
            cards.append(
                f"<div class=case><h2>{case['id']} · {kind}: {html.escape(case['name'])}</h2>"
                f"<p class=meta>{html.escape(str(case.get('age_band') or 'no age band'))}, "
                f"{html.escape(str(case.get('position') or 'no position'))}, "
                f"{res.get('ms', '?')} ms on the phone<br>{html.escape(json.dumps(inputs))}</p>"
                f"<div class=cols><div class=col><h3>Claude (live today)</h3>{block(case['claude'], key_list)}</div>"
                f"<div class=col><h3>On-device ({platform})</h3>{block(res.get('parsed'), key_list)}"
                + (f"<p class=fail>{html.escape(str(res.get('error')))}</p>" if res.get('error') else "")
                + retry_note(res)
                + "</div></div><ul>"
                + "".join(f"<li class={lvl}>{html.escape(msg)}</li>" for lvl, msg in checks)
                + "</ul></div>")
            rows.append({"id": case["id"], "kind": kind, "name": case["name"],
                         "auto_fails": sum(1 for l, _ in checks if l == "fail"),
                         "auto_warns": sum(1 for l, _ in checks if l == "warn"),
                         "ms": res.get("ms", ""),
                         "attempts": res.get("attempts", 1),
                         "fallback": "y" if res.get("fallback") else "",
                         "tone_1to5": "", "basketball_sense_1to5": "", "would_ship_y_n": "", "notes": ""})

    times = [r["ms"] for r in rows if isinstance(r["ms"], int)]
    retried = sum(1 for r in rows if r["attempts"] and int(r["attempts"]) > 1)
    fell = sum(1 for r in rows if r["fallback"])
    summary = (f"<p>Model: {html.escape(meta.get('status', '?'))}. Checks: {totals['ok']} passed, "
               f"{totals['warn']} warnings, {totals['fail']} failures. "
               + (f"Median time {sorted(times)[len(times)//2]} ms. " if times else "")
               + (f"Retried {retried}, template fallback {fell}." if meta.get("prompt", "v3") not in ("v3", "v4-od", "v5-od") else "")
               + "</p>"
               "<p>Score each case in scores.csv: tone 1 to 5, basketball sense 1 to 5, would you ship it (y/n). "
               "Pass bar: per-game insights you would ship; the player story graded honestly.</p>")
    (out / "review.html").write_text(
        f"<!doctype html><meta charset=utf-8><title>On-device AI test: {platform}</title>"
        f"<style>{CSS}</style><h1>On-device AI test: {platform}</h1>{summary}{''.join(cards)}")
    with open(out / "scores.csv", "w", newline="") as f:
        w = csv.DictWriter(f, fieldnames=list(rows[0].keys()))
        w.writeheader()
        w.writerows(rows)
    print(f"Wrote {out / 'review.html'} and {out / 'scores.csv'}")
    print(f"Checks: {totals['ok']} passed, {totals['warn']} warnings, {totals['fail']} failures")
    print(f"Retried: {retried}. Template fallback: {fell}.")


if __name__ == "__main__":
    main()
