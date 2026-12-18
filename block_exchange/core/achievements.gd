extends RefCounted
## Rules consume successful ledger events and game time in fractional days.

const IDS := ["first_buy", "first_profit", "diamond_hands", "paper_hands", "rug_victim", "rug_dodger", "moon_rider", "dividend_king", "degen", "liquidated", "short_king", "whale", "tip_follower", "bag_holder"]
var _unlocked: Dictionary = {}
var _held: Dictionary = {}
var _sold: Dictionary = {}
var _tips: Dictionary = {}
var _flavor: Dictionary = {}
var _fresh: Array[String] = []


func setup(flavor: Dictionary) -> void:
	_flavor = flavor


func entries() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for id in IDS:
		var row := {"id": id, "title": id, "desc": id, "unlocked": _unlocked.has(id)}
		for text in _flavor.get("achievements", []):
			if text is Dictionary and text.get("id") == id:
				row.title = str(text.get("title", id))
				row.desc = str(text.get("desc", id))
		out.append(row)
	return out


func _unlock(id: String) -> void:
	if not _unlocked.has(id):
		_unlocked[id] = true
		_fresh.append(id)


func observe(kind: String, data: Dictionary, portfolio, market, now: float) -> Array[String]:
	_fresh.clear()
	var symbol := str(data.get("symbol", ""))
	if kind == "buy":
		_unlock("first_buy")
		if not _held.has(symbol): _held[symbol] = {"bought": now, "drawdown": false, "realized": 0.0}
		# Adding to a position resets the quick-sale clock conservatively.
		_held[symbol].bought = now
		for tip in _tips.values():
			if tip.symbols.has(symbol) and now >= float(tip.time) and now - float(tip.time) <= 0.25:
				tip["bought"] = true
				if tip.get("real", false): _unlock("tip_follower")
	elif kind == "sell":
		var profit := float(data.get("profit", 0))
		var closed := not _owns(portfolio, symbol)
		if profit > 0: _unlock("first_profit")
		if _held.has(symbol):
			_held[symbol]["realized"] = float(_held[symbol].get("realized", 0)) + profit
			if profit < 0 and now - float(_held[symbol].bought) < 1.0 / 24.0: _unlock("paper_hands")
			if closed and float(_held[symbol].realized) > 0 and _held[symbol].drawdown: _unlock("diamond_hands")
		var basis := float(data.get("proceeds", 0)) - profit
		if closed and basis > 0 and float(data.get("proceeds", 0)) >= basis * 10.0: _unlock("moon_rider")
		# Only a full exit counts as dodging; a $1 trim while still holding does not.
		if closed and market.asset(symbol).get("class") == "meme_coin": _sold[symbol] = now
		if closed: _held.erase(symbol)
	elif kind == "rug":
		if _owns(portfolio, symbol): _unlock("rug_victim")
		if not _owns(portfolio, symbol) and _sold.has(symbol) and now >= float(_sold[symbol]) and now - float(_sold[symbol]) <= 1.0: _unlock("rug_dodger")
		_held.erase(symbol)
		_sold.erase(symbol)
	elif kind == "tip":
		var id := str(data.get("tip_id", ""))
		if not id.is_empty():
			if data.get("tip_status") == "pending":
				_tips[id] = {"time": now, "symbols": Array(data.get("symbols", [])), "bought": false, "real": false}
			elif _tips.has(id):
				if data.get("tip_status") == "real" and data.get("tip_actionable", false):
					_tips[id]["real"] = true
					if _tips[id].bought: _unlock("tip_follower")
				else:
					_tips.erase(id)
	elif kind == "open_lev" and int(data.get("lev", 0)) == 10:
		_unlock("degen")
	elif kind == "liquidated":
		_unlock("liquidated")
	elif kind == "close_lev" and int(data.get("side", 0)) == -1 and float(data.get("profit", 0)) >= 2.0 * float(data.get("cost_basis", data.get("margin", INF))):
		_unlock("short_king")
	for row in portfolio.holdings():
		if market.asset(row.symbol).get("dead", false): continue
		if not _held.has(row.symbol): _held[row.symbol] = {"bought": now - 1.0, "drawdown": false, "realized": 0.0}
		var worth := float(row.shares) * float(market.price(row.symbol))
		var basis := float(row.cost_basis)
		if basis <= 0: continue
		# Under $100 the $1 minimum fee alone looks like a drawdown: ignore tiny positions.
		if basis >= 100.0 and worth <= basis * 0.5 and _held.has(row.symbol): _held[row.symbol].drawdown = true
		if worth <= basis * 0.1: _unlock("bag_holder")
	if float(portfolio.value(market)) > 1000000.0: _unlock("whale")
	if float(portfolio.stats().get("dividends_earned", 0)) >= 10000.0: _unlock("dividend_king")
	# Expired sale records cannot qualify for a future rug.
	for sold_symbol in _sold.keys():
		if now - float(_sold[sold_symbol]) > 1.0: _sold.erase(sold_symbol)
	for id in _tips.keys():
		var age := now - float(_tips[id].time)
		# A tip whose coin rugged during the lead never resolves: drop it after 2 days.
		if (_tips[id].get("real", false) and age > 0.25) or age > 2.0: _tips.erase(id)
	return _fresh.duplicate()


func _owns(portfolio, symbol: String) -> bool:
	for row in portfolio.holdings():
		if row.symbol == symbol: return true
	return false


func to_save() -> Dictionary:
	return {"unlocked": _unlocked.duplicate(), "held": _held.duplicate(true), "sold": _sold.duplicate(), "tips": _tips.duplicate(true)}


func from_save(data: Dictionary) -> void:
	_unlocked.clear()
	if data.get("unlocked") is Dictionary:
		for id in IDS:
			if data.unlocked.get(id) == true: _unlocked[id] = true
	_held.clear()
	_sold.clear()
	_tips.clear()
	if data.get("held") is Dictionary:
		for symbol in data.held:
			var row = data.held[symbol]
			if row is Dictionary and _number(row.get("bought")) and row.get("drawdown") is bool and _number(row.get("realized", 0.0)): _held[symbol] = row.duplicate()
	if data.get("sold") is Dictionary:
		for symbol in data.sold:
			if _number(data.sold[symbol]): _sold[symbol] = float(data.sold[symbol])
	if data.get("tips") is Dictionary:
		for id in data.tips:
			var row = data.tips[id]
			if row is Dictionary and _number(row.get("time")) and row.get("symbols") is Array and row.get("bought") is bool:
				_tips[id] = row.duplicate(true)


func _number(value: Variant) -> bool:
	return (value is float or value is int) and is_finite(float(value))
