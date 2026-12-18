# Block Exchange (HOOD mod)

A gameplay mod for HOOD (Steam app 5165390, Godot 4.7, by AOZ): a parody stock and crypto market in the in-game phone. Read [DESIGN.md](DESIGN.md) first. It is the contract between modules (schema, interfaces, owners).

## Layout

- `block_exchange/`: the mod (the folder that ships). `mod.json`, `main.gd`, `core/`, `ui/`, `data/`.
- `tests/`: headless unit tests for `core/` (`python tools/dev.py unit`).
- `tools/dev.py`: `deploy`, `test`, `unit`, `log`. Finds the game and user data itself.
- Never rename the mod `id`. Players' approval and install folder are keyed to it.

## The game's code is the spec

The game ships its scripts inside `HOOD.pck`. Extract them to a git-ignored `reference/` folder with any Godot PCK tool, and read them before guessing. Never commit or publish them. Start with:

- `modding/hood_api.gd`, `modding/api/phone.gd`, `modding/api/net.gd`, `modding/api/ui.gd`: the `hood` API.
- `ui/phone_window.gd`: the phone and its look.
- `autoload/game_state.gd`: money, bank, the day clock.
- `autoload/save_game.gd`: saving.
- `autoload/mod_loader.gd`, `core/hood_mods.gd`: loading, the manifest schema, consent.

## Checks

1. `python tools/dev.py unit` (needs `GODOT` set to a Godot 4.7 executable). Must pass.
2. `python tools/dev.py test --shots 4`: boots a no-save solo world off screen and screenshots it. Only one game runs at a time; the tool waits for a lock.
3. Look at screenshots. A clean log alone doesn't prove the UI works.

## Rules

- `core/` stays pure (no game classes): see DESIGN.md code rules.
- Prefer the `hood` API and public game methods over `patches`. Patches break on game updates.
- No personal paths, names, or machine details in committed files. This repo goes public.
- Workshop publishing is public. The maintainer does it from the in-game MODS window. Ask before publishing or updating.
- Follow the HOOD community modding policy: credit others, no paywalled content, no "official" claims.
- When the game updates: re-extract the scripts, re-check the files above, bump `game_version` in `mod.json`.
