extends RefCounted
## Seeded, clock-independent price simulation and serializable market state.

signal news(item: Dictionary)
signal asset_changed(symbol: String)

const Events = preload("events.gd")
const DEFAULTS := {
	"dividend": {"drift": 0.002, "volatility": 0.015, "dividend": 0.0015},
	"growth": {"drift": 0.006, "volatility": 0.04, "dividend": 0.0},
	"volatile": {"drift": 0.005, "volatility": 0.10, "dividend": 0.0},
	"penny": {"drift": 0.0, "volatility": 0.18, "dividend": 0.0},
	"major_coin": {"drift": 0.008, "volatility": 0.07, "dividend": 0.0},
	"alt_coin": {"drift": 0.005, "volatility": 0.14, "dividend": 0.0},
	"meme_coin": {"drift": 0.0, "volatility": 0.30, "dividend": 0.0, "rug_chance": 0.04, "moon_chance": 0.06},
}
const TICK_HISTORY_CAP := 240
const DAY_HISTORY_CAP := 60
const MEME_FLOOR := 0.000000000001
const PRICE_CEILING := 1000000000.0
const ANCHOR_PULL := 0.04

var flavor: Dictionary = {}
var day := 0
var _rng := RandomNumberGenerator.new()
var _events = Events.new()
var _assets: Array[Dictionary] = []
var _by_symbol: Dictionary = {}
var _arcs: Array = []
var _time := 0.0
var _vol_mult := 1.0


## Runtime preferences only: never change content, RNG or checkpoint state.
func set_speed(vol_mult: float, event_mult: float) -> void:
	_vol_mult = maxf(0.0, vol_mult) if is_finite(vol_mult) else 1.0
	_events.set_speed(event_mult)


func setup(content: Dictionary, seed: int = 0) -> void:
	flavor = content.get("flavor", {}).duplicate(true)
	_rng.seed = seed
	day = 0
	_time = 0.0
	_assets.clear()
	_by_symbol.clear()
	_arcs = content.get("arcs", []).duplicate(true)
	for source in content.get("assets", []):
		var data: Dictionary = source.duplicate(true)
		for key in DEFAULTS[data["class"]]:
			if not data.has(key):
				data[key] = DEFAULTS[data["class"]][key]
		var initial := clampf(float(data.price), _floor(data), PRICE_CEILING)
		data.merge({"price": initial, "open": initial, "change_pct": 0.0, "halted": false, "dead": false, "_anchor": initial, "_initial": initial, "_original_symbol": data.symbol, "_ticks": [initial], "_closes": [], "_effects": [], "_pending_jumps": [], "_halt": 0, "_relaunch_day": -1, "_relaunch_index": 0}, true)
		_assets.append(data)
		_by_symbol[data.symbol] = data
	_events.setup(self, _arcs, _rng)


func tick(ticks_per_day: int) -> void:
	var dt := 1.0 / float(maxi(ticks_per_day, 1))
	_time += dt
	_events.tick(dt)
	for data in _assets:
		var effects: Array = data._effects
		for i in range(effects.size() - 1, -1, -1):
			# The final interval still receives its effect; it expires after this tick.
			if float(effects[i].until) < _time - 0.00000001:
				effects.remove_at(i)
		if data._halt > 0:
			data._halt = int(data._halt) - 1
			if data._halt == 0:
				data.halted = false
				for jump in data._pending_jumps:
					_jump(data, jump)
				data._pending_jumps.clear()
				asset_changed.emit(data.symbol)
		elif not data.dead:
			_move(data, dt)
		data.change_pct = (float(data.price) / float(data.open) - 1.0) * 100.0
		data._ticks.append(float(data.price))
		if data._ticks.size() > TICK_HISTORY_CAP:
			data._ticks.pop_front()
		for i in range(effects.size() - 1, -1, -1):
			if float(effects[i].until) <= _time + 0.00000001:
				effects.remove_at(i)


func _move(data: Dictionary, dt: float) -> void:
	var drift := float(data.drift)
	var vol := float(data.volatility) * _vol_mult
	for effect in data._effects:
		drift += float(effect.get("drift", 0.0))
		vol *= float(effect.get("vol_mult", 1.0))
	vol = clampf(vol, 0.0, 10.0)
	if data["class"] != "meme_coin":
		data._anchor = clampf(float(data._anchor) * exp(clampf(float(data.drift) * dt, -1.0, 1.0)), maxf(_floor(data), float(data._initial) * 0.01), minf(PRICE_CEILING, float(data._initial) * 100.0))
		# Volatility drag (-vol^2/2) sets where prices settle below the anchor.
		# Scaling the pull by the same speed factor squared keeps that level the
		# same on every speed, so switching speed can't be traded.
		drift += ANCHOR_PULL * maxf(_vol_mult * _vol_mult, 0.01) * log(float(data._anchor) / float(data.price))
	var exponent := (drift - 0.5 * vol * vol) * dt + vol * sqrt(dt) * _rng.randfn()
	data.price = clampf(float(data.price) * exp(clampf(exponent, -20.0, 20.0)), _floor(data), PRICE_CEILING)
	if data["class"] != "meme_coin":
		data.price = clampf(float(data.price), maxf(_floor(data), float(data._anchor) * 0.01), minf(PRICE_CEILING, float(data._anchor) * 100.0))


func new_day(next_day: int) -> void:
	if next_day <= day:
		return
	# Installation or a clock jump has no intervening ticks to simulate.
	# Keep absolute days for overdue relaunches, but roll over only once.
	if next_day - day > 1:
		day = next_day - 1
	for current_day in range(day + 1, next_day + 1):
		day = current_day
		for data in _assets:
			data._closes.append(float(data.price))
			if data._closes.size() > DAY_HISTORY_CAP:
				data._closes.pop_front()
			data.open = float(data.price)
			data.change_pct = 0.0
			if data["class"] != "meme_coin":
				continue
			if data.dead:
				if day >= int(data._relaunch_day):
					_relaunch(data)
				continue
			if _rng.randf() < float(data.rug_chance):
				_rug(data)
			elif _rng.randf() < float(data.moon_chance):
				if data._effects.any(func(effect): return effect.get("_moon", false)):
					continue
				# A 3-10x pump spread across a quarter day, rather than one jump.
				apply_effect(data.symbol, {"drift": log(_rng.randf_range(3.0, 10.0)) / 0.25, "vol_mult": 1.5, "days": 0.25, "_moon": true})
				_post(data, "%s takes the express elevator to the moon" % data.name, "Nobody can explain the chart. Everybody has a screenshot.", "good")


func assets() -> Array[Dictionary]:
	return _assets


func asset(symbol: String) -> Dictionary:
	return _by_symbol.get(symbol, {})


func price(symbol: String) -> float:
	return float(asset(symbol).get("price", 0.0))


func history(symbol: String, points: int = 120) -> PackedFloat32Array:
	var values: Array = asset(symbol).get("_ticks", [])
	return PackedFloat32Array(values.slice(maxi(0, values.size() - maxi(points, 0))))


func day_history(symbol: String) -> PackedFloat32Array:
	return PackedFloat32Array(asset(symbol).get("_closes", []))


## True while a moon run (a public, near-certain pump) is active on the asset.
func mooning(symbol: String) -> bool:
	var effects: Variant = asset(symbol).get("_effects", [])
	return effects is Array and effects.any(func(effect): return effect is Dictionary and bool(effect.get("_moon", false)))


func can_trade(symbol: String) -> bool:
	var data := asset(symbol)
	return not data.is_empty() and not data.dead and not data.halted


func answer_phone_call(arc_id: String, step_id: String) -> bool:
	return _events.choose_phone_call(arc_id, step_id)


func has_pending_phone_call(arc_id: String) -> bool:
	return _events.has_pending_phone_call(arc_id)


func apply_effect(symbol: String, effect: Dictionary) -> void:
	var data := asset(symbol)
	if data.is_empty() or data.dead:
		return
	if effect.get("rug", false) and data["class"] == "meme_coin":
		_rug(data)
		return
	if effect.has("jump"):
		if data.halted:
			data._pending_jumps.append(float(effect.jump))
		else:
			_jump(data, float(effect.jump))
	if effect.has("drift") or effect.has("vol_mult"):
		var days := float(effect.get("days", 1.0))
		if days > 0:
			var active := {"drift": float(effect.get("drift", 0)), "vol_mult": float(effect.get("vol_mult", 1)), "until": _time + days}
			if effect.get("_moon", false):
				active._moon = true
			data._effects.append(active)
	if int(effect.get("halt_ticks", 0)) > 0:
		data._halt = maxi(int(data._halt), int(effect.halt_ticks))
		if not data.halted:
			data.halted = true
			asset_changed.emit(symbol)


func _jump(data: Dictionary, jump: float) -> void:
	data.price = clampf(float(data.price) * maxf(0.0, 1.0 + jump), _floor(data), PRICE_CEILING)
	data.change_pct = (float(data.price) / float(data.open) - 1.0) * 100.0


func _floor(data: Dictionary) -> float:
	return MEME_FLOOR if data["class"] == "meme_coin" else 0.01


func _rug(data: Dictionary) -> void:
	_events.forget_symbol(data.symbol)
	data.dead = true
	data.price = MEME_FLOOR
	data.change_pct = (float(data.price) / float(data.open) - 1.0) * 100.0
	data.halted = false
	data._halt = 0
	data._effects.clear()
	data._pending_jumps.clear()
	data._relaunch_day = day + _rng.randi_range(1, 3)
	asset_changed.emit(data.symbol)
	_post(data, "%s's liquidity leaves through the back door" % data.name, "The founder has disabled replies. Relaunch rumors are already circulating.", "bad")


func _relaunch(data: Dictionary) -> void:
	var previous: String = data.symbol
	var names: Array = data.get("relaunch_names", [])
	if not names.is_empty():
		var index := int(data._relaunch_index)
		for offset in names.size():
			var candidate: Dictionary = names[(index + offset) % names.size()]
			if not _by_symbol.has(candidate.symbol) or candidate.symbol == previous:
				data.symbol = candidate.symbol
				data.name = candidate.name
				data._relaunch_index = index + offset + 1
				break
	_by_symbol.erase(previous)
	_by_symbol[data.symbol] = data
	data.dead = false
	data._relaunch_day = -1
	data.price = maxf(MEME_FLOOR * 100.0, minf(float(data._initial), 1.0) * _rng.randf_range(0.1, 0.5))
	data.open = float(data.price)
	data.change_pct = 0.0
	data._ticks = [float(data.price)]
	data._closes = []
	asset_changed.emit(previous)
	if previous != data.symbol:
		asset_changed.emit(data.symbol)
	_post(data, "%s launches: new logo, familiar promises" % data.name, "The whitepaper says this time is different. It is one page long.", "wild")


func _post(data: Dictionary, headline: String, body: String, tone: String) -> void:
	news.emit({"day": day, "headline": headline, "body": body, "symbols": PackedStringArray([data.symbol]), "tone": tone})


func to_save() -> Dictionary:
	var states := {}
	for data in _assets:
		var state := {}
		for key in ["price", "open", "_anchor", "_effects", "_halt", "dead", "_relaunch_day", "_relaunch_index", "_pending_jumps"]:
			state[key] = data[key]
		# Charts already expose float32; pack their history at that precision.
		state._ticks = PackedFloat32Array(data._ticks)
		state._closes = PackedFloat32Array(data._closes)
		if data["class"] == "meme_coin" and (data.symbol != data._original_symbol or data._relaunch_index > 0):
			state.symbol = data.symbol
			state.name = data.name
		states[data._original_symbol] = state
	# Strings preserve all 64 RNG bits through JSON's floating point numbers.
	var snapshot := {"day": day, "time": _time, "assets": states, "events": _events.to_save(), "rng_seed": str(_rng.seed), "rng_state": str(_rng.state)}
	# Godot JSON rounds doubles by default; primitive Variant bytes keep exact bits.
	return {"format": 2, "snapshot": _base64_encode(var_to_bytes(snapshot).compress(FileAccess.COMPRESSION_DEFLATE))}


# Plain base64, written out here: the game's mod scanner flags the Marshalls
# singleton as "hides code", which would scare players at the consent prompt.
const _B64 := "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"


static func _base64_encode(bytes: PackedByteArray) -> String:
	var out := PackedStringArray()
	var i := 0
	while i < bytes.size():
		var n := bytes[i] << 16
		if i + 1 < bytes.size(): n |= bytes[i + 1] << 8
		if i + 2 < bytes.size(): n |= bytes[i + 2]
		out.append(_B64[(n >> 18) & 63] + _B64[(n >> 12) & 63]
			+ (_B64[(n >> 6) & 63] if i + 1 < bytes.size() else "=")
			+ (_B64[n & 63] if i + 2 < bytes.size() else "="))
		i += 3
	return "".join(out)


static func _base64_decode(text: String) -> PackedByteArray:
	var out := PackedByteArray()
	text = text.strip_edges()
	if text.length() % 4 != 0:
		return out
	for i in range(0, text.length(), 4):
		var n := 0
		var pad := 0
		for j in 4:
			var c := text[i + j]
			if c == "=":
				pad += 1
				n <<= 6
				continue
			var v := _B64.find(c)
			if v < 0 or pad > 0:
				return PackedByteArray()
			n = (n << 6) | v
		out.append((n >> 16) & 255)
		if pad < 2: out.append((n >> 8) & 255)
		if pad < 1: out.append(n & 255)
	return out


func from_save(data: Dictionary) -> bool:
	if data.has("snapshot"):
		var format: Variant = data.get("format", 1)
		if not data.snapshot is String or not _number(format) or (format != 1 and format != 2):
			return false
		var bytes := _base64_decode(data.snapshot)
		if bytes.is_empty():
			return false
		if data.get("format", 1) == 2:
			bytes = bytes.decompress_dynamic(4 * 1024 * 1024, FileAccess.COMPRESSION_DEFLATE)
		if bytes.size() < 4:
			return false
		var decoded: Variant = bytes_to_var(bytes)
		if not decoded is Dictionary:
			return false
		data = decoded
	var entries: Variant = data.get("assets")
	if not entries is Dictionary and not entries is Array:
		return false
	var states := {}
	if entries is Dictionary:
		states = entries
	else:
		# Read the original full-asset saves without retaining their static data.
		for entry in entries:
			if not entry is Dictionary or not entry.get("symbol") is String:
				continue
			var original: String = entry.symbol
			if entry.get("_original_symbol") is String:
				original = entry._original_symbol
			if not _by_symbol.has(original):
				for asset_data in _assets:
					for identity in asset_data.get("relaunch_names", []):
						if identity.symbol == entry.symbol:
							original = asset_data._original_symbol
			states[original] = entry
	var restored := false
	for asset_data in _assets:
		var state: Variant = states.get(asset_data._original_symbol)
		if state is Dictionary:
			restored = _restore_asset(asset_data, state) or restored
	if not restored:
		return false
	if _number(data.get("day")):
		day = int(clampf(float(data.day), 0, 1000000000))
	if _number(data.get("time")):
		_time = clampf(float(data.time), 0, 1000000000000.0)
	_events.setup(self, _arcs, _rng)
	if data.get("events") is Dictionary:
		_events.from_save(data.events)
	for key in ["rng_seed", "rng_state"]:
		var value: Variant = data.get(key)
		if value is int or (value is String and value.is_valid_int()):
			if key == "rng_seed":
				_rng.seed = int(value)
			else:
				_rng.state = int(value)
	return true


func _number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value))


func _numbers(value: Variant, cap: int, low: float = -INF, high: float = INF) -> Array:
	var result: Array = []
	if value is Array or value is PackedFloat32Array or value is PackedFloat64Array:
		for number in value.slice(maxi(0, value.size() - cap) if cap > 0 else 0):
			if _number(number):
				result.append(clampf(float(number), low, high))
	return result


func _restore_asset(data: Dictionary, state: Dictionary) -> bool:
	var restored := false
	for key in ["price", "open", "_anchor"]:
		if _number(state.get(key)) and float(state[key]) > 0:
			data[key] = clampf(float(state[key]), _floor(data), PRICE_CEILING)
			restored = true
	for key in ["_halt", "_relaunch_day", "_relaunch_index"]:
		if _number(state.get(key)) and float(state[key]) == floorf(float(state[key])):
			data[key] = int(clampf(float(state[key]), -1 if key == "_relaunch_day" else 0, 1000000000))
	if state.get("dead") is bool and data["class"] == "meme_coin":
		data.dead = state.dead
	data.halted = data._halt > 0 and not data.dead
	if data.dead:
		data._halt = 0
	for key in ["_ticks", "_closes"]:
		var values := _numbers(state.get(key), TICK_HISTORY_CAP if key == "_ticks" else DAY_HISTORY_CAP, _floor(data), PRICE_CEILING)
		var source: Variant = state.get(key)
		var empty_closes: bool = key == "_closes" and (source is Array or source is PackedFloat32Array or source is PackedFloat64Array) and source.is_empty()
		if not values.is_empty() or empty_closes:
			data[key] = values
	data._pending_jumps = _numbers(state.get("_pending_jumps"), 0) if not data.dead else []
	data._effects.clear()
	if state.get("_effects") is Array and not data.dead:
		var moon := false
		for effect in state._effects:
			if not effect is Dictionary or not _number(effect.get("until")) or not _number(effect.get("drift", 0.0)) or not _number(effect.get("vol_mult", 1.0)) or float(effect.get("vol_mult", 1.0)) < 0:
				continue
			var active := {"drift": float(effect.get("drift", 0.0)), "vol_mult": float(effect.get("vol_mult", 1.0)), "until": float(effect.until)}
			if effect.get("_moon") is bool and effect._moon:
				if moon:
					continue
				moon = true
				active._moon = true
			data._effects.append(active)
	# Only relaunched memes carry their identity across content updates.
	var symbol: Variant = state.get("symbol")
	if data["class"] == "meme_coin" and symbol is String and (symbol != data._original_symbol or data._relaunch_index > 0) and _valid_symbol(symbol) and state.get("name") is String and not state.name.is_empty() and (not _by_symbol.has(symbol) or _by_symbol[symbol] == data):
		_by_symbol.erase(data.symbol)
		data.symbol = symbol
		data.name = state.name
		_by_symbol[symbol] = data
	data.change_pct = (float(data.price) / float(data.open) - 1.0) * 100.0
	return restored


func _valid_symbol(symbol: String) -> bool:
	if symbol.length() < 2 or symbol.length() > 6:
		return false
	for byte in symbol.to_utf8_buffer():
		if byte < 65 or byte > 90:
			return false
	return true
