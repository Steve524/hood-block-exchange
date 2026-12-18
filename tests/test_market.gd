extends RefCounted
## Deterministic price, clock, lifecycle, and persistence checks.

const Market = preload("../block_exchange/core/market.gd")
const Content = preload("../block_exchange/core/content.gd")


func _market():
	var market = Market.new()
	var content := Content.load_dir("res://tests/fixtures/engine_valid")
	content.arcs = []
	market.setup(content, 527)
	return market


func test_drift_scaling_and_positive_prices(t) -> void:
	var market = _market()
	var stock: Dictionary = market.asset("WNGZ")
	stock.volatility = 0.0
	stock.drift = 0.006
	for i in 1200:
		market.tick(120)
	t.near(market.price("WNGZ"), 100.0 * exp(0.006 * 10.0), 0.01, "daily drift scales by ticks")
	t.check(market.history("WNGZ", 1000).size() == 240, "tick history capped")
	stock.volatility = 5.0
	for i in 10000:
		market.tick(120)
		if market.price("WNGZ") <= 0 or not is_finite(market.price("WNGZ")):
			t.fail("random walk must stay positive and finite")
			break
	t.check(market.price("WNGZ") < 1000000000, "anchor contains long-session prices")


func test_stochastic_drift_mean(t) -> void:
	var total := 0.0
	for seed_value in 250:
		var market = Market.new()
		market.setup({"assets": [{"symbol": "TEST", "name": "Test", "kind": "stock", "class": "growth", "price": 100, "drift": 0.02, "volatility": 0.04}]}, seed_value)
		for tick_index in 120:
			market.tick(120)
		total += market.price("TEST")
	t.near(total / 250.0, 100.0 * exp(0.02), 0.7, "seed ensemble roughly follows expected drift")


func test_effect_expiration_and_halt(t) -> void:
	var market = _market()
	var stock: Dictionary = market.asset("WNGZ")
	stock.drift = 0.0
	stock.volatility = 0.0
	market.apply_effect("WNGZ", {"drift": 0.1, "days": 0.5})
	market.tick(4)
	t.check(market.price("WNGZ") > 100, "effect moves price")
	t.check(stock._effects.size() == 1, "effect lives for half day")
	market.tick(4)
	t.check(stock._effects.is_empty(), "effect expires after half day")
	var moved: float = market.price("WNGZ")
	market.apply_effect("WNGZ", {"halt_ticks": 2})
	t.check(not market.can_trade("WNGZ"), "halt blocks trading")
	market.apply_effect("WNGZ", {"jump": 0.5})
	market.tick(4)
	t.near(market.price("WNGZ"), moved, 0.000001, "halt freezes first tick and incoming jumps")
	t.check(not market.can_trade("WNGZ"), "halt still active")
	market.tick(4)
	t.near(market.price("WNGZ"), moved, 0.000001, "halt freezes full duration")
	t.check(market.can_trade("WNGZ"), "halt ends on schedule")
	market.apply_effect("WNGZ", {"jump": -10})
	t.check(market.price("WNGZ") >= 0.01, "non-meme floor survives jumps")


func test_rug_relaunch_and_daily_history(t) -> void:
	var market = _market()
	var posted: Array = []
	var changed: Array = []
	market.news.connect(func(item): posted.append(item))
	market.asset_changed.connect(func(symbol): changed.append(symbol))
	market.asset("DOGG").rug_chance = 1.0
	market.new_day(1)
	t.check(market.asset("DOGG").dead and not market.can_trade("DOGG"), "daily rug kills coin")
	t.check(market.price("DOGG") < 0.000001, "rug is near zero")
	market.asset("DOGG").rug_chance = 0.0
	market.new_day(4)
	t.check(not market.asset("CATZ").is_empty() and market.can_trade("CATZ"), "relaunch uses next identity in 1-3 days")
	t.check(market.asset("DOGG").is_empty(), "old identity is gone")
	t.check(posted.size() == 2 and changed.has("DOGG") and changed.has("CATZ"), "rug and relaunch emit notifications")
	market.new_day(70)
	t.check(market.day_history("WNGZ").size() == 60, "daily closes capped")
	market.apply_effect("WNGZ", {"jump": 0.25})
	t.near(float(market.asset("WNGZ").change_pct), 25.0, 0.00001, "daily change uses opening price")
	market.new_day(71)
	t.near(float(market.asset("WNGZ").change_pct), 0.0, 0.00001, "new day resets opening price")


func test_json_save_has_identical_future(t) -> void:
	var market = _market()
	market.apply_effect("WNGZ", {"drift": 0.1, "days": 2, "halt_ticks": 4})
	market.apply_effect("DOGG", {"rug": true})
	for i in 10:
		market.tick(120)
	var restored = Market.new()
	restored.from_save(JSON.parse_string(JSON.stringify(market.to_save())))
	for i in 400:
		market.tick(120)
		restored.tick(120)
		if i % 120 == 0:
			market.new_day(1 + i / 120)
			restored.new_day(1 + i / 120)
	t.check(JSON.stringify(market.to_save()) == JSON.stringify(restored.to_save()), "JSON save restores prices, histories, effects, dead coins and RNG exactly")



func test_moon_is_a_multi_tick_pump(t) -> void:
	var market = _market()
	var coin: Dictionary = market.asset("DOGG")
	coin.moon_chance = 1.0
	coin.volatility = 0.0
	var initial: float = market.price("DOGG")
	var posted: Array = []
	market.news.connect(func(item): posted.append(item))
	market.new_day(1)
	t.near(market.price("DOGG"), initial, 0.0000001, "moon starts without instant jump")
	t.check(posted.size() == 1 and coin._effects.size() == 1, "moon emits news and schedules pump")
	for i in 30:
		market.tick(120)
	t.check(market.price("DOGG") >= initial * 3.0 - 0.0000001, "moon pumps at least threefold over quarter day")
	t.check(coin._effects.is_empty(), "moon effect expires")
