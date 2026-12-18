# Balance check

A reproducible sample on the shipping engines and JSON: **30 game days, 50 paired seeds (1–50), $10,000 starting cash, normal speed, 180 ticks/day**. Returns include fees, dividends, daily borrowing charges, liquidations and whole-dollar payout rounding. Paired seeds give every strategy the same market path.

| Strategy | Median return | p10 | p90 |
| --- | ---: | ---: | ---: |
| Hold dividend stocks | +20.98% | +7.37% | +35.25% |
| Equal-weight all-stock buy-and-hold | +10.21% | −8.22% | +23.75% |
| Chase only real tips (oracle benchmark) | −1.46% | −6.46% | +4.08% |
| Chase every tip blindly | −3.89% | −8.83% | +2.49% |
| Daily 5× growth-stock longs | −78.26% | −90.26% | −47.30% |

p10/p90 are the interpolated 10th/90th percentiles of final returns, not confidence intervals or a guarantee about future seeds. There are four strategy families; the tip family has two variants.

## Rules used

- **Dividend hold:** split starting cash equally across every dividend stock, buy once, keep dividends in cash. No reinvestment or rebalancing.
- **All-stock index:** split starting cash equally across every stock, including penny and volatile stocks. Buy once; keep dividends in cash.
- **Tip chasing:** reserve up to $1,000 per tip, capped by remaining cash; divide a market-wide tip's budget among its symbols. Buy at the first end-of-tick quote after the tip. Sell those exact shares at the first end-of-tick quote after its first headline applies its price effect. A busted tip exits at its bust message. Halts delay execution; rugs erase the holding. Unresolved tips remain exposed until the horizon. Both bullish and bearish tips are bought, as specified; no sentiment filter or shorting.
- **Real-tip oracle:** the same rules, but deliberately reads the event runner's hidden `tip_real` flag to skip fake tips. This is an upper-information diagnostic, **not information a player can see**. Truth says an arc will happen; it does not promise a positive first price move.
- **Daily 5× longs:** divide available cash equally across all tradable growth stocks and open 5× longs. Sweep liquidation checks every tick, charge one rollover's vig, close and reopen daily. A halted position stays open and keeps paying vig; no leverage is opened on a moon run. Failed minimum-fee orders leave cash idle.

The simulation loads `core/content.gd`, which validates the real `data/*.json`, then uses the unmodified `core/market.gd` (which owns `core/events.gd`) and `core/portfolio.gd`. It mirrors `main.gd`'s rollover order: advance market, sweep rugs, charge vig, pay dividends. Vig already reduces ledger margin; its returned accounting total is not charged a second time. The game clock is 720 seconds/day and the exchange ticks every four seconds: 180 ticks/day.

At the horizon, positions are valued as if liquidated at the last quote, with the relevant closing fee and payout rounding. Halted assets use their frozen quote; that is a liquidation-value estimate, not a promise that an immediate sale is available. There is no price impact, spread or reaction delay beyond end-of-tick execution. The horizon begins on day 1 and ends at the day-31 rollover after 30 full days and 30 dividend/vig charges.

## Free-money findings

- **Dividend stocks are a generous passive income source:** +20.98% median in 30 days, with positive p10. Their built-in daily drift plus roughly 0.2% daily dividend compounds into a strong low-effort reward. This deserves a balance decision before release if money scarcity matters. It is not a proven risk-free exploit: stories and market-wide shocks still affect them, and 50 seeds cannot establish a loss-free bound.
- **No automatic tip profit in this sample:** even perfect knowledge of which tips are real has a slightly negative median under the prescribed buy-every-tip rule. Blindly following every rumor is worse. Neither result proves all sentiment-aware or leveraged tip strategies safe from exploits; those were not tested.
- **Daily leverage is very punitive:** 5× longs lose 78% at the median. Opening fees, closing fees and one day's vig cost about 7.3% of starting margin for a flat-price daily round trip, before dollar rounding. This is a strong house edge, not a passive money printer.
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

Content SHA-256 for this run: `eddb358da0d0dba8201023b4fbc128950a6d8cf74d2383ef275792d7468501b6`.

## Art and screenshots

`home.png`, `market.png`, `asset.png`, `degen.png`, `news.png` and `portfolio.png` are real in-game captures cropped to the phone; they contain no HUD player names or Steam names. A throwaway scratch mod seeded a deterministic market (seed 524), a WNGZ holding and a growth-stock leveraged position, earned trophies through the normal achievement rules, and generated headlines/tips from the real event runner. Only the scratch bootstrap disconnected the fresh-world tutorial phone call and selected pages/scroll positions. Captures used `python tools/dev.py test` in a no-save solo world; no staging hooks ship in the mod.

Regenerate the Workshop picture and README banner from the committed screenshots:

```sh
python tools/make_art.py
```

Requires Pillow. The script loads Impact and Consolas Bold from the build machine on Windows, with system-font fallbacks on Linux/macOS; **no fonts are bundled or redistributed**. `BLOCKX_TITLE_FONT` and `BLOCKX_MONO_FONT` can select installed fonts. Identical inputs, fonts and Pillow version reproduce the same PNG pixels. The Workshop picture is 1024×1024 and is checked against the stricter 1,000,000-byte upload limit; the banner is 1600×600.
