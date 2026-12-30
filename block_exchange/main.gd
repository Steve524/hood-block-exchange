extends Node

signal ticked
signal news_posted(item: Dictionary)
signal trade_result(result: Dictionary)

const Achievements := preload("core/achievements.gd")
const Portfolio := preload("core/portfolio.gd")
const MinerFarm := preload("core/farm.gd")
const Wallet := preload("core/wallet.gd")
const Store := preload("core/store.gd")
const Calls := preload("core/calls.gd")
const ExchangeNet := preload("net.gd")
const TICK_SECONDS := 4.0
const TOAST_SECONDS := 30.0
# Not "settings.cfg": the game's mod scanner guards its own file by that name.
const SETTINGS_PATH := "user://block_exchange/options.cfg"
const SETTINGS_DEFAULTS := {"news_toasts": true, "tip_toasts": true, "trophy_toasts": true,
	"degen_mode": true, "calls": true, "market_speed": "normal"}
const MARKET_SPEEDS := {"chill": 0.6, "normal": 1.0, "wild": 1.5}

var hood
var market
var achievements = Achievements.new()
var calls = Calls.new()
var portfolio = Portfolio.new()
var farm = MinerFarm.new()
var _wallet
var _store
var _app
var _content: Dictionary = {}
var _mod_id := "block_exchange"
var _base_dir := ""
var _world: Node
var _depot: Node3D
var _state: Node
var _save: Node
var _timer: Timer
var _ring_timer: Timer
var _call_land_timer: Timer
var _call_result_timer: Timer
var _feed: Array[Dictionary] = []
var _news_seq := 0
var _last_day := 0
var _last_toast := -100000.0
var _reported: Dictionary = {}
var _saving_ok := true
var _exchange_net
var _synced := false
var _client_cash := 0
var _client_pnl := 0.0
var _client_call: Dictionary = {}
var _client_tape: Dictionary = {}
var _choice_pending := false
var _call_player: Node
var _previous_phone_page := &""
var _call_result: Dictionary = {}
var _host_account := ""
var _active_account := ""
var _accounts: Dictionary = {}
var _settings: Dictionary = SETTINGS_DEFAULTS.duplicate()
var _toast_setting := ""
# Today's P/L = value now - value at day start - money put in today + money taken out today.
var _day_start_value := 0.0
var _day_flows := 0.0


func _mod_init(api, mod) -> void:
	hood = api
	_load_settings()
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
	_exchange_net = ExchangeNet.new(hood.net, self, _mod_id)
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
	_ring_timer = Timer.new()
	_ring_timer.process_mode = Node.PROCESS_MODE_PAUSABLE
	_ring_timer.wait_time = 1.6
	_ring_timer.one_shot = false
	_ring_timer.timeout.connect(_on_ring_beep)
	add_child(_ring_timer)
	_call_land_timer = Timer.new()
	_call_land_timer.process_mode = Node.PROCESS_MODE_PAUSABLE
	_call_land_timer.wait_time = 3.0
	_call_land_timer.one_shot = true
	_call_land_timer.timeout.connect(_on_call_timeout)
	add_child(_call_land_timer)
	_call_result_timer = Timer.new()
	_call_result_timer.process_mode = Node.PROCESS_MODE_PAUSABLE
	_call_result_timer.wait_time = 3.0
	_call_result_timer.one_shot = true
	_call_result_timer.timeout.connect(_clear_call_result)
	add_child(_call_result_timer)
	_connect(_state, "day_changed", _on_day_changed)
	_connect(_save, "saved", _on_saved)
	_connect(_save, "household_wiped", _on_wiped)
	var net: Node = hood.get_autoload("Net")
	_connect(net, "session_ended", _on_session_ended)
	_connect(net, "peer_left", _on_call_peer_left)
	hood.world.on_ready(_on_world_ready)
	hood.log_info("Block Exchange ready; solo uses cash then bank, co-op uses each player's pockets.", _mod_id)


func setting(key: String) -> Variant:
	return _settings.get(key, SETTINGS_DEFAULTS.get(key))


func _load_settings(path: String = SETTINGS_PATH) -> void:
	_settings = SETTINGS_DEFAULTS.duplicate()
	var cfg := ConfigFile.new()
	if cfg.load(path) == OK:
		for key: String in SETTINGS_DEFAULTS:
			var value: Variant = cfg.get_value("settings", key, SETTINGS_DEFAULTS[key])
			if _valid_setting(key, value): _settings[key] = value
	_apply_market_speed()


func _valid_setting(key: String, value: Variant) -> bool:
	if key == "market_speed": return value is String and MARKET_SPEEDS.has(value)
	return SETTINGS_DEFAULTS.has(key) and value is bool


func _set_setting(key: String, value: Variant, path: String = SETTINGS_PATH) -> void:
	if not _valid_setting(key, value): return
	_settings[key] = value
	if key == "calls" and not value and _client_call.get("status") == "ringing":
		call_hangup(_client_call.token)
	var cfg := ConfigFile.new()
	for saved_key: String in SETTINGS_DEFAULTS:
		cfg.set_value("settings", saved_key, setting(saved_key))
	var err := DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	if err == OK: err = cfg.save(path)
	if err != OK: _error("Could not save Block Exchange settings: " + error_string(err))
	_apply_market_speed()
	_emit_ticked()


func _apply_market_speed() -> void:
	# A client only renders the host's quotes. Its local speed never simulates.
	if _is_client() or not is_instance_valid(market): return
	var mult := float(MARKET_SPEEDS.get(setting("market_speed"), 1.0))
	market.set_speed(mult, mult)


func _mod_settings(box: VBoxContainer, api) -> void:
	box.add_child(api.ui.text(hood.t("Changes apply now. Settings stay on this machine."), true))
	_setting_toggle(box, api, "news_toasts", hood.t("NEWS TOASTS"), hood.t("Headlines about assets you hold."))
	_setting_toggle(box, api, "tip_toasts", hood.t("STREET TIP TOASTS"), hood.t("A heads-up when a new tip arrives."))
	_setting_toggle(box, api, "trophy_toasts", hood.t("TROPHY TOASTS"), hood.t("Celebrate new trophies. Progress always counts."))
	_setting_toggle(box, api, "degen_mode", hood.t("DEGEN MODE"), hood.t("Show leverage controls. Close existing positions in Portfolio."))
	_setting_toggle(box, api, "calls", hood.t("PHONE CALLS"), hood.t("Ring for the Block Exchange emergencies."))
	box.add_child(api.ui.rule())
	var speed: Button = api.ui.button("", func(): pass)
	var refresh := func():
		var label := String(hood.t("NORMAL"))
		match String(setting("market_speed")):
			"chill": label = String(hood.t("CHILL"))
			"wild": label = String(hood.t("WILD"))
		speed.text = String(hood.t("MARKET SPEED: %s")) % label
	speed.pressed.connect(func():
		var options := ["chill", "normal", "wild"]
		_set_setting("market_speed", options[(options.find(setting("market_speed")) + 1) % options.size()])
		refresh.call())
	refresh.call()
	box.add_child(speed)
	box.add_child(api.ui.text(hood.t("Chill 0.6x / Normal 1x / Wild 1.5x swings and storylines. Host rules in co-op."), true))


func _setting_toggle(box: VBoxContainer, api, key: String, label: String, help: String) -> void:
	var row := HBoxContainer.new()
	var caption: Label = api.ui.text(label)
	caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(caption)
	var button: Button = api.ui.button(hood.t("ON") if bool(setting(key)) else hood.t("OFF"), func(): pass)
	button.pressed.connect(func():
		_set_setting(key, not bool(setting(key)))
		button.text = hood.t("ON") if bool(setting(key)) else hood.t("OFF"))
	row.add_child(button)
	box.add_child(row)
	box.add_child(api.ui.text(help, true))


func cash_available() -> int:
	if _is_client(): return _client_cash if can_play() else 0
	return _wallet.available() if can_play() and _wallet != null else 0


func _calls_may_ring() -> bool:
	if not bool(setting("calls")) or not can_play() or _is_client(): return false
	if is_instance_valid(_state) and not bool(_state.get("clock_running")): return false
	var ui_manager: Variant = hood.get_autoload("UIManager") if is_instance_valid(hood) else null
	var quest: Variant = hood.get_autoload("QuestLog") if is_instance_valid(hood) else null
	if is_instance_valid(quest) and quest.has_method("ringing_call") and StringName(quest.call("ringing_call")) != &"": return false
	var phone_window: Variant = ui_manager.call("find_window", &"phone") if is_instance_valid(ui_manager) and ui_manager.has_method("find_window") else null
	if is_instance_valid(phone_window) and float(phone_window.get("_ring_left")) > 0.0: return false
	if is_instance_valid(ui_manager) and bool(ui_manager.get("cinematic")): return false
	var player: Variant = hood.player() if is_instance_valid(hood) and hood.has_method("player") else null
	if is_instance_valid(player):
		for method in ["is_dead", "is_downed", "is_session_downed", "is_in_vehicle", "is_driving", "is_ragdolling", "is_spectating", "is_cinematic_body"]:
			if player.has_method(method) and bool(player.call(method)): return false
	# The game's own rule: any blocking window stops a call, except the phone
	# itself. An open phone takes the call on its own screen.
	if is_instance_valid(quest) and quest.has_method("_phone_can_pop"):
		return bool(quest.call("_phone_can_pop"))
	return not (is_instance_valid(ui_manager) and ui_manager.has_method("has_blocking_window") and bool(ui_manager.call("has_blocking_window")))

func _on_call_rang(call: Dictionary) -> void:
	if _exchange_net != null and not _is_client():
		for peer: int in hood.net.peers(): _exchange_net.send(peer, {"type": "call_ring", "token": int(call.get("token", 0))})
	_open_call()

func _phone_window():
	var manager = hood.get_autoload("UIManager") if is_instance_valid(hood) else null
	return manager.find_window(&"phone") if is_instance_valid(manager) else null

func _open_call() -> void:
	var phone = _phone_window()
	_previous_phone_page = phone.current_page() if is_instance_valid(phone) and phone.is_open else &""
	if is_instance_valid(hood) and is_instance_valid(hood.phone):
		hood.phone.open(_mod_id)
	_start_ring_sound()
	_emit_ticked()

func _restore_phone() -> void:
	var phone = _phone_window()
	if not is_instance_valid(phone) or not phone.is_open or phone.current_page() != StringName(_mod_id):
		return
	if _previous_phone_page == &"":
		phone.close()
	elif _previous_phone_page != StringName(_mod_id):
		phone.show_page(_previous_phone_page)

func _client_ring(token: int) -> void:
	if not _synced or _client_call.get("token") == token: return
	if not bool(setting("calls")):
		_client_request("call_hangup", [token])
		return
	_client_call = {"token": token, "status": "ringing"}
	_open_call()

func _on_call_ended(token: int) -> void:
	if _call_land_timer != null: _call_land_timer.stop()
	_stop_ring_sound()
	if _exchange_net != null and not _is_client():
		for peer: int in hood.net.peers(): _exchange_net.send(peer, {"type": "call_end", "token": token})
	_emit_ticked()

func active_call() -> Dictionary:
	if _is_client(): return _client_call.duplicate(true)
	return calls.view_for(_host_account) if is_instance_valid(calls) else {}

func _answer_taken() -> void:
	hood.ui.toast(hood.t("Someone else picked up."), 0, 2.0)

func call_answer(token: int, account: String = "") -> Dictionary:
	if _is_client(): return _client_request("call_answer", [token])
	var ringing: bool = active_call().get("status") == "ringing"
	var owner := account if not account.is_empty() else _host_account
	var result := calls.answer(token, owner)
	if result.get("ok", false):
		_stop_ring_sound()
		result["call"] = calls.view(token)
		for peer: int in hood.net.peers():
			if _account_for(peer) != owner:
				_exchange_net.send(peer, {"type": "call_end", "token": token, "answered": true})
		_emit_ticked()
		if ringing and owner != _host_account:
			_restore_phone()
	elif account.is_empty() and calls._active.get("owner", "") != "":
		_answer_taken()
	return result

func _net_call(peer: int, op: String, args: Array) -> Dictionary:
	var account := _account_for(peer)
	if account.is_empty() or account == _host_account or _peer_for(account) != peer:
		return {"ok": false}
	_update_call_participants()
	match op:
		"call_answer":
			return call_answer(args[0], account)
		"call_choose":
			return call_choose(args[0], args[1], account)
		"call_finished":
			if calls._active.get("owner") != account or calls._active.get("status") != "chosen" or calls._active.token != args[0]:
				return {"ok": false}
			_land_call(args[0])
			return {"ok": true}
		"call_hangup":
			call_hangup(args[0], account)
			return {"ok": true}
	return {"ok": false}

func call_choose(token: int, index: int, account: String = "") -> Dictionary:
	if _is_client():
		if _choice_pending: return {"ok": false}
		var request := _client_request("call_choose", [token, index])
		_choice_pending = request.get("pending", false)
		return request
	var owner := account if not account.is_empty() else _host_account
	# A four-second market tick could count time before the choice. Use the
	# one-shot timer for the full twenty seconds when a remote player owns it.
	var remote := owner != _host_account
	var timeout := INF if remote and _call_land_timer != null else Calls.SCENE_SECONDS
	var result := calls.choose(token, owner, index, timeout)
	if not result.ok: return result
	if remote:
		if _call_land_timer != null: _call_land_timer.start(Calls.SCENE_SECONDS)
		return {"ok": true, "call": calls.view(token), "tape": calls.tape(token)}
	# The reply stays readable first; the timeout then starts the scene.
	if _call_land_timer != null: _call_land_timer.start(3.0)
	_emit_ticked()
	return result

func _on_call_timeout() -> void:
	if _is_client():
		if _client_call.get("status") == "chosen":
			_play_call(_client_call, _client_tape)
	elif calls._active.get("status") == "chosen":
		var token: int = calls._active.token
		if calls._active.owner == _host_account:
			_play_call(calls.view(token), calls.tape(token))
		else:
			_land_call(token)

func _new_call_player() -> Node:
	var path := _base_dir.path_join("ui/cutscene.gd")
	if not ResourceLoader.exists(path): return null
	var script = load(path)
	if not script is GDScript or not script.can_instantiate(): return null
	return script.new()

func _play_call(page: Dictionary, tape: Dictionary) -> void:
	var token := int(page.token)
	_call_player = _new_call_player()
	if _call_player == null or not _call_player.has_signal("finished") or not _call_player.has_method("play"):
		_finish_scene(token)
		return
	add_child(_call_player)
	_call_player.connect("finished", _finish_scene, CONNECT_ONE_SHOT)
	var words := tape.duplicate(true)
	words.headline = hood.t(String(words.get("headline", "")))
	for shot: Dictionary in words.get("shots", []):
		shot.caption = hood.t(String(shot.get("caption", "")))
	_call_player.call("play", token, "%s/%d" % [page.id, page.choice], words)

func _clear_call_player() -> void:
	if is_instance_valid(_call_player):
		_call_player.queue_free()
	_call_player = null

func _finish_scene(token: int) -> void:
	_clear_call_player()
	if _is_client():
		if _client_call.get("token") == token and _client_call.status == "chosen":
			_client_request("call_finished", [token])
	else:
		_land_call(token)

func _show_call_result(tape: Dictionary) -> void:
	_call_result = tape
	if _call_result_timer != null: _call_result_timer.start()

func _land_call(token: int) -> void:
	if calls._active.get("token") != token or calls._active.status != "chosen": return
	if calls._active.owner == _host_account:
		_show_call_result(calls.tape(token))
	calls.land(token)
	_sweep_dead()
	_each_account(_sweep_liquidations)
	if _exchange_net != null: _exchange_net.publish()

func call_result() -> Dictionary:
	return _call_result.duplicate(true)

func call_hangup(token: int, account: String = "") -> void:
	if _is_client():
		if _choice_pending or _client_call.get("token") != token or _client_call.status == "chosen": return
		_stop_ring_sound()
		_client_call.clear()
		_client_request("call_hangup", [token])
		_emit_ticked()
		return
	_update_call_participants()
	calls.hangup(token, account if not account.is_empty() else _host_account)
	if account.is_empty() and active_call().is_empty():
		_stop_ring_sound()
		_emit_ticked()

func _update_call_participants() -> void:
	var accounts: Array[String] = [_host_account]
	for peer: int in hood.net.peers():
		accounts.append(_account_for(peer))
	calls.set_participants(accounts)

func _on_call_peer_left(_peer: int) -> void:
	if _is_client() or calls._active.is_empty(): return
	_update_call_participants()
	var owner := String(calls._active.get("owner", ""))
	if not owner.is_empty() and _peer_for(owner) == 0:
		calls.ignore(calls._active.token)


## Every farm breaks down on its own schedule; a save brings its own state back.
func _new_farm() -> RefCounted:
	var fresh := MinerFarm.new()
	fresh.set_seed(randi())
	return fresh


func farm_rigs() -> Array[Dictionary]:
	return farm.all()

func farm_slots() -> Array[Dictionary]:
	return farm.slots()

func farm_repair_cost(slot: int) -> int:
	return farm.repair_cost(slot)

func farm_stats() -> Dictionary:
	var quote := _bcrst_price()
	return {"count": farm.count(), "daily": farm.daily_income(quote), "hash": farm.hash_rate(), "mode": farm.mode(), "mode_name": farm.mode_name(), "capacity": farm.capacity(), "silo": farm.silo_coin(), "silo_value": farm.silo_coin() * quote, "quote": quote}

func buy_farmer(tier_id: String) -> Dictionary:
	if _is_client(): return _client_request("rig_buy", [tier_id])
	if not can_play() or _wallet == null or not _wallet.ready():
		return {"ok": false, "error": "The depot opens once the world is loaded."}
	var buyer: Variant = _player_for(_peer_for(_active_account))
	if not is_instance_valid(_depot) or not is_instance_valid(buyer) or not buyer is Node3D:
		return {"ok": false, "error": "Walk inside the Bitcorn Depot first."}
	if (buyer as Node3D).global_position.distance_to(_depot.global_position) > 5.0:
		return {"ok": false, "error": "Walk inside the Bitcorn Depot first."}
	if not _saving_ok:
		return {"ok": false, "error": "Buying is off: this game version's saves can't keep your farm."}
	if farm.count() >= MinerFarm.MAX_SLOTS:
		return {"ok": false, "error": "The farm is full. The landlord has feelings."}
	var wanted: Dictionary = {}
	for row: Dictionary in farm.all():
		if String(row.id) == tier_id: wanted = row; break
	if wanted.is_empty(): return {"ok": false, "error": "Unknown miner rig."}
	var cost := int(wanted.cost)
	if not _wallet.take(cost): return {"ok": false, "error": "Not enough cash and bank funds."}
	var result := farm.buy(tier_id)
	if not result.get("ok", false): _wallet.give(cost, 0)
	else:
		if is_instance_valid(_depot) and _depot.has_method("refresh"): _depot.refresh()
		_emit_ticked()
	return result

func farm_collect() -> Dictionary:
	if _is_client(): return _client_request("farm_collect", [])
	if not can_play(): return {"ok":false, "error":"The farm is unavailable."}
	var amount := farm.silo_coin()
	if amount <= 0.0: return {"ok":false, "error":"The silo is empty."}
	var price := _bcrst_price()
	var credited := portfolio.credit_mined("BCRST", amount, amount * price)
	if not credited.ok: return credited
	farm.collect()
	if is_instance_valid(_depot):
		_depot.refresh()
	_emit_ticked()
	return {"ok":true, "coin":amount, "value":credited.value}

func rig_buy(tier_id: String) -> Dictionary:
	return buy_farmer(tier_id)

func farm_repair(slot: int) -> Dictionary:
	if _is_client(): return _client_request("farm_repair", [slot])
	if not can_play() or not _wallet.ready(): return {"ok":false, "error":"The farm is unavailable."}
	var cost := farm.repair_cost(slot)
	if cost <= 0: return {"ok":false, "error":"That rig is not broken."}
	if not _wallet.take(cost): return {"ok":false, "error":"Not enough cash and bank funds."}
	var result := farm.repair(slot)
	if not result.ok: _wallet.give(cost, 0)
	elif is_instance_valid(_depot) and _depot.has_method("refresh"): _depot.refresh()
	_emit_ticked()
	return result

func farm_mode(value: int) -> Dictionary:
	if _is_client(): return _client_request("farm_mode", [value])
	var result := farm.set_mode(value); _emit_ticked(); return result

func _bcrst_price() -> float:
	var quote: Variant = _call(market, "price", ["BCRST"], 39850.0)
	return float(quote) if (quote is float or quote is int) and float(quote) > 0.0 else 39850.0


func buy(symbol: String, dollars: int) -> Dictionary:
	if _is_client(): return _client_request("buy", [symbol, dollars])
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
	_achievement_event("buy", {"symbol": symbol})
	_day_flows += float(dollars)
	_emit_ticked()
	return result


func sell(symbol: String, shares: float) -> Dictionary:
	if _is_client(): return _client_request("sell", [symbol, shares])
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
	_give(payout, maxi(0, int(floor(float(result["profit"])))))
	portfolio.from_save(trial.to_save())
	_day_flows -= float(payout)
	_achievement_event("sell", {"symbol": symbol, "profit": result["profit"], "proceeds": result["proceeds"]})
	result["proceeds"] = payout
	_emit_ticked()
	return result


func open_lev(symbol: String, margin: int, lev: int, side: int) -> Dictionary:
	if _is_client(): return _client_request("open_lev", [symbol, margin, lev, side])
	if not can_play() or _wallet == null or not _wallet.ready():
		return _trade_error("Trading is available in a loaded world.")
	if not _saving_ok:
		return _trade_error("Opening positions is paused until saving is available.")
	if not bool(_call(market, "can_trade", [symbol], false)):
		return _trade_error("This asset cannot trade right now.")
	# Meme coins gap 50x up or 98% down in one tick. Losses stop at the margin, so
	# leverage on them is free money. Spot only. (Also covers moon runs.)
	var asset_row: Variant = _call(market, "asset", [symbol], {})
	if asset_row is Dictionary and asset_row.get("class") == "meme_coin":
		return _trade_error("No leverage on meme coins. Buy spot like everybody else.")
	if bool(_call(market, "mooning", [symbol], false)):
		return _trade_error("No leverage while it's mooning. Buy spot like everybody else.")
	_sync_roster()
	var trial := Portfolio.new()
	trial.from_save(portfolio.to_save())
	trial.current_day = day()
	var result := trial.open_lev(symbol, margin, lev, side, float(_call(market, "price", [symbol], 0.0)))
	if not result.get("ok", false):
		return result
	if not _wallet.take(margin):
		return _trade_error("Not enough cash and bank funds.")
	portfolio.from_save(trial.to_save())
	_day_flows += float(margin)
	result.merge({"symbol": symbol, "margin": margin, "lev": lev, "side": side})
	_achievement_event("open_lev", result)
	_emit_ticked()
	return result


func close_lev(id: String) -> Dictionary:
	if _is_client(): return _client_request("close_lev", [id])
	if not can_play() or _wallet == null or not _wallet.ready():
		return _trade_error("Trading is available in a loaded world.")
	var symbol := ""
	for row: Dictionary in portfolio.lev_positions():
		if row.id == id:
			symbol = String(row.symbol)
			break
	if symbol.is_empty():
		return _trade_error("This position is already closed.")
	if not bool(_call(market, "can_trade", [symbol], false)):
		return _trade_error("This asset cannot trade right now.")
	var trial := Portfolio.new()
	trial.from_save(portfolio.to_save())
	var result := trial.close_lev(id, float(_call(market, "price", [symbol], -1.0)))
	if not result.get("ok", false):
		return result
	_pay_lev(result)
	portfolio.from_save(trial.to_save())
	_achievement_event("close_lev", result)
	_emit_ticked()
	return result


func _pay_lev(result: Dictionary) -> void:
	var payout := int(floor(float(result.get("payout", 0.0))))
	_give(payout, maxi(0, int(floor(float(result.get("profit", 0.0))))))
	_day_flows -= float(payout)
	result["payout"] = payout


func _sweep_liquidations() -> void:
	for row: Dictionary in portfolio.liquidations(market):
		var line := "LIQUIDATED."
		var flavor: Dictionary = _content.get("flavor", {})
		var lines: Variant = flavor.get("liquidation", [])
		if lines is Array and not lines.is_empty():
			line = String(lines[randi() % lines.size()])  # cosmetic: keep the market's RNG untouched
		var translated := String(hood.t(line)) if is_instance_valid(hood) and hood.has_method("t") else line
		_owner_toast(translated.replace("{SYMBOL}", String(row.symbol)), 2)
		_achievement_event("liquidated", row)


func _settle_lev_rug(symbol: String) -> void:
	if _wallet == null:
		return
	for row: Dictionary in portfolio.lev_positions():
		if row.symbol != symbol:
			continue
		var result: Dictionary = portfolio.close_lev(String(row.id), 0.0)
		if result.get("ok", false):
			_pay_lev(result)
			_achievement_event("close_lev", result)


func news_feed() -> Array[Dictionary]:
	return _feed.duplicate(true)


func day_pnl() -> float:
	if _is_client(): return _client_pnl
	if not is_instance_valid(market):
		return 0.0
	return portfolio.value(market) - _day_start_value - _day_flows


func _mark_day_start() -> void:
	_day_start_value = portfolio.value(market) if is_instance_valid(market) else 0.0
	_day_flows = 0.0


func day() -> int:
	if _is_client() and _synced: return int(market.day)
	return int(_state.get("day")) if is_instance_valid(_state) else 1


func can_play() -> bool:
	return is_instance_valid(_world) and _world.is_inside_tree() and is_instance_valid(hood) \
		and hood.net != null and hood.net.is_online() and (hood.net.is_host() or _synced) and is_instance_valid(market)


func show_depot_on_map() -> void:
	if not is_instance_valid(_depot):
		return
	var map = load("res://scripts/ui/map_window.gd")
	map.set_marker(_depot.global_position + Vector3(-4.8, 0, 0))
	hood.ui.toast(hood.t("Bitcorn Depot marked on the map."), 1, 3.0)


func open_depot() -> void:
	if is_instance_valid(hood):
		hood.phone.open(_mod_id)
	if is_instance_valid(_app) and _app.has_method("open_depot"):
		_app.call_deferred("open_depot")


func _on_world_ready(world: Node) -> void:
	if world == _world:
		return
	_world = world
	_install_depot(world)
	_exchange_net.reset()
	_synced = false
	if not hood.net.is_online():
		return
	if _is_client():
		market = ExchangeNet.Mirror.new()
		portfolio = Portfolio.new()
		farm = _new_farm()
		achievements = Achievements.new()
		achievements.setup(_content.get("flavor", {}))
		_exchange_net.request_sync()
		_timer.start()
		return
	_reset_market()
	_last_day = day()
	var account := ""
	if is_instance_valid(_save) and _save.has_method("account_id_for"):
		account = str(_save.call("account_id_for", hood.net.my_id()))
	_host_account = account
	_active_account = account
	_wallet = _wallet_for(hood.net.my_id())
	_stash_account()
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
			for owner: String in data.get("portfolios", {}):
				_load_account(owner, data.portfolios[owner])
			_select_account(_host_account)
			_restore_news(data.get("news", []))
			if data.get("market", {}).get("calls") is Dictionary: calls.from_save(data.market.calls)
			_last_day = int(data.get("last_day", day()))
		else:
			_error("Saved market could not be restored; starting a fresh market.")
			_reset_market()
	if not restored:
		_call(market, "new_day", [day()])
	_apply_market_speed()
	# Apply any dead state before the app can trade a loaded position.
	_sync_roster()
	_sweep_dead()
	_each_account(_mark_day_start)
	if _timer != null and is_instance_valid(market):
		_timer.start()
	_emit_ticked()
	# Clients that stayed connected through a host reload need the new state.
	for peer: int in hood.net.peers():
		_exchange_net.send(peer, _net_snapshot(peer))


func _install_depot(world: Node) -> void:
	if is_instance_valid(_depot):
		_depot.queue_free()
		_depot = null
	var Depot := load(_base_dir.path_join("world/depot.gd"))
	if Depot is Script:
		_depot = Depot.new()
		_depot.name = "BlockExchangeBitcornDepot"
		world.add_child(_depot)
		_depot.build(world, self)


func _on_session_ended(_reason: String) -> void:
	_clear_call_player()
	_choice_pending = false
	_client_tape = {}
	_stop_ring_sound()
	if _call_land_timer != null: _call_land_timer.stop()
	if _call_result_timer != null: _call_result_timer.stop()
	_call_result.clear()
	_client_call.clear()
	if _timer != null:
		_timer.stop()
	_world = null
	_depot = null
	_store = null
	_synced = false
	_accounts.clear()
	farm = _new_farm()
	if _exchange_net != null: _exchange_net.reset()


func _start_ring_sound() -> void:
	_stop_ring_sound()
	_on_ring_beep()
	if _ring_timer != null:
		_ring_timer.start()


func _stop_ring_sound() -> void:
	if _ring_timer != null:
		_ring_timer.stop()
	var sfx: Variant = hood.get_autoload("Sfx") if is_instance_valid(hood) else null
	if is_instance_valid(sfx) and sfx.has_method("stop_ui"):
		sfx.call("stop_ui", &"phone_ring")


func _on_ring_beep() -> void:
	var sfx: Variant = hood.get_autoload("Sfx") if is_instance_valid(hood) else null
	if is_instance_valid(sfx) and sfx.has_method("play_ui"):
		sfx.call("play_ui", &"phone_ring", -8.0)


func _clear_call_result() -> void:
	_call_result.clear()
	_emit_ticked()


func _on_wiped() -> void:
	if not can_play() or _is_client():
		return
	_reset_market()
	_active_account = _host_account
	_wallet = _wallet_for(hood.net.my_id())
	_stash_account()
	_last_day = day()
	_call(market, "new_day", [_last_day])
	_mark_day_start()
	_emit_ticked()
	if is_instance_valid(_depot) and _depot.has_method("refresh"): _depot.refresh()
	for peer: int in hood.net.peers():
		_exchange_net.send(peer, _net_snapshot(peer))


func _on_tick() -> void:
	if _is_client():
		if not _synced: _exchange_net.request_sync()
		return
	if not can_play():
		if _timer != null:
			_timer.stop()
		return
	# The clock also stops during the intro; no prices move while it is stopped.
	if not is_instance_valid(_state) or not bool(_state.get("clock_running")):
		return
	_call(market, "tick", [_ticks_per_day()])
	if is_instance_valid(calls):
		if not bool(setting("calls")) and calls._active.get("status") in ["ringing", "choosing"]:
			calls.ignore(calls._active.token)
		calls.tick(1.0 / float(_ticks_per_day()), _calls_may_ring(), TICK_SECONDS)
	_sweep_dead()
	_each_account(func():
		_flush_pending()
		_achievement_event("tick", {})
		_sweep_liquidations())
	_emit_ticked()
	_exchange_net.publish(true)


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
	if not can_play() or _is_client() or next_day <= _last_day:
		return
	var days_passed := next_day - _last_day
	_last_day = next_day
	_call(market, "new_day", [next_day])
	_sweep_dead()
	_each_account(func():
		_mark_day_start()
		portfolio.current_day = next_day
		for i in days_passed:
			portfolio.charge_vig()
		var dividend: int = portfolio.pay_dividends(market)
		if dividend > 0: _give(dividend)
		farm.advance(days_passed, _bcrst_price())
		_achievement_event("day", {}))
	_emit_ticked()
	if is_instance_valid(_depot) and _depot.has_method("refresh"): _depot.refresh()
	_exchange_net.publish()


func _on_saved() -> void:
	if not can_play() or _is_client() or _store == null:
		return
	if calls._active.get("status") == "chosen" and calls._active.owner == _host_account:
		_land_call(calls._active.token)
	var saved: Variant = _call(market, "to_save", [], {})
	if saved is Dictionary and is_instance_valid(calls): saved["calls"] = calls.to_save()
	if not saved is Dictionary or saved.is_empty():
		_error("Market returned no save data; checkpoint skipped.")
		return
	_stash_account()
	var ledgers := {}
	for account: String in _accounts:
		ledgers[account] = _account_save(account)
	if not _store.checkpoint(saved, ledgers.get(_host_account, {}), _feed, _last_day, ledgers) and _store.last_error != "":
		_error(_store.last_error)


func _reset_market() -> void:
	_accounts.clear()
	farm = _new_farm()
	market = _instance("core/market.gd", ["setup", "tick", "new_day", "assets", "asset", "price",
		"history", "day_history", "can_trade", "to_save", "from_save"])
	achievements = Achievements.new()
	achievements.setup(_content.get("flavor", {}))
	portfolio = Portfolio.new()
	portfolio.setup(_content.get("assets", []))
	_feed.clear()
	_last_toast = -100000.0
	if market == null:
		return
	_connect(market, "news", _on_news)
	_connect(market, "asset_changed", _on_asset_changed)
	_call(market, "setup", [_content, int(Time.get_unix_time_from_system()) ^ Time.get_ticks_usec()])
	calls = Calls.new()
	calls.setup(_content.get("calls", []), market, market.get("_rng"))
	_connect(calls, "rang", _on_call_rang)
	_connect(calls, "ended", _on_call_ended)
	_apply_market_speed()


func _on_news(item: Variant) -> void:
	if not item is Dictionary or not item.get("headline") is String:
		_error("Market emitted a news item without a headline.")
		return
	var copy: Dictionary = item.duplicate(true)
	_news_seq += 1
	copy["seq"] = _news_seq
	if not str(copy.get("tip_id", "")).is_empty():
		_each_account(func(): _achievement_event("tip", copy))
	if copy.get("symbols") is PackedStringArray:
		copy["symbols"] = Array(copy["symbols"])
	_feed.push_front(copy)
	if _feed.size() > 50:
		_feed.resize(50)
	news_posted.emit(copy.duplicate(true))
	if _exchange_net != null and not _is_client():
		for peer: int in hood.net.peers(): _exchange_net.send(peer, {"type": "news", "item": copy})
	_each_account(func(): _notify_news(copy))


func _notify_news(copy: Dictionary) -> void:
	if not can_play(): return
	if copy.get("tone") == "tip":
		if copy.get("tip_status", "pending") == "pending":
			_setting_toast(String(copy["headline"]), "tip_toasts")
		return
	# Remote preferences are evaluated on the receiving machine.
	if _active_account == _host_account and not bool(setting("news_toasts")): return
	var now := float(Time.get_ticks_msec()) / 1000.0
	if now - _last_toast < TOAST_SECONDS:
		return
	var symbols: Variant = copy.get("symbols", [])
	if not symbols is Array:
		return
	for row: Dictionary in portfolio.holdings() + portfolio.lev_positions():
		if symbols.has(row["symbol"]):
			_last_toast = now
			_setting_toast(String(copy["headline"]), "news_toasts", 2 if copy.get("tone") == "bad" else 0)
			break


func _on_asset_changed(symbol: String) -> void:
	_each_account(func(): _asset_changed(symbol))


func _asset_changed(symbol: String) -> void:
	var asset: Variant = _call(market, "asset", [symbol], {})
	if asset is Dictionary and bool(asset.get("dead", false)):
		_achievement_event("rug", {"symbol": symbol})
		portfolio.on_dead(symbol)
		_settle_lev_rug(symbol)
	_sync_roster()


func _sync_roster() -> void:
	# Relaunches can rename a coin. Its new ticker still owes crypto fees.
	var assets: Variant = _call(market, "assets", [], [])
	if assets is Array and not assets.is_empty():
		portfolio.setup(assets)


func _sweep_dead() -> void:
	_each_account(_sweep_player_dead)


func _sweep_player_dead() -> void:
	for row: Dictionary in portfolio.holdings():
		_asset_changed(String(row["symbol"]))
	for row: Dictionary in portfolio.lev_positions():
		_asset_changed(String(row["symbol"]))


func _restore_news(raw: Variant) -> void:
	_feed.clear()
	if not raw is Array:
		return
	for row: Variant in raw:
		if row is Dictionary and row.get("headline") is String:
			var copy: Dictionary = row.duplicate(true)
			_news_seq += 1
			copy["seq"] = _news_seq
			_feed.append(copy)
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


func _achievement_event(kind: String, data: Dictionary) -> void:
	if not is_instance_valid(market): return
	var now := float(day())
	# The game clock is fractional days, including accelerated time.
	if is_instance_valid(_state) and _state.get("time_of_day") != null:
		now += float(_state.get("time_of_day"))
	else:
		now = float(market.day) + fmod(float(market._time), 1.0)
	var unlocked: Array[String] = achievements.observe(kind, data, portfolio, market, now)
	if unlocked.is_empty() or not is_instance_valid(hood):
		return
	for row in achievements.entries():
		if unlocked.has(row.id):
			# Translate the pieces, not the filled string, so lang files can match them.
			var template := String(hood.t("TROPHY: %s"))
			if not template.contains("%s"): template = "TROPHY: %s"  # a lang file dropped the slot
			_setting_toast(template % String(hood.t(str(row.title))), "trophy_toasts")


func _is_client() -> bool:
	return is_instance_valid(hood) and hood.net != null and not hood.net.is_host()


func _client_request(op: String, args: Array) -> Dictionary:
	if not can_play(): return _trade_error("Waiting for the host's exchange snapshot.")
	return _exchange_net.request(op, args)


func _account_for(peer: int) -> String:
	return str(_save.call("account_id_for", peer)) if is_instance_valid(_save) and _save.has_method("account_id_for") else ""


func _peer_for(account: String) -> int:
	if account == _host_account: return int(hood.net.my_id())
	for peer: int in hood.net.peers():
		if _account_for(peer) == account: return peer
	return 0


func _player_for(peer: int):
	if peer <= 0 or not is_inside_tree(): return null
	# Same authenticated peer-id lookup as NetUtil, without naming a game class.
	for player: Node in get_tree().get_nodes_in_group(&"player"):
		if player.get("peer_id") == peer: return player
	return null


func _wallet_for(peer: int):
	var net: Node = hood.get_autoload("Net")
	var personal := is_instance_valid(net) and net.has_method("is_hosted_session") and bool(net.call("is_hosted_session"))
	return Wallet.new(_state, hood.net, func(): return _player_for(peer), personal)


func _load_account(account: String, data: Dictionary) -> void:
	if account == "": return
	var ledger := Portfolio.new()
	ledger.setup(_content.get("assets", []))
	ledger.from_save(data)
	var miners := _new_farm()
	miners.from_save(data.get("farm", {}))
	var trophies := Achievements.new()
	trophies.setup(_content.get("flavor", {}))
	trophies.from_save(data.get("achievements", {}))
	_accounts[account] = {"portfolio": ledger, "farm": miners, "achievements": trophies, "start": 0.0, "flows": 0.0,
		"toast": -100000.0, "pending": maxi(0, int(data.get("pending_payout", 0))),
		"earned": maxi(0, int(data.get("pending_earned", 0)))}


func _stash_account() -> void:
	if _active_account == "": return
	var row: Dictionary = _accounts.get(_active_account, {"pending": 0, "earned": 0})
	row.merge({"portfolio": portfolio, "farm": farm, "achievements": achievements, "start": _day_start_value,
		"flows": _day_flows, "toast": _last_toast}, true)
	_accounts[_active_account] = row


func _select_account(account: String) -> void:
	if not _accounts.has(account): _load_account(account, {})
	var row: Dictionary = _accounts[account]
	_active_account = account
	portfolio = row.portfolio
	farm = row.get("farm", _new_farm())
	achievements = row.achievements
	_day_start_value = float(row.start)
	_day_flows = float(row.flows)
	_last_toast = float(row.toast)
	_wallet = _wallet_for(_peer_for(account))
	if is_instance_valid(_depot) and _depot.has_method("refresh"): _depot.refresh()


## Synchronous only: callbacks never await. UI signals are suppressed while
## another player's objects are selected, so the host cannot see their ledger.
func _with_account(account: String, callback: Callable) -> Variant:
	if account == "": return null
	var previous := _active_account
	_stash_account()
	_select_account(account)
	var result: Variant = callback.call()
	_stash_account()
	if previous != "":
		_select_account(previous)
	return result


func _each_account(callback: Callable) -> void:
	if _accounts.is_empty():
		callback.call()
		return
	for account: String in _accounts.keys(): _with_account(account, callback)


func _account_save(account: String) -> Dictionary:
	var row: Dictionary = _accounts[account]
	var data: Dictionary = row.portfolio.to_save()
	data["achievements"] = row.achievements.to_save()
	data["farm"] = row.get("farm", _new_farm()).to_save()
	data["pending_payout"] = row.pending
	data["pending_earned"] = row.earned
	return data


func _give(amount: int, earned_amount: int = -1) -> void:
	if amount <= 0: return
	if _wallet != null and _wallet.can_pay():
		_wallet.give(amount, earned_amount)
		return
	if not _accounts.has(_active_account): return
	var row: Dictionary = _accounts[_active_account]
	row.pending = int(row.pending) + amount
	row.earned = int(row.earned) + (amount if earned_amount < 0 else clampi(earned_amount, 0, amount))


func _flush_pending() -> void:
	if not _accounts.has(_active_account) or _wallet == null or not _wallet.can_pay(): return
	var row: Dictionary = _accounts[_active_account]
	if int(row.pending) > 0:
		_wallet.give(int(row.pending), int(row.earned))
		row.pending = 0
		row.earned = 0


func _setting_toast(message: String, key: String, kind: int = 0) -> void:
	if _active_account == _host_account or _active_account == "":
		if not bool(setting(key)): return
	var previous := _toast_setting
	_toast_setting = key
	_owner_toast(message, kind)
	_toast_setting = previous


func _owner_toast(message: String, kind: int = 0) -> void:
	if _active_account == _host_account or _active_account == "":
		hood.ui.toast(hood.t(message), kind, 5.0)
		return
	var peer := _peer_for(_active_account)
	if peer > 0:
		_exchange_net.send(peer, {"type": "toast", "message": message, "kind": kind, "setting": _toast_setting})


func _emit_ticked() -> void:
	if _is_client() or _active_account == _host_account: ticked.emit()


func _net_trade(peer: int, request: Dictionary) -> Dictionary:
	var account := _account_for(peer)
	if account == "" or (peer != 1 and account == _host_account) or not is_instance_valid(_player_for(peer)):
		return _trade_error("Your player is not ready to trade.")
	var result: Dictionary = _with_account(account, func():
		_flush_pending()
		return callv(String(request.op), request.args))
	_emit_ticked()
	return result


func _net_private(peer: int) -> Dictionary:
	var account := _account_for(peer)
	# LAN account IDs are self-declared by the game. A guest must never alias
	# the host's ledger/body even if it claims the same ID during game login.
	if account == "" or (peer != 1 and account == _host_account): return {}
	return _with_account(account, func():
		_flush_pending()
		_sync_roster()
		_stash_account()
		return {"portfolio": _account_save(account), "cash": cash_available(), "pnl": day_pnl()})


func _net_snapshot(peer: int) -> Dictionary:
	var rows: Array[Dictionary] = []
	for asset: Dictionary in market.assets():
		var row := {}
		for key: String in asset:
			if not key.begins_with("_"): row[key] = asset[key]
		row["key"] = asset.get("_original_symbol", asset.symbol)
		row["_ticks"] = market.history(String(asset.symbol), 240)
		row["_closes"] = market.day_history(String(asset.symbol))
		rows.append(row)
	var packet := {"type": "snapshot", "day": day(), "assets": rows, "news": news_feed(), "own": _net_private(peer)}
	if calls._active.get("status") == "ringing" and not calls._active.hangups.has(_account_for(peer)):
		packet["ring"] = calls._active.token
	return packet


func _net_apply(packet: Dictionary) -> void:
	if not _is_client() or not is_instance_valid(_world): return
	var kind := String(packet.get("type", ""))
	if kind == "snapshot" or (kind == "delta" and _synced):
		market.apply(packet)
	if kind == "snapshot":
		_feed.assign(packet.get("news", []))
		_synced = true
		if packet.has("ring"):
			_client_ring(packet.ring)
	if packet.get("own") is Dictionary and not packet.own.is_empty():
		var own: Dictionary = packet.own
		portfolio.from_save(own.get("portfolio", {}))
		farm.from_save(own.get("portfolio", {}).get("farm", {}))
		if is_instance_valid(_depot):
			_depot.refresh()
		achievements.from_save(own.get("portfolio", {}).get("achievements", {}))
		portfolio.setup(market.assets())
		_client_cash = maxi(0, int(own.get("cash", 0)))
		_client_pnl = float(own.get("pnl", 0.0))
	if kind == "call_end" and _client_call.get("token") == packet.get("token"):
		_stop_ring_sound()
		if _call_land_timer != null: _call_land_timer.stop()
		_choice_pending = false
		if _client_call.status == "chosen":
			_clear_call_player()
			_show_call_result(_client_tape)
			_client_tape = {}
		_client_call.clear()
		if packet.get("answered", false):
			_restore_phone()
	if kind == "call_ring":
		_client_ring(packet.token)
	if kind == "news" and packet.get("item") is Dictionary:
		var item: Dictionary = packet.item.duplicate(true)
		_feed.push_front(item)
		if _feed.size() > 50: _feed.resize(50)
		news_posted.emit(item)
	if kind == "toast":
		var preference := str(packet.get("setting", ""))
		if preference.is_empty() or bool(setting(preference)):
			hood.ui.toast(hood.t(str(packet.get("message", ""))), int(packet.get("kind", 0)), 5.0)
	if kind == "result" and packet.get("result") is Dictionary:
		var result: Dictionary = packet.result
		if result.get("op") == "call_answer":
			if result.get("call") is Dictionary:
				_stop_ring_sound()
				_client_call = result.call
			else:
				_answer_taken()
		elif result.get("op") == "call_choose":
			_choice_pending = false
			if result.get("ok", false) and result.call.token == _client_call.get("token"):
				_client_call = result.call
				_client_tape = result.tape
				if _call_land_timer != null: _call_land_timer.start(3.0)
		trade_result.emit(result)
	_emit_ticked()

