extends RefCounted
## Native modal pages for the incoming and answered call states.
var _page: VBoxContainer
var _ui
var _ctx
var _token := 0

func build_ringing(page: VBoxContainer, ui, ctx, token: int) -> void:
	_page = page; _ui = ui; _ctx = ctx; _token = token
	_page.add_child(_ui.label("INCOMING CALL", 14))
	_page.add_child(_ui.label("UNKNOWN NUMBER", 28))
	_page.add_child(_ui.label("Calling...", 18))
	_page.add_child(_ui.button("ANSWER", func(): _ctx.call_answer(_token)))
	_page.add_child(_ui.button("HANG UP", func(): _ctx.call_hangup(_token)))

func build_answered(page: VBoxContainer, ui, ctx, call: Dictionary) -> void:
	_page = page; _ui = ui; _ctx = ctx; _token = int(call.get("token", 0))
	_page.add_child(_ui.label("INCOMING CALL", 14))
	_page.add_child(_ui.label(String(call.get("caller", "UNKNOWN NUMBER")), 24))
	var portrait_script = load("res://mods/block_exchange/ui/cutscene.gd")
	if portrait_script != null and portrait_script.has_method("portrait"):
		var bust: Variant = portrait_script.call("portrait", String(call.get("id", "")))
		if bust is Control: _page.add_child(bust)
	_page.add_child(_ui.label(String(call.get("place", "")), 16))
	_page.add_child(_ui.label(String(call.get("opener", "")), 15))
	var choices: Array = call.get("choices", [])
	for i in choices.size():
		var button: Button = _ui.button(String(choices[i].get("label", "CHOICE %d" % (i + 1))), func(): _ctx.call_choose(_token, i))
		button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		button.custom_minimum_size.y = 64
		_page.add_child(button)
