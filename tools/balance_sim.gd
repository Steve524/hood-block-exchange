extends SceneTree
## Run from the repository root: godot --headless --path . -s tools/balance_sim.gd
## No game, wallet, save or network dependencies; production engines and JSON only.
const Content = preload("../block_exchange/core/content.gd")
const Market = preload("../block_exchange/core/market.gd")
const Portfolio = preload("../block_exchange/core/portfolio.gd")
const Farm = preload("../block_exchange/core/farm.gd")
const DAYS := 30
const SEEDS := 50
const TICKS := 180 # 720 game seconds / main.gd's four-second timer.
const CAPITAL := 10000
const NAMES := ["Dividend hold", "All-stock index", "Real-tip oracle", "All tips blindly", "5x growth longs"]
var messages: Array[Dictionary] = []

func _initialize() -> void:
	var initial_hash := _content_hash()
	var content: Dictionary = Content.load_dir("res://block_exchange/data")
	if not content.errors.is_empty():
		push_error(str(content.errors))
		quit(1)
		return
	var samples: Array = [[], [], [], [], []]
	var trade_counts := [0, 0, 0, 0, 0]
	for seed_id in range(1, SEEDS + 1):
		var market = Market.new()
		market.setup(content, seed_id)
		market.new_day(1)
		market.news.connect(func(item: Dictionary): messages.append(item.duplicate(true)))
		var books: Array = []
		for i in NAMES.size():
			var ledger = Portfolio.new()
			ledger.setup(market.assets())
			books.append({"p": ledger, "cash": CAPITAL, "tips": {}, "exits": {}})
		_buy_basket(books[0], market, "dividend")
		_buy_basket(books[1], market, "stock")
		_open_growth(books[4], market)
		for elapsed in DAYS:
			for tick_id in TICKS:
				messages.clear()
				market.tick(TICKS)
				for book in books:
					_sweep(book, market)
				for i in [2, 3]:
					_tips(books[i], market, i == 2)
			# Mirror main.gd rollover: market first, then vig and dividends.
			market.new_day(elapsed + 2)
			for book in books:
				# Relaunches only rename symbols on rollover, so refresh kinds once/day.
				book.p.setup(market.assets())
				book.p.current_day = elapsed + 2
				_sweep(book, market)
				book.p.charge_vig() # deducted inside margin; never double-charge cash.
				book.cash += book.p.pay_dividends(market)
			_close_leverage(books[4], market)
			if elapsed + 1 < DAYS:
				_open_growth(books[4], market)
		for i in books.size():
			var book: Dictionary = books[i]
			_close_leverage(book, market, true)
			var terminal := float(book.cash)
			for row in book.p.holdings():
				var gross: float = row.shares * market.price(row.symbol)
				# Terminal liquidation value, including halted holdings at their frozen quote.
				var fee: float = maxf(1.0, gross * (0.015 if market.asset(row.symbol).kind == "crypto" else 0.005))
				terminal += floor(maxf(0.0, gross - fee))
			terminal += book.p.value(market) - _spot_value(book, market)
			samples[i].append((terminal / CAPITAL - 1.0) * 100.0)
			trade_counts[i] += int(book.p.stats().trades)
		if seed_id % 10 == 0: print("Completed seed %d/%d" % [seed_id, SEEDS])
	if initial_hash != _content_hash():
		push_error("Content changed during the simulation; rerun on stable data.")
		quit(1)
		return
	print("Content SHA-256: ", initial_hash)
	print("30 days; 50 paired seeds (1..50); 180 ticks/day; $10,000; normal speed")
	print("Farm payback simulation (50 seeds, 30 days, moving BCRST quote):")
	for mode in 3:
		print("  ", ["CHILL", "NORMAL", "COOKING"][mode], ": ", _farm_run(mode))
	print("| Strategy | Median | p10 | p90 | Mean trades |")
	print("| --- | ---: | ---: | ---: | ---: |")
	for i in NAMES.size():
		samples[i].sort()
		print("| %s | %+.2f%% | %+.2f%% | %+.2f%% | %.1f |" % [NAMES[i], _quantile(samples[i], 0.5), _quantile(samples[i], 0.1), _quantile(samples[i], 0.9), trade_counts[i] / float(SEEDS)])
	quit()

func _quantile(values: Array, q: float) -> float:
	var at := (values.size() - 1) * q
	return lerpf(float(values[int(floor(at))]), float(values[int(ceil(at))]), at - floor(at))

func _buy(book: Dictionary, market, symbol: String, amount: int) -> void:
	if amount <= 1 or not market.can_trade(symbol): return
	var result: Dictionary = book.p.buy(symbol, amount, market.price(symbol))
	if result.ok: book.cash -= amount

func _buy_basket(book: Dictionary, market, category: String) -> void:
	var assets: Array = market.assets().filter(func(a): return a.kind == "stock" if category == "stock" else a["class"] == category)
	var each := int(book.cash / assets.size())
	for asset in assets: _buy(book, market, asset.symbol, each)

func _open_growth(book: Dictionary, market) -> void:
	var eligible: Array = market.assets().filter(func(a): return a["class"] == "growth" and market.can_trade(a.symbol) and not market.mooning(a.symbol))
	if eligible.is_empty(): return
	var each := int(book.cash / eligible.size())
	for asset in eligible:
		var result: Dictionary = book.p.open_lev(asset.symbol, each, 5, 1, asset.price)
		if result.ok: book.cash -= each

func _close_leverage(book: Dictionary, market, terminal: bool = false) -> void:
	for row in book.p.lev_positions():
		if not terminal and not market.can_trade(row.symbol): continue
		var result: Dictionary = book.p.close_lev(row.id, market.price(row.symbol))
		if result.ok: book.cash += int(floor(result.payout))

func _spot_value(book: Dictionary, market) -> float:
	var total := 0.0
	for row in book.p.holdings(): total += row.shares * market.price(row.symbol)
	return total

func _sweep(book: Dictionary, market) -> void:
	for row in book.p.holdings():
		if market.asset(row.symbol).get("dead", false):
			book.p.on_dead(row.symbol)
	for row in book.p.lev_positions():
		if market.asset(row.symbol).get("dead", false):
			var result: Dictionary = book.p.close_lev(row.id, 0.0)
			if result.ok: book.cash += int(floor(result.payout))
	book.p.liquidations(market)

func _tips(book: Dictionary, market, oracle: bool) -> void:
	for item in messages:
		var id := str(item.get("tip_id", ""))
		var status := str(item.get("tip_status", ""))
		if id.is_empty(): continue
		if status == "pending":
			var real := not oracle
			# Deliberate oracle benchmark: inspect the engine's hidden pre-drawn truth.
			if oracle:
				for running in market._events._active:
					for follow in running.pending:
						if follow.get("tip_id") == id: real = bool(follow.get("tip_real", false))
			if not real: continue
			var symbols: Array = Array(item.get("symbols", []))
			var budget := mini(1000, int(book.cash))
			var each := int(budget / maxi(1, symbols.size()))
			for symbol in symbols:
				if not market.can_trade(symbol) or each <= 1: continue
				var before := _shares(book, symbol)
				_buy(book, market, symbol, each)
				var added := _shares(book, symbol) - before
				if added > 0:
					if not book.tips.has(id): book.tips[id] = []
					book.tips[id].append({"symbol": symbol, "shares": added})
		elif status in ["real", "fake"] and book.tips.has(id):
			# First headline already applied its effect; exit at the end-of-tick quote.
			book.exits[id] = book.tips[id]
			book.tips.erase(id)
	for id in book.exits.keys():
		var pending: Array = []
		for lot in book.exits[id]:
			if not market.can_trade(lot.symbol):
				if not market.asset(lot.symbol).get("dead", false): pending.append(lot)
				continue
			var result: Dictionary = book.p.sell(lot.symbol, minf(lot.shares, _shares(book, lot.symbol)), market.price(lot.symbol))
			if result.ok: book.cash += int(floor(result.proceeds))
		if pending.is_empty(): book.exits.erase(id)
		else: book.exits[id] = pending

func _shares(book: Dictionary, symbol: String) -> float:
	for row in book.p.holdings():
		if row.symbol == symbol: return float(row.shares)
	return 0.0


func _content_hash() -> String:
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	var files := DirAccess.get_files_at("res://block_exchange/data")
	files.sort()
	for file in files:
		if file.ends_with(".json"):
			hash.update(file.to_utf8_buffer())
			hash.update(FileAccess.get_file_as_bytes("res://block_exchange/data/" + file))
	return hash.finish().hex_encode()

func _farm_run(mode: int) -> Dictionary:
	var rows: Array[Dictionary] = []
	for tier: Dictionary in Farm.new().tiers():
		var paybacks: Array[float] = []
		var returns: Array[float] = []
		for seed in range(1, SEEDS + 1):
			var farm := Farm.new()
			farm.set_seed(seed)
			farm.set_mode(mode)
			farm.buy(String(tier.id))
			var spent := float(tier.price)
			var cash := 0.0
			var payback_day := 0.0
			var price := 39850.0
			for day_id in range(1, DAYS + 1):
				price *= 1.0 + sin(float(seed * 13 + day_id) * 0.37) * 0.025
				farm.advance(1, price)
				var coin := farm.collect()
				if coin.ok: cash += float(coin.coin) * price
				for row in farm.slots():
					if row.broken:
						var repair := farm.repair(row.slot)
						spent += float(repair.cost)
				if payback_day <= 0.0 and cash >= spent: payback_day = float(day_id)
			if payback_day <= 0.0: payback_day = float(DAYS) * spent / maxf(cash, 0.000001)
			paybacks.append(payback_day)
			returns.append(cash / spent)
		paybacks.sort(); returns.sort()
		rows.append({"id":String(tier.id), "payback_days":snappedf(_quantile(paybacks, 0.5), 0.1), "p10_days":snappedf(_quantile(paybacks, 0.1), 0.1), "p90_days":snappedf(_quantile(paybacks, 0.9), 0.1), "return_x":snappedf(_quantile(returns, 0.5), 0.001)})
	return {"mode": ["CHILL", "NORMAL", "COOKING"][mode], "rigs": rows}
