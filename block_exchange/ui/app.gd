extends RefCounted
## All game state comes through ctx. Rebuild only when navigating.

const Chart := preload("chart.gd")
const Degen := preload("degen.gd")
const UP := Color(0.36, 0.86, 0.46)
const DOWN := Color(1.0, 0.37, 0.36)
const GOLD := Color(0.98, 0.8, 0.16)
const DIM := Color(0.55, 0.55, 0.48)

var _page: VBoxContainer
var _ui
var _ctx
var _route := "home"
var _symbol := ""
var _kind := "stock"
var _days := false
var _stack: Array[Dictionary] = []
var _updates: Array[Callable] = []
var _body: VBoxContainer
var _feedback: Label
var _connected := false
var _can_play := false
var _degen_mode := true
var _pending_trades: Dictionary = {}
var _news_rows: Dictionary = {}
var _call_rows: Dictionary = {}
var _holding_rows: Dictionary = {}
var _max_armed_until := 0.0
var _max_armed_symbol := ""
var _degen := Degen.new()
const MAX_CONFIRM_SECONDS := 3.0


func build(page: VBoxContainer, ui, ctx) -> void:
	_disconnect()
	_page = page
	_ui = ui
	_ctx = ctx
	_route = "home"
	_stack.clear()
	_page.add_theme_constant_override("separation", 3)
	_page.visibility_changed.connect(_visibility_changed)
	_page.tree_exiting.connect(_page_exiting)
	if _ui.phone.has_signal("closed") and not _ui.phone.closed.is_connected(_disconnect):
		_ui.phone.closed.connect(_disconnect)
	_render()
	_visibility_changed()


func on_open(_unused_page = null, _phone = null) -> void:
	_connect()
	_refresh()


func open_depot() -> void:
	_stack.clear()
	_route = "farm"
	_render()


func on_close(_unused_page = null, _phone = null) -> void:
	_disconnect()


func on_back(_unused_page = null, _phone = null) -> bool:
	if _stack.is_empty():
		return false
	var previous: Dictionary = _stack.pop_back()
	_route = previous.route
	_kind = previous.kind
	_symbol = previous.symbol
	_render()
	return true


func _visibility_changed() -> void:
	if is_instance_valid(_page) and _page.is_visible_in_tree():
		on_open()
	else:
		_disconnect()


func _connect() -> void:
	if _connected or not is_instance_valid(_ctx):
		return
	_ctx.ticked.connect(_refresh)
	_ctx.news_posted.connect(_on_news)
	if _ctx.has_signal("trade_result"):
		_ctx.trade_result.connect(_on_trade_result)
	_connected = true


func _disconnect() -> void:
	if _connected and is_instance_valid(_ctx):
		if _ctx.ticked.is_connected(_refresh):
			_ctx.ticked.disconnect(_refresh)
		if _ctx.news_posted.is_connected(_on_news):
			_ctx.news_posted.disconnect(_on_news)
		if _ctx.has_signal("trade_result") and _ctx.trade_result.is_connected(_on_trade_result):
			_ctx.trade_result.disconnect(_on_trade_result)
	_pending_trades.clear()
	_connected = false


func _page_exiting() -> void:
	_disconnect()
	_updates.clear()
	_news_rows.clear()
	_call_rows.clear()
	_holding_rows.clear()
	_page = null


func _on_news(_item: Dictionary) -> void:
	_refresh()
	if _item.has("phone_call") and _route != "news" and not (_route == "asset" and Array(_item.get("symbols", [])).has(_symbol)):
		_show_phone_call(_item)


func _show_phone_call(item: Dictionary) -> void:
	if not is_instance_valid(_body):
		return
	var arc_id := String(item.get("arc_id", ""))
	var call: Dictionary = item.get("phone_call", {})
	if arc_id.is_empty() or call.is_empty() or _call_rows.has(arc_id):
		return
	var card := VBoxContainer.new()
	card.add_theme_constant_override("separation", 4)
	_append_phone_call(card, item)
	_body.add_child(card)
	_call_rows[arc_id] = card


func _phone_text(text: String, max_chars: int = 34) -> String:
	return text if text.length() <= max_chars else text.left(max_chars - 3) + "..."


func _append_phone_call(card: VBoxContainer, item: Dictionary) -> void:
	var arc_id := String(item.get("arc_id", ""))
	var call: Dictionary = item.get("phone_call", {})
	card.add_child(_label(_t("PHONE CALL / %s") % _phone_text(_t(String(call.get("caller", "Unknown number"))), 28), 14, GOLD))
	card.add_child(_label(_t(String(call.get("prompt", "The phone is buzzing."))), 13, DIM))
	var cutscene: Dictionary = item.get("cutscene", {})
	if not cutscene.is_empty():
		card.add_child(_label(_t("CUTSCENE / %s") % _t(String(cutscene.get("title", "INCOMING CALL"))), 12, GOLD))
		for beat: Variant in cutscene.get("beats", []):
			card.add_child(_label("• " + _phone_text(_t(String(beat)), 38), 12, DIM))
	var symbols: Array = Array(item.get("symbols", []))
	if not symbols.is_empty():
		card.add_child(_label(_t("MARKET IMPACT / %s") % ", ".join(PackedStringArray(symbols)), 11, DIM))
	card.add_child(_label(_t("CHOOSE ONE. THE CHART WILL REMEMBER."), 11, GOLD))
	var choice_buttons: Array[BaseButton] = []
	for choice: Dictionary in call.get("choices", []):
		var step_id := String(choice.get("step", ""))
		var button := _button(_phone_text(_t(String(choice.get("label", "Answer"))), 30), _answer_phone_choice.bind(arc_id, step_id, card, choice_buttons), 13)
		button.disabled = not _ctx.phone_call_pending(arc_id) if _ctx.has_method("phone_call_pending") else true
		choice_buttons.append(button)
		card.add_child(button)
	_updates.append(func():
		var pending: bool = _ctx.phone_call_pending(arc_id) if _ctx.has_method("phone_call_pending") else false
		for choice_button: BaseButton in choice_buttons:
			if is_instance_valid(choice_button): choice_button.disabled = not pending
	)


func _answer_phone_choice(arc_id: String, step_id: String, card: VBoxContainer, choice_buttons: Array[BaseButton]) -> void:
	if not _ctx.has_method("answer_phone_call") or not bool(_ctx.answer_phone_call(arc_id, step_id)):
		return
	for choice_button: BaseButton in choice_buttons:
		choice_button.disabled = true
	card.add_child(_label("CALL ANSWERED. CHECK THE CHART.", 12, UP))


func _go(route: String, value: String = "") -> void:
	_stack.append({"route": _route, "kind": _kind, "symbol": _symbol})
	_route = route
	if route == "market":
		_kind = value
	elif route == "asset":
		_symbol = value
		_days = false
	_render()


func _render() -> void:
	if not is_instance_valid(_page):
		return
	_pending_trades.clear()
	_can_play = bool(_ctx.can_play())
	_degen_mode = bool(_ctx.setting("degen_mode"))
	_updates.clear()
	_news_rows.clear()
	_call_rows.clear()
	_holding_rows.clear()
	_feedback = null
	for child: Node in _page.get_children():
		_page.remove_child(child)
		child.queue_free()
	var title := _t("BLOCKX / LIVE")
	match _route:
		"market": title = _t("BLOCKX / STOCKS") if _kind == "stock" else _t("BLOCKX / CRYPTO")
		"asset": title = _t("BLOCKX / %s") % _symbol
		"news": title = _t("BLOCKX / THE WIRE")
		"portfolio": title = _t("BLOCKX / YOUR BAG")
		"farm": title = _t("BLOCKX / BITCORN DEPOT")
	_page.add_child(_ui.title(title))
	_body = _ui.list(_page)
	_body.get_parent().size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 5)
	match _route:
		"home": _home()
		"market": _market()
		"asset": _asset()
		"news": _news()
		"portfolio": _portfolio()
		"farm": _farm()
	var hint: Control = _ui.back_hint()
	hint.size_flags_vertical = Control.SIZE_SHRINK_END
	_page.add_child(hint)
	_refresh()


func _refresh() -> void:
	if not is_instance_valid(_page):
		_disconnect()
		return
	if _can_play != bool(_ctx.can_play()) or _degen_mode != bool(_ctx.setting("degen_mode")):
		_render()
		return
	for update: Callable in _updates:
		update.call()


func _t(text: String) -> String:
	return String(_ctx.hood.t(text))


func _label(text: String = "", size: int = 16, color: Color = Color(0.92, 0.92, 0.86)) -> Label:
	var label: Label = _ui.label(_t(text), size)
	label.add_theme_color_override("font_color", color)
	return label


func _line(text: String, size: int = 16, color: Color = Color(0.92, 0.92, 0.86)) -> Label:
	var label := _label(text, size, color)
	_body.add_child(label)
	return label


func _button(text: String, action: Callable, size: int = 16) -> Button:
	var button: Button = _ui.button(_t(text), action)
	button.add_theme_font_size_override("font_size", size)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_compact_button(button)
	button.mouse_entered.connect(_compact_button.bind(button))
	button.mouse_exited.connect(_compact_button.bind(button))
	button.custom_minimum_size.y = 30
	return button


func _compact_button(button: Button) -> void:
	# Keep the native outline and hover, with tighter margins for phone controls.
	for state: String in ["normal", "hover", "pressed", "focus", "disabled"]:
		var style := button.get_theme_stylebox(state).duplicate() as StyleBox
		style.content_margin_left = 6
		style.content_margin_right = 6
		style.content_margin_top = 5
		style.content_margin_bottom = 5
		button.add_theme_stylebox_override(state, style)


## A digits-only dollar box in the phone's button look. Digits only: the phone
## lets WASD walk, so letters would move the player while typing.
func _amount_box(on_change: Callable, on_submit: Callable) -> LineEdit:
	var box := LineEdit.new()
	box.placeholder_text = _t("$ ANY AMOUNT")
	box.max_length = 10
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.custom_minimum_size.y = 30
	var look := _button("", func(): pass, 13)
	box.add_theme_font_override("font", look.get_theme_font("font"))
	box.add_theme_font_size_override("font_size", 13)
	for state: String in ["normal", "focus", "read_only"]:
		box.add_theme_stylebox_override(state, look.get_theme_stylebox("normal"))
	look.free()
	box.text_changed.connect(func(text: String):
		var digits := ""
		for c: String in text:
			if c >= "0" and c <= "9": digits += c
		if digits != text:
			box.text = digits
			box.caret_column = digits.length()
		on_change.call(mini(int(digits), 1000000000) if not digits.is_empty() else 0))
	box.text_submitted.connect(func(_text: String):
		box.release_focus()
		on_submit.call())
	return box


func _row(parent: Node) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 5)
	parent.add_child(row)
	return row


func _rule() -> void:
	var rule := ColorRect.new()
	rule.color = Color(1, 1, 1, 0.18)
	rule.custom_minimum_size.y = 1
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_body.add_child(rule)


func _home() -> void:
	_line("YOUR BLOCK. YOUR BAG.", 13, DIM)
	var value := _line("", 28)
	var daily := _line("", 15)
	var cash := _line("", 14, DIM)
	_updates.append(func():
		value.text = _money(float(_ctx.portfolio.value(_ctx.market)))
		var change := _day_profit()
		daily.text = _t("TODAY %s") % _signed_money(change)
		daily.add_theme_color_override("font_color", _ink(change))
		cash.text = _t("CASH + BANK %s  /  DAY %d") % [_money(_ctx.cash_available(), false), _ctx.day()]
	)
	var pending_call := _pending_call()
	if not pending_call.is_empty():
		var call_button := _button("PHONE CALL WAITING  /  OPEN THE WIRE", func(): _go("news"), 13)
		call_button.add_theme_color_override("font_color", GOLD)
		_body.add_child(call_button)
	var first := _row(_body)
	first.add_child(_button("STOCKS", func(): _go("market", "stock")))
	first.add_child(_button("CRYPTO", func(): _go("market", "crypto")))
	var second := _row(_body)
	second.add_child(_button("NEWS", func(): _go("news")))
	second.add_child(_button("PORTFOLIO", func(): _go("portfolio")))
	var farm_button := _button("BITCORN DEPOT", func(): _go("farm"))
	_body.add_child(farm_button)
	_rule()
	_line("ON THE MOVE", 13, DIM)
	# Three reusable slots: the leaders can change without rebuilding rows.
	var movers := {"list": []}
	_updates.append(func():
		var live: Array = _ctx.market.assets().filter(func(a): return not bool(a.get("dead", false)))
		live.sort_custom(func(a, b): return absf(float(a.get("change_pct", 0))) > absf(float(b.get("change_pct", 0))))
		movers.list = live)
	for index: int in range(3):
		var slot := {"symbol": ""}
		var button := _button("", func():
			if not String(slot.symbol).is_empty(): _go("asset", slot.symbol))
		_body.add_child(button)
		_updates.append(func():
			var assets: Array = movers.list
			button.visible = index < assets.size()
			if index < assets.size():
				var asset: Dictionary = assets[index]
				slot.symbol = asset.symbol
				button.text = "%s  %s  %s" % [asset.symbol, _money(float(asset.price)), _percent(float(asset.get("change_pct", 0)))]
				button.add_theme_color_override("font_color", _ink(float(asset.get("change_pct", 0)))))
	_rule()
	_line("FRESH OFF THE CURB", 13, DIM)
	var headline := _line("No news. Suspiciously quiet.", 15)
	_updates.append(func():
		var feed: Array = _ctx.news_feed()
		headline.text = _news_headline(feed[0]) if not feed.is_empty() else _t("No news. Suspiciously quiet.")
		headline.add_theme_color_override("font_color", GOLD if not feed.is_empty() and feed[0].get("tone") == "tip" else Color(0.92, 0.92, 0.86)))
	_host_note()


func _market() -> void:
	_line("EVERY DAY IS MARKET DAY.", 13, DIM)
	for asset: Dictionary in _ctx.market.assets():
		if String(asset.get("kind", "stock")) == _kind:
			_asset_row(String(asset.symbol), _body)
	_host_note()


func _asset_row(symbol: String, parent: VBoxContainer) -> Dictionary:
	var live_asset: Dictionary = _ctx.market.asset(symbol)
	var button := _button("", func(): _go("asset", String(live_asset.get("symbol", symbol))))
	button.custom_minimum_size.y = 58
	parent.add_child(button)
	var padding: MarginContainer = _ui.padded(HBoxContainer.new(), 9, 6, 9, 6)
	padding.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	button.add_child(padding)
	var row := padding.get_child(0) as HBoxContainer
	row.add_theme_constant_override("separation", 4)
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 1)
	row.add_child(info)
	var symbol_label := _label(symbol, 17)
	info.add_child(symbol_label)
	var detail := _label("", 12, DIM)
	info.add_child(detail)
	var chart := Chart.new()
	chart.sparkline = true
	chart.custom_minimum_size = Vector2(44, 32)
	row.add_child(chart)
	var prices := VBoxContainer.new()
	prices.custom_minimum_size.x = 112
	prices.add_theme_constant_override("separation", 1)
	row.add_child(prices)
	var price := _label("", 16)
	price.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	prices.add_child(price)
	var change := _label("", 13)
	change.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	prices.add_child(change)
	_ignore_mouse(padding)
	button.mouse_entered.connect(func(): padding.modulate = Color.BLACK)
	button.mouse_exited.connect(func(): padding.modulate = Color.WHITE)
	_updates.append(func():
		var current_symbol := String(live_asset.get("symbol", symbol))
		var asset: Dictionary = _ctx.market.asset(current_symbol)
		if asset.is_empty(): return
		var pct := float(asset.get("change_pct", 0))
		symbol_label.text = String(asset.get("symbol", symbol))
		detail.text = _badge(asset)
		if detail.text.is_empty(): detail.text = _t(String(asset.get("class", "")).replace("_", " ").to_upper())
		detail.add_theme_color_override("font_color", GOLD if not _badge(asset).is_empty() else DIM)
		price.text = _money(float(asset.price))
		price.add_theme_font_size_override("font_size", 14 if price.text.length() > 10 else 16)
		change.text = _percent(pct)
		change.add_theme_color_override("font_color", _ink(pct))
		chart.day_change = pct
		chart.set_prices(_ctx.market.history(current_symbol, 35)))
	return {"button": button, "detail": detail, "change": change}


func _asset() -> void:
	var asset: Dictionary = _ctx.market.asset(_symbol)
	if asset.is_empty():
		_line("This ticker left the block.")
		return
	var live_asset := asset
	_line(String(asset.get("name", _symbol)), 20)
	var price := _line("", 28)
	var change := _line("", 14)
	var chart := Chart.new()
	chart.custom_minimum_size.y = 89
	chart.label_font = price.get_theme_font("font")
	chart.empty_text = _t("No history yet")
	_body.add_child(chart)
	var ranges := _row(_body)
	var today := _button("TODAY", func(): _days = false; _refresh(), 13)
	var days := _button("60 DAYS", func(): _days = true; _refresh(), 13)
	ranges.add_child(today)
	ranges.add_child(days)
	var position := _line("", 13, DIM)
	var pnl := _line("", 13)
	var trade_buttons: Array[Button] = []
	var custom := {"dollars": 0, "button": null}
	if _ctx.can_play():
		var buys := _row(_body)
		for amount: int in [100, 1000, 10000, -1]:
			var title := {100: "$100", 1000: "$1K", 10000: "$10K", -1: "MAX"}
			var button := _button(_t("BUY %s") % title[amount], _buy.bind(amount), 12)
			buys.add_child(button)
			trade_buttons.append(button)
		var typed := _row(_body)
		var buy_typed := func():
			if custom.dollars > 0 and not custom.button.disabled: _buy(custom.dollars)
		typed.add_child(_amount_box(func(dollars: int):
			custom.dollars = dollars
			_refresh(), buy_typed))
		custom.button = _button("BUY", buy_typed, 12)
		custom.button.size_flags_horizontal = Control.SIZE_FILL
		custom.button.custom_minimum_size.x = 90
		typed.add_child(custom.button)
		var sells := _row(_body)
		for fraction: float in [0.25, 0.5, 1.0]:
			var title := "ALL" if fraction == 1.0 else "%d%%" % int(fraction * 100)
			var button := _button(_t("SELL %s") % _t(title), _sell.bind(fraction), 13)
			sells.add_child(button)
			trade_buttons.append(button)
	else:
		_host_note()
	_feedback = _line("", 13, GOLD)
	_feedback.visible = false
	_line(_t("FEES: %s, MIN $1") % ("1.5%" if asset.get("kind") == "crypto" else "0.5%"), 12, DIM)
	if _degen_mode:
		_degen.build_asset(self)
	_line(String(asset.get("tagline", "")), 15)
	_line(String(asset.get("bio", "")), 14, DIM)
	_rule()
	_line("WORD ON THE STREET", 13, DIM)
	var news := VBoxContainer.new()
	news.add_theme_constant_override("separation", 7)
	_body.add_child(news)
	_updates.append(func():
		# A relaunch renames the coin in place; follow it to its new ticker.
		var renamed := String(live_asset.get("symbol", _symbol))
		if renamed != _symbol:
			_symbol = renamed
			_render.call_deferred()
			return
		var current: Dictionary = _ctx.market.asset(_symbol)
		if current.is_empty(): return
		price.text = _money(float(current.price))
		var pct := float(current.get("change_pct", 0))
		change.text = "%s  %s" % [_percent(pct), _badge(current)]
		change.add_theme_color_override("font_color", GOLD if not _badge(current).is_empty() else _ink(pct))
		chart.set_prices(_ctx.market.day_history(_symbol) if _days else _ctx.market.history(_symbol))
		today.text = _t("TODAY") if _days else "> %s <" % _t("TODAY")
		days.text = "> %s <" % _t("60 DAYS") if _days else _t("60 DAYS")
		var holding := _holding(_symbol)
		var count := float(holding.get("shares", 0))
		position.text = _t("YOU: %s SHARES / %s") % [_shares(count), _money(count * float(current.price))]
		# Unrealized gain or loss against the fee-inclusive cost, so moves show.
		var basis := float(holding.get("cost_basis", 0))
		var gain := count * float(current.price) - basis
		pnl.visible = count > 0 and basis > 0
		pnl.text = _t("P/L %s / %s") % [_signed_money(gain), _percent(gain / basis * 100.0)] if pnl.visible else ""
		pnl.add_theme_color_override("font_color", _ink(gain))
		if custom.button != null:
			custom.button.disabled = not _ctx.market.can_trade(_symbol) or not _ctx.can_play() or custom.dollars <= 0 or _ctx.cash_available() < custom.dollars
		for i: int in range(trade_buttons.size()):
			var disabled: bool = not _ctx.market.can_trade(_symbol) or not _ctx.can_play()
			if i < 4:
				var required: int = [100, 1000, 10000, 2][i]
				disabled = disabled or _ctx.cash_available() < required
			else:
				disabled = disabled or count <= 0
			trade_buttons[i].disabled = disabled
		_sync_news(news, _symbol, 4))


func _buy(amount: int) -> void:
	if amount < 0:
		var now := Time.get_ticks_msec() / 1000.0
		if now > _max_armed_until or _max_armed_symbol != _symbol:
			# MAX spends cash AND bank: make it a deliberate second tap.
			_max_armed_until = now + MAX_CONFIRM_SECONDS
			_max_armed_symbol = _symbol
			if is_instance_valid(_feedback):
				_feedback.text = _t("Tap MAX again to spend %s (cash + bank).") % _money(_ctx.cash_available(), false)
				_feedback.visible = true
			return
		_max_armed_until = 0.0
	var dollars := int(_ctx.cash_available()) if amount < 0 else amount
	_result(_ctx.buy(_symbol, dollars), true)


func _sell(fraction: float) -> void:
	_result(_ctx.sell(_symbol, float(_holding(_symbol).get("shares", 0)) * fraction), false)


func _result(result: Dictionary, buying: bool) -> void:
	var message := _t(String(result.get("error", "Trade failed.")))
	if result.get("pending", false):
		_watch_trade(result, _result.bind(buying))
		message = _t("Sending to host...")
	elif bool(result.get("ok", false)):
		message = (_t("Bought %s shares. Fee %s.") % [_shares(float(result.get("shares", 0))), _money(float(result.get("fee", 0)))]) if buying else (_t("Sold. Received %s. Fee %s.") % [_money(float(result.get("proceeds", 0))), _money(float(result.get("fee", 0)))])
	if is_instance_valid(_feedback):
		_feedback.text = message
		_feedback.visible = true
	_refresh()


func _watch_trade(result: Dictionary, callback: Callable) -> void:
	if result.get("pending", false) and result.has("request_id"):
		_pending_trades[str(result.request_id)] = callback


func _on_trade_result(result: Dictionary) -> void:
	var id := str(result.get("request_id", ""))
	if _pending_trades.has(id):
		var callback: Callable = _pending_trades[id]
		_pending_trades.erase(id)
		callback.call(result)


func _news() -> void:
	_line("RUMORS MOVE MONEY.", 13, DIM)
	_updates.append(_sync_news.bind(_body, "", 50))


func _sync_news(parent: VBoxContainer, symbol: String, limit: int) -> void:
	var keep: Dictionary = {}
	var index := 0
	for item: Dictionary in _ctx.news_feed():
		var symbols: Array = Array(item.get("symbols", []))
		if not symbol.is_empty() and not symbols.has(symbol): continue
		if index >= limit: break
		var key := str(item.get("seq", index))
		keep[key] = true
		if not _news_rows.has(key):
			var card := VBoxContainer.new()
			card.add_theme_constant_override("separation", 3)
			var tone := String(item.get("tone", "wild"))
			var caption := _label(_t("DAY %d / %s") % [int(item.get("day", 0)), " · ".join(symbols) if not symbols.is_empty() else _t("THE BLOCK")], 12, DOWN if tone == "bad" else (UP if tone == "good" else GOLD))
			card.add_child(caption)
			card.add_child(_label(_news_headline(item), 16, GOLD if tone == "tip" else Color(0.92, 0.92, 0.86)))
			var body := String(item.get("body", ""))
			if not body.is_empty(): card.add_child(_label(body, 13, DIM))
			if item.has("phone_call"):
				_append_phone_call(card, item)
			if symbol.is_empty() and not symbols.is_empty():
				var target := String(symbols[0])
				card.add_child(_button(_t("OPEN %s") % target, func(): _go("asset", target), 13))
				for child: Node in card.get_children():
					if child is Control and not child is BaseButton: _ignore_mouse(child)
				card.mouse_filter = Control.MOUSE_FILTER_STOP
				card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
				card.gui_input.connect(func(event: InputEvent):
					if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
						_go("asset", target))
			parent.add_child(card)
			_news_rows[key] = card
		parent.move_child(_news_rows[key], index + (1 if parent == _body and _route == "news" else 0))
		index += 1
	for key: String in _news_rows.keys():
		if key == "empty" and index == 0: continue
		if not keep.has(key):
			var old: Node = _news_rows[key]
			old.get_parent().remove_child(old)
			old.queue_free()
			_news_rows.erase(key)
	if not _news_rows.has("empty") and index == 0:
		var empty := _label("No news. Suspiciously quiet.", 14, DIM)
		parent.add_child(empty)
		_news_rows["empty"] = empty


func _portfolio() -> void:
	_line("YOUR BAG", 13, DIM)
	var value := _line("", 28)
	var daily := _line("", 14)
	var stats := _line("", 14, DIM)
	_rule()
	_line("HOLDINGS / UNREALIZED P&L", 12, DIM)
	var holdings := VBoxContainer.new()
	holdings.add_theme_constant_override("separation", 5)
	_body.add_child(holdings)
	var empty := _line("Your bag is empty. Start small.", 15, DIM)
	_updates.append(func():
		value.text = _money(float(_ctx.portfolio.value(_ctx.market)))
		var change := _day_profit()
		daily.text = _t("TODAY %s") % _signed_money(change)
		daily.add_theme_color_override("font_color", _ink(change))
		var summary: Dictionary = _ctx.portfolio.stats()
		stats.text = _t("REALIZED %s\nDIVIDENDS %s\nBEST %s / WORST %s") % [_signed_money(_stat_amount(summary.get("realized_profit", 0))), _money(_stat_amount(summary.get("dividends_earned", 0))), _signed_money(_stat_amount(summary.get("best_trade", 0))), _signed_money(_stat_amount(summary.get("worst_trade", 0)))]
		var keep: Dictionary = {}
		for holding: Dictionary in _ctx.portfolio.holdings():
			var symbol := String(holding.symbol)
			keep[symbol] = true
			if not _holding_rows.has(symbol):
				var button := _button("", func(): _go("asset", symbol), 15)
				button.alignment = HORIZONTAL_ALIGNMENT_LEFT
				holdings.add_child(button)
				_holding_rows[symbol] = button
			var button: Button = _holding_rows[symbol]
			var worth := float(holding.shares) * float(_ctx.market.price(symbol))
			var profit := worth - float(holding.get("cost_basis", 0))
			button.text = "%s  %s\n%s  /  %s" % [symbol, _money(worth), _signed_money(profit), _t("%s shares") % _shares(float(holding.shares))]
			button.add_theme_color_override("font_color", _ink(profit))
		for symbol: String in _holding_rows.keys():
			if not keep.has(symbol):
				var old: Node = _holding_rows[symbol]
				holdings.remove_child(old)
				old.queue_free()
				_holding_rows.erase(symbol)
		empty.visible = keep.is_empty() and _ctx.portfolio.lev_positions().is_empty())
	_degen.build_positions(self)
	_trophies()
	_host_note()

func _farm() -> void:
	_body.add_theme_constant_override("separation", 4)
	var silo := _line("", 14, DIM)
	silo.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var value := _line("", 26)
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var level := ProgressBar.new()
	level.show_percentage = false
	level.custom_minimum_size.y = 6
	level.max_value = 1.0
	level.step = 0.001
	level.add_theme_stylebox_override("background", _bar_color(Color("37372f")))
	level.add_theme_stylebox_override("fill", _bar_color(GOLD))
	_body.add_child(level)
	var collect := _button("", func(): _farm_result(_ctx.farm_collect()))
	_body.add_child(collect)
	_rule()
	var rate := _line("", 14)
	rate.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var switches := _row(_body)
	var modes: Array[Button] = []
	var labels := [_t("CHILL"), _t("NORMAL"), _t("COOKING")]
	var effects := ["0.6x / 0%", "1x / 2%", "1.7x / 12%"]
	for i in 3:
		var dial := _button("", func(): _farm_result(_ctx.farm_mode(i)), 13)
		dial.text = "%s\n%s" % [labels[i], effects[i]]
		dial.toggle_mode = true
		dial.add_theme_color_override("font_pressed_color", Color.BLACK)
		dial.custom_minimum_size.y = 48
		switches.add_child(dial)
		modes.append(dial)
	var key := _line("Output / daily chance of breaking", 12, DIM)
	key.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_rule()
	var header := _line("", 14, DIM)
	var names := {}
	for tier: Dictionary in _ctx.farm_rigs():
		names[tier.id] = String(tier.name).trim_suffix(" Rig")
	var rows: Array[HBoxContainer] = []
	for i in 12:
		var row := _row(_body)
		var title := _label("", 14)
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(title)
		var running := _label("RUNNING", 13, UP)
		running.autowrap_mode = TextServer.AUTOWRAP_OFF
		row.add_child(running)
		var repair := _button("", func(): _farm_result(_ctx.farm_repair(i)), 13)
		repair.size_flags_horizontal = Control.SIZE_SHRINK_END
		row.add_child(repair)
		rows.append(row)
	_rule()
	_line("Buy rigs in the brick alley storage unit.", 14)
	_body.add_child(_button("SHOW ON MAP", func(): _ctx.show_depot_on_map(), 15))
	_updates.append(func():
		var s: Dictionary = _ctx.farm_stats()
		var slots: Array = _ctx.farm_slots()
		var filled := float(s.silo) / float(s.capacity) if s.capacity > 0 else 0.0
		silo.text = _t("SILO   %d%% FULL") % floori(filled * 100)
		level.value = filled
		value.text = _money(s.silo_value)
		collect.text = _t("COLLECT %.5f BCRST") % s.silo if s.silo > 0 else _t("SILO EMPTY")
		collect.disabled = s.silo <= 0
		rate.text = _t("%d GH/s    %s / day") % [s.hash, _money(s.daily, false)]
		for i in modes.size():
			var selected := i == int(s.mode)
			modes[i].set_pressed_no_signal(selected)
		header.text = _t("YOUR RIGS   %d / 12") % slots.size()
		for i in rows.size():
			var row := rows[i]
			row.visible = i < slots.size()
			if not row.visible:
				continue
			var slot: Dictionary = slots[i]
			row.get_child(0).text = "%02d  %s" % [i + 1, names.get(slot.id, slot.id)]
			row.get_child(1).visible = not slot.broken
			var repair := row.get_child(2) as Button
			repair.visible = slot.broken
			if slot.broken:
				repair.text = _t("REPAIR $%d") % _ctx.farm_repair_cost(i)
				row.get_child(0).add_theme_color_override("font_color", DOWN)
			else:
				row.get_child(0).remove_theme_color_override("font_color")
	)
	_host_note()


func _bar_color(color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	return style


func _farm_result(result: Dictionary) -> void:
	if not result.get("ok", false):
		_ctx.hood.ui.toast(_t(String(result.get("error", "The farm is unavailable."))), 2, 3.0)
	_refresh()


func _news_headline(item: Dictionary) -> String:
	var text := _t(str(item.get("headline", "")))
	return _t(str(item.get("from", "Unknown number"))) + ": " + text if item.get("tone") == "tip" else text


func _pending_call() -> Dictionary:
	if not _ctx.has_method("phone_call_pending"):
		return {}
	for item: Dictionary in _ctx.news_feed():
		var arc_id := String(item.get("arc_id", ""))
		if item.has("phone_call") and not arc_id.is_empty() and bool(_ctx.phone_call_pending(arc_id)):
			return item
	return {}


func _trophies() -> void:
	if _ctx.get("achievements") == null: return
	_rule()
	_line("TROPHIES", 13, GOLD)
	for row in _ctx.achievements.entries():
		var title := _line("", 14)
		var desc := _line("", 12, DIM)
		var id := str(row.id)
		_updates.append(func():
			for current in _ctx.achievements.entries():
				if current.id == id:
					title.text = _t(str(current.title))
					title.add_theme_color_override("font_color", GOLD if current.unlocked else DIM)
					desc.text = _t(str(current.desc)) if current.unlocked else _t("???")
					break)


func _holding(symbol: String) -> Dictionary:
	for item: Dictionary in _ctx.portfolio.holdings():
		if String(item.symbol) == symbol: return item
	return {}


func _day_profit() -> float:
	# Main tracks today's buys and sells, so fresh buys don't count as gains.
	return float(_ctx.day_pnl())


func _host_note() -> void:
	if not _ctx.can_play():
		_line("Waiting for host sync...", 14, GOLD)


func _badge(asset: Dictionary) -> String:
	if bool(asset.get("dead", false)): return _t("RUGGED")
	if bool(asset.get("halted", false)): return _t("HALTED")
	if float(asset.get("change_pct", 0)) >= 25.0: return _t("MOONING")
	return ""


func _ink(value: float) -> Color:
	return UP if value >= 0 else DOWN


func _percent(value: float) -> String:
	if not is_finite(value): return "--"
	value = snappedf(value, 0.1)
	if is_zero_approx(value): value = 0.0
	return ("+" if value >= 0 else "") + ("%.1f%%" % value)


func _signed_money(value: float) -> String:
	if not is_finite(value): return "--"
	value = snappedf(value, 0.01)
	return ("+" if value >= 0 else "-") + _money(absf(value))


func _money(value: float, cents: bool = true) -> String:
	if not is_finite(value): return "--"
	var magnitude := absf(value)
	var digits := 2 if cents else 0
	if magnitude > 0 and magnitude < 0.01: digits = 6
	if magnitude > 0 and magnitude < 0.000001: return ("-" if value < 0 else "") + "$" + _scientific(magnitude)
	var pieces := (str("%.*f" % [digits, magnitude])).split(".")
	var whole := String(pieces[0])
	var grouped := ""
	for i: int in range(whole.length()):
		if i > 0 and (whole.length() - i) % 3 == 0: grouped += ","
		grouped += whole[i]
	var fraction := String(pieces[1]) if pieces.size() > 1 else ""
	if digits > 2:
		while fraction.ends_with("0"): fraction = fraction.trim_suffix("0")
	return ("-" if value < 0 else "") + "$" + grouped + (("." + fraction) if not fraction.is_empty() else "")


func _shares(value: float) -> String:
	if not is_finite(value): return "--"
	if value > 0 and (value < 0.000001 or value >= 1.0e15): return _scientific(value)
	for unit in [[1.0e12, "T"], [1.0e9, "B"], [1.0e6, "M"], [1.0e3, "K"]]:
		if absf(value) >= float(unit[0]): return "%.2f%s" % [value / float(unit[0]), unit[1]]
	if value > 0 and value < 0.0001: return "%.8f" % value
	return ("%.4f" % value).trim_suffix("0000").trim_suffix("000").trim_suffix("00").trim_suffix("0").trim_suffix(".")


func _stat_amount(value: Variant) -> float:
	if value is Dictionary: return float(value.get("profit", 0))
	return float(value)


func _ignore_mouse(node: Control) -> void:
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for child: Node in node.get_children():
		if child is Control: _ignore_mouse(child)


func _scientific(value: float) -> String:
	var exponent := int(floor(log(value) / log(10.0)))
	return "%.2fe%d" % [value / pow(10.0, exponent), exponent]
