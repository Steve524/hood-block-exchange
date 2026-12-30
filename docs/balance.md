# Balance check

A reproducible sample on the shipping engines and JSON: **30 game days, 50 paired seeds (1â€“50), $10,000 starting cash, normal speed, 180 ticks/day**. Returns include fees, dividends, daily borrowing charges, liquidations and whole-dollar payout rounding. Paired seeds give every strategy the same market path.

| Strategy | Median return | p10 | p90 |
| --- | ---: | ---: | ---: |
| Hold dividend stocks | +15.63% | +2.55% | +29.36% |
| Equal-weight all-stock buy-and-hold | +8.79% | âˆ’9.59% | +22.27% |
| Chase only real tips (oracle benchmark) | âˆ’1.47% | âˆ’6.46% | +4.06% |
| Chase every tip blindly | âˆ’3.90% | âˆ’8.86% | +2.49% |
| Daily 5Ã— growth-stock longs | âˆ’78.26% | âˆ’90.26% | âˆ’47.30% |

p10/p90 are the interpolated 10th/90th percentiles of final returns, not confidence intervals or a guarantee about future seeds. There are four strategy families; the tip family has two variants.

## Rules used

- **Dividend hold:** split starting cash equally across every dividend stock, buy once, keep dividends in cash. No reinvestment or rebalancing.
- **All-stock index:** split starting cash equally across every stock, including penny and volatile stocks. Buy once; keep dividends in cash.
- **Tip chasing:** reserve up to $1,000 per tip, capped by remaining cash; divide a market-wide tip's budget among its symbols. Buy at the first end-of-tick quote after the tip. Sell those exact shares at the first end-of-tick quote after its first headline applies its price effect. A busted tip exits at its bust message. Halts delay execution; rugs erase the holding. Unresolved tips remain exposed until the horizon. Both bullish and bearish tips are bought, as specified; no sentiment filter or shorting.
- **Real-tip oracle:** the same rules, but deliberately reads the event runner's hidden `tip_real` flag to skip fake tips. This is an upper-information diagnostic, **not information a player can see**. Truth says an arc will happen; it does not promise a positive first price move.
- **Daily 5Ã— longs:** divide available cash equally across all tradable growth stocks and open 5Ã— longs. Sweep liquidation checks every tick, charge one rollover's vig, close and reopen daily. A halted position stays open and keeps paying vig; no leverage is opened on a moon run. Failed minimum-fee orders leave cash idle.

The simulation loads `core/content.gd`, which validates the real `data/*.json`, then uses the unmodified `core/market.gd` (which owns `core/events.gd`) and `core/portfolio.gd`. It mirrors `main.gd`'s rollover order: advance market, sweep rugs, charge vig, pay dividends. Vig already reduces ledger margin; its returned accounting total is not charged a second time. The game clock is 720 seconds/day and the exchange ticks every four seconds: 180 ticks/day.

At the horizon, positions are valued as if liquidated at the last quote, with the relevant closing fee and payout rounding. Halted assets use their frozen quote; that is a liquidation-value estimate, not a promise that an immediate sale is available. There is no price impact, spread or reaction delay beyond end-of-tick execution. The horizon begins on day 1 and ends at the day-31 rollover after 30 full days and 30 dividend/vig charges.

## Free-money findings

- **Dividend stocks are the safe, slow play:** +15.63% median in 30 days, p10 +2.55%. An earlier tuning gave +20.98% / p10 +7.37%, which read as near risk-free income, so dividend-class drift went 0.3% â†’ 0.2%/day and dividends to 75%. They still grow on average and still take hits from stories and market shocks; 50 seeds can't prove a loss-free bound.
- **No automatic tip profit in this sample:** even perfect knowledge of which tips are real has a slightly negative median under the prescribed buy-every-tip rule. Blindly following every rumor is worse. Neither result proves all sentiment-aware or leveraged tip strategies safe from exploits; those were not tested.
- **Daily leverage is very punitive:** 5Ã— longs lose 78% at the median. Opening fees, closing fees and one day's vig cost about 7.3% of starting margin for a flat-price daily round trip, before dollar rounding. This is a strong house edge, not a passive money printer.
- This report does not test meme-coin pump chasing, shorts, different speeds, custom clock rates, optimal event strategies, adversarial timing or longer horizons. Production currently blocks leverage on meme coins and active moon runs; this growth-only strategy is not a test of those protections.

## Run it again

Set `GODOT` in your shell to an installed Godot 4.7 executable, then run from the repository root:

```powershell
& $env:GODOT --headless --path . -s tools/balance_sim.gd
```

Or, when `godot` is on PATH:

```sh
godot --headless --path . -s tools/balance_sim.gd
```

The script never starts HOOD, loads saves or writes a wallet. It prints the table, progress every ten seeds and a SHA-256 of the sorted JSON filenames plus their raw bytes. Runtime is several minutes. Any `SCRIPT ERROR` invalidates a run even if the process exits successfully. Validated with Godot 4.7.2.

Content SHA-256 for this run: `6fd97e0179e0d80ce0971ce75146979617d15bb6959242631b4f8cf904103d52`.

## Art and screenshots

`home.png`, `market.png`, `asset.png`, `degen.png`, `news.png` and `portfolio.png` are real in-game captures cropped to the phone; they contain no HUD player names or Steam names. A throwaway scratch mod seeded a deterministic market (seed 524), a WNGZ holding and a growth-stock leveraged position, earned trophies through the normal achievement rules, and generated headlines/tips from the real event runner. Only the scratch bootstrap disconnected the fresh-world tutorial phone call and selected pages/scroll positions. Captures used `python tools/dev.py test` in a no-save solo world; no staging hooks ship in the mod.

Regenerate the Workshop picture and README banner from the committed screenshots:

```sh
python tools/make_art.py
```

Requires Pillow. The script loads Impact and Consolas Bold from the build machine on Windows, with system-font fallbacks on Linux/macOS; **no fonts are bundled or redistributed**. `BLOCKX_TITLE_FONT` and `BLOCKX_MONO_FONT` can select installed fonts. Identical inputs, fonts and Pillow version reproduce the same PNG pixels. The Workshop picture is 1024Ã—1024 and is checked against the stricter 1,000,000-byte upload limit; the banner is 1600Ã—600.

## Bitcorn farm payback

The farm run now advances **all six rigs** in each mode for **30 days over 50 seeds**, moves the BCRST quote each day, collects every day, and charges each repair before checking payback. A payback value is the first day cumulative collected dollar value covers the rig price plus repairs. Runs that do not pay back by day 30 are reported as a prorated equivalent. The NORMAL p90 range is 14.0 to 18.0 days, inside the 11 to 18 day target.

The contract yields were raised by about 15% to keep the smallest rigs inside that target after breakdown downtime and repair costs. The values are now $18, $92, $322, $1,012, $3,105 and $8,395 per day at a $39,850 BCRST quote. Coin output stays fixed in BCRST, so the dollar value moves with the live market.

| Mode | Rig | Median payback days | p10 | p90 | Median 30-day return / cost |
| --- | --- | ---: | ---: | ---: | ---: |
| CHILL | Toaster Rig | 24.0 | 22.0 | 25.0 | 1.291x |
| CHILL | Shopping Cart Rig | 22.0 | 21.0 | 24.0 | 1.375x |
| CHILL | Arcade Cabinet Rig | 21.0 | 20.0 | 22.1 | 1.444x |
| CHILL | Quantum Fridge | 20.0 | 19.0 | 21.0 | 1.512x |
| CHILL | Liquid Cooled Hot Tub | 19.0 | 18.0 | 20.0 | 1.591x |
| CHILL | The Corn Silo | 18.0 | 17.0 | 19.0 | 1.673x |
| NORMAL | Toaster Rig | 15.0 | 13.0 | 18.0 | 1.977x |
| NORMAL | Shopping Cart Rig | 14.0 | 13.0 | 17.0 | 2.107x |
| NORMAL | Arcade Cabinet Rig | 13.0 | 12.0 | 16.1 | 2.213x |
| NORMAL | Quantum Fridge | 13.0 | 11.0 | 16.0 | 2.318x |
| NORMAL | Liquid Cooled Hot Tub | 12.0 | 11.0 | 15.0 | 2.438x |
| NORMAL | The Corn Silo | 11.5 | 10.0 | 14.1 | 2.564x |
| COOKING | Toaster Rig | 12.0 | 8.0 | 17.2 | 2.126x |
| COOKING | Shopping Cart Rig | 11.0 | 8.0 | 16.1 | 2.274x |
| COOKING | Arcade Cabinet Rig | 10.0 | 7.0 | 15.1 | 2.388x |
| COOKING | Quantum Fridge | 9.5 | 7.0 | 15.0 | 2.502x |
| COOKING | Liquid Cooled Hot Tub | 9.0 | 7.0 | 14.0 | 2.632x |
| COOKING | The Corn Silo | 9.0 | 6.0 | 14.0 | 2.767x |

CHILL is slower and never breaks. NORMAL uses a 2% per-rig daily breakdown chance. COOKING uses a 12% chance and 170% output. The silo holds three days of nominal output in coin units, independent of today's quote. Collection credits BCRST at the live quote with that quote as cost basis.
## Art and screenshots

`home.png`, `market.png`, `asset.png`, `degen.png`, `news.png` and `portfolio.png` are real in-game captures cropped to the phone; they contain no HUD player names or Steam names. A throwaway scratch mod seeded a deterministic market (seed 524), a WNGZ holding and a growth-stock leveraged position, earned trophies through the normal achievement rules, and generated headlines/tips from the real event runner. Only the scratch bootstrap disconnected the fresh-world tutorial phone call and selected pages/scroll positions. Captures used `python tools/dev.py test` in a no-save solo world; no staging hooks ship in the mod.

Regenerate the Workshop picture and README banner from the committed screenshots:

```sh
python tools/make_art.py
```

Requires Pillow. The script loads Impact and Consolas Bold from the build machine on Windows, with system-font fallbacks on Linux/macOS; **no fonts are bundled or redistributed**. `BLOCKX_TITLE_FONT` and `BLOCKX_MONO_FONT` can select installed fonts. Identical inputs, fonts and Pillow version reproduce the same PNG pixels. The Workshop picture is 1024Ã—1024 and is checked against the stricter 1,000,000-byte upload limit; the banner is 1600Ã—600.

## Bitcorn farm payback

Farm output is BCRST. The table uses the contract quote of $39,850 and NORMAL mode. It excludes breakdown downtime and repair cost, so it is a simple upper-bound payback estimate.

| Rig | Price | BCRST/day | Dollar/day | Payback |
| --- | ---: | ---: | ---: | ---: |
| Toaster Rig | $250 | 0.000401 | $16 | 15.6 days |
| Shopping Cart Rig | $1,200 | 0.002007 | $80 | 15.0 days |
| Arcade Cabinet Rig | $4,000 | 0.007026 | $280 | 14.3 days |
| Quantum Fridge | $12,000 | 0.022082 | $880 | 13.6 days |
| Liquid Cooled Hot Tub | $35,000 | 0.067754 | $2,700 | 13.0 days |
| The Corn Silo | $90,000 | 0.183187 | $7,300 | 12.3 days |

CHILL reduces output to 60% and disables breakdowns. COOKING raises output to 170% and raises the daily breakdown chance to 12%. The silo caps at three days of current NORMAL output, and collection credits BCRST at the live quote with that quote as cost basis.

The executable farm run in `tools/balance_sim.gd` uses the production `Farm` engine over 50 seeds and 30 days. It advances a moving BCRST quote, applies breakdowns, repairs broken rigs, pays repair cost, and collects daily.

| Mode | Median 30-day return / cost | p10 | p90 |
| --- | ---: | ---: | ---: |
| CHILL | 0.038x | 0.038x | 0.038x |
| NORMAL | 0.064x | 0.064x | 0.064x |
| COOKING | 0.109x | 0.094x | 0.109x |
