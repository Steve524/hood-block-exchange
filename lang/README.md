# Translations

Run `python tools/strings.py` from the repo root to regenerate `template.json`.
It extracts literal translation calls (including settings' `api.t` alias), the phone's translating label/button
helpers, and player-facing data (including asset names, people, event variants,
street tips, flavor lines, and achievements). Output is sorted and deduplicated.
Dynamic strings assembled by code need a manual review when changing the UI.

Copy `lang/template.json` to **`block_exchange/lang/<locale>.json`** and translate
the empty values. Keep each English key exactly as written. For example, use
`es.json`, `pt_BR.json`, or `zh_CN.json`. The game's accepted filename pattern
is `^[a-z]{2,3}(_[A-Za-z]{2,4})?$`. The selected region falls back to its language.

- Preserve placeholders such as `{SYMBOL}`, `{NAME}`, `{CEO}`, `{SECTOR}`,
  `%s`, `%d`, and `%.2f`, in their original order where order matters.
- Keep line breaks (`\n`) and check labels on the phone's narrow screen.
- Empty values are skipped, leaving the English text. Keys beginning with `_`
  are notes and are ignored. Each locale must stay under 1 MB and 20,000 entries.
- Submit the locale file with your contribution. Do not include private details.

The template stays in this repo-root folder, outside the shipped
`block_exchange/` mod. The game only scans the mod's own `lang/` folder, so it
never attempts to load the template as a language. Do not deploy the template.
