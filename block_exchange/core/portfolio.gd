extends RefCounted

## Pure ledger. A buy's dollars include its fee; basis includes that fee too.
## Supply the roster once so fees never have to guess an asset's kind.
var _kinds: Dictionary = {}
var _positions: Dictionary = {}
var _realized := 0.0
var _dividends := 0
var _dividend_carry := 0.0
var _best := 0.0
var _worst := 0.0
var _trades := 0
var _closed := 0
var _leveraged: Dictionary = {}
var _next_lev_id := 1
# The caller supplies the game day; the ledger stays independent of the clock.
var current_day := 0


func setup(assets: Array) -> void:
	_kinds.clear()
	for row: Variant in assets:
		if row is Dictionary and row.get("kind") in ["stock", "crypto"]:
			_kinds[String(row.get("symbol", ""))] = String(row["kind"])


func buy(symbol: String, dollars: int, price: float) -> Dictionary:
	if not _kinds.has(symbol):
		return _error("Unknown asset.")
	if dollars <= 0 or not is_finite(price) or price <= 0.0:
		return _error("Enter a positive amount and price.")
	var fee := _fee(symbol, float(dollars))
	if float(dollars) <= fee:
		return _error("Amount must cover the trading fee.")
	var shares := (float(dollars) - fee) / price
	if not is_finite(shares) or shares <= 0.0:
		return _error("Invalid share amount.")
	var row: Dictionary = _positions.get(symbol, {"shares": 0.0, "cost_basis": 0.0})
	row["shares"] = float(row["shares"]) + shares
	row["cost_basis"] = float(row["cost_basis"]) + float(dollars)
	_positions[symbol] = row
	_trades += 1
	return {"ok": true, "shares": shares, "fee": fee, "error": ""}

## Credit mined coin without counting it as a player trade or trophy event.
## The caller has already converted the silo balance at the live market quote.
func credit_mined(symbol: String, shares: float, value: float) -> Dictionary:
	if not _kinds.has(symbol) or _kinds[symbol] != "crypto": return _error("Mined asset is unavailable.")
	if not is_finite(shares) or not is_finite(value) or shares <= 0.0 or value <= 0.0:
		return _error("Mined coin is invalid.")
	var row: Dictionary = _positions.get(symbol, {"shares": 0.0, "cost_basis": 0.0})
	row["shares"] = float(row["shares"]) + shares
	row["cost_basis"] = float(row["cost_basis"]) + value
	_positions[symbol] = row
	return {"ok": true, "shares": shares, "value": value, "error": ""}


func sell(symbol: String, shares: float, price: float) -> Dictionary:
	if not _positions.has(symbol) or not _kinds.has(symbol):
		return _error("You do not own this asset.")
	var row: Dictionary = _positions[symbol]
	var owned := float(row["shares"])
	if not is_finite(shares) or not is_finite(price) or shares <= 0.0 or price <= 0.0:
		return _error("Enter a positive amount and price.")
	if shares > owned and not is_equal_approx(shares, owned):
		return _error("You do not own that many shares.")
	shares = minf(shares, owned)
	var gross := shares * price
	if not is_finite(gross):
		return _error("Invalid sale amount.")
	var fee := _fee(symbol, gross)
	if gross < fee:
		# Dust: only a full close is allowed, and it pays nothing.
		if shares < owned and not is_equal_approx(shares, owned):
			return _error("Sale must cover the trading fee.")
		fee = gross
	var basis := float(row["cost_basis"]) * (shares / owned)
	var proceeds := gross - fee
	var profit := proceeds - basis
	row["shares"] = owned - shares
	row["cost_basis"] = maxf(0.0, float(row["cost_basis"]) - basis)
	if float(row["shares"]) <= 0.0:
		_positions.erase(symbol)
	_record_profit(profit)
	_trades += 1
	return {"ok": true, "proceeds": proceeds, "fee": fee, "profit": profit, "error": ""}


func holdings() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var symbols := _positions.keys()
	symbols.sort()
	for symbol: String in symbols:
		var row: Dictionary = _positions[symbol]
		out.append({"symbol": symbol, "shares": float(row["shares"]),
			"cost_basis": float(row["cost_basis"]),
			"avg_price": float(row["cost_basis"]) / float(row["shares"])})
	return out


func value(market) -> float:
	if not is_instance_valid(market) or not market.has_method("price"):
		return 0.0
	var total := 0.0
	for row: Dictionary in holdings():
		var price: Variant = market.call("price", row["symbol"])
		if (price is float or price is int) and is_finite(float(price)) and float(price) > 0.0:
			total += float(row["shares"]) * float(price)
	for row: Dictionary in lev_positions():
		total += lev_value(String(row.id), float(market.call("price", row.symbol)))
	return total


func open_lev(symbol: String, margin: int, lev: int, side: int, price: float) -> Dictionary:
	if not _kinds.has(symbol):
		return _error("Unknown asset.")
	if margin <= 0 or lev not in [2, 5, 10] or side not in [-1, 1] or not is_finite(price) or price <= 0.0:
		return _error("Choose a positive margin, 2x/5x/10x and LONG or SHORT.")
	var fee := _fee(symbol, float(margin) * lev)
	if float(margin) <= fee:
		return _error("Margin must cover the opening fee.")
	# Same asset, side and leverage stacks into one position. The blended entry
	# keeps the combined value equal to the two positions' sum at every price.
	for row: Dictionary in _leveraged.values():
		if row.symbol == symbol and int(row.side) == side and int(row.lev) == lev:
			var added := float(margin) - fee
			var total := float(row.margin) + added
			row.entry = total / (float(row.margin) / float(row.entry) + added / price)
			row.margin = total
			row.cost_basis = float(row.cost_basis) + float(margin)
			_trades += 1
			return {"ok": true, "id": row.id, "fee": fee, "stacked": true, "error": ""}
	var id := "lev_%d" % _next_lev_id
	_next_lev_id += 1
	_leveraged[id] = {"id": id, "symbol": symbol, "margin": float(margin) - fee,
		"cost_basis": float(margin), "lev": lev, "side": side, "entry": price,
		"opened_day": current_day}
	_trades += 1
	return {"ok": true, "id": id, "fee": fee, "error": ""}


func close_lev(id: String, price: float) -> Dictionary:
	if not _leveraged.has(id):
		return _error("This position is already closed.")
	if not is_finite(price) or price < 0.0:
		return _error("The market price is unavailable.")
	var row: Dictionary = _leveraged[id]
	var gross := lev_value(id, price)
	if not is_finite(gross):
		return _error("Invalid position value.")
	var fee := minf(gross, _fee(String(row.symbol), float(row.margin) * int(row.lev)))
	var payout := gross - fee
	var profit := payout - float(row.cost_basis)
	_leveraged.erase(id)
	_record_profit(profit)
	_trades += 1
	return {"ok": true, "id": id, "symbol": row.symbol, "margin": row.cost_basis,
		"side": row.side, "lev": row.lev, "payout": payout, "fee": fee, "profit": profit, "error": ""}


func lev_positions() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for row: Dictionary in _leveraged.values():
		out.append(row.duplicate(true))
	return out


func lev_value(id: String, price: float) -> float:
	if not _leveraged.has(id) or not is_finite(price) or price < 0.0:
		return 0.0
	var row: Dictionary = _leveraged[id]
	# Price zero settles rugs, including the short's natural maximum return.
	return maxf(0.0, float(row.margin) * (1.0 + int(row.lev) * int(row.side) * (price / float(row.entry) - 1.0)))


func liquidations(market) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not is_instance_valid(market) or not market.has_method("asset"):
		return out
	for row: Dictionary in lev_positions():
		var asset: Dictionary = market.call("asset", row.symbol)
		# Rugs settle separately so winning shorts still receive their payout.
		if asset.is_empty() or asset.get("halted", false) or asset.get("dead", false):
			continue
		var price := _number(asset.get("price"), -1.0)
		if price < 0.0:
			continue
		if lev_value(String(row.id), price) <= float(row.margin) * 0.1 + 0.000000001:
			_leveraged.erase(row.id)
			_record_profit(-float(row.cost_basis))
			_trades += 1
			out.append({"id": row.id, "symbol": row.symbol, "loss": row.cost_basis})
	return out


func charge_vig() -> int:
	var total := 0.0
	for row: Dictionary in _leveraged.values():
		var vig := float(row.margin) * int(row.lev) * 0.005
		row.margin = maxf(0.0, float(row.margin) - vig)
		total += vig
	return int(ceil(total))


func pay_dividends(market) -> int:
	if not is_instance_valid(market) or not market.has_method("asset"):
		return 0
	var total := _dividend_carry
	for row: Dictionary in holdings():
		var asset: Variant = market.call("asset", row["symbol"])
		if not asset is Dictionary or asset.get("class", "") != "dividend" or asset.get("dead", false):
			continue
		var price := float(asset.get("price", 0.0))
		var rate := float(asset.get("dividend", 0.0))
		if is_finite(price) and is_finite(rate) and price > 0.0 and rate > 0.0:
			total += float(row["shares"]) * price * rate
	var payout := int(floor(total))
	_dividend_carry = total - float(payout)
	_dividends += payout
	return payout


func on_dead(symbol: String) -> void:
	if not _positions.has(symbol):
		return
	_record_profit(-float(_positions[symbol]["cost_basis"]))
	_positions.erase(symbol)


func stats() -> Dictionary:
	return {"realized_profit": _realized, "dividends_earned": _dividends,
		"best_trade": _best, "worst_trade": _worst, "trades": _trades,
		"leveraged_positions": _leveraged.size()}


func to_save() -> Dictionary:
	return {"version": 2, "kinds": _kinds.duplicate(), "holdings": holdings(),
		"stats": stats(), "closed": _closed, "dividend_carry": _dividend_carry,
		"leverage": lev_positions(), "next_lev_id": _next_lev_id, "lev_day": current_day}


func from_save(data: Dictionary) -> void:
	_positions.clear()
	_leveraged.clear()
	var kinds: Variant = data.get("kinds", {})
	if kinds is Dictionary:
		for symbol: Variant in kinds:
			if symbol is String and kinds[symbol] in ["stock", "crypto"]:
				_kinds[symbol] = kinds[symbol]
	var rows: Variant = data.get("holdings", [])
	if rows is Array:
		for row: Variant in rows:
			if not row is Dictionary or not row.get("symbol") is String:
				continue
			var shares := _number(row.get("shares"), 0.0)
			var basis := _number(row.get("cost_basis"), -1.0)
			if shares > 0.0 and basis >= 0.0 and _kinds.has(row["symbol"]):
				_positions[row["symbol"]] = {"shares": shares, "cost_basis": basis}
	var saved: Variant = data.get("stats", {})
	if not saved is Dictionary:
		saved = {}
	_realized = _number(saved.get("realized_profit"), 0.0)
	_dividends = maxi(0, int(_number(saved.get("dividends_earned"), 0.0)))
	_best = _number(saved.get("best_trade"), 0.0)
	_worst = _number(saved.get("worst_trade"), 0.0)
	_trades = maxi(0, int(_number(saved.get("trades"), 0.0)))
	_closed = maxi(0, int(_number(data.get("closed"), 0.0)))
	_dividend_carry = clampf(_number(data.get("dividend_carry"), 0.0), 0.0, 0.999999999)
	_next_lev_id = maxi(1, int(_number(data.get("next_lev_id"), 1.0)))
	current_day = maxi(0, int(_number(data.get("lev_day"), 0.0)))
	var leverage: Variant = data.get("leverage", [])
	if leverage is Array:
		for row: Variant in leverage:
			if not row is Dictionary or not row.get("id") is String or not _kinds.has(row.get("symbol")):
				continue
			var margin := _number(row.get("margin"), -1.0)
			var basis := _number(row.get("cost_basis"), -1.0)
			var entry := _number(row.get("entry"), 0.0)
			var lev := _number(row.get("lev"), 0.0)
			var side := _number(row.get("side"), 0.0)
			if margin < 0.0 or basis < margin or entry <= 0.0 or lev not in [2.0, 5.0, 10.0] or side not in [-1.0, 1.0]:
				continue
			var id := String(row.id)
			if not id.begins_with("lev_") or not id.trim_prefix("lev_").is_valid_int():
				continue
			_leveraged[id] = {"id": id, "symbol": String(row.symbol), "margin": margin,
				"cost_basis": basis, "lev": int(lev), "side": int(side), "entry": entry,
				"opened_day": maxi(0, int(_number(row.get("opened_day"), 0.0)))}
			_next_lev_id = maxi(_next_lev_id, int(id.trim_prefix("lev_")) + 1)


func _fee(symbol: String, amount: float) -> float:
	return maxf(1.0, amount * (0.015 if _kinds.get(symbol) == "crypto" else 0.005))


func _record_profit(profit: float) -> void:
	_realized += profit
	_best = profit if _closed == 0 else maxf(_best, profit)
	_worst = profit if _closed == 0 else minf(_worst, profit)
	_closed += 1


func _number(value: Variant, fallback: float) -> float:
	if (value is float or value is int) and is_finite(float(value)):
		return float(value)
	return fallback


func _error(message: String) -> Dictionary:
	return {"ok": false, "shares": 0.0, "proceeds": 0.0, "payout": 0.0, "id": "", "fee": 0.0, "profit": 0.0, "error": message}
