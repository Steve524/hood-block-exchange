# Writing a cutscene

Everything is in `block_exchange/data/cutscenes.json`. `sets` are places. `scenes` holds two shots for each choice, `"<call id>/<0 or 1>"`. The camera looks toward -z; +x is right; metres.

## A shot

| key | meaning |
| --- | --- |
| `s` | seconds |
| `set` | a name from `sets` |
| `light` | `day`, `dusk`, `night`, `room`, `dim` or `dark`; replaces the set's own |
| `sky` | background colour |
| `sfx` | one of the game's sound ids |
| `cam` | `from`, `to`, `look`, `look2`, `fov`, `shake` |
| `lamps` | `[x, y, z, colour, energy, range, id]` |
| `props` | `[what, x, y, z, yaw, scale, id]` |
| `people` | see below |
| `moves` | `[id, what, start, end, x, y, z]`, times as shares of the shot |

**Props** without a colon are file names of the game's models (`payphone`, `TrafficCone`). With a colon they are built here: `box:w,h,d:colour:glow`, `cyl:radius,height,top:colour:glow`, `ball:radius:colour:glow`, `text:words:w,h:colour:glow`, `fx:kind`, `rig:id`, `window:w,h`, `screen:smile|frown|flat|sulk`, `pigeon:colour`, `sock:colour`, `fish:colour`, `scooter:`, `rocket:`, `tower:`, `barge:`.

**fx**: smoke, fire, spark, money, confetti, feather, steam, bubble, splash, corn, coin, paper, rain.

**People**: `who` (a name from `ui/cast.gd`), `at` `[x, z]` or `[x, y, z]`, `yaw` (0 faces the camera, 90 right), `do` (idle, talk, sit, cheer, phone, crouch, march, jog, fall), and optionally `to` with `when` `[start, end]`, `then`, `turn`, `hold`, `hold_scale`, `mouth`, `seat`, `scale`, `id`. For `sit`, y is the height of the seat.

**Moves**: `move` (eased), `go` (steady), `fall`, `rise`, `tip` (degrees), `spin` (turns), `shake` (x = metres), `bob` (x = height, y = speed), `grow`, `show`, `hide`.

## Look at it

`tests/test_cutscene.gd` builds every shot. To see one in the game, add `ui/cutscene.gd` to the tree and call `play(1, "sock_portal/0", {"symbol": "SUDZ", "pct": 12.0, "headline": "...", "shots": []})`.
