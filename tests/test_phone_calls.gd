extends RefCounted

const Content := preload("../block_exchange/core/content.gd")
const Market := preload("../block_exchange/core/market.gd")


func test_phone_call_pack_has_twenty_branching_calls(t) -> void:
	var loaded: Dictionary = Content.load_dir("res://block_exchange/data")
	var calls: Array = []
	for arc: Dictionary in loaded.get("arcs", []):
		if arc.get("phone_call") is Dictionary:
			calls.append(arc)
	t.check(loaded.get("errors", []).is_empty(), "phone-call pack validates: " + str(loaded.get("errors", [])))
	t.check(calls.size() == 20, "exactly twenty phone calls are shipped")
	for arc: Dictionary in calls:
		var choices: Array = arc.phone_call.get("choices", [])
		t.check(choices.size() == 2, str(arc.id) + " has two choices")
		var steps: Dictionary = arc.steps
		var first: Dictionary = steps.get(String(choices[0].step), {})
		var second: Dictionary = steps.get(String(choices[1].step), {})
		t.check(float(first.get("effect", {}).get("jump", 0.0)) * float(second.get("effect", {}).get("jump", 0.0)) < 0.0,
			str(arc.id) + " choices move opposite ways")


func test_phone_call_choice_applies_effect_and_clears_pending(t) -> void:
	var market := Market.new()
	market.setup(Content.load_dir("res://block_exchange/data"), 7)
	var events: Variant = market.get("_events")
	var running := {"id": "call_ai_receipt", "symbols": ["TYPE"], "pending": []}
	events._active.append(running)
	events._fire(running, "ring")
	var before := market.price("TYPE")
	t.check(events.has_pending_phone_call("call_ai_receipt"), "incoming call stays answerable")
	t.check(market.answer_phone_call("call_ai_receipt", "red"), "player choice resolves")
	t.check(not events.has_pending_phone_call("call_ai_receipt"), "answered call clears pending state")
	t.check(market.price("TYPE") < before, "bearish answer moves the stock down")
	var saved := market.to_save()
	var restored := Market.new()
	restored.setup(Content.load_dir("res://block_exchange/data"), 0)
	t.check(restored.from_save(JSON.parse_string(JSON.stringify(saved))), "call state save restores")
	t.check(JSON.stringify(restored.to_save()) == JSON.stringify(saved), "call save remains deterministic")
