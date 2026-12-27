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
2. Test in the game with the `hood` MCP tools (HoodBridge) when you have them: `start_game` with the absolute path to `block_exchange/`, `restart_game` after edits, `stop_game` when done. `coop: true` adds a second player. One agent drives the game at a time; tell a subagent who tests to use these tools, and the others to leave the game closed.
   Without the MCP: `python tools/dev.py test --shots 4` boots a no-save solo world off screen and screenshots it. It waits for a lock if another run has the game.
3. Look at screenshots. A clean log alone doesn't prove the UI works.

## Release

- Run `python tools/privacy_check.py` before release. It scans tracked file contents for user-profile paths, drive-letter Steam paths, and emails. Put private handles or other forbidden literals in the optional, git-ignored `.privacy-denylist` (one per line; case-insensitive; `#` comments allowed). Never commit that file. New files enter the scan after the maintainer stages them.
- After the first Workshop publish, the game writes `workshop_id` into the *deployed* `mod.json` only. Copy it into `block_exchange/mod.json` and commit it, or the next publish creates a second item. (`dev.py deploy` also keeps a deployed `workshop_id` if the repo's manifest lacks one.)
- Run `python tools/strings.py` after text changes (CI runs `--check`); commit the sorted `lang/template.json`. See `lang/README.md` for locale contributions; the template stays outside the shipped mod.
- `.github/workflows/tests.yml` runs on pushes and PRs with Ubuntu and the pinned official Godot 4.7.2 Linux x86_64 build. It runs the privacy check and `python tools/dev.py unit`; non-zero exits and script/parse/compile errors fail the job.
- Local equivalents (Python 3.10+): `python tools/privacy_check.py`, `python tools/strings.py`, then `python tools/dev.py unit` with `GODOT` set to the Godot executable. The workflow's download block also runs in Bash locally; replace `$RUNNER_TEMP` with a temporary directory and set `GODOT` to the extracted binary rather than writing `$GITHUB_ENV`.

## Rules

- `core/` stays pure (no game classes): see DESIGN.md code rules.
- Prefer the `hood` API and public game methods over `patches`. Patches break on game updates.
- No personal paths, names, or machine details in committed files. This repo goes public.
- Workshop publishing is public. The maintainer does it from the in-game MODS window. Ask before publishing or updating.
- Follow the HOOD community modding policy: credit others, no paywalled content, no "official" claims.
- When the game updates: re-extract the scripts, re-check the files above, bump `game_version` in `mod.json`.

## Saving

- `core/store.gd` writes JSON under `user://block_exchange/`, keyed by the active `SaveGame.path` and the host's stable account ID. Market, per-account portfolios (including trophies and deferred payouts), dividend carry, last dividend day, and the latest 50 news items restore together. M1's single `portfolio` migrates to the host only; M2 uses `portfolios[account_id]`.
- The game has no general mod-data save API. `SaveGame._capture_live()` rebuilds its snapshot, so adding extra game-save fields would lose them. We never modify game files or game-owned save data.
- `main.gd` loads the matching checkpoint from `hood.world.on_ready`, after the game loads its slot. It writes only on `SaveGame.saved`, including manual saves, autosaves and normal quit saves. Trades and ticks stay in memory until the game saves, so reloading also rolls back the ledger with the player's money.
- Autosaves announce before their disk worker finishes. Store reads `SaveGame._snapshot` **read-only** to fingerprint the captured `saved_at`, household and players, and retains two checkpoints. On restart it compares with the actual slot file. An interrupted autosave can therefore use the preceding matching checkpoint. This private property is the one compatibility point to re-check after game updates.
- A missing/deleted household slot starts fresh even if an old sidecar exists. `SaveGame.household_wiped` resets the live market, ledger and news. `SaveGame.enabled == false` (`--no-save`) or no selected slot means no mod writes. Clients do not load or write a portfolio.
- Back up or restore the sidecar folder **with** the game's saves. A missing/mismatched sidecar starts a fresh exchange; it never applies holdings to unrelated money. A game save and its sidecar are separate atomic file replacements, not a cross-file transaction; retain both when moving saves.
- Money boundary: `core/wallet.gd` keeps M1 solo behavior (pocket cash first, then bank; payouts to bank). In a hosted co-op session **every player, including the host, uses only their personal pocket cash**: the bank belongs to the whole crew and must not fund private portfolios. Host-side `try_spend(amount, player)` and `add_money(amount, player, false)` target the authenticated sender's body. `add_money` drops overflow physically at that player's feet, matching ordinary game pay; a full pocket does not silently lose the payout. Payouts for an absent body wait in that account's sidecar ledger until they return. `cash_available()` means cash plus bank solo, personal cash in co-op. Sales count only positive profit as earned; returned principal and refunds do not. All dividends count as earned. The game's own `note_earned` counts household earnings for all connected players.
- Co-op authority: `net.gd` uses `hood.net` reliable messages, checks the transport sender and validates bounded request arguments. Each peer gets four trades per second and one sync request per two seconds; duplicate request IDs cannot execute twice. Host snapshots include compact float32 chart histories; tick deltas carry only quotes/status changes, while news retains tip metadata. Private ledgers and balances go only to their owner. Clients never simulate the market or load/write sidecars.
