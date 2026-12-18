extends RefCounted
## Branching stories resolve targets, fill text, and survive JSON saves.

const Market = preload("../block_exchange/core/market.gd")
const Content = preload("../block_exchange/core/content.gd")


func test_arc_branches_placeholders_and_cooldown(t) -> void:
	var market = Market.new()
	market.setup(Content.load_dir("res://tests/fixtures/engine_valid"), 42)
	var posted: Array = []
	market.news.connect(func(item): posted.append(item))
	market._events._try_start("stock")
	t.check(posted.size() == 1, "starts a targeted arc")
	t.check("Big Tony" in posted[0].headline and "{" not in posted[0].body, "variants and placeholders resolved")
	t.check(posted[0].symbols == PackedStringArray(["WNGZ"]) and posted[0].tone == "bad", "news symbols and tone")
	market._events._try_start("stock")
	t.check(posted.size() == 1, "one active arc per asset")
	market.tick(8)
	t.check(posted.size() == 1, "fractional follow-up waits")
	market.tick(8)
	t.check(posted.size() == 2, "quarter-day follow-up runs")
	t.check("cleared" in posted[1].headline or "arrested" in posted[1].headline, "weighted branch resolves")
	market._events._try_start("stock")
	t.check(posted.size() == 2, "cooldown prevents immediate repeat")


func test_pending_arc_round_trip(t) -> void:
	var market = Market.new()
	market.setup(Content.load_dir("res://tests/fixtures/engine_valid"), 74)
	market._events._try_start("stock")
	var restored = Market.new()
	restored.setup(Content.load_dir("res://tests/fixtures/engine_valid"), 0)
	restored.from_save(JSON.parse_string(JSON.stringify(market.to_save())))
	var first: Array = []
	var second: Array = []
	market.news.connect(func(item): first.append(item))
	restored.news.connect(func(item): second.append(item))
	for i in 240:
		market.tick(120)
		restored.tick(120)
	t.check(JSON.stringify(first) == JSON.stringify(second) and first.size() == 1, "pending branch timing and random choices survive save")
	t.check(JSON.stringify(market.to_save()) == JSON.stringify(restored.to_save()), "full story state remains deterministic")


func test_target_filters_market_scope_and_min_day(t) -> void:
	var content := Content.load_dir("res://tests/fixtures/engine_valid")
	content.arcs = [{"id": "whole", "targets": {"scope": "market", "kinds": ["crypto"]}, "min_day": 2, "cooldown_days": 3, "start": "a", "steps": {"a": {"headline": "Coins on sale", "effect": {"jump": -0.2}}}}]
	var market = Market.new()
	market.setup(content, 1)
	var posted: Array = []
	market.news.connect(func(item): posted.append(item))
	market._events._try_start("market")
	t.check(posted.is_empty(), "min day gates arc")
	market.new_day(2)
	market._events._try_start("market")
	t.check(posted.size() == 1 and posted[0].symbols.size() == 2, "market arc hits all matching coins")
	t.near(market.price("CORN"), 40.0, 0.00001, "market effect applied")
	t.near(market.price("WNGZ"), 100.0, 0.00001, "unmatched stocks stay unchanged")
	t.check(market._events._matches(market.asset("WNGZ"), {"classes": ["growth"], "kinds": ["stock"], "sectors": ["food"], "tags": ["local"]}), "combined template selectors match")
	t.check(not market._events._matches(market.asset("WNGZ"), {"tags": ["space"]}), "tags filter assets")


func test_market_arc_uses_non_busy_assets(t) -> void:
	var content := Content.load_dir("res://tests/fixtures/engine_valid")
	content.arcs.append({"id": "whole", "targets": {"scope": "market"}, "start": "a", "steps": {"a": {"headline": "Everything on sale", "effect": {"jump": -0.2}}}})
	var market = Market.new()
	market.setup(content, 1)
	market._events._try_start("stock")
	var posted: Array = []
	market.news.connect(func(item): posted.append(item))
	market._events._try_start("market")
	t.check(posted.size() == 1 and posted[0].symbols.size() == 2 and not posted[0].symbols.has("WNGZ"), "market story hits free assets while stock is busy")
	t.near(market.price("WNGZ"), 90.0, 0.000001, "busy stock keeps its own story effect")
	t.near(market.price("CORN"), 40.0, 0.000001, "free crypto gets market effect")


func test_rug_clears_old_arc_before_symbol_reuse(t) -> void:
	var content := Content.load_dir("res://tests/fixtures/engine_valid")
	content.assets[2].relaunch_names = [{"symbol": "DOGG", "name": "Dogg Again"}]
	content.arcs = [{"id": "meme_story", "targets": {"classes": ["meme_coin"]}, "start": "a", "steps": {"a": {"headline": "Rumors", "next": [{"after_days": 0.25, "options": [{"chance": 1.0, "step": "b"}]}]}, "b": {"headline": "Old rumor resolves", "effect": {"jump": 100.0}}}}]
	var market = Market.new()
	market.setup(content, 5)
	market._events._try_start("crypto")
	t.check(market._events._busy("DOGG"), "meme starts with active story")
	market.apply_effect("DOGG", {"rug": true})
	t.check(not market._events._busy("DOGG"), "rug immediately detaches old symbol from active stories")
	market.new_day(10)
	var restored = Market.new()
	restored.setup(content, 0)
	restored.from_save(market.to_save())
	t.check(restored.asset("DOGG").name == "Dogg Again", "relaunch name saves even when the original ticker is reused")
	var posted: Array = []
	market.news.connect(func(item): posted.append(item))
	# Prevent fresh random arcs while testing the old pending follow-up.
	market._events._cooldowns.meme_story = 100.0
	market._events.tick(0.25)
	t.check(posted.is_empty() and market._events._active.is_empty(), "old follow-up cannot fire at a reused symbol")


func test_rug_during_story_tick_keeps_runner_stable(t) -> void:
	var content := Content.load_dir("res://tests/fixtures/engine_valid")
	content.arcs = [{"id": "rug_story", "targets": {"classes": ["meme_coin"]}, "start": "a", "steps": {"a": {"headline": "Promises", "next": [{"after_days": 0.25, "options": [{"chance": 1.0, "step": "b"}]}]}, "b": {"headline": "Gone", "effect": {"rug": true}, "next": [{"after_days": 1, "options": [{"chance": 1.0, "step": "c"}]}]}, "c": {"headline": "Should never run"}}}]
	var market = Market.new()
	market.setup(content, 5)
	market._events._try_start("crypto")
	market._events.tick(0.25)
	t.check(market.asset("DOGG").dead and market._events._active.is_empty(), "rug from a pending story removes its future beats safely")


func test_save_drops_missing_and_malformed_arcs(t) -> void:
	var content := Content.load_dir("res://tests/fixtures/engine_valid")
	var market = Market.new()
	market.setup(content, 12)
	market._events._try_start("stock")
	var restored = Market.new()
	content.arcs = []
	restored.setup(content, 0)
	restored.from_save(market.to_save())
	t.check(restored._events._active.is_empty(), "removed arc id drops on updated content load")
	market._events.from_save({"active": [null, {"id": "spy"}, {"id": "spy", "symbols": ["WNGZ"], "pending": [{"due": 0.0, "options": [{"chance": 1.0, "step": "missing"}]}]}, {"id": "spy", "symbols": ["WNGZ"], "pending": [{"due": [], "options": []}]}], "time": [], "cooldowns": {"spy": {}, "removed": 100}})
	t.check(market._events._active.is_empty(), "malformed running arcs do not reach tick execution")
	market.tick(120)
	t.check(is_finite(market.price("WNGZ")), "tick remains valid after malformed running arcs")


func _tip_content(real: bool) -> Dictionary:
	var content := Content.load_dir("res://tests/fixtures/engine_valid")
	content.flavor = {"tip_senders": ["Cousin Dre"], "tip_busted": ["{FROM} was wrong about {SYMBOL}."]}
	content.arcs = [{"id": "tip", "cooldown_days": 100, "targets": {"symbols": ["WNGZ"]}, "tip": {"text": ["Watch {SYMBOL}, {CEO}!"], "lead_days": 0.25, "accuracy": 1.0 if real else 0.0}, "start": "go", "steps": {"go": {"headline": "News arrived", "effect": {"jump": 0.5}}}}]
	return content


func test_real_tip_waits_and_restores(t) -> void:
	var market = Market.new()
	market.setup(_tip_content(true), 5)
	var posted: Array = []
	market.news.connect(func(item): posted.append(item))
	market._events._try_start("stock")
	t.check(posted.size() == 1 and posted[0].tone == "tip" and posted[0]["from"] == "Cousin Dre", "tip is a sender text")
	t.check("WNGZ" in posted[0].headline and "{" not in posted[0].headline, "tip placeholders filled")
	t.near(market.price("WNGZ"), 100, 0.001, "tip has no early price effect")
	market._events.tick(0.125)
	var restored = Market.new()
	restored.setup(_tip_content(true), 1)
	restored.from_save(JSON.parse_string(JSON.stringify(market.to_save())))
	var after: Array = []
	restored.news.connect(func(item): after.append(item))
	restored._events.tick(0.125)
	t.check(after.size() == 1 and after[0].tip_status == "real", "saved pending tip fires after remaining lead")
	t.near(restored.price("WNGZ"), 150, 0.001, "real tip starts arc effect")


func test_fake_tip_fizzles_and_never_fires(t) -> void:
	var market = Market.new()
	market.setup(_tip_content(false), 9)
	var posted: Array = []
	market.news.connect(func(item): posted.append(item))
	market._events._try_start("stock")
	market._events.tick(0.25)
	t.check(posted.size() == 2 and posted[1].tip_status == "fake", "fake tip posts busted followup")
	t.check(posted[1].headline == "Cousin Dre was wrong about WNGZ.", "busted fills sender and symbol")
	market._events.tick(1.0)
	t.near(market.price("WNGZ"), 100, 0.001, "fake arc never applies effects")
	t.check(market._events._active.is_empty(), "fake pending arc is finished")


func test_market_tip_busted_has_no_arbitrary_symbol(t) -> void:
	var content := _tip_content(false)
	content.arcs[0].targets = {"scope": "market", "kinds": ["stock"]}
	content.flavor.tip_busted = ["That {SYMBOL} advice was bad", "{FROM} says never mind."]
	var market = Market.new()
	market.setup(content, 3)
	var posted: Array = []
	market.news.connect(func(item): posted.append(item))
	market._events._try_start("market")
	market._events.tick(0.25)
	t.check(posted.back().headline == "Cousin Dre says never mind.", "market busted selects a symbol-free flavor line")


func test_real_rumor_tip_has_no_achievement_credit(t) -> void:
	var content := _tip_content(true)
	content.arcs[0].steps.go.erase("effect")
	var market = Market.new()
	market.setup(content, 3)
	var posted: Array = []
	market.news.connect(func(item): posted.append(item))
	market._events._try_start("stock")
	market._events.tick(0.25)
	t.check(posted.back().tip_status == "real" and not posted.back().tip_actionable, "rumor-only arc resolves without actionable tip credit")
	t.near(market.price("WNGZ"), 100, 0.001, "rumor-only arc does not change prices")


func test_zero_lead_tip_resolves_immediately(t) -> void:
	var content := _tip_content(true)
	content.arcs[0].tip.lead_days = 0.0
	var market = Market.new()
	market.setup(content, 4)
	var posted: Array = []
	market.news.connect(func(item): posted.append(item))
	market._events._try_start("stock")
	t.check(posted.size() == 2 and posted[0].tip_status == "pending" and posted[1].tip_status == "real", "zero lead resolves after tip without another tick")
