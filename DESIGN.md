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
| dividend | +0.3% | 1.5% | dividend 0.15-0.3%/day |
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
# -> {"assets": Array[Dictionary], "arcs": Array[Dictionary], "errors": PackedStringArray}
# Reads every data/*.json, fills class defaults, validates the schema above.
# Bad entries are skipped and reported in "errors" (never crash the game).
```

### `core/market.gd`

```gdscript
signal news(item: Dictionary)          # {"day": int, "headline": String, "body": String, "symbols": PackedStringArray, "tone": "good"|"bad"|"wild"}
signal asset_changed(symbol: String)    # rug, relaunch, halt start/end

func setup(content: Dictionary, seed: int = 0) -> void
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
func can_play() -> bool                         # false on a co-op client (show the "host only for now" note)
```

Pages (back button walks up):
1. **Home**: portfolio value, today's P/L, cash available, top movers, latest headline. Tabs: STOCKS, CRYPTO, NEWS, PORTFOLIO.
2. **Market list** (stocks or crypto): symbol, price, day change % in green/red, tiny sparkline. HALTED / RUGGED badges.
3. **Asset page**: name, tagline, chart (ticks today, or days), price, your position, BUY presets ($100, $1k, $10k, MAX) and SELL presets (25%, 50%, ALL), recent headlines for it.
4. **News**: the feed, newest first, tap a story to open its asset.
5. **Portfolio**: holdings with P/L, realized profit, dividends earned, best/worst trade.

Refreshes live while open (on each tick) without rebuilding the whole page.

## Co-op

`kind: gameplay` (it changes money). Milestone 1 targets **solo and host**. Each player has their own portfolio. Market prices are the host's. Client support (prices synced through `hood.net`, trades sent to the host) is a later milestone; until then a client sees a clear "host only for now" note.

## Saving

Market state, portfolio, and the last 50 news items save with the game's save slot and load with it. A new game starts a fresh market. Exact mechanism: see `core/store.gd` (owner documents it in AGENTS.md).

## Privacy and portability

This repo goes public. No personal paths, usernames, or machine names in committed files. Tools find paths themselves (`tools/dev.py`). Author is `steve524`.
