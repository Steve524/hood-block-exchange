extends RefCounted
## Native phone controls. The app owns navigation, styles and refresh callbacks.

var enabled := false
var margin := 100


func build_asset(app) -> void:
	if not bool(app._ctx.setting("degen_mode")):
		return
	var symbol := String(app._symbol)
	if app._ctx.market.asset(symbol).get("class") == "meme_coin":
		app._body.add_child(app._label("NO LEVERAGE ON MEME COINS. SPOT ONLY.", 12, app.DIM))
		return
	var toggle: Button = app._button("DEGEN MODE", func(): pass, 13)
	app._body.add_child(toggle)
	var controls := VBoxContainer.new()
	controls.add_theme_constant_override("separation", 4)
	controls.visible = enabled
	app._body.add_child(controls)
	toggle.pressed.connect(func():
		enabled = not enabled
		controls.visible = enabled
		toggle.text = app._t("DEGEN MODE / ON" if enabled else "DEGEN MODE / OFF"))
	toggle.text = app._t("DEGEN MODE / ON" if enabled else "DEGEN MODE / OFF")
	controls.add_child(app._label("MARGIN / LOSE IT ALL AT 10%", 12, app.GOLD))
	var amounts: HBoxContainer = app._row(controls)
	var presets: Dictionary = {}
	var typed: LineEdit = app._amount_box(func(dollars: int): margin = dollars; app._refresh(), func(): pass)
	for dollars: int in [100, 1000, 10000]:
		# clear() reports an empty box (margin 0), so pick the preset after it.
		var button: Button = app._button("", func(): typed.clear(); margin = dollars; app._refresh(), 13)
		amounts.add_child(button)
		presets[dollars] = button
	if margin not in presets:
		typed.text = str(margin)
	controls.add_child(typed)
	var feedback: Label = app._label("", 12, app.GOLD)
	feedback.visible = false
	_listen_result(app, feedback, true)
	var opens: Array[Button] = []
	for side: int in [1, -1]:
		var row: HBoxContainer = app._row(controls)
		for lev: int in [2, 5, 10]:
			var title: String = app._t("LONG %dx" if side == 1 else "SHORT %dx") % lev
			var button: Button = app._button(title, func():
				var result: Dictionary = app._ctx.open_lev(symbol, margin, lev, side)
				_show_result(app, feedback, result, true), 12)
			row.add_child(button)
			opens.append(button)
	controls.add_child(app._label("FEES ON NOTIONAL / DAILY VIG 0.5%", 11, app.DIM))
	app._body.add_child(feedback)
	app._updates.append(func():
		for dollars: int in presets:
			var label: String = {100: "$100", 1000: "$1K", 10000: "$10K"}[dollars]
			presets[dollars].text = "> %s <" % label if margin == dollars else label
		var blocked: bool = margin <= 0 or not app._ctx.can_play() or not app._ctx.market.can_trade(symbol) or app._ctx.cash_available() < margin
		for button: Button in opens:
			button.disabled = blocked)
	build_positions(app, symbol)


func build_positions(app, symbol: String = "") -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 5)
	app._body.add_child(box)
	box.add_child(app._label("LEVERAGED POSITIONS", 12, app.GOLD))
	var positions := VBoxContainer.new()
	positions.add_theme_constant_override("separation", 6)
	box.add_child(positions)
	var feedback: Label = app._label("", 12, app.GOLD)
	feedback.visible = false
	_listen_result(app, feedback, false)
	box.add_child(feedback)
	var rows: Dictionary = {}
	app._updates.append(func():
		var keep: Dictionary = {}
		for position: Dictionary in app._ctx.portfolio.lev_positions():
			if not symbol.is_empty() and position.symbol != symbol:
				continue
			var id := String(position.id)
			keep[id] = true
			if not rows.has(id):
				var card := VBoxContainer.new()
				card.add_theme_constant_override("separation", 1)
				positions.add_child(card)
				var top: HBoxContainer = app._row(card)
				var caption: Label = app._label("", 13)
				caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				top.add_child(caption)
				var close: Button = app._button("CLOSE", func():
					_show_result(app, feedback, app._ctx.close_lev(id), false), 12)
				close.size_flags_horizontal = Control.SIZE_SHRINK_END
				top.add_child(close)
				var value: Label = app._label("", 14)
				card.add_child(value)
				var risk: Label = app._label("LIQ RISK", 12, app.DOWN)
				risk.visible = false
				card.add_child(risk)
				var flash := risk.create_tween().set_loops()
				flash.tween_property(risk, "modulate:a", 0.2, 0.45)
				flash.tween_property(risk, "modulate:a", 1.0, 0.45)
				rows[id] = {"card": card, "caption": caption, "close": close, "value": value, "risk": risk}
			var row: Dictionary = rows[id]
			var worth: float = app._ctx.portfolio.lev_value(id, app._ctx.market.price(position.symbol))
			var basis := float(position.get("cost_basis", position.margin))
			var pnl := worth - basis
			row.caption.text = "%s / %s" % [position.symbol, app._t("LONG %dx" if int(position.side) == 1 else "SHORT %dx") % int(position.lev)]
			row.value.text = "%s / %s" % [app._money(worth), app._percent(pnl / basis * 100.0) if basis > 0 else "--"]
			row.value.add_theme_color_override("font_color", app._ink(pnl))
			row.risk.visible = worth < float(position.margin) * 0.3
			row.close.disabled = not app._ctx.can_play() or not app._ctx.market.can_trade(position.symbol)
		for id: String in rows.keys():
			if not keep.has(id):
				positions.remove_child(rows[id].card)
				rows[id].card.queue_free()
				rows.erase(id)
		box.visible = not keep.is_empty() or feedback.visible)


func _show_result(app, feedback: Label, result: Dictionary, opening: bool) -> void:
	var message: String = app._t(String(result.get("error", "Trade failed.")))
	if result.get("pending", false):
		message = app._t("Sending to host...")
		feedback.set_meta("request_id", int(result.get("request_id", -1)))
	elif result.get("ok", false):
		var opened: String = app._t("Added to your position. Fee %s.") if result.get("stacked", false) else app._t("Position open. Fee %s.")
		message = (opened % app._money(float(result.get("fee", 0)))) if opening else (app._t("Closed. Received %s. Fee %s.") % [app._money(float(result.get("payout", 0))), app._money(float(result.get("fee", 0)))])
	feedback.text = message
	feedback.visible = true
	app._refresh()


func _listen_result(app, feedback: Label, opening: bool) -> void:
	var ctx = app._ctx
	if not ctx.has_signal("trade_result"):
		return
	var receive := func(result: Dictionary):
		if String(result.get("op", "")) != ("open_lev" if opening else "close_lev"):
			return
		if not feedback.has_meta("request_id") or int(result.get("request_id", -2)) != int(feedback.get_meta("request_id")):
			return
		feedback.remove_meta("request_id")
		_show_result(app, feedback, result, opening)
	ctx.trade_result.connect(receive)
	feedback.tree_exiting.connect(func():
		if is_instance_valid(ctx) and ctx.trade_result.is_connected(receive):
			ctx.trade_result.disconnect(receive))
