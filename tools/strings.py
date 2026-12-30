"""Regenerate the translator template: python tools/strings.py (no dependencies)."""
import ast
import json, sys
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parent.parent
MOD = ROOT / "block_exchange"
OUTPUT = ROOT / "lang" / "template.json"
# Tokenize comments as well as strings so commented calls never become entries.
TOKENS = re.compile(
    r'''(?P<comment>\#[^\n]*)|(?P<string>r?(?:"""[\s\S]*?"""|'''
    + r"'''[\s\S]*?'''"
    + r'''|"(?:\\[\s\S]|[^"\\])*"|'(?:\\[\s\S]|[^'\\])*'))'''
    + r"|(?P<word>[A-Za-z_]\w*)|(?P<other>[^\s])"
)
TEXT_FIELDS = {
    "headline", "body", "text", "from", "title", "desc",
    "name", "tagline", "bio", "ceo", "founder", "caller", "place", "opener", "label", "reply", "caption",
}
# These UI helpers translate their first argument before displaying it.
HELPERS = {"_t", "_label", "_line", "_button"}


def script_strings(source):
    tokens = [(m.lastgroup, m.group()) for m in TOKENS.finditer(source)
              if m.lastgroup != "comment"]
    for i, (kind, value) in enumerate(tokens):
        if kind != "word" or i + 1 >= len(tokens) or tokens[i + 1][1] != "(":
            continue
        # The settings callback receives the same hood object as `api`.
        hood_call = value == "t" and i >= 2 and tokens[i - 2][1] in {"hood", "api"} and tokens[i - 1][1] == "."
        if value not in HELPERS and not hood_call:
            continue
        depth = 0
        for arg_kind, arg in tokens[i + 2:]:
            if depth == 0 and arg in {",", ")"}:
                break
            if arg_kind == "string" and depth == 0:
                text = ast.literal_eval(arg)
                if text:
                    yield text
            elif arg in {"(", "[", "{"}:
                depth += 1
            elif arg in {")", "]", "}"}:
                depth -= 1


def data_strings(value, selected=False, flavor=False):
    if isinstance(value, dict):
        for key, item in value.items():
            if key == "id" or key.startswith("_"):
                continue
            yield from data_strings(item, selected or key in TEXT_FIELDS, flavor)
    elif isinstance(value, list):
        for item in value:
            yield from data_strings(item, selected, flavor)
    elif isinstance(value, str) and value and (selected or flavor):
        yield value


# Built at run time (app.gd upper-cases the asset class), so the scan can't see them.
EXTRA = ["DIVIDEND", "GROWTH", "VOLATILE", "PENNY", "MAJOR COIN", "ALT COIN", "MEME COIN"]


def main():
    strings = set(EXTRA)
    for path in sorted(MOD.rglob("*.gd")):
        strings.update(script_strings(path.read_text(encoding="utf-8")))
    for path in sorted((MOD / "data").glob("*.json")):
        strings.update(data_strings(json.loads(path.read_text(encoding="utf-8")),
                                    flavor=path.name == "flavor.json"))
    text = json.dumps(dict.fromkeys(sorted(strings), ""), ensure_ascii=False, indent=2) + "\n"
    if "--check" in sys.argv:
        current = OUTPUT.read_text(encoding="utf-8") if OUTPUT.exists() else ""
        if current.replace("\r\n", "\n") != text:
            sys.exit("lang/template.json is stale: run python tools/strings.py and commit it")
        print(f"lang/template.json is up to date ({len(strings)} strings)")
        return
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    OUTPUT.write_text(text, encoding="utf-8", newline="\n")
    print(f"Wrote {len(strings)} strings to {OUTPUT.relative_to(ROOT).as_posix()}")


if __name__ == "__main__":
    main()
