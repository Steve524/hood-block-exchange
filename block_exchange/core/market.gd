extends RefCounted
## Seeded, clock-independent price simulation and serializable market state.

signal news(item: Dictionary)
signal asset_changed(symbol: String)

const Events = preload("events.gd")
const DEFAULTS := {
	"dividend": {"drift": 0.003, "volatility": 0.015, "dividend": 0.002},
	"growth": {"drift": 0.006, "volatility": 0.04, "dividend": 0.0},
	"volatile": {"drift": 0.002, "volatility": 0.10, "dividend": 0.0},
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

var day := 0
var _rng := RandomNumberGenerator.new()
var _events = Events.new()
var _assets: Array[Dictionary] = []
var _by_symbol: Dictionary = {}
var _arcs: Array = []
var _time := 0.0


func setup(content: Dictionary, seed: int = 0) -> void:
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
		data.merge({"price": initial, "open": initial, "change_pct": 0.0, "halted": false, "dead": false, "_anchor": initial, "_initial": initial, "_ticks": [initial], "_closes": [], "_effects": [], "_halt": 0, "_relaunch_day": -1, "_relaunch_index": 0}, true)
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
	var vol := float(data.volatility)
	for effect in data._effects:
		drift += float(effect.get("drift", 0.0))
		vol *= float(effect.get("vol_mult", 1.0))
	vol = clampf(vol, 0.0, 10.0)
	if data["class"] != "meme_coin":
		data._anchor = clampf(float(data._anchor) * exp(clampf(float(data.drift) * dt, -1.0, 1.0)), maxf(_floor(data), float(data._initial) * 0.01), minf(PRICE_CEILING, float(data._initial) * 100.0))
		drift += ANCHOR_PULL * log(float(data._anchor) / float(data.price))
	var exponent := (drift - 0.5 * vol * vol) * dt + vol * sqrt(dt) * _rng.randfn()
	data.price = clampf(float(data.price) * exp(clampf(exponent, -20.0, 20.0)), _floor(data), PRICE_CEILING)
	if data["class"] != "meme_coin":
		data.price = clampf(float(data.price), maxf(_floor(data), float(data._anchor) * 0.01), minf(PRICE_CEILING, float(data._anchor) * 100.0))


func new_day(next_day: int) -> void:
	if next_day <= day:
		return
	# Process every crossed day once; ticks remain the source of intraday time.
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
				# A 3-10x pump spread across a quarter day, rather than one jump.
				apply_effect(data.symbol, {"drift": log(_rng.randf_range(3.0, 10.0)) / 0.25, "vol_mult": 1.5, "days": 0.25})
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


func can_trade(symbol: String) -> bool:
	var data := asset(symbol)
	return not data.is_empty() and not data.dead and not data.halted


func apply_effect(symbol: String, effect: Dictionary) -> void:
	var data := asset(symbol)
	if data.is_empty() or data.dead:
		return
	if effect.get("rug", false) and data["class"] == "meme_coin":
		_rug(data)
		return
	if effect.has("jump") and not data.halted:
		data.price = clampf(float(data.price) * maxf(0.0, 1.0 + float(effect.jump)), _floor(data), PRICE_CEILING)
		data.change_pct = (float(data.price) / float(data.open) - 1.0) * 100.0
	if effect.has("drift") or effect.has("vol_mult"):
		var days := float(effect.get("days", 1.0))
		if days > 0:
			data._effects.append({"drift": float(effect.get("drift", 0)), "vol_mult": float(effect.get("vol_mult", 1)), "until": _time + days})
	if int(effect.get("halt_ticks", 0)) > 0:
		data._halt = maxi(int(data._halt), int(effect.halt_ticks))
		if not data.halted:
			data.halted = true
			asset_changed.emit(symbol)


func _floor(data: Dictionary) -> float:
	return MEME_FLOOR if data["class"] == "meme_coin" else 0.01


func _rug(data: Dictionary) -> void:
	data.dead = true
	data.price = MEME_FLOOR
	data.change_pct = (float(data.price) / float(data.open) - 1.0) * 100.0
	data.halted = false
	data._halt = 0
	data._effects.clear()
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
	# Strings preserve all 64 RNG bits through JSON's floating point numbers.
	var snapshot := {"day": day, "time": _time, "assets": _assets.duplicate(true), "arcs": _arcs.duplicate(true), "events": _events.to_save(), "rng_seed": str(_rng.seed), "rng_state": str(_rng.state)}
	# Godot JSON rounds doubles by default; primitive Variant bytes keep exact bits.
	return {"format": 1, "snapshot": Marshalls.raw_to_base64(var_to_bytes(snapshot))}


func from_save(data: Dictionary) -> void:
	if data.get("snapshot") is String:
		var decoded: Variant = bytes_to_var(Marshalls.base64_to_raw(data.snapshot))
		if not decoded is Dictionary:
			return
		data = decoded
	day = int(data.get("day", 0))
	_time = float(data.get("time", 0))
	_assets.clear()
	_by_symbol.clear()
	for entry in data.get("assets", []):
		var restored: Dictionary = entry.duplicate(true)
		_assets.append(restored)
		_by_symbol[restored.symbol] = restored
	_arcs = data.get("arcs", _arcs).duplicate(true)
	_events.setup(self, _arcs, _rng)
	_events.from_save(data.get("events", {}))
	_rng.seed = int(data.get("rng_seed", "0"))
	_rng.state = int(data.get("rng_state", str(_rng.state)))
