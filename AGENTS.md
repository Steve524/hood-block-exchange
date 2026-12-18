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

## Saving

- `core/store.gd` writes JSON under `user://block_exchange/`, keyed by the active `SaveGame.path` and the host's stable account ID. Market, portfolio, dividend carry, last dividend day, and the latest 50 news items restore together.
- The game has no general mod-data save API. `SaveGame._capture_live()` rebuilds its snapshot, so adding extra game-save fields would lose them. We never modify game files or game-owned save data.
- `main.gd` loads the matching checkpoint from `hood.world.on_ready`, after the game loads its slot. It writes only on `SaveGame.saved`, including manual saves, autosaves and normal quit saves. Trades and ticks stay in memory until the game saves, so reloading also rolls back the ledger with the player's money.
- Autosaves announce before their disk worker finishes. Store reads `SaveGame._snapshot` **read-only** to fingerprint the captured `saved_at`, household and players, and retains two checkpoints. On restart it compares with the actual slot file. An interrupted autosave can therefore use the preceding matching checkpoint. This private property is the one compatibility point to re-check after game updates.
- A missing/deleted household slot starts fresh even if an old sidecar exists. `SaveGame.household_wiped` resets the live market, ledger and news. `SaveGame.enabled == false` (`--no-save`) or no selected slot means no mod writes. Clients do not load or write a portfolio.
- Back up or restore the sidecar folder **with** the game's saves. A missing/mismatched sidecar starts a fresh exchange; it never applies holdings to unrelated money. A game save and its sidecar are separate atomic file replacements, not a cross-file transaction; retain both when moving saves.
- Money boundary: `core/wallet.gd` spends pocket cash first, then the bank, and pays into the bank. Cash is a physical inventory item and `add_money` can drop overflow, whereas bank payouts cannot spill. `cash_available()` therefore means combined spendable funds. Sales count only positive profit as earned; returned principal and refunds do not. All dividends count as earned.
