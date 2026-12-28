extends RefCounted

const Content := preload("../block_exchange/core/content.gd")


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
