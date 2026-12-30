![Block Exchange](docs/banner.png)
# Block Exchange for HOOD

Open **BLOCKX** on your phone in [HOOD](https://store.steampowered.com/app/5165390/HOOD/) to trade fictional stocks and crypto with your in-game cash. Collect a daily dividend from Wingz N Thingz or put your rent money into Curb Crumbs, a coin backed by one very busy pigeon.

- **19 stocks** across four classes, including **Robbin' Da Hood (HOOD)**, the trading app with a mind of its own. Dividend stocks pay each game day. Growth stocks swing a bit more. Volatile stocks live and die by the headlines. Penny stocks can drop to a cent.
- **12 coins** from majors like BitCrust to riskier altcoins and meme coins. A meme coin can shoot up, crash to zero and relaunch under a new name.
- **News and street tips** give you a reason to check your phone. Stories branch over several days. A tip might get you in early or turn out to be made up.
- **Degen Mode** lets you bet on a rise (long) or a fall (short) at 2x, 5x or 10x. Meme coins sit this one out.
- **Portfolio** tracks your holdings, profits, dividends, best and worst trades, and 14 trophies. Yes, there's one for getting wiped out.
- **Phone calls** from 20 business owners in trouble. Pick one of two bad ideas, watch the cutscene, and see the stock jump or crash.
- **Bitcorn Depot**, a shop in a downtown alley that sells mining rigs. Yours run in a cage there and pay in BitCrust. Find it with SHOW ON MAP on the app's depot page.
- **Co-op** puts the whole crew on the same market. Everyone gets their own portfolio.

## Screenshots

| Home | Asset | Degen Mode |
| --- | --- | --- |
| ![Home with top movers](docs/home.png) | ![Price chart and trade controls](docs/asset.png) | ![Leverage controls](docs/degen.png) |

| News | Portfolio |
| --- | --- |
| ![News feed](docs/news.png) | ![Holdings, positions and trophies](docs/portfolio.png) |

## Install

**Workshop**: [subscribe](https://steamcommunity.com/sharedfiles/filedetails/?id=3858152943), then turn it on in the game's MODS window and approve it once.

**By hand**

1. Copy the `block_exchange` folder to `%APPDATA%\Godot\app_userdata\HOOD\mods\`.
2. Start HOOD, turn on **Block Exchange** in **MODS** and approve it once (it runs code).
3. Load a world and open **BLOCKX** on your phone.

## Settings

Open **MODS → Block Exchange → SETTINGS**. Changes apply right away and stick across saves on this machine.

| Setting | Default | What it does |
| --- | --- | --- |
| News toasts | On | Show headlines about assets you hold or have leveraged. |
| Street tip toasts | On | Show tips as they come in. |
| Trophy toasts | On | Announce new trophies. |
| Degen Mode | On | Turn it off to hide new leverage trades. You can still see and close open positions. |
| Phone calls | On | Let business owners ring you. The host picks in co-op; turning it off on your own machine keeps your phone quiet. |
| Market speed | Normal | Chill (0.6x), Normal (1x) or Wild (1.5x) changes price swings and how often stories start. The host picks in co-op. |

## How money works

Both markets trade around the clock while the world runs. You can buy fractions of a share or coin.

| Mode | Buys come from | Payouts go to |
| --- | --- | --- |
| Solo | Pocket cash first, then the bank | Bank |
| Co-op, including the host | Your own pocket cash | Your pockets. Overflow drops at your feet. |

**Fees** are 0.5% for stocks and 1.5% for crypto, with a $1 minimum on each buy or sale. A $100 stock buy puts $99 into shares.

**Leverage** multiplies gains and losses. Your deposit is your margin. Opening and closing fees apply to the full trade size (margin × leverage). The opening fee comes out of your deposit.

Each game day, you also pay **0.5% of the current trade size** out of your margin. That's the vig. At 10x, it eats 5% of your remaining margin a day, even if the price stays flat. If the position's value falls to 10% of your remaining margin or less, it closes and you get $0.

## Saving

Block Exchange saves the market, portfolios, trophies and last 50 news items in a separate file for your save slot. This companion file is called a sidecar.

**Back up and restore `%APPDATA%\Godot\app_userdata\HOOD\block_exchange\` with your game saves.** A missing or mismatched sidecar starts a fresh exchange. In co-op, the host keeps the files for everyone.

## Co-op

- Everyone needs the same version enabled. It's a `kind: gameplay` mod because it moves game money.
- The host runs the market and checks trades. The crew bank stays out of it.
- Away from the game? Payouts wait for you. Prices, daily vig and liquidations keep going while the host plays.
- Play LAN games with people you trust. Like HOOD, the mod trusts the account ID a LAN guest supplies. Someone could claim an offline guest's ID.
- Tested on one PC with two game instances. Internet play is untested.

## FAQ

**Is this real money?** No. Everything stays in HOOD. There's no real wallet or exchange.

**Why can't I leverage meme coins?** A coin can jump straight to zero before the game can close a losing trade. That makes shorts too easy to exploit.

**My coin got rugged. What now?** The holding is gone and the loss goes on your record. A relaunch is a new coin. Your old coins don't carry over.

**Why can't I sell?** Look for **HALTED**. Trading stops temporarily, including opening and closing leveraged positions. A **RUGGED** coin is gone for good.

**Does it work with other mods?** Block Exchange uses the game's phone and mod APIs with no script patches. Mods that change the phone, money or saving are worth checking together.

## Compatibility

Built for HOOD 0.14.38, mod API 1.

## Developing

Run from the repo root. For unit tests, set `GODOT` to a Godot 4.7 executable (the console build on Windows) or put `godot` on your PATH.

| Command | What it does |
| --- | --- |
| `python tools/dev.py unit` | Run the headless tests. |
| `python tools/dev.py deploy` | Copy the mod into HOOD's mods folder. |
| `python tools/dev.py test --shots 4` | Deploy and approve the mod, run a no-save solo world off screen and take four screenshots in `test_output/`. |
| `python tools/dev.py log` | Show the mod log and the end of the game log. |

CI runs the headless tests and a privacy check on pushes and pull requests. See [DESIGN.md](DESIGN.md) for the market rules and data format.

## Credits

Made by **steve524** with AI assistance. This mod is fan-made, not affiliated with AOZ or HOOD's developers.

## License

[MIT](LICENSE)
