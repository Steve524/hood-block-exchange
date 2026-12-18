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
