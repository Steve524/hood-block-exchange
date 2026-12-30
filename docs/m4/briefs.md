# Milestone 4 build briefs

Contract: `DESIGN.md`, Milestone 4. Scripts: `docs/m4/calls.json`.

Rules for every builder

- Read `AGENTS.md`, `DESIGN.md` and the game scripts it names before you write code. The extracted game scripts are the spec; never commit them.
- Build only your part. In shared files (`main.gd`, `net.gd`, `ui/app.gd`) add small hooks, never reformat.
- Copy in `calls.json` is final. Do not add filler text, placeholders or a second system beside one that exists.
- The game runs one at a time on this machine, and the hood `game_status` tool only sees your own. Take the shared turn lock your task names, queue for it, keep it short, and give it back. No-save worlds only. Never stop a game you did not start.
- Never kill HOOD while it is still loading. Its crash guards then restart it on the other graphics API or switch mods off, and the hood tools cannot connect ("exited during startup", "actively refused it"). Check that `hood_bridge=true` in the game's `mods.cfg`; if it is false, run HoodBridge's `python tools/install.py`.
- Read `godot.log` after every start. A script error there means your code stopped halfway, even if the unit tests pass.
- "It works" means you looked at it in the game. Attach the picture. Say plainly what you did not test.
- Commit to your branch. Do not push, open a PR or publish.

| Wave | Builder | Makes | Needs |
| --- | --- | --- | --- |
| 1 | switchboard | calls engine, ring and call page, co-op ops, removes the old draft | |
| 1 | projector | cutscene player, stage, portraits, 2 finished sample scenes: `ceo_boomerang/0`, `sock_portal/0` | |
| 1 | depot | shop, Kernel Kev, cage, farm rules, farm page, balance run | |
| 2 | director A | scenes for calls 1 to 10 in file order | projector |
| 2 | director B | scenes for calls 11 to 20 in file order | projector |
| 3 | orchestrator | merges, plays it, sends fixes back, captures, PR | all |
