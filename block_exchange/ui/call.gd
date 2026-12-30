extends RefCounted
## Native modal pages for the incoming and answered call states.
var _page: VBoxContainer
var _ui
var _ctx
var _token := 0
var _opener: Label
var _type
var _type_timer: Timer
var _choices: Array[Button] = []
var _hint: Control
var _portrait_provider

func build_ringing(page: VBoxContainer, ui, ctx, token: int) -> void:
	_page = page
	_ui = ui
	_ctx = ctx
	_token = token
	_page.tree_exiting.connect(_cleanup)
	_page.alignment = BoxContainer.ALIGNMENT_BEGIN
	_page.add_theme_constant_override("separation", 10)
	_page.add_child(_status_bar())
	_add_centered(_ui.label("INCOMING CALL", 14, true))
	_add_centered(_ui.label("UNKNOWN NUMBER", 28))
	_add_centered(_ui.label("Calling...", 18, true))
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 8)
	var answer: Button = _ui.button("ANSWER", func(): _ctx.call_answer(_token))
	var hangup: Button = _ui.button("HANG UP", func(): _ctx.call_hangup(_token))
	answer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hangup.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(answer)
	row.add_child(hangup)
	_page.add_child(row)
	_page.add_child(_back_hint())

func build_answered(page: VBoxContainer, ui, ctx, call: Dictionary) -> void:
	_page = page
	_ui = ui
	_ctx = ctx
	_token = int(call.get("token", 0))
	_page.tree_exiting.connect(_cleanup)
	_page.alignment = BoxContainer.ALIGNMENT_BEGIN
	_page.add_theme_constant_override("separation", 8)
	_page.add_child(_status_bar())
	var who := VBoxContainer.new()
	who.alignment = BoxContainer.ALIGNMENT_CENTER
	who.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for line: Label in [_ui.label("CONNECTED", 13, true), _ui.label(String(call.get("caller", "")), 22), _ui.label(String(call.get("place", "")), 14)]:
		line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		who.add_child(line)
	var card := HBoxContainer.new()
	card.add_theme_constant_override("separation", 8)
	_portrait_provider = _load_cutscene_script()
	if _portrait_provider != null and _portrait_provider.has_method("portrait"):
		var bust: Variant = _portrait_provider.call("portrait", String(call.get("id", "")))
		if bust is Control:
			card.add_child(bust)
	card.add_child(who)
	_page.add_child(_ui.padded(card, 8, 0, 8, 0))
	_opener = _ui.label("", 15)
	_opener.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_opener.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_opener.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_opener.custom_minimum_size.y = 82
	_opener.mouse_filter = Control.MOUSE_FILTER_STOP
	_opener.gui_input.connect(_on_opener_input)
	_page.add_child(_opener)
	var status := String(call.get("status", "choosing"))
	if status == "chosen":
		_add_centered(_ui.label("CALLER REPLY", 13, true))
		var reply: Label = _ui.label(String(call.get("reply", "")), 16)
		reply.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		reply.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		reply.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_page.add_child(reply)
	else:
		var choices: Array = call.get("choices", [])
		for i in choices.size():
			var button: Button = _ui.button(String(choices[i].get("label", "CHOICE %d" % (i + 1))), func(): _ctx.call_choose(_token, i))
			button.add_theme_font_size_override("font_size", 18)
			button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			button.custom_minimum_size = Vector2(0, 46)
			button.disabled = true
			_page.add_child(button)
			_choices.append(button)
		_hint = _ui.label("Click the story to finish reading", 12)
		_add_centered(_hint)
	if status == "chosen":
		_opener.text = String(call.get("opener", ""))
	else:
		_start_typewriter(String(call.get("opener", "")))

func build_result(page: VBoxContainer, ui, ctx, result: Dictionary) -> void:
	_page = page
	_ui = ui
	_ctx = ctx
	_page.tree_exiting.connect(_cleanup)
	_page.alignment = BoxContainer.ALIGNMENT_BEGIN
	_page.add_theme_constant_override("separation", 10)
	_page.add_child(_status_bar())
	_add_centered(_ui.label("MARKET UPDATE", 14, true))
	var headline: Label = _ui.label(String(result.get("headline", "")), 20)
	headline.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	headline.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	headline.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_page.add_child(headline)
	var jump := float(result.get("pct", 0.0))
	var move: Label = _ui.label("%s  %s" % [String(result.get("symbol", "")), _format_pct(jump)], 24)
	move.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	move.add_theme_color_override("font_color", Color(0.36, 0.86, 0.46) if jump >= 0.0 else Color(1.0, 0.37, 0.36))
	_page.add_child(move)
	var body: Label = _ui.label(String(result.get("body", "")), 14)
	body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_page.add_child(body)

func _start_typewriter(text: String) -> void:
	var script = load("res://scripts/ui/typewriter.gd") if ResourceLoader.exists("res://scripts/ui/typewriter.gd") else null
	if script is GDScript:
		_type = script.new()
		_type.start(text)
	else:
		_type = null
		_opener.text = text
		_enable_choices()
	if _type != null:
		_type_timer = Timer.new()
		_type_timer.wait_time = 0.03
		_type_timer.timeout.connect(_tick_typewriter)
		_page.add_child(_type_timer)
		_type_timer.start()

func _tick_typewriter() -> void:
	if _type == null or not is_instance_valid(_opener): return
	_opener.text = _type.tick(0.03)
	if _type.is_done():
		_enable_choices()
		if _type_timer != null: _type_timer.stop()

func _on_opener_input(event: InputEvent) -> void:
	var click := event as InputEventMouseButton
	if click != null and click.pressed and click.button_index == MOUSE_BUTTON_LEFT and _type != null and not _type.is_done():
		_type.skip()
		_opener.text = _type.full_text
		_enable_choices()

func _enable_choices() -> void:
	for button: Button in _choices:
		button.disabled = false
	if _hint != null:
		_hint.visible = false

func _add_centered(control: Control) -> void:
	control.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_page.add_child(control)

## The phone's own status bar, from the same parts. PhoneWindow keeps every label
## its _make_status_bar() makes, and these pages come and go, so it is built here.
func _status_bar() -> Control:
	var phone = _ui.phone
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	var owner_name: Label = phone._mono_label(_owner_name(), phone.FONT_STATUS, phone.FG)
	owner_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	owner_name.clip_text = true
	owner_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.add_child(owner_name)
	row.add_child(phone._make_signal_bars())
	var clock: Label = phone._mono_label(_clock_text(), phone.FONT_CLOCK, phone.FG)
	clock.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(clock)
	return _ui.padded(row, 8, 8, 8, 6)

func _owner_name() -> String:
	var player: Variant = _ctx.hood.player() if is_instance_valid(_ctx) and is_instance_valid(_ctx.hood) else null
	var name := String(player.get("display_name")).strip_edges() if is_instance_valid(player) and player.get("display_name") != null else ""
	return name if name != "" else "Tenant"

func _back_hint() -> Control:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var hints_path := "res://scripts/ui/input_hints.gd"
	if ResourceLoader.exists(hints_path):
		var hints = load(hints_path)
		if hints is GDScript:
			row.add_child(hints.call("make_chip", "RMB", "Back", 15))
	return row

func _clock_text() -> String:
	var state: Variant = _ctx.hood.get_autoload("GameState") if is_instance_valid(_ctx) and is_instance_valid(_ctx.hood) else null
	return String(state.clock_string()) if is_instance_valid(state) and state.has_method("clock_string") else "00:00"

func _format_pct(value: float) -> String:
	return "+%.1f%%" % value if value >= 0.0 else "%.1f%%" % value

func _load_cutscene_script():
	for path in ["res://mods/block_exchange/ui/cutscene.gd", "res://block_exchange/ui/cutscene.gd"]:
		if not ResourceLoader.exists(path): continue
		var script = load(path)
		if script is GDScript and script.can_instantiate(): return script.new()
	return null

func _cleanup() -> void:
	if _type_timer != null:
		_type_timer.stop()
	if _portrait_provider is Node and is_instance_valid(_portrait_provider):
		_portrait_provider.free()
	_portrait_provider = null
