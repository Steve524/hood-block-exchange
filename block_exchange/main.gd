extends Node

signal ticked
signal news_posted(item: Dictionary)

const Portfolio := preload("core/portfolio.gd")
const Wallet := preload("core/wallet.gd")
const Store := preload("core/store.gd")
const TICK_SECONDS := 4.0
const TOAST_SECONDS := 30.0

var hood
var market
var portfolio = Portfolio.new()
var _wallet
var _store
var _app
var _content: Dictionary = {}
var _mod_id := "block_exchange"
var _base_dir := ""
var _world: Node
var _state: Node
var _save: Node
var _timer: Timer
var _feed: Array[Dictionary] = []
var _last_day := 0
var _last_toast := -100000.0
var _reported: Dictionary = {}
var _saving_ok := true
# Today's P/L = value now - value at day start - money put in today + money taken out today.
var _day_start_value := 0.0
var _day_flows := 0.0


func _mod_init(api, mod) -> void:
	hood = api
	_mod_id = String(mod.get("id", "block_exchange"))
	_base_dir = String(mod.get("dir", "res://mods/block_exchange"))
	_state = hood.get_autoload("GameState")
	_save = hood.get_autoload("SaveGame")
	_wallet = Wallet.new(_state, hood.net, Callable(hood, "player"))
	var loader = load(_base_dir.path_join("core/content.gd"))
	if loader == null or not loader.has_method("load_dir"):
		_error("Content loader could not be loaded.")
		return
	var loaded: Variant = loader.call("load_dir", _base_dir.path_join("data"))
	if not loaded is Dictionary or not loaded.get("assets") is Array:
		_error("Content loader returned invalid data.")
		return
	_content = loaded
	var errors: Variant = _content.get("errors", [])
	if errors is Array or errors is PackedStringArray:
		for message: Variant in errors:
			_error(str(message))
	_reset_market()
	_app = _instance("ui/app.gd", ["build", "on_open", "on_close", "on_back"])
	if _app != null:
		hood.phone.add_app({"id": _mod_id, "label": "BLOCKX", "glyph": &"cash",
			"build": func(page, ui):
				if is_instance_valid(_app) and is_instance_valid(market):
					_app.call("build", page, ui, self)
				else:
					page.add_child(ui.label(hood.t("The market could not load. Check the mods log."))),
			"on_open": Callable(_app, "on_open"), "on_close": Callable(_app, "on_close"),
			"on_back": Callable(_app, "on_back")}, _mod_id)
	_timer = Timer.new()
	# The loader runs while paused; prices must pause with GameState instead.
	_timer.process_mode = Node.PROCESS_MODE_PAUSABLE
	_timer.wait_time = TICK_SECONDS
	_timer.timeout.connect(_on_tick)
	add_child(_timer)
	_connect(_state, "day_changed", _on_day_changed)
	_connect(_save, "saved", _on_saved)
	_connect(_save, "household_wiped", _on_wiped)
	var net: Node = hood.get_autoload("Net")
	_connect(net, "session_ended", _on_session_ended)
	hood.world.on_ready(_on_world_ready)
	hood.log_info("Block Exchange ready; buys use cash then bank, payouts go to bank.", _mod_id)


func cash_available() -> int:
	return _wallet.available() if can_play() and _wallet != null else 0


func buy(symbol: String, dollars: int) -> Dictionary:
	if not can_play() or _wallet == null or not _wallet.ready():
		return _trade_error("Trading is available to the host in a loaded world.")
	if not _saving_ok:
		return _trade_error("Buying is off: this game version's saves can't keep your holdings. Selling still works.")
	if not bool(_call(market, "can_trade", [symbol], false)):
		return _trade_error("This asset cannot trade right now.")
	_sync_roster()
	var price: Variant = _call(market, "price", [symbol], 0.0)
	if not (price is float or price is int):
		return _trade_error("The market price is unavailable.")
	# Validate on a copy before taking money. Keep the UI's ledger object stable.
	var trial := Portfolio.new()
	trial.from_save(portfolio.to_save())
	var result := trial.buy(symbol, dollars, float(price))
	if not result.get("ok", false):
		return result
	if not _wallet.take(int(ceil(float(dollars)))):
		return _trade_error("Not enough cash and bank funds.")
	portfolio.from_save(trial.to_save())
	_day_flows += float(dollars)
	ticked.emit()
	return result


func sell(symbol: String, shares: float) -> Dictionary:
	if not can_play() or _wallet == null or not _wallet.ready():
		return _trade_error("Trading is available to the host in a loaded world.")
	if not bool(_call(market, "can_trade", [symbol], false)):
		return _trade_error("This asset cannot trade right now.")
	var price: Variant = _call(market, "price", [symbol], 0.0)
	if not (price is float or price is int):
		return _trade_error("The market price is unavailable.")
	var trial := Portfolio.new()
	trial.from_save(portfolio.to_save())
	var result := trial.sell(symbol, shares, float(price))
	if not result.get("ok", false):
		return result
	var payout := int(floor(float(result["proceeds"])))
	_wallet.give(payout, maxi(0, int(floor(float(result["profit"])))))
	portfolio.from_save(trial.to_save())
	_day_flows -= float(payout)
	result["proceeds"] = payout
	ticked.emit()
	return result


func news_feed() -> Array[Dictionary]:
	return _feed.duplicate(true)


func day_pnl() -> float:
	if not is_instance_valid(market):
		return 0.0
	return portfolio.value(market) - _day_start_value - _day_flows


func _mark_day_start() -> void:
	_day_start_value = portfolio.value(market) if is_instance_valid(market) else 0.0
	_day_flows = 0.0


func day() -> int:
	return int(_state.get("day")) if is_instance_valid(_state) else 1


func can_play() -> bool:
	return is_instance_valid(_world) and _world.is_inside_tree() and is_instance_valid(hood) \
		and hood.net != null and hood.net.is_online() and hood.net.is_host() and is_instance_valid(market)


func _on_world_ready(world: Node) -> void:
	if world == _world:
		return
	_world = world
	if not hood.net.is_online() or not hood.net.is_host():
		return
	_reset_market()
	_last_day = day()
	var account := ""
	if is_instance_valid(_save) and _save.has_method("account_id_for"):
		account = str(_save.call("account_id_for", hood.net.my_id()))
	_store = Store.new(_save, account)
	_saving_ok = _store.healthy()
	if not _saving_ok:
		_error("Saving looks different in this game version; buying is off until the mod updates.")
		hood.ui.toast(hood.t("Block Exchange: buying is paused until the mod updates for this game version."), 2, 8.0)
	var data: Dictionary = _store.open_slot()
	if _store.last_error != "":
		_error(_store.last_error)
	var restored := false
	if data.get("market") is Dictionary:
		# from_save is false when the saved market can't be read. Then the saved
		# portfolio must not be laid over fresh prices (a crashed stock would
		# come back at its starting price).
		if bool(_call(market, "from_save", [data["market"]], false)):
			restored = true
			if data.get("portfolio") is Dictionary:
				portfolio.from_save(data["portfolio"])
			_restore_news(data.get("news", []))
			_last_day = int(data.get("last_day", day()))
		else:
			_error("Saved market could not be restored; starting a fresh market.")
			_reset_market()
	if not restored:
		_call(market, "new_day", [day()])
	# Apply any dead state before the app can trade a loaded position.
	_sync_roster()
	_sweep_dead()
	_mark_day_start()
	if _timer != null and is_instance_valid(market):
		_timer.start()
	ticked.emit()


func _on_session_ended(_reason: String) -> void:
	if _timer != null:
		_timer.stop()
	_world = null
	_store = null


func _on_wiped() -> void:
	if not can_play():
		return
	_reset_market()
	_last_day = day()
	_call(market, "new_day", [_last_day])
	_mark_day_start()
	ticked.emit()


func _on_tick() -> void:
	if not can_play():
		if _timer != null:
			_timer.stop()
		return
	# The clock also stops during the intro; no prices move while it is stopped.
	if not is_instance_valid(_state) or not bool(_state.get("clock_running")):
		return
	_call(market, "tick", [_ticks_per_day()])
	_sweep_dead()
	ticked.emit()


func _ticks_per_day() -> int:
	if is_instance_valid(_state):
		var script = _state.get_script()
		if script is Script:
			var constants: Dictionary = script.get_script_constant_map()
			var seconds := float(constants.get("DAY_LENGTH_SECONDS", 0.0))
			# Both timers and the game clock use scaled delta, so time_scale cancels.
			if seconds > 0.0 and is_finite(seconds):
				return maxi(1, int(round(seconds / TICK_SECONDS)))
	return 120


func _on_day_changed(next_day: int) -> void:
	if not can_play() or next_day <= _last_day or _wallet == null or not _wallet.can_pay():
		return
	_last_day = next_day
	_call(market, "new_day", [next_day])
	_sweep_dead()
	_mark_day_start()
	var dividend := portfolio.pay_dividends(market)
	if dividend > 0:
		_wallet.give(dividend)
	ticked.emit()


func _on_saved() -> void:
	if not can_play() or _store == null:
		return
	var saved: Variant = _call(market, "to_save", [], {})
	if not saved is Dictionary or saved.is_empty():
		_error("Market returned no save data; checkpoint skipped.")
		return
	if not _store.checkpoint(saved, portfolio.to_save(), _feed, _last_day) and _store.last_error != "":
		_error(_store.last_error)


func _reset_market() -> void:
	market = _instance("core/market.gd", ["setup", "tick", "new_day", "assets", "asset", "price",
		"history", "day_history", "can_trade", "to_save", "from_save"])
	portfolio = Portfolio.new()
	portfolio.setup(_content.get("assets", []))
	_feed.clear()
	_last_toast = -100000.0
	if market == null:
		return
	_connect(market, "news", _on_news)
	_connect(market, "asset_changed", _on_asset_changed)
	_call(market, "setup", [_content, int(Time.get_unix_time_from_system()) ^ Time.get_ticks_usec()])


func _on_news(item: Variant) -> void:
	if not item is Dictionary or not item.get("headline") is String:
		_error("Market emitted a news item without a headline.")
		return
	var copy: Dictionary = item.duplicate(true)
	if copy.get("symbols") is PackedStringArray:
		copy["symbols"] = Array(copy["symbols"])
	_feed.push_front(copy)
	if _feed.size() > 50:
		_feed.resize(50)
	news_posted.emit(copy.duplicate(true))
	var now := float(Time.get_ticks_msec()) / 1000.0
	if not can_play() or now - _last_toast < TOAST_SECONDS:
		return
	var symbols: Variant = copy.get("symbols", [])
	if not symbols is Array:
		return
	for row: Dictionary in portfolio.holdings():
		if symbols.has(row["symbol"]):
			_last_toast = now
			hood.ui.toast(hood.t(String(copy["headline"])), 2 if copy.get("tone") == "bad" else 0, 5.0)
			break


func _on_asset_changed(symbol: String) -> void:
	var asset: Variant = _call(market, "asset", [symbol], {})
	if asset is Dictionary and bool(asset.get("dead", false)):
		portfolio.on_dead(symbol)
	_sync_roster()


func _sync_roster() -> void:
	# Relaunches can rename a coin. Its new ticker still owes crypto fees.
	var assets: Variant = _call(market, "assets", [], [])
	if assets is Array and not assets.is_empty():
		portfolio.setup(assets)


func _sweep_dead() -> void:
	for row: Dictionary in portfolio.holdings():
		_on_asset_changed(String(row["symbol"]))


func _restore_news(raw: Variant) -> void:
	_feed.clear()
	if not raw is Array:
		return
	for row: Variant in raw:
		if row is Dictionary and row.get("headline") is String:
			_feed.append(row.duplicate(true))
			if _feed.size() == 50:
				break


func _instance(path: String, methods: Array) -> Variant:
	var script = load(_base_dir.path_join(path))
	if not script is GDScript or not script.can_instantiate():
		_error("Cannot load " + path)
		return null
	var instance: Variant = script.new()
	if not instance is RefCounted:
		_error(path + " must extend RefCounted.")
		if instance is Node:
			instance.free()
		return null
	for method: String in methods:
		if not instance.has_method(method):
			_error(path + " is missing " + method)
			return null
	return instance


func _call(target: Variant, method: String, args: Array = [], fallback: Variant = null) -> Variant:
	if not is_instance_valid(target) or not target.has_method(method):
		_error("Unavailable module method: " + method)
		return fallback
	var result: Variant = target.callv(method, args)
	return fallback if result == null and fallback != null else result


func _connect(target: Variant, event: String, callback: Callable) -> void:
	if is_instance_valid(target) and target.has_signal(event):
		if not target.is_connected(event, callback):
			target.connect(event, callback)
	else:
		_error("Unavailable signal: " + event)


func _error(message: String) -> void:
	if _reported.has(message):
		return
	_reported[message] = true
	if is_instance_valid(hood):
		hood.log_error(message, _mod_id)
	else:
		push_warning("Block Exchange: " + message)


func _trade_error(message: String) -> Dictionary:
	return {"ok": false, "shares": 0.0, "proceeds": 0, "fee": 0.0, "profit": 0.0, "error": message}
