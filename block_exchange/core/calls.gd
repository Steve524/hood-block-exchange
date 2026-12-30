extends RefCounted
## Standalone phone-call scheduler. Market is duck-typed and only used for assets,
## effects and news. Pre-choice state is intentionally not checkpointed.
signal rang(call: Dictionary)
signal ended(token: int)

const RING_SECONDS := 25.0
const ANSWER_SECONDS := 45.0
const SCENE_SECONDS := 20.0
var _calls: Array[Dictionary] = []
var _market
var _rng: RandomNumberGenerator
var _time := 0.0
var _real_time := 0.0
var _next_due := 0.2
var _token := 0
var _heard := {}
var _active: Dictionary = {}
var _later: Array[Dictionary] = []
var _participants: Array[String] = []
var _last_id := ""

func setup(calls: Array, market, rng) -> void:
	_calls.clear()
	_market = market
	_rng = rng
	_time = 0.0
	_next_due = _rng.randf_range(0.15, 0.30) if _rng else 0.2
	_token = 0
	_last_id = ""
	_heard.clear()
	_active.clear()
	_later.clear()
	for source in calls:
		if source is Dictionary:
			var row: Dictionary = source.duplicate(true)
			row.erase("real")
			_calls.append(row)

func set_participants(accounts: Array[String]) -> void:
	_participants = accounts
	if _active.get("status") == "ringing":
		_check_hangups()

func _check_hangups() -> void:
	for account in _participants:
		if not _active.hangups.has(account):
			return
	if not _active.hangups.is_empty():
		ignore(_active.token)

func tick(delta_days: float, may_ring: bool = true, real_seconds: float = -1.0) -> void:
	if not is_finite(delta_days) or delta_days < 0.0: return
	_time += delta_days
	_real_time += real_seconds if real_seconds >= 0.0 else delta_days * 86400.0
	if not _active.is_empty() and _real_time >= float(_active.get("deadline", INF)):
		if _active.get("status") == "chosen": land(int(_active.get("token", -1)))
		else: ignore(int(_active.get("token", -1)))
	for i in range(_later.size() - 1, -1, -1):
		var later: Dictionary = _later[i]
		if float(later.due) <= _time + 0.000001:
			_later.remove_at(i)
			_apply_news(later.symbol, later.outcome)
	if not _active.is_empty() or not may_ring or _time < _next_due: return
	var available: Array[Dictionary] = []
	for call in _calls:
		if _heard.has(String(call.get("id", ""))): continue
		var symbol := _resolve_symbol(call)
		if symbol.is_empty(): continue
		var asset: Dictionary = _market.asset(symbol)
		if asset.is_empty() or bool(asset.get("dead", false)) or bool(asset.get("halted", false)): continue
		available.append(call)
	if available.is_empty():
		# A dead or halted target must not permanently exhaust the call system.
		# Start a fresh pass, avoiding the last call when another call exists.
		_heard.clear()
		if _calls.size() > 1 and not _last_id.is_empty(): _heard[_last_id] = true
		_next_due = _time + _rng.randf_range(0.6, 1.0)
		return
	var selected: Dictionary = available[_rng.randi_range(0, available.size() - 1)]
	var symbol := _resolve_symbol(selected)
	_token += 1
	_last_id = String(selected.id)
	_active = {"token": _token, "id": String(selected.id), "symbol": symbol, "status": "ringing", "owner": "", "started": _time, "deadline": _real_time + RING_SECONDS, "hangups": {}}
	rang.emit({"token": _token, "id": String(selected.id)})

func answer(token: int, account: String) -> Dictionary:
	if _active.is_empty() or int(_active.get("token", -1)) != token: return {"ok": false, "error": "That call is no longer ringing."}
	if String(_active.get("status", "")) != "ringing": return {"ok": false, "error": "That call was already answered."}
	if account.is_empty(): return {"ok": false, "error": "A player account is required."}
	if _active.hangups.has(account): return {"ok": false, "error": "You hung up on this call."}
	var call := _call_by_id(String(_active.id))
	if call.is_empty(): return {"ok": false, "error": "Unknown call."}
	_active.status = "choosing"
	_active.owner = account
	_active.deadline = _real_time + ANSWER_SECONDS
	return {"ok": true, "id": String(call.id), "symbol": String(_active.symbol)}

func view_for(account: String) -> Dictionary:
	if _active.is_empty() or _active.hangups.has(account): return {}
	if _active.status != "ringing" and _active.owner != account: return {}
	return view(_active.token)

func view(token: int) -> Dictionary:
	if _active.is_empty() or int(_active.get("token", -1)) != token: return {}
	var status := String(_active.get("status", ""))
	if status == "ringing":
		return {"token": token, "status": status}
	var call := _call_by_id(String(_active.id))
	if call.is_empty(): return {}
	var labels: Array = []
	for choice in call.get("choices", []): labels.append({"label": choice.get("label", "")})
	var result := {"token": token, "id": String(call.get("id", "")), "status": status,
		"caller": call.get("caller", ""), "place": call.get("place", ""),
		"opener": call.get("opener", ""), "choices": labels}
	if status == "chosen":
		var choice_index := int(_active.get("choice", -1))
		if choice_index >= 0 and choice_index < call.get("choices", []).size():
			result["choice"] = choice_index
			result["reply"] = String(call.choices[choice_index].get("reply", ""))
	return result

func tape(token: int) -> Dictionary:
	if _active.is_empty() or int(_active.get("token", -1)) != token or _active.get("status") != "chosen": return {}
	var call := _call_by_id(String(_active.id))
	if call.is_empty(): return {}
	var choice_index := int(_active.get("choice", -1))
	if choice_index < 0 or choice_index >= call.get("choices", []).size(): return {}
	var choice: Dictionary = call.choices[choice_index]
	var outcome: Dictionary = choice.get(String(_active.get("outcome", "main")), {})
	var effect: Dictionary = outcome.get("effect", {}) if outcome.get("effect") is Dictionary else {}
	var asset: Dictionary = _market.asset(String(_active.get("symbol", "")))
	return {"symbol": String(_active.get("symbol", "")), "name": String(asset.get("name", "")),
		"pct": float(effect.get("jump", 0.0)) * 100.0, "jump": float(effect.get("jump", 0.0)),
		"headline": _fill(String(outcome.get("headline", "")), asset), "body": _fill(String(outcome.get("body", "")), asset),
		"twist": String(_active.get("outcome", "")) == "twist", "shots": choice.get("shots", []).duplicate(true),
		"reply": String(choice.get("reply", ""))}

func choose(token: int, account: String, index: int, timeout: float = SCENE_SECONDS) -> Dictionary:
	if _active.is_empty() or int(_active.get("token", -1)) != token: return {"ok": false, "error": "That call is no longer active."}
	if _active.get("status") != "choosing" or String(_active.get("owner")) != account: return {"ok": false, "error": "You do not own this call."}
	var call := _call_by_id(String(_active.id))
	if call.is_empty() or index < 0 or index >= call.get("choices", []).size(): return {"ok": false, "error": "Invalid choice."}
	var outcome := "main" if _rng.randf() < 0.8 else "twist"
	_active.status = "chosen"
	_active.choice = index
	_active.outcome = outcome
	# Keep the reply and reel on screen before the host applies the effect.
	_active.deadline = _real_time + timeout
	return {"ok": true, "outcome": outcome, "reply": String(call.choices[index].get("reply", "")), "shots": call.choices[index].get("shots", []).duplicate(true)}

func land(token: int) -> void:
	if _active.is_empty() or int(_active.get("token", -1)) != token: return
	if _active.get("status") != "chosen" or bool(_active.get("landed", false)): return
	var call := _call_by_id(String(_active.id))
	if call.is_empty(): return
	var choice: Dictionary = call.choices[int(_active.choice)]
	var outcome: Dictionary = choice.get(String(_active.outcome), {})
	_apply_news(String(_active.symbol), outcome)
	_active.landed = true
	_heard[String(call.id)] = true
	_schedule_later(String(_active.symbol), call.get("later", {}), outcome)
	_active.clear()
	ended.emit(token)
	_next_due = _time + _rng.randf_range(0.6, 1.0)

func hangup(token: int, account: String) -> void:
	if _active.is_empty() or int(_active.get("token", -1)) != token: return
	if _active.status == "choosing" and _active.owner == account:
		ignore(token)
	elif _active.status == "ringing" and not account.is_empty():
		_active.hangups[account] = true
		_check_hangups()

func ignore(token: int) -> void:
	if _active.is_empty() or int(_active.get("token", -1)) != token: return
	var call := _call_by_id(String(_active.id))
	if call.is_empty(): _active.clear(); return
	_apply_news(String(_active.symbol), call.get("ignored", {}))
	_heard[String(call.id)] = true
	_active.clear()
	ended.emit(token)
	_next_due = _time + _rng.randf_range(0.6, 1.0)

func to_save() -> Dictionary:
	# A host autosave must not cut short a remote player's scene. Keep the
	# already rolled choice with the pre-effect market until it actually lands.
	var pending := {}
	if _active.get("status") == "chosen":
		pending = {"id": _active.id, "symbol": _active.symbol, "status": "chosen",
			"choice": _active.choice, "outcome": _active.outcome}
	return {"time": _time, "real_time": _real_time, "next_due": _next_due,
		"heard": _heard.duplicate(), "later": _later.duplicate(true), "active": pending}

func from_save(data: Dictionary) -> void:
	_active.clear()
	_later.clear()
	_heard.clear()
	if not data is Dictionary: return
	_time = maxf(0.0, float(data.get("time", 0.0))) if _number(data.get("time")) else 0.0
	_real_time = maxf(0.0, float(data.get("real_time", 0.0))) if _number(data.get("real_time")) else 0.0
	_next_due = maxf(_time, float(data.get("next_due", _time + 0.2))) if _number(data.get("next_due")) else _time + 0.2
	if data.get("heard") is Dictionary: _heard = data.heard.duplicate()
	if data.get("later") is Array:
		for row in data.later:
			if row is Dictionary and _number(row.get("due")) and row.get("symbol") is String and row.get("outcome") is Dictionary: _later.append(row.duplicate(true))
	var active: Variant = data.get("active")
	if not active is Dictionary or not active.get("id") is String: return
	if active.get("landed") == true:
		_heard[active.id] = true
		return
	if active.get("status") != "chosen" or not active.get("symbol") is String: return
	if not _number(active.get("choice")) or int(active.choice) not in [0, 1]: return
	if active.get("outcome") not in ["main", "twist"] or _heard.has(active.id): return
	var call := _call_by_id(active.id)
	if call.get("choices", []).size() <= int(active.choice) or _market.asset(active.symbol).is_empty(): return
	_token += 1
	_active = {"token": _token, "status": "chosen", "id": active.id, "symbol": active.symbol,
		"choice": int(active.choice), "outcome": active.outcome, "owner": "", "hangups": {}}
	land(_token)

func _resolve_symbol(call: Dictionary) -> String:
	if call.get("symbol") is String and not String(call.symbol).is_empty():
		var direct := String(call.symbol)
		var asset: Dictionary = _market.asset(direct)
		return direct if not asset.is_empty() and not asset.get("dead", false) and not asset.get("halted", false) else ""
	if call.get("sector") is String:
		var matches: Array[String] = []
		for asset in _market.assets():
			if asset.get("sector") == call.sector and not asset.get("dead", false) and not asset.get("halted", false): matches.append(String(asset.symbol))
		return String(matches[_rng.randi_range(0, matches.size() - 1)]) if not matches.is_empty() else ""
	return ""

func _call_by_id(id: String) -> Dictionary:
	for call in _calls:
		if String(call.get("id", "")) == id: return call
	return {}

func _apply_news(symbol: String, outcome: Dictionary) -> void:
	if outcome.is_empty(): return
	if _market.asset(symbol).is_empty() or _market.asset(symbol).get("dead", false): return
	_market.apply_effect(symbol, outcome.get("effect", {}))
	var asset: Dictionary = _market.asset(symbol)
	var jump := float(outcome.get("effect", {}).get("jump", 0.0))
	_market.news.emit({"day": _market.day, "headline": _fill(String(outcome.get("headline", "")), asset), "body": _fill(String(outcome.get("body", "")), asset), "symbols": PackedStringArray([symbol]), "tone": "good" if jump > 0 else ("bad" if jump < 0 else "wild")})

func _schedule_later(symbol: String, later: Variant, outcome: Dictionary) -> void:
	if not later is Dictionary or not _number(later.get("after_days")): return
	var key := "up" if _rng.randf() < 0.5 else "down"
	var selected: Variant = later.get(key)
	if selected is Dictionary: _later.append({"due": _time + float(later.after_days), "symbol": symbol, "outcome": selected.duplicate(true)})

func _fill(text: String, asset: Dictionary) -> String:
	return text.replace("{SYMBOL}", str(asset.get("symbol", ""))).replace("{NAME}", str(asset.get("name", ""))).replace("{CEO}", str(asset.get("ceo", asset.get("founder", "the founder")))).replace("{SECTOR}", str(asset.get("sector", "the block")))

func _number(value: Variant) -> bool: return (value is int or value is float) and is_finite(float(value))

