extends RefCounted

const Market := preload("../block_exchange/core/market.gd")
const App := preload("../block_exchange/ui/app.gd")
const TEST_PATH := "user://block_exchange_test_settings.cfg"

class UiStub extends RefCounted:
	var toasts: Array = []
	func toast(message, kind, _seconds): toasts.append([message, kind])
	func label(message, _size = 16) -> Label: return text(message)
	func text(message, _dim = false) -> Label:
		var label := Label.new()
		label.text = message
		return label
	func button(message, callback) -> Button:
		var button := Button.new()
		button.text = message
		button.pressed.connect(callback)
		return button
	func rule() -> Control: return Control.new()

class HoodStub extends RefCounted:
	var ui := UiStub.new()
	func t(message: String) -> String: return message

class TransportStub extends RefCounted:
	var sent: Array = []
	func send(peer: int, packet: Dictionary): sent.append([peer, packet])

class Context extends "../block_exchange/main.gd":
	var client := false
	func _is_client() -> bool: return client
	func can_play() -> bool: return true
	func _peer_for(_account: String) -> int: return 2
	func _set_setting(key: String, value: Variant, path: String = TEST_PATH) -> void:
		super._set_setting(key, value, path)


func _context():
	var ctx := Context.new()
	ctx.hood = HoodStub.new()
	ctx._exchange_net = TransportStub.new()
	ctx.market = Market.new()
	ctx.market.setup({"assets": [{"symbol": "TEST", "name": "Test", "kind": "stock", "class": "growth", "price": 100.0}]}, 19)
	ctx.portfolio.setup(ctx.market.assets())
	return ctx


func test_defaults_roundtrip_validation_and_broken_config(t) -> void:
	DirAccess.remove_absolute(TEST_PATH)
	var ctx = _context()
	ctx._load_settings(TEST_PATH)
	t.check(ctx.setting("market_speed") == "normal" and ctx.setting("degen_mode") == true, "missing config uses defaults")
	t.check(ctx.setting("unknown") == null, "unknown preferences do not appear")
	for key in ["news_toasts", "tip_toasts", "trophy_toasts", "degen_mode"]:
		ctx._set_setting(key, false)
	ctx._set_setting("market_speed", "wild")
	var restored = _context()
	restored._load_settings(TEST_PATH)
	t.check(restored._settings == ctx._settings, "all five preferences persist per machine")
	t.near(restored.market._vol_mult, 1.5, 0.00001, "load reapplies market speed")
	var cfg := ConfigFile.new()
	cfg.set_value("settings", "news_toasts", "false")
	cfg.set_value("settings", "tip_toasts", false)
	cfg.set_value("settings", "market_speed", "warp")
	cfg.save(TEST_PATH)
	restored._load_settings(TEST_PATH)
	t.check(restored.setting("news_toasts") == true and restored.setting("market_speed") == "normal", "invalid types and choices fall back per key")
	t.check(restored.setting("tip_toasts") == false, "valid neighboring value survives")
	var file := FileAccess.open(TEST_PATH, FileAccess.WRITE)
	file.store_string("[broken\nvalue=")
	file.close()
	restored._load_settings(TEST_PATH)
	t.check(restored._settings == restored.SETTINGS_DEFAULTS, "unreadable config resets all preferences")
	ctx.free()
	restored.free()
	DirAccess.remove_absolute(TEST_PATH)


func test_live_host_speed_and_client_preference_is_local(t) -> void:
	var host = _context()
	var checkpoint: Dictionary = host.market.to_save()
	host._set_setting("market_speed", "chill")
	t.near(host.market._vol_mult, 0.6, 0.00001, "host speed applies without restart")
	t.near(host.market._events._start_mult, 0.6, 0.00001, "host storyline rate changes with volatility")
	t.check(host.market.to_save() == checkpoint, "preferences do not alter saved moving state")
	var client = _context()
	client.client = true
	client._set_setting("market_speed", "wild")
	t.near(client.market._vol_mult, 1.0, 0.00001, "client preference cannot change simulation")
	t.check(host.market.to_save() == checkpoint, "client preference leaves host checkpoint alone")
	host.free()
	client.free()
	DirAccess.remove_absolute(TEST_PATH)


func test_toasts_obey_recipient_preferences_and_trophies_still_unlock(t) -> void:
	var ctx = _context()
	ctx._settings.news_toasts = false
	ctx._settings.tip_toasts = false
	ctx._settings.trophy_toasts = false
	ctx.portfolio.buy("TEST", 100, 100.0)
	ctx._notify_news({"headline": "News", "symbols": ["TEST"]})
	ctx._notify_news({"headline": "Tip", "tone": "tip", "tip_status": "pending"})
	ctx._achievement_event("buy", {"symbol": "TEST"})
	t.check(ctx.hood.ui.toasts.is_empty(), "disabled news, tips and trophies stay quiet")
	t.check(ctx.achievements.to_save().unlocked.has("first_buy"), "quiet trophy still unlocks")
	ctx._settings.tip_toasts = true
	ctx._notify_news({"headline": "Tip", "tone": "tip", "tip_status": "pending"})
	ctx._notify_news({"headline": "Old tip", "tone": "tip", "tip_status": "fake"})
	t.check(ctx.hood.ui.toasts.size() == 1, "tips notify only on arrival and independently of holdings")
	ctx._settings.news_toasts = true
	ctx._notify_news({"headline": "News", "symbols": ["TEST"]})
	t.check(ctx.hood.ui.toasts.size() == 2, "held asset news applies live")
	ctx._host_account = "host"
	ctx._active_account = "guest"
	ctx._settings.trophy_toasts = false
	ctx._setting_toast("Guest trophy", "trophy_toasts")
	t.check(ctx._exchange_net.sent.size() == 1 and ctx._exchange_net.sent[0][1].setting == "trophy_toasts", "host's disabled preference cannot suppress a guest notification")
	ctx.client = true
	ctx._world = Node.new()
	ctx._net_apply(ctx._exchange_net.sent[0][1])
	t.check(ctx.hood.ui.toasts.size() == 2, "client filters incoming trophy with its own preference")
	ctx._settings.trophy_toasts = true
	ctx._net_apply(ctx._exchange_net.sent[0][1])
	t.check(ctx.hood.ui.toasts.size() == 3, "client can enable remote trophies live")
	ctx._world.free()
	ctx.free()


func test_native_settings_card_and_hidden_degen_keeps_exit(t) -> void:
	var ctx = _context()
	var box := VBoxContainer.new()
	ctx._mod_settings(box, ctx.hood)
	var toggles: Array[Button] = []
	var speed: Button
	for child: Node in box.get_children():
		if child is HBoxContainer: toggles.append(child.get_child(1))
		if child is Button: speed = child
	t.check(toggles.size() == 5 and speed != null, "card exposes four native toggles and a speed picker")
	toggles[3].pressed.emit()
	t.check(ctx.setting("degen_mode") == false and toggles[3].text == "OFF", "card toggle applies and refreshes immediately")
	speed.pressed.emit()
	t.check(ctx.setting("market_speed") == "wild" and speed.text.contains("WILD"), "native speed picker cycles")
	var app := App.new()
	app._ctx = ctx
	app._ui = ctx.hood.ui
	app._body = VBoxContainer.new()
	app._symbol = "TEST"
	app._degen.build_asset(app)
	t.check(app._body.get_child_count() == 0, "disabled degen adds no leverage UI")
	ctx.portfolio.open_lev("TEST", 100, 2, 1, 100.0)
	(Engine.get_main_loop() as SceneTree).root.add_child(app._body)
	app._degen.build_positions(app)
	for update: Callable in app._updates: update.call()
	var positions: VBoxContainer = app._body.get_child(0).get_child(1)
	t.check(positions.get_child_count() == 1, "existing leverage remains in Portfolio with degen disabled")
	var close: Button = positions.get_child(0).get_child(0).get_child(1)
	t.check(close.text == "CLOSE" and not close.disabled, "existing position keeps its close action")
	app._updates.clear()
	app._body.free()
	box.free()
	ctx.free()
	DirAccess.remove_absolute(TEST_PATH)

