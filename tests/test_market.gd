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
	t.near(market.price("WNGZ"), moved * 1.5, 0.000001, "queued jump applies when halt ends")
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
	for next_day in range(5, 71):
		market.new_day(next_day)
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
	var restored = _market()
	t.check(restored.from_save(JSON.parse_string(JSON.stringify(market.to_save()))), "save restores onto setup roster")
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


func test_multi_day_catch_up_and_moon_does_not_stack(t) -> void:
	var market = _market()
	var coin: Dictionary = market.asset("DOGG")
	coin.moon_chance = 1.0
	coin.volatility = 0.0
	var initial: float = coin.price
	var posted: Array = []
	market.news.connect(func(item): posted.append(item))
	market.new_day(45)
	t.check(market.day == 45 and market.day_history("DOGG").size() == 1, "late install rolls over just once at destination day")
	t.check(coin._effects.size() == 1 and posted.size() == 1, "catch-up rolls one moon")
	market.new_day(46)
	market.new_day(80)
	t.check(coin._effects.size() == 1 and posted.size() == 1, "advancing days without ticks cannot stack moons or headlines")
	for i in 30:
		market.tick(120)
	t.check(coin.price >= initial * 3.0 and coin.price <= initial * 10.0, "single moon stays in its intended 3-10x range")


func test_content_update_merges_saved_state(t) -> void:
	var original = _market()
	original.apply_effect("WNGZ", {"jump": 0.25})
	original.apply_effect("DOGG", {"rug": true})
	original.new_day(20)
	t.check(not original.asset("CATZ").is_empty(), "clock jump still relaunches an overdue coin")
	var data := Content.load_dir("res://tests/fixtures/engine_valid")
	data.assets.remove_at(1) # Remove CORN.
	data.assets[0].name = "Updated Wingz"
	data.assets[0].drift = 0.025
	data.assets.append({"symbol": "FRESH", "name": "Fresh", "kind": "stock", "class": "growth", "price": 42.0})
	data.arcs = []
	var current = Market.new()
	current.setup(data, 3)
	t.check(current.from_save(original.to_save()), "old moving state restores into new content")
	t.check(current.assets().size() == 3 and current.asset("CORN").is_empty(), "removed asset drops from roster")
	t.near(current.price("FRESH"), 42.0, 0.000001, "added asset starts fresh")
	t.near(current.price("WNGZ"), 125.0, 0.000001, "survivor retains price")
	t.check(current.asset("WNGZ").name == "Updated Wingz" and current.asset("WNGZ").drift == 0.025, "new content owns text and balance")
	t.check(not current.asset("CATZ").is_empty() and current.asset("DOGG").is_empty(), "relaunch identity restores by original symbol")
	# The previous format stored entire asset and arc dictionaries.
	var legacy := {"day": 20, "assets": original.assets().duplicate(true), "arcs": [{"broken": true}]}
	current.setup(data, 3)
	t.check(current.from_save({"format": 1, "snapshot": Marshalls.raw_to_base64(var_to_bytes(legacy))}), "legacy full-asset envelope migrates")
	t.check(current._arcs.is_empty() and current.asset("WNGZ").name == "Updated Wingz", "legacy static content is ignored")
	t.check(not current.asset("CATZ").is_empty(), "legacy relaunch still maps to its original coin")


func test_garbage_save_keeps_market_tickable(t) -> void:
	var cases := [
		{}, {"assets": 42}, {"assets": [null, "oops", 42, {"symbol": "X"}]},
		{"assets": {"WNGZ": null}}, {"snapshot": 7}, {"snapshot": ""},
		{"assets": {"WNGZ": {"price": "bad", "open": 0, "_anchor": NAN, "_effects": [null, {}, {"until": 5, "drift": "bad"}], "_ticks": ["bad", null], "_closes": {}, "_halt": "bad", "dead": [], "_relaunch_day": INF, "_pending_jumps": [null, NAN]}}},
		{"day": {}, "time": [], "rng_seed": [], "rng_state": {}, "assets": {"WNGZ": {"price": 123, "open": -1, "_effects": "bad", "_ticks": [NAN, "bad", 2.0], "_halt": -2}}, "events": {"time": {}, "active": [null, {"id": "spy"}], "cooldowns": []}},
	]
	for saved in cases:
		var market = _market()
		market.from_save(saved)
		for i in 3:
			market.tick(120)
		t.check(market.assets().size() == 3 and is_finite(market.price("WNGZ")) and market.price("WNGZ") > 0, "garbage fields leave a complete tickable setup asset")
	var market = _market()
	t.check(not market.from_save({"assets": [{"symbol": "X"}]}), "unknown-only save reports no restoration")
	t.check(market.from_save({"assets": {"WNGZ": {"price": 123.0}}}), "partial moving state restores")
	t.near(market.price("WNGZ"), 123.0, 0.000001, "valid partial price is overlaid")


func test_real_content_save_size(t) -> void:
	var market = Market.new()
	market.setup(Content.load_dir("res://block_exchange/data"), 91)
	for next_day in range(1, 62):
		market.new_day(next_day)
		for i in 120:
			market.tick(120)
	var saved: Dictionary = market.to_save()
	var size := JSON.stringify(saved).to_utf8_buffer().size()
	print("  real-content save with full histories: %d bytes" % size)
	t.check(size < 60000, "real roster with capped histories saves under 60 KB")
	var payload: Dictionary = bytes_to_var(Marshalls.base64_to_raw(saved.snapshot).decompress_dynamic(4 * 1024 * 1024, FileAccess.COMPRESSION_DEFLATE))
	t.check(not payload.has("arcs") and not payload.assets.WNGZ.has("bio") and not payload.assets.WNGZ.has("class"), "save excludes static assets and arc text")
	var restored = Market.new()
	restored.setup(Content.load_dir("res://block_exchange/data"), 0)
	t.check(restored.from_save(JSON.parse_string(JSON.stringify(saved))), "full real-content save restores")
	for i in 120:
		market.tick(120)
		restored.tick(120)
	t.check(JSON.stringify(market.to_save()) == JSON.stringify(restored.to_save()), "real content retains exact future prices and RNG")


func test_queued_jump_survives_save(t) -> void:
	var market = _market()
	market.apply_effect("WNGZ", {"halt_ticks": 2})
	market.apply_effect("WNGZ", {"jump": 0.5})
	market.apply_effect("WNGZ", {"jump": -0.2})
	var restored = _market()
	restored.from_save(market.to_save())
	restored.tick(120)
	t.near(restored.price("WNGZ"), 100.0, 0.000001, "restored halt still freezes price")
	restored.tick(120)
	t.near(restored.price("WNGZ"), 120.0, 0.000001, "queued jumps preserve order and compound after restored halt")


func test_volatile_drift_offsets_volatility_drag(t) -> void:
	t.near(float(Market.DEFAULTS.volatile.drift), 0.005, 0.000001, "volatile drift is half a percent daily")
	t.near(float(Market.DEFAULTS.volatile.drift) - 0.5 * pow(float(Market.DEFAULTS.volatile.volatility), 2), 0.0, 0.000001, "volatile default log drift offsets GBM drag")
	t.near(float(Market.DEFAULTS.penny.drift), 0.0, 0.000001, "penny retains losing-to-zero flavor")


func test_active_effect_snapshot_is_canonical(t) -> void:
	var market = _market()
	market.apply_effect("WNGZ", {"drift": 0.01, "vol_mult": 2.0, "days": 4})
	var restored = _market()
	restored.from_save(market.to_save())
	t.check(market.to_save() == restored.to_save(), "active effect key order remains canonical in compressed snapshots")


func test_mooning_flag(t) -> void:
	var m = Market.new()
	m.setup(Content.load_dir("res://tests/fixtures/engine_valid"), 7)
	var meme := ""
	for a: Dictionary in m.assets():
		if a.get("class") == "meme_coin":
			meme = a.symbol
	if meme.is_empty():
		return
	t.check(not m.mooning(meme), "not mooning at start")
	m.apply_effect(meme, {"drift": 1.0, "days": 0.25, "_moon": true})
	t.check(m.mooning(meme), "mooning while a moon effect is active")


func test_speed_scales_noise_without_changing_drift_or_save(t) -> void:
	var normal = _market()
	var wild = _market()
	var checkpoint: Dictionary = normal.to_save()
	wild.set_speed(1.5, 1.5)
	t.check(wild.to_save() == checkpoint, "switching speed does not touch prices, content, events or RNG")
	normal.tick(120)
	wild.tick(120)
	var vol := float(normal.asset("WNGZ").volatility)
	var drift := float(normal.asset("WNGZ").drift)
	var noise := log(normal.price("WNGZ") / 100.0) - (drift - 0.5 * vol * vol) / 120.0
	var expected := 100.0 * exp((drift - 0.5 * pow(vol * 1.5, 2)) / 120.0 + noise * 1.5)
	# The tiny anchor-pull term (scaled by speed squared) is left out of this hand formula.
	t.near(wild.price("WNGZ"), expected, 0.0001, "wild multiplies per-tick volatility")
	var restored = _market()
	restored.set_speed(0.6, 0.6)
	restored.from_save(wild.to_save())
	t.near(restored._vol_mult, 0.6, 0.000001, "loading a wild market keeps local runtime preference")
	t.check(restored.to_save() == wild.to_save(), "speed never enters the checkpoint")
	wild.set_speed(0.6, 0.6)
	for i in 240:
		wild.tick(120)
		restored.tick(120)
	t.check(wild.to_save() == restored.to_save(), "saved market has identical future after speed is reapplied")


func test_storyline_speed_changes_starts_not_followup_timing(t) -> void:
	var data := {"assets": [{"symbol": "TEST", "name": "Test", "kind": "stock", "class": "growth", "price": 100.0}],
		"arcs": [{"id": "story", "targets": {"symbols": ["TEST"]}, "start": "first", "steps": {
			"first": {"headline": "First", "next": [{"after_days": 0.5, "options": [{"chance": 1.0, "step": "last"}]}]},
			"last": {"headline": "Last"}}}]}
	var slow = Market.new()
	slow.setup(data, 123)
	slow.set_speed(1.0, 0.0)
	var posted: Array = []
	slow.news.connect(func(item): posted.append(item))
	for i in 240: slow.tick(120)
	t.check(posted.is_empty(), "zero storyline multiplier prevents new starts")
	slow._events._try_start("stock")
	slow.set_speed(1.0, 1000000.0)
	for i in 59: slow.tick(120)
	t.check(posted.size() == 1, "new speed cannot accelerate an existing story")
	slow.tick(120)
	t.check(posted.size() == 2 and posted[1].headline == "Last", "follow-up still arrives half a market day later")
	var counts := []
	for speed in [0.6, 1.5]:
		var market = Market.new()
		var instant: Dictionary = data.duplicate(true)
		instant.arcs[0].steps.first.erase("next")
		instant.arcs[0].cooldown_days = 0
		market.setup(instant, 71)
		market.set_speed(1.0, speed)
		var starts: Array = []
		market.news.connect(func(item): starts.append(item))
		for i in 12000: market.tick(120)
		counts.append(starts.size())
	t.check(counts[1] > counts[0] * 1.5, "wild starts more storylines than chill over a seeded long run")


func _settled_log_ratio(speed: float) -> float:
	var market = _market()
	market.set_speed(speed, 1.0)
	var a: Dictionary = market.asset("WNGZ")
	a.volatility = 0.2
	a.drift = 0.0
	var total := 0.0
	var samples := 0
	for i in 30000:
		market.tick(10)
		if i >= 3000:
			total += log(float(a.price) / float(a._anchor))
			samples += 1
	return total / samples


func test_speed_does_not_move_settled_price_level(t) -> void:
	# Expected settle level is -vol^2 / (2 * pull) = -0.5 on every speed.
	# Before the fix: about -0.18 on chill and -1.13 on wild (a tradable gap).
	var chill := _settled_log_ratio(0.6)
	var wild := _settled_log_ratio(1.5)
	t.check(absf(chill - wild) < 0.3, "chill %.2f vs wild %.2f settle at the same level" % [chill, wild])
	t.check(absf(chill + 0.5) < 0.3 and absf(wild + 0.5) < 0.3, "both settle near -0.5 (chill %.2f, wild %.2f)" % [chill, wild])
