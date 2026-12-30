extends RefCounted
## Native modal pages for the incoming and answered call states.
var _page: VBoxContainer
var _ui
var _ctx
var _token := 0

func build_ringing(page: VBoxContainer, ui, ctx, token: int) -> void:
	_page = page; _ui = ui; _ctx = ctx; _token = token
	_clear()
	_page.add_child(_ui.title("UNKNOWN NUMBER"))
	_page.add_child(_ui.text("INCOMING CALL", true))
	_page.add_child(_ui.text("The phone is ringing.", false))
	_page.add_child(_ui.button("ANSWER", func(): _ctx.call_answer(_token), 14))
	_page.add_child(_ui.button("HANG UP", func(): _ctx.call_hangup(_token), 14))

func build_answered(page: VBoxContainer, ui, ctx, call: Dictionary) -> void:
	_page = page; _ui = ui; _ctx = ctx; _token = int(call.get("token", 0))
	_clear()
	_page.add_child(_ui.title(String(call.get("caller", "UNKNOWN NUMBER"))))
	_page.add_child(_ui.text(String(call.get("place", "")), true))
	_page.add_child(_ui.text(String(call.get("opener", "")), false))
	var choices: Array = call.get("choices", [])
	for i in choices.size():
		var label := String(choices[i].get("label", "CHOICE %d" % (i + 1)))
		var button := _ui.button(label, func(): _ctx.call_choose(_token, i), 14)
		button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		button.custom_minimum_size.y = 64
		_page.add_child(button)

func _clear() -> void:
	if not is_instance_valid(_page): return
	for child in _page.get_children(): child.queue_free()
