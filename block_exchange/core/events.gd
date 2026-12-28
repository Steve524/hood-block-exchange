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
var _start_mult := 1.0


func set_speed(event_mult: float) -> void:
	_start_mult = maxf(0.0, event_mult) if is_finite(event_mult) else 1.0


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
			if running.symbols.is_empty():
				break
			if float(follow.due) <= _time + 0.00000001:
				if follow.has("tip_real"):
					_resolve_tip(running, follow)
				else:
					# An unanswered phone call takes its scheduled branch. The call
					# remains a choice while the player is present, but never locks
					# an asset forever when the phone is ignored.
					running.erase("phone_pending")
					_fire(running, _choose(follow.options))
			else:
				running.pending.append(follow)
		if running.pending.is_empty() and not running.get("phone_pending", false):
			_finish(running)
			_active.remove_at(index)
	for kind in ["stock", "crypto", "market"]:
		var rate: float = {"stock": STOCK_STARTS_PER_DAY, "crypto": CRYPTO_STARTS_PER_DAY, "market": MARKET_STARTS_PER_DAY}[kind]
		if _rng.randf() < 1.0 - exp(-rate * _start_mult * delta_days):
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
		for asset in market.assets():
			if not _matches(asset, arc.targets) or (not market_scope and asset.kind != kind):
				continue
			if not _busy(asset.symbol):
				matches.append(asset.symbol)
		if matches.is_empty():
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
	if arc.has("tip"):
		var tip: Dictionary = arc.tip
		var sender := _variant(tip.get("from", market.flavor.get("tip_senders", [])))
		if sender.is_empty(): sender = "Unknown number"
		var tip_id := "%s:%s" % [arc.id, str(_time)]
		market.news.emit({"day": market.day, "headline": _fill(_variant(tip.text), market.asset(symbols[0])), "body": "", "symbols": PackedStringArray(symbols), "tone": "tip", "from": sender, "tip_id": tip_id, "tip_status": "pending"})
		running.pending.append({"due": _time + float(tip.lead_days), "tip_real": _rng.randf() < float(tip.accuracy), "from": sender, "tip_id": tip_id})
		if float(tip.lead_days) == 0.0: _resolve_tip(running, running.pending.pop_back())
	else:
		_fire(running, arc.start)
	if running.pending.is_empty() and not running.get("phone_pending", false):
		_finish(running)
		_active.erase(running)


func choose_phone_call(arc_id: String, step_id: String) -> bool:
	for running: Dictionary in _active:
		if running.get("id") != arc_id or not running.get("phone_pending", false):
			continue
		var arc: Dictionary = _arcs.get(arc_id, {})
		var call: Dictionary = arc.get("phone_call", {})
		for choice: Dictionary in call.get("choices", []):
			if String(choice.get("step", "")) != step_id or not arc.steps.has(step_id):
				continue
			running.erase("phone_pending")
			running.pending.clear()
			_fire(running, step_id)
			if running.pending.is_empty():
				_finish(running)
				_active.erase(running)
			return true
	return false


func has_pending_phone_call(arc_id: String) -> bool:
	for running: Dictionary in _active:
		if running.get("id") == arc_id and bool(running.get("phone_pending", false)):
			return true
	return false


func _resolve_tip(running: Dictionary, follow: Dictionary) -> void:
	var market = _market.get_ref()
	if follow.tip_real:
		running["tip_id"] = follow.tip_id
		running["tip_actionable"] = _arcs[running.id].steps.values().any(func(step): return not step.get("effect", {}).is_empty())
		_fire(running, _arcs[running.id].start)
		running.erase("tip_id")
		running.erase("tip_actionable")
	else:
		var lines: Array = market.flavor.get("tip_busted", [])
		if _arcs[running.id].targets.get("scope") == "market":
			lines = lines.filter(func(text): return "{SYMBOL}" not in str(text))
		var line := _variant(lines)
		if line.is_empty(): line = "that tip went nowhere" if _arcs[running.id].targets.get("scope") == "market" else "that {SYMBOL} tip went nowhere"
		line = _fill(line.replace("{FROM}", str(follow["from"])), market.asset(running.symbols[0]))
		market.news.emit({"day": market.day, "headline": line, "body": "", "symbols": PackedStringArray(running.symbols), "tone": "tip", "from": follow["from"], "tip_id": follow.tip_id, "tip_status": "fake"})


func forget_symbol(symbol: String) -> void:
	# Keep the runner array stable if a rug happens inside _fire()/tick().
	for running in _active:
		running.symbols.erase(symbol)
		if running.symbols.is_empty():
			running.pending.clear()
			running.erase("phone_pending")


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
	var item: Dictionary = {}
	for symbol in running.symbols.duplicate():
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
		var arc: Dictionary = _arcs.get(running.id, {})
		item = {"day": market.day, "headline": _fill(_variant(step.headline), subject), "body": _fill(_variant(step.get("body", "")), subject), "symbols": symbols, "tone": tone, "tip_id": running.get("tip_id", ""), "tip_status": "real" if running.has("tip_id") else "", "tip_actionable": running.get("tip_actionable", false), "arc_id": running.id}
		if arc.has("phone_call") and step_id == arc.get("start"):
			item["phone_call"] = arc.phone_call.duplicate(true)
		if arc.has("cutscene") and step_id == arc.get("start"):
			item["cutscene"] = arc.cutscene.duplicate(true)
		if arc.has("phone_call") and step_id == arc.get("start") and not symbols.is_empty():
			# Set before synchronous observers render the card.
			running["phone_pending"] = true
	var arc_for_step: Dictionary = _arcs.get(running.id, {})
	if arc_for_step.has("phone_call") and step_id == arc_for_step.get("start"):
		if not running.symbols.is_empty():
			running["phone_pending"] = true
	if not symbols.is_empty():
		market.news.emit(item)
	if not running.symbols.is_empty():
		for follow in step.get("next", []):
			running.pending.append({"due": _time + float(follow.after_days), "options": follow.options.duplicate(true)})


func to_save() -> Dictionary:
	return {"time": _time, "active": _active.duplicate(true), "cooldowns": _cooldowns.duplicate(true)}


func from_save(data: Dictionary) -> void:
	if _number(data.get("time")):
		_time = maxf(0.0, float(data.time))
	_active.clear()
	if data.get("active") is Array:
		for running in data.active:
			if not running is Dictionary or not _arcs.has(running.get("id")) or not running.get("symbols") is Array or not running.get("pending") is Array:
				continue
			var symbols: Array = []
			for symbol in running.symbols:
				if symbol is String and not _market.get_ref().asset(symbol).is_empty() and not _busy(symbol) and not symbols.has(symbol):
					symbols.append(symbol)
			var pending: Array = []
			for follow in running.pending:
				if follow is Dictionary and _number(follow.get("due")) and follow.get("tip_real") is bool and follow.get("tip_id") is String and follow.get("from") is String and _arcs[running.id].has("tip"):
					pending.append(follow.duplicate(true))
					continue
				if not follow is Dictionary or not _number(follow.get("due")) or not follow.get("options") is Array or follow.options.is_empty():
					continue
				var valid := true
				var total := 0.0
				for option in follow.options:
					if not option is Dictionary or not _number(option.get("chance")) or float(option.chance) < 0 or float(option.chance) > 1 or not option.get("step") is String or not _arcs[running.id].steps.has(option.step):
						valid = false
						break
					total += float(option.chance)
				if valid and absf(total - 1.0) <= 0.0001:
					pending.append(follow.duplicate(true))
			if not symbols.is_empty() and (not pending.is_empty() or bool(running.get("phone_pending", false))):
				if bool(running.get("phone_pending", false)) and not _arcs[running.id].has("phone_call"):
					continue
				var restored := {"id": running.id, "symbols": symbols, "pending": pending}
				if bool(running.get("phone_pending", false)):
					restored["phone_pending"] = true
				_active.append(restored)
	_cooldowns.clear()
	if data.get("cooldowns") is Dictionary:
		for id in data.cooldowns:
			if _arcs.has(id) and _number(data.cooldowns[id]):
				_cooldowns[id] = maxf(0.0, float(data.cooldowns[id]))


func _number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value))
