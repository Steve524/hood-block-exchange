extends RefCounted
## Weighted story arcs; all random choices use the market's generator.

# About three beats per stock day / four per crypto day for three-step arcs.
const STOCK_STARTS_PER_DAY := 1.0
const CRYPTO_STARTS_PER_DAY := 4.0 / 3.0
const MARKET_STARTS_PER_DAY := 0.2

var _market: WeakRef
var _rng: RandomNumberGenerator
var _arcs: Dictionary = {}
var _active: Array = []
var _cooldowns: Dictionary = {}
var _time := 0.0


func setup(market, arcs: Array, rng: RandomNumberGenerator) -> void:
	_market = weakref(market)
	_rng = rng
	_arcs.clear()
	_active.clear()
	_cooldowns.clear()
	_time = 0.0
	for arc in arcs:
		_arcs[arc.id] = arc.duplicate(true)


func tick(delta_days: float) -> void:
	_time += delta_days
	for index in range(_active.size() - 1, -1, -1):
		var running: Dictionary = _active[index]
		var pending: Array = running.pending.duplicate(true)
		running.pending.clear()
		for follow in pending:
			if float(follow.due) <= _time + 0.00000001:
				_fire(running, _choose(follow.options))
			else:
				running.pending.append(follow)
		if running.pending.is_empty():
			_finish(running)
			_active.remove_at(index)
	for kind in ["stock", "crypto", "market"]:
		var rate: float = {"stock": STOCK_STARTS_PER_DAY, "crypto": CRYPTO_STARTS_PER_DAY, "market": MARKET_STARTS_PER_DAY}[kind]
		if _rng.randf() < 1.0 - exp(-rate * delta_days):
			_try_start(kind)


func _matches(asset: Dictionary, targets: Dictionary) -> bool:
	for key in ["symbols", "classes", "kinds", "sectors"]:
		var field: String = {"symbols": "symbol", "classes": "class", "kinds": "kind", "sectors": "sector"}[key]
		if targets.has(key) and not targets[key].has(asset.get(field, "")):
			return false
	if targets.has("tags"):
		var matched := false
		for tag in targets.tags:
			if asset.get("tags", []).has(tag):
				matched = true
		if not matched:
			return false
	return not asset.get("dead", false)


func _busy(symbol: String) -> bool:
	for running in _active:
		if running.symbols.has(symbol):
			return true
	return false


func _try_start(kind: String) -> void:
	var market = _market.get_ref()
	var candidates: Array = []
	var total := 0.0
	for arc in _arcs.values():
		var market_scope: bool = arc.targets.get("scope") == "market"
		if (kind == "market") != market_scope or market.day < int(arc.get("min_day", 0)) or _time < float(_cooldowns.get(arc.id, 0)):
			continue
		var already_active := false
		for running in _active:
			if running.id == arc.id:
				already_active = true
		if already_active:
			continue
		var matches: Array = []
		var blocked := false
		for asset in market.assets():
			if not _matches(asset, arc.targets) or (not market_scope and asset.kind != kind):
				continue
			if _busy(asset.symbol):
				blocked = true
			else:
				matches.append(asset.symbol)
		if matches.is_empty() or (market_scope and blocked):
			continue
		var weight := float(arc.get("weight", 1.0))
		if weight <= 0:
			continue
		total += weight
		candidates.append({"id": arc.id, "symbols": matches, "weight": weight})
	if candidates.is_empty():
		return
	var roll := _rng.randf() * total
	var chosen: Dictionary = candidates.back()
	for candidate in candidates:
		roll -= float(candidate.weight)
		if roll <= 0:
			chosen = candidate
			break
	var arc: Dictionary = _arcs[chosen.id]
	var symbols: Array = chosen.symbols
	if arc.targets.get("scope") != "market":
		symbols = [symbols[_rng.randi_range(0, symbols.size() - 1)]]
	var running := {"id": arc.id, "symbols": symbols, "pending": []}
	_active.append(running)
	_fire(running, arc.start)
	if running.pending.is_empty():
		_finish(running)
		_active.erase(running)


func _finish(running: Dictionary) -> void:
	_cooldowns[running.id] = _time + float(_arcs[running.id].get("cooldown_days", 1.0))


func _choose(options: Array) -> String:
	var roll := _rng.randf()
	for option in options:
		roll -= float(option.chance)
		if roll <= 0:
			return option.step
	return options.back().step


func _variant(value: Variant) -> String:
	if value is Array:
		return str(value[_rng.randi_range(0, value.size() - 1)]) if not value.is_empty() else ""
	return str(value)


func _fill(text: String, asset: Dictionary) -> String:
	var values := {"SYMBOL": asset.get("symbol", ""), "NAME": asset.get("name", ""), "CEO": asset.get("ceo", asset.get("founder", "the founder")), "SECTOR": asset.get("sector", "the block")}
	for key in values:
		text = text.replace("{" + key + "}", str(values[key]))
	return text


func _fire(running: Dictionary, step_id: String) -> void:
	var market = _market.get_ref()
	var step: Dictionary = _arcs[running.id].steps[step_id]
	var effect: Dictionary = step.get("effect", {})
	var symbols := PackedStringArray()
	var subject: Dictionary = {}
	for symbol in running.symbols:
		var asset: Dictionary = market.asset(symbol)
		if asset.is_empty() or asset.get("dead", false):
			continue
		if subject.is_empty():
			subject = asset
		symbols.append(symbol)
		market.apply_effect(symbol, effect)
	if not symbols.is_empty():
		var move := float(effect.get("jump", effect.get("drift", 0.0)))
		var tone := "good" if move > 0 else ("bad" if move < 0 or effect.get("rug", false) else "wild")
		market.news.emit({"day": market.day, "headline": _fill(_variant(step.headline), subject), "body": _fill(_variant(step.get("body", "")), subject), "symbols": symbols, "tone": tone})
	for follow in step.get("next", []):
		running.pending.append({"due": _time + float(follow.after_days), "options": follow.options.duplicate(true)})


func to_save() -> Dictionary:
	return {"time": _time, "active": _active.duplicate(true), "cooldowns": _cooldowns.duplicate(true)}


func from_save(data: Dictionary) -> void:
	_time = float(data.get("time", 0))
	_active.clear()
	for running in data.get("active", []):
		if running is Dictionary and _arcs.has(running.get("id")):
			_active.append(running.duplicate(true))
	_cooldowns = data.get("cooldowns", {}).duplicate(true)
