# Block Exchange: design contract

A phone app for HOOD: a parody stock and crypto market, hood style. Everything is exaggerated and funny. The player puts cash in, watches it grow (safe) or swing (wild), and reacts to headlines.

This file is the contract between modules. If you need to change an interface here, change this file in the same commit and say so in your handoff.

## Feel

- **Stocks.** Three flavors:
  - `dividend`: slow, steady drift up, low volatility, pays a dividend each game day. "Let it ride."
  - `growth`: medium drift, medium volatility.
  - `volatile`: hype stocks. Big volatility, driven by storyline events (CEO caught dating a spy, product recalled, viral TikTok-style moment). You have to manage these.
  - `penny`: tiny price, huge swings, can go to near zero.
- **Crypto.** Trades 24/7, more volatile than stocks.
  - `major_coin`: the "Bitcoin" of the hood. Volatile but trends up long term.
  - `alt_coin`: wilder.
  - `meme_coin`: can 10x in a minute or rug to zero instantly. Dead coins get relaunched later as a new coin.
- **News.** A feed of headlines. Storyline arcs play out over several steps and branch ("CEO caught dating a spy" -> "CEO says she's just a friend" -> either "cleared" or "arrested at the airport").
- **Tone.** Funny, street, PG-13. Parody names only. No real people, no real company or coin names (puns are fine: "Bitcorn", not "Bitcoin"). No slurs. Workshop safe.

## Time

- The market lives on the game clock. A **market day** is one game day (`GameState.day_changed`).
- Inside a day the engine **ticks** on a real-time timer while a world is up: `TICK_SECONDS` (default 4 s). Ticks per day = how many ticks fit in a game day at the current clock speed; the engine just needs `ticks_per_day` passed in (main.gd computes it, falls back to 120).
- Drift and volatility in data are **per market day**. The engine scales them per tick (`drift / ticks_per_day`, `vol / sqrt(ticks_per_day)`).
- Stocks trade every tick too (no market hours, it's the hood). Dividends pay on `day_changed`.

## Files and owners

```
block_exchange/
  mod.json
  main.gd                entry: wires everything, the tick timer, save hooks        (integration)
  core/content.gd        loads + validates data/*.json into plain Dictionaries      (engine)
  core/market.gd         prices, history, per-tick sim, applies event effects       (engine)
  core/events.gd         storyline runner: picks arcs, steps them, emits news       (engine)
  core/portfolio.gd      holdings, cost basis, buy/sell math, fees, dividends       (integration)
  core/wallet.gd         the only file that touches the game's money                (integration)
  core/store.gd          save/load of market + portfolio + news per save slot       (integration)
  ui/app.gd              the phone app: pages, navigation                           (ui)
  ui/chart.gd            price chart Control (sparkline + full chart)               (ui)
  data/stocks.json       stock roster                                               (content A)
  data/stock_events.json storyline arcs for stocks                                  (content A)
  data/crypto.json       crypto roster                                              (content B)
  data/crypto_events.json storyline arcs for crypto                                 (content B)
  data/market_events.json market-wide events (both sides)                           (content B)
tests/run.gd             headless test runner: runs tests/test_*.gd (shared, done)
tests/test_<area>.gd     unit tests per area (engine: market/events/content, integration: portfolio)
project.godot            minimal, only so Godot can run tests/ headless (done)
tools/dev.py             deploy / test / unit / log
```

### Code rules

- Godot 4.7 GDScript, static types where easy, tabs.
- **No `class_name`** in mod scripts (global names can clash with the game or other mods). Use `const Market := preload("core/market.gd")` with **relative** paths, so the same code loads at `res://mods/block_exchange/` in game and `res://block_exchange/` in tests.
- `core/` scripts are pure: `extends RefCounted`, no game classes (`GameState`, `PhoneWindow`, `hood`), no scene tree. That keeps them unit-testable headless. Only `main.gd`, `core/wallet.gd`, `core/store.gd`, and `ui/` touch the game.
- Randomness goes through one `RandomNumberGenerator` the Market owns (seedable for tests).
- All player-facing text goes through `hood.t()` in UI. Data text is English.
- Money is `int` dollars in the game. Prices are `float`. Shares are `float` (fractional shares allowed, so small cash works on pricey coins). Round money to int only at the wallet boundary (floor on payout, ceil on cost).

## Data schema

### Asset (`stocks.json`, `crypto.json`)

Top level: `{"assets": [ ... ]}`.

```json
{
  "symbol": "WNGZ",
  "name": "Wingz N Thingz",
  "kind": "stock",
  "class": "dividend",
  "price": 48.0,
  "drift": 0.004,
  "volatility": 0.015,
  "dividend": 0.002,
  "tagline": "Lemon pepper since '09.",
  "bio": "Two sentences of company lore.",
  "ceo": "Big Tony Marchetti",
  "sector": "food",
  "tags": ["food", "local"]
}
```

- `symbol`: 2-6 uppercase letters, unique across both files.
- `kind`: `stock` or `crypto`. `class`: one of the classes above (matches `kind`).
- `drift`, `volatility`, `dividend` are optional; missing ones come from the class defaults below. `dividend` = fraction of price paid per share per day (only `dividend` class, others 0).
- `ceo` (stocks) or `founder` (crypto): used by `{CEO}` in event text.
- Meme coins only: optional `rug_chance` and `moon_chance` (per day), `relaunch_names` (list of `{"symbol","name"}` used when it relaunches after a rug). A relaunch symbol must not match any asset's own symbol (restores would collide).

Class defaults (per market day; engine owns the final numbers in `core/market.gd`):

| class | drift | volatility | notes |
| --- | --- | --- | --- |
| dividend | +0.2% | 1.5% | dividend 0.14-0.21%/day |
| growth | +0.6% | 4% | |
| volatile | +0.5% | 10% | event magnet; offsets volatility drag for a roughly flat median |
| penny | 0% | 18% | floor at $0.01 |
| major_coin | +0.8% | 7% | |
| alt_coin | +0.5% | 14% | |
| meme_coin | 0% | 30% | rug_chance 4%/day, moon_chance 6%/day |

### Event arc (`*_events.json`)

Top level: `{"arcs": [ ... ]}`.

```json
{
  "id": "ceo_spy_romance",
  "weight": 1.0,
  "targets": {"classes": ["volatile", "growth"]},
  "cooldown_days": 6,
  "min_day": 0,
  "start": "caught",
  "steps": {
    "caught": {
      "headline": "{CEO} of {NAME} spotted on date with suspected foreign spy",
      "body": "Witnesses say they split a 10-piece and a state secret.",
      "effect": {"jump": -0.18, "drift": -0.02, "vol_mult": 2.0, "days": 2},
      "next": [{"after_days": 1, "options": [{"chance": 0.5, "step": "denial"}, {"chance": 0.5, "step": "doubles_down"}]}]
    },
    "denial": {
      "headline": "{CEO}: \"She's just a friend who asks a lot of questions\"",
      "effect": {"jump": 0.05},
      "next": [{"after_days": 1, "options": [{"chance": 0.6, "step": "cleared"}, {"chance": 0.4, "step": "arrested"}]}]
    },
    "cleared": {"headline": "...", "effect": {"jump": 0.25}},
    "arrested": {"headline": "...", "effect": {"jump": -0.45, "vol_mult": 3.0, "days": 3}}
  }
}
```

- `targets` picks the asset when the arc starts. One of:
  - `{"symbols": ["WNGZ"]}`: a specific company's storyline. Only for stocks and non-meme coins: a rugged meme coin relaunches under a new symbol, so target meme coins by `sectors`/`tags` instead.
  - `{"classes": [...]}` and/or `{"kinds": [...]}` and/or `{"sectors": [...]}` / `{"tags": [...]}`: a **template** that can hit any matching asset. Templates are how one script gets many variants.
  - `{"scope": "market", "kinds": ["crypto"]}` (market events only): hits every matching asset at once.
- Placeholders in `headline` and `body`: `{SYMBOL}`, `{NAME}`, `{CEO}` (falls back to founder), `{SECTOR}`. Market-scope arcs use none.
- `effect` (all optional): `jump` = instant fractional move (+0.25 = +25%, -0.9 = -90%), `drift` = extra per-day drift while active, `vol_mult` = volatility multiplier while active, `days` = how long `drift`/`vol_mult` last (default 1). `rug: true` (meme coins) = price to ~0 and the coin dies, relaunching later. `halt_ticks: N` = trading halted for N ticks (buy/sell disabled, price frozen).
- `next`: list of follow-ups. Each fires `after_days` later (fractions OK: 0.25 = a quarter day). `options` chances should sum to 1; a step with no `next` ends the arc.
- `after_days` and `days` are market days.
- Variety rule: a headline can be a list of strings instead of one string; the runner picks one at random. Same for `body`.

## Module interfaces

### `core/content.gd`

```gdscript
static func load_dir(dir: String) -> Dictionary
# -> {"assets": Array[Dictionary], "arcs": Array[Dictionary], "errors": PackedStringArray, "flavor": Dictionary}
# Reads every data/*.json, fills class defaults, validates the schema above.
# Bad entries are skipped and reported in "errors" (never crash the game).
```

### `core/market.gd`

```gdscript
signal news(item: Dictionary)          # {"day": int, "headline": String, "body": String, "symbols": PackedStringArray, "tone": "good"|"bad"|"wild"}
signal asset_changed(symbol: String)    # rug, relaunch, halt start/end

func setup(content: Dictionary, seed: int = 0) -> void
func set_speed(vol_mult: float, event_mult: float) -> void # runtime only; never changes a checkpoint
func tick(ticks_per_day: int) -> void       # advance one tick: events, prices, history
func new_day(day: int) -> void              # day rollover bookkeeping (event timers, rugs, relaunches)
func assets() -> Array[Dictionary]          # live view: {symbol, name, kind, class, price, open, change_pct, halted, dead, ...}
func asset(symbol: String) -> Dictionary
func price(symbol: String) -> float
func history(symbol: String, points: int = 120) -> PackedFloat32Array   # oldest first, one point per tick, capped
func day_history(symbol: String) -> PackedFloat32Array                  # closing price per day, capped at 60
func can_trade(symbol: String) -> bool      # false while halted or dead
func to_save() -> Dictionary                # JSON-safe
func from_save(data: Dictionary) -> bool     # call after setup(); true when matching saved state restored
```

`core/events.gd` is owned by Market (Market creates it and calls it); others don't call it directly. Its `forget_symbol(symbol: String) -> void` detaches a rugged identity from active arcs, preventing old follow-ups from hitting a reused ticker.

Market saves contain only moving state keyed by each asset's original symbol, plus event progress and RNG state. Loading overlays that state onto the current content: added assets start fresh, removed assets/arcs disappear, and updated text/defaults take effect. Relaunched memes retain their current symbol and name. The JSON-safe compressed snapshot keeps prices/RNG exact and chart histories at their public float32 precision. Skipped days simulate one rollover at the destination day; overdue relaunches still use absolute game days.

### `core/portfolio.gd`

```gdscript
func setup(assets: Array) -> void          # content.assets; tells stocks from crypto for fees
func buy(symbol: String, dollars: int, price: float) -> Dictionary    # -> {"ok", "shares", "fee", "error"}
func sell(symbol: String, shares: float, price: float) -> Dictionary  # -> {"ok", "proceeds", "fee", "profit", "error"}
func holdings() -> Array[Dictionary]       # {symbol, shares, cost_basis, avg_price}
func value(market) -> float
func pay_dividends(market) -> int          # dollars owed to the player today
func on_dead(symbol: String) -> void       # rugged coin: holdings go to 0, logged as a loss
func stats() -> Dictionary                 # realized_profit, dividends_earned, best_trade, worst_trade, trades
func to_save() -> Dictionary
func from_save(data: Dictionary) -> void
```

Fees: stocks 0.5%, crypto 1.5%, minimum $1. Keeps flipping from being free money.

### `core/wallet.gd`

The only code that moves game money. Uses `GameState` (`cash_count`, `try_spend`, `bank_balance`, `bank_try_spend`, `bank_add`, `note_earned`). Buys spend pocket cash, then bank. Payouts go to the bank (cash is a physical item and can spill). Host/solo only; see co-op below.

```gdscript
func ready() -> bool      # can take money (host + live local player)
func can_pay() -> bool    # can pay into the bank (host; no player body needed)
func available() -> int
func take(amount: int) -> bool
func give(amount: int, earned_amount: int = -1) -> void   # -1 = all earned (dividends); sales pass floor(max(profit, 0))
```

### `ui/app.gd`

Built through `hood.phone.add_app({...})` with the phone's own `PhoneUI` kit so it looks native. Gets everything through a context object (`ctx`, the `main.gd` node); never touches `GameState` itself.

```gdscript
# ui/app.gd
func build(page: VBoxContainer, ui, ctx) -> void   # ui = the PhoneUI kit add_app's build() hands over

# ctx (main.gd) gives the UI:
signal ticked                                   # after each market tick
signal news_posted(item: Dictionary)
var hood                                        # the hood API (hood.t, hood.ui.toast)
var market                                      # core/market.gd
var portfolio                                   # core/portfolio.gd
func cash_available() -> int
func buy(symbol: String, dollars: int) -> Dictionary     # -> {"ok", "shares", "fee", "error"}; moves money
func sell(symbol: String, shares: float) -> Dictionary   # -> {"ok", "proceeds", "fee", "profit", "error"}; moves money
func day_pnl() -> float                         # portfolio P/L since the day started or the save was loaded (counts today's buys/sells)
func news_feed() -> Array[Dictionary]           # newest first, max 50
func day() -> int
func can_play() -> bool                         # client becomes ready after the host snapshot arrives
func setting(key: String) -> Variant             # local machine preference; see Settings card
signal trade_result(result: Dictionary)         # async client trade completion; includes request_id and op
```

Pages (back button walks up):
1. **Home**: portfolio value, today's P/L, cash available, top movers, latest headline. Tabs: STOCKS, CRYPTO, NEWS, PORTFOLIO.
2. **Market list** (stocks or crypto): symbol, price, day change % in green/red, tiny sparkline. HALTED / RUGGED badges.
3. **Asset page**: name, tagline, chart (ticks today, or days), price, your position with unrealized P/L (value minus fee-inclusive cost), BUY presets ($100, $1k, $10k, MAX) plus a digits-only `$ ANY AMOUNT` box with BUY (Enter buys too; digits only because the phone lets WASD walk), SELL presets (25%, 50%, ALL), recent headlines for it.
4. **News**: the feed, newest first, tap a story to open its asset.
5. **Portfolio**: holdings with P/L, realized profit, dividends earned, best/worst trade.

Refreshes live while open (on each tick) without rebuilding the whole page.

## Co-op

`kind: gameplay` (it changes money). The host runs the market and each player's account-keyed portfolio. Clients receive a compact snapshot (including chart histories), quote deltas each tick and news as posted. Each client's private portfolio, trophies, money and day's P/L are mirrored only to that client. Waiting clients show a sync note.

Client `buy`, `sell`, `open_lev` and `close_lev` return `{"ok": true, "pending": true, "request_id": int}` when sent. The host validates the request and emits the eventual `trade_result(result)` on that client; the result includes `request_id` and `op`. UI must wait for that result before formatting shares, fees or payouts. Host/solo calls remain synchronous. The host resolves account identity and player body from the transport sender, never from request fields.

Co-op uses each player's pocket cash for buys and payouts, including the host (the crew bank is shared). Game payouts spill inventory overflow at that owner's feet. Offline owners' dividends and rug settlements are queued until their body returns; their market risk, liquidations and vig still progress. Solo retains M1's cash-then-bank buys and bank payouts. All portfolios, trophies and pending payouts checkpoint together on the host's game save; an M1 sidecar's single portfolio belongs to the host.

## Saving

Market state, portfolio, and the last 50 news items save with the game's save slot and load with it. A new game starts a fresh market. Exact mechanism: see `core/store.gd` (owner documents it in AGENTS.md).

## Privacy and portability

This repo goes public. No personal paths, usernames, or machine names in committed files. Tools find paths themselves (`tools/dev.py`). Author is `steve524`.

## Milestone 2: mega cook

Four features. Each has one owner. Shared files (`main.gd`, `ui/app.gd`) take small, local edits only: re-read the file right before each edit, never rewrite or reformat it whole.

### Degen mode (leverage and shorts)

Owner: **degen**. Files: `core/portfolio.gd` (leveraged positions), `ui/degen.gd` (its UI block), plus small hooks in `main.gd` and `ui/app.gd`.

- Not available on meme coins (they gap past liquidation: free money). On other assets' pages, a `DEGEN MODE` toggle reveals: `LONG 2x / 5x / 10x`, `SHORT 2x / 5x / 10x`, and a margin amount (same presets as BUY: $100, $1K, $10K; no MAX; or any whole-dollar amount typed in the same digits-only box).
- A leveraged position: margin `M` (dollars taken from the wallet), leverage `L`, side `+1` long / `-1` short, entry price `P0`. Value = `M * (1 + L * side * (P / P0 - 1))`, floored at 0.
- **Liquidation**: when value <= 10% of `M`, the position closes at 0. Toast with a flavor line from `data/flavor.json` (`liquidation`). Checked every tick.
- Fees: opening fee = the asset's normal fee rate on the notional (`M * L`), taken from the margin. A daily "vig" of 0.5% of notional is charged at day rollover by shrinking `M`. Closing pays out value minus the normal fee on notional (floor 0).
- Rug on the underlying: longs go to 0, shorts pay out as if price went to 0 (capped at `M * (1 + L)`).
- Halted asset: can't open or close; liquidation waits for the halt to end.
- Portfolio interface additions:
  ```gdscript
  func open_lev(symbol: String, margin: int, lev: int, side: int, price: float) -> Dictionary  # {"ok","id","fee","error"}; "stacked": true when added to an existing position
  func close_lev(id: String, price: float) -> Dictionary    # {"ok","payout","fee","profit","error"}
  func lev_positions() -> Array[Dictionary]                 # {id, symbol, margin, cost_basis, lev, side, entry, opened_day}
  func lev_value(id: String, price: float) -> float
  func liquidations(market) -> Array[Dictionary]            # closes at zero; returns notifications: {id, symbol, loss}
  func charge_vig() -> int                                  # day rollover; returns dollars of vig taken
  ```
  Leveraged positions count in `value(market)` and `stats()` and save with the portfolio.
  **Stacking**: opening on an asset, side and leverage that already has a position adds to it instead of creating a new one. Margins (after the opening fee) and cost bases add; the existing `id` and `opened_day` stay. Entry becomes `total_margin / (old_margin / old_entry + added_margin / price)`, so the stacked value equals the two positions' sum at every price. A different leverage or side stays a separate position. Each stacked open counts as a trade.
  `cost_basis` is the original wallet deposit; `margin` is collateral after the opening fee and daily vig. Opening fees use deposit times leverage. Thereafter the value formula, liquidation threshold, closing notional and vig use current `margin`; notional is current margin times leverage. Profit is net payout minus original cost basis. `charge_vig()` shrinks float collateral exactly and returns the total rounded up to whole dollars for reporting only. At price zero `close_lev()` settles rugs: long zero, short gross capped at current margin times (1 + leverage), with the normal closing fee deducted. ctx gates opening/closing during halts; `liquidations()` skips halted and dead assets (rugs settle separately).
  The caller sets `portfolio.current_day` before opening or day rollover; saves store it as `lev_day` and each position retains `opened_day`. Version 2 portfolio saves add `leverage` and `next_lev_id`; absent leverage fields in M1 saves restore an empty leverage ledger. `stats()` includes leverage opens/closes in trades and realized results, plus `leveraged_positions` for the active count.
- ctx additions: `open_lev(symbol, margin, lev, side) -> Dictionary`, `close_lev(id) -> Dictionary`.
  Successful opens, closes and liquidation notifications call ctx `_achievement_event("open_lev"|"close_lev"|"liquidated", data)`; open data includes symbol/lev/side/original margin, close data includes symbol/side/original margin/profit/payout, and liquidation data includes symbol/loss. Margin deposits and payouts count as day P/L flows; fees and vig remain losses.

### Street tips (insider texts, some fake)

Owner: **street**. Files: `core/events.gd`, `core/content.gd`, `core/market.gd`.

- An arc may carry a `tip` that posts *before* the arc starts:
  ```json
  "tip": {"from": ["Cousin Dre", "Unc"], "text": ["Yo stay away from {SYMBOL} this week. Trust me."],
          "lead_days": 0.25, "accuracy": 0.7}
  ```
  When the runner picks an arc that has a tip, it posts the tip first as a news item with `"tone": "tip"` and `"from": <picked sender>`, then starts the arc `lead_days` later. With chance `1 - accuracy` the arc never happens (a fake tip); optionally post a follow-up from `flavor.json` `tip_busted` lines.
  `from` is optional; missing means pick from `flavor.json` `tip_senders`.
- Tip text hints at the *first* step's direction (bad news or good news coming). Placeholders work as in headlines.
- Rumor-only arcs: an arc whose steps all have no `effect` is allowed (pure noise, good for fake hype).

### Achievements and stats

Owner: **street**. Files: `core/achievements.gd` (pure, new), `ui/app.gd` (a small TROPHIES section on Portfolio), small hook in `main.gd`.

Fixed rule ids the code knows; titles and descriptions come from `data/flavor.json` `achievements` (`{"id","title","desc"}`):
`first_buy`, `first_profit`, `diamond_hands` (held a position through a -50% drawdown and closed it green), `paper_hands` (sold at a loss less than an hour of game time after buying), `rug_victim`, `rug_dodger` (sold a meme coin within one game day before it rugged), `moon_rider` (closed a position at 10x+ its cost), `dividend_king` ($10,000 dividends lifetime), `degen` (opened a 10x position), `liquidated`, `short_king` (closed a short at 2x+ profit), `whale` (portfolio value over $1,000,000), `tip_follower` (bought within a quarter day after a tip that turned out real), `bag_holder` (holding a position at -90%).
Unlocking posts a toast. Saved with the portfolio checkpoint.

### Co-op

Owner: **coop**. Files: `net.gd` (new, mod root: may use `hood.net`), plus `main.gd` edits for client mode.

- Host is the authority: it runs the market and every portfolio. Prices and news reach clients through `hood.net` (read `modding/api/net.gd` in the game source).
- Each player has their own portfolio, keyed by their account id, saved in the host's sidecar.
- Clients send trade requests to the host. The host validates and moves that player's money. Pick the money source after reading the game's code: personal pocket cash is likely right for co-op (the bank is shared by the crew), but explain the choice.
- Client UI is the same app. `can_play()` becomes true for clients once synced. ctx results for client trades arrive async: `buy`/`sell` return `{"ok": true, "pending": true}` and the result lands later through a `trade_result(result)` signal on ctx that the UI shows.
- Solo behavior must stay exactly as Milestone 1.

### Content (two writers)

- **stocks writer**: `data/stock_events.json` (add `tip` to ~12 existing arcs, add ~8 new arcs incl. 3 crossover arcs that name two companies, and 4 rumor-only fake hype arcs), `data/flavor.json` keys `achievements` and `tip_senders`.
- **crypto writer**: `data/crypto_events.json` and `data/market_events.json` (add `tip` to ~12 arcs, add ~8 new arcs), `data/flavor.json` keys `liquidation` (20+ lines), `tip_busted` (10+ lines). Write your keys into `data/flavor.json` with a small merge, never overwrite the other writer's keys.
- `flavor.json` is not an arc or asset file: `content.gd` must ignore it in `load_dir` and expose it as `content.flavor` (owner: street).


### Street integration details

- News gets a unique `seq` from main; restored feed rows receive fresh ids. Tips use `tone: "tip"`, `from`, `tip_id`, and `tip_status: "pending"|"real"|"fake"`. A real tip resolution also carries `tip_actionable` (the arc contains at least one nonempty effect); rumor-only tips do not count toward `tip_follower`.
- `core/achievements.gd`: `setup(flavor)`, `observe(kind, data, portfolio, market, time_days) -> Array[String]` of newly unlocked ids, `entries() -> Array[Dictionary]` (`id/title/desc/unlocked`), `to_save()` and `from_save(data)`. Times use the game day plus `GameState.time_of_day`. State saves under each portfolio checkpoint's `achievements` key.
- Main routes successful `buy`, `sell`, `open_lev`, `close_lev`, `liquidated`, `rug` (before removing holdings), `tip`, `tick`, and `day` events through `_achievement_event(kind, data)` using the currently selected player's ledger. Sell data includes `symbol`, `profit`, `proceeds`; close_lev includes `side`, `cost_basis` (original margin) and `profit`; open_lev includes `lev`.
- Drawdowns compare position value with fee-inclusive basis; diamond hands requires a full close with positive combined realized profit. Paper hands uses the latest buy time. Moon rider requires a full close with net proceeds at least 10 times the sold basis; short king requires profit at least twice original margin. Rug dodger needs a full exit (a partial sale does not count) within the preceding day.

Trust note: on LAN (ENet) the game itself trusts a joining player's self-declared account id, so a guest could claim an offline guest's id. The mod follows the game's trust model and only blocks claiming the host's id. Steam ids are authenticated by Steam.

## Milestone 3: ship-ready

Goal: a public GitHub repo and a Workshop item a stranger can install and enjoy. Same shared-file rule as M2.

### Settings card (owner: **settings**)

`main.gd` gains `_mod_settings(box: VBoxContainer, hood)` (the game's MODS window calls it). Settings persist in `user://block_exchange/options.cfg` (ConfigFile, per machine, not per save). Each setting applies live, no restart:

| key | default | what |
| --- | --- | --- |
| `news_toasts` | true | toast big news about assets you hold |
| `tip_toasts` | true | toast street tips when they arrive |
| `trophy_toasts` | true | toast trophy unlocks |
| `degen_mode` | true | show the DEGEN block at all (off = no leverage UI; existing positions still show and can close) |
| `market_speed` | "normal" | "chill" (x0.6 volatility, x0.6 storyline rate), "normal", "wild" (x1.5 / x1.5). Host's setting rules in co-op. |

`ctx.setting(key) -> Variant` exposes them to the UI. The engine takes speed through a new `market.set_speed(vol_mult: float, event_mult: float)` (not saved in the market; reapplied on load).

### Repo and release plumbing (owner: **release**)

- `mod.json`: `version` "1.0.0", `tags` from the game's `HoodWorkshop.CONTENT_TAGS` only (`"UI"` and `"Quality of Life"` fit; gameplay/client tags are added by the game itself), final description.
- `.github/workflows/tests.yml`: download Godot 4.7.2 (pinned, Linux headless) and run the unit suite on push/PR. Same failure rule as `dev.py unit` (any SCRIPT ERROR fails).
- `tools/strings.py`: extract every literal passed to `hood.t(...)` / `_t(...)` / `app._t(...)` plus all data text (headlines, bodies, tips, flavor) into `lang/template.json` (`{"English": ""}`) for translators. `lang/README.md` explains how to contribute a locale (`lang/<locale>.json`). Check how the game loads `lang/` (`hood_api.gd` `load_translations`) so `template.json` is never picked up as a locale, or name it so it isn't.
- `tools/privacy_check.py`: fails if tracked files contain a Windows user path, a drive-letter Steam path, an email, or a non-public handle. Run it in CI.
- `CHANGELOG.md` with 1.0.0.

### Workshop and README art (owner: **art**)

- `block_exchange/preview.png`: Workshop picture, under 1 MB, square-ish (the game's other mods use 512â€“1024 px). Built from real in-game screenshots of the app plus a bold "BLOCK EXCHANGE" title in a hood/street look. Generated by a committed script `tools/make_art.py` (PIL) from screenshots in `docs/`, so it's reproducible.
- `docs/banner.png` (README header), and clean screenshots `docs/home.png`, `docs/market.png`, `docs/asset.png`, `docs/degen.png`, `docs/news.png`, `docs/portfolio.png`. Taken in a no-save solo world. **No player names, Steam names, or HUD name tags in any image.**
- `docs/balance.md`: a short report from a headless sim of a few player strategies over 30 game days on the real data (hold dividend, buy-and-hold index of all stocks, chase every tip, 10x degen on growth stocks). Flag anything that's free money.

### Words (two writers)

- **readme writer**: `README.md` (pitch, features, install by Workshop and by hand, settings table, co-op notes incl. money rules and LAN trust, FAQ, credits, license, "fan-made, not affiliated"), `docs/workshop.txt` (Steam BBCode description, under 8000 chars), `CHANGELOG.md` body text.
- **polish writer**: proofread every data file for typos, repeated phrasing, headline length, and tone; add 1â€“2 more headline variants to the 20 most frequently fired arcs; never change effects, chances, or structure (text only).

## Milestone 4: the phone rings, the corn grows

Replaces the first draft on this branch (`phone_calls.json`, phone code inside `events.gd`, the floating depot sign, flat-dollar rigs). None of that shipped: delete it, no migration.

**The loop.** The phone rings. A business owner is having the worst day of their life. You pick one of two bad ideas. A short 3D cutscene shows what you did, and the stock moves. Between calls you buy Bitcorn miners at a real shop. They pay in BCRST, so a call about BitCrust hits your farm too.

The 20 scripts are final copy: [docs/m4/calls.json](docs/m4/calls.json). `real` says which 2026 event a call parodies; it never appears in game. `stage` is direction for whoever builds the shots; it never appears in game.

### Calls (owner: **switchboard**)

Files: `core/calls.gd` (pure, new), `data/calls.json`, `ui/call.gd` (new), hooks in `main.gd`, `net.gd`, `ui/app.gd`.

- Calls are their own small system, not event arcs. `events.gd` and `market.gd` go back to `main`'s version, plus only what a call needs to apply an effect and post news.
- One call at a time. The first comes 0.15 to 0.3 market days into a session's play; then one every 0.6 to 1.0 days. No repeat until all available calls have been heard. Skip calls whose asset is dead or halted. `sector` targets resolve to the live asset in that sector when the call is picked.
- **Ringing:** 25 s, the game's own `phone_ring` sound, and a screen that matches the game's incoming-call page. It says **UNKNOWN NUMBER**: the caller and company stay hidden until you answer, so nobody can buy first. HANG UP or no answer runs `ignored`.
- Never ring over the game's own calls (`QuestLog.ringing_call()`, `PhoneWindow._ring_left`), a blocking window, another mod's window, or while the player is dead, driving or in a fight. Wait and try again.
- **Answered:** caller name and place, a live 3D caller portrait, `opener` typed out, then two full-width choice buttons with the whole label visible (wrap, never cut with "..."). The page is modal: no trading from it. 45 s without choosing counts as `ignored`.
- **Outcome:** 80% `main`, 20% `twist`, rolled by the host with the market's RNG when you choose. Order: `reply` line, cutscene, then the effect and headline land together. If the cutscene is skipped or fails, the outcome still lands exactly once.
- **Later:** after an answered call, `later.after_days` on, `up` or `down` fires at 50/50. `ignored` has no later.
- A call in progress and a scheduled `later` save with the market. A save made while ringing or choosing restores as no call, not a lost effect. A save made after choosing restores with the outcome landed.
- Setting `calls` (default true, "Phone calls"): off means no ringing at all.
- **Co-op:** the host picks the call and it rings for everyone. First to answer owns it; it stops ringing for the rest. The owner sees the choices and the cutscene; everyone gets the headline and the price. New ops `call_answer [call_token]`, `call_choose [call_token, 0|1]`, `call_hangup [call_token]` (hangs up only for that player) go through the existing validated request path. Owner leaves: `ignored`.

```gdscript
# core/calls.gd
signal rang(call: Dictionary)            # {"token": int, "id": String}
signal ended(token: int)
func setup(calls: Array, market, rng) -> void
func tick(delta_days: float, may_ring: bool) -> void
func answer(token: int, account: String) -> Dictionary        # {"ok", "id", "symbol", "error"}
func choose(token: int, account: String, index: int) -> Dictionary  # {"ok", "outcome": "main"|"twist", "error"}
func land(token: int) -> void                                  # applies effect + news once; safe to repeat
func ignore(token: int) -> void
func to_save() -> Dictionary
func from_save(data: Dictionary) -> void
```

### Cutscenes (owner: **projector**, then **directors**)

Files: `ui/cutscene.gd` (player, new), `ui/stage.gd` (builds sets, actors and props, new), `data/cutscenes.json`.

- Real staged 3D, not text. A fullscreen window with letterbox bars holding a low-resolution `SubViewport` with its own world, scaled up with a nearest filter so it matches the game's PSX look. Actors are the game's character models, props are the game's GLBs plus simple meshes built in code. Read `estate_cinematic_window.gd` and `contact_portrait.gd` first: they solve HUD hiding, camera handover, idle poses and lighting.
- Each scene is the call's two `shots` (about 3 s each) and then a shared **tape** shot (2 s): the ticker, a chart line drawn up or down and the % move, in green or red. So a scene is about 8 s. ESC or RMB skips.
- 40 scenes: 20 calls x 2 choices. A `twist` plays the same two shots, then a record-scratch cut to the tape going the other way with the twist headline.
- A cutscene never moves the player, pauses the world or changes world state. Being hit, dying, or the session ending closes it and gives the camera and HUD back.
- Reference game assets by `res://` path. Never copy a game asset into this repo. A missing asset is skipped, never an error on screen.

```json
{"scenes": {"ceo_boomerang/0": {"shots": [{
  "set": "boardroom", "seconds": 3.0, "caption": "...", "light": "day|night|neon|fire",
  "actors": [{"id": "lex", "look": "caller|cop|suit|vest|mask|chef|crowd|...", "at": [0,0,0], "yaw": 180, "pose": "idle|talk|walk|run|sit|cheer|point|dance", "carry": "res://optional/prop.glb"}],
  "props": [{"id": "tv", "kind": "monitor|ticker|chart|headline|table|box", "at": [0,1,0], "yaw": 0, "scale": 1.0, "text": "optional", "symbol": "optional", "pct": 0.0, "value": 0.0}],
  "moves": [{"id": "lex", "what": "move|spin|shake|drop|grow|hide|show|spray", "from": 0.2, "to": 0.8, "value": [0,0,2]}],
  "camera": {"from": [2,1.6,4], "to": [1,1.5,2.5], "look": [0,1.2,0], "fov": 45, "shake": 0.0},
  "sfx": [{"at": 0.5, "id": "phone_ring"}]
}]}}}
```

```gdscript
# ui/cutscene.gd
signal finished(token: int)     # exactly once: played, skipped or failed
func play(token: int, scene_id: String, tape: Dictionary) -> void   # tape: {symbol, name, pct, headline, twist}
func portrait(call_id: String) -> Control                           # live talking bust for the call page
func skip() -> void                                                  # closes the reel and emits finished once
func end_session() -> void                                           # closes it when the world/session ends
```

`stage.gd` builds one private `World3D` per shot. `look` names a game character
model, `carry` mounts a game prop through `CharacterVisual.set_carry_prop`, and
`pose` uses only the public locomotion/body-loop methods. `ticker` and `chart`
props receive the tape percentage in percent points and animate from zero to the
final value during the shared tape shot. Unknown models, props, and scene IDs
are skipped safely. `portrait` returns a live `SubViewportContainer` bust that
keeps its own world, nearest filtering, lighting, and a small talking sway.

### Bitcorn Depot and the farm (owner: **depot**)

Files: `core/farm.gd` (rewrite), `world/depot.gd` (new), farm page in `ui/app.gd`, hooks in `main.gd`, `net.gd`.

- **A real shop on the map**, inside a building the city already has: the vacant `storage_unit` near (-25.7, 0.1, 23.7), about 5.3 x 13.5 m inside. The map has no open lot big enough for a new building. Miners in a storage unit: a proper lit BITCORN DEPOT sign on the outside built as solid geometry, the door open, warm light, a counter and a person: **Kernel Kev**. Players must be able to spot it from the street, and it needs a map marker. Leave the building's own walls and doors as they are.
- **Buying happens in the shop.** The rigs stand on display with price tags. Look at one, `E  Buy Toaster Rig  $250`, and it is yours. Use the game's `Interactable` as is; no input polling. The phone's farm page shows, collects and repairs, but does not sell.
- **You can see your farm.** Behind the counter is a cage with 12 slots. Your rigs stand in it with blinking lights and fans. Broken ones smoke. In co-op each player sees their own rigs.
- **Rigs pay in BCRST.** Mined coin fills a silo; collect it at the silo or on the phone. It joins your portfolio with a cost basis equal to its value at that moment. The silo holds 3 days of output, then mining stops, so come back.

| id | name | price | value per day at a $39,850 coin | GH/s |
| --- | --- | --- | --- | --- |
| toaster | Toaster Rig | $250 | $18 | 12 |
| cart | Shopping Cart Rig | $1,200 | $92 | 64 |
| arcade | Arcade Cabinet Rig | $4,000 | $322 | 230 |
| fridge | Quantum Fridge | $12,000 | $1,012 | 760 |
| hottub | Liquid Cooled Hot Tub | $35,000 | $3,105 | 2,400 |
| silo | The Corn Silo | $90,000 | $8,395 | 6,600 |

- **One dial, whole farm:** CHILL (x0.6, never breaks), NORMAL (x1, 2% a day per rig), COOKING (x1.7, 12% a day per rig). A broken rig mines nothing until repaired for 15% of its price. Coin yield is fixed per rig, so the dollar value moves with the market.
- State saves per account under the existing `farm` key. Co-op ops `rig_buy [tier]`, `farm_collect []`, `farm_repair [slot]`, `farm_mode [0|1|2]`, checked on the host; `rig_buy` also checks the player is near the shop.
- No infinite money: extend `tools/balance_sim.gd` with a farm run and put the payback table in `docs/balance.md`. Target payback at NORMAL: 11 to 18 days.

### Done means

- `python tools/dev.py unit`, `tools/strings.py --check` and `tools/privacy_check.py` pass.
- Every one of the 40 scenes was played in the real game and looked at, one contact sheet per call in `docs/verification/`.
- One unbroken recording in the real game: ring, answer, choose, cutscene, chart moves. Another: walk to the depot, buy a rig, see it in the cage, collect corn.
- A two-player run: a client answers a call, and a client buys a rig.

