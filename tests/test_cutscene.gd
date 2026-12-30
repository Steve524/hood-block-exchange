extends RefCounted

const Cutscene := preload("../block_exchange/ui/cutscene.gd")
const Stage := preload("../block_exchange/ui/stage.gd")
const Cast := preload("../block_exchange/ui/cast.gd")
const Content := preload("../block_exchange/core/content.gd")


func _player(t, seen: Array) -> Node:
	var player := Cutscene.new()
	t.get_root().add_child(player)
	player.finished.connect(func(token: int): seen.append(token))
	return player


func test_every_choice_has_two_shots_and_every_caller_a_face(t) -> void:
	var scenes: Dictionary = Cutscene.pack().get("scenes", {})
	var sets: Dictionary = Cutscene.pack().get("sets", {})
	for call: Dictionary in Content.load_dir("res://block_exchange/data").calls:
		t.check(Cast.LOOKS.has(Cast.CALLERS.get(call.id, "")), "%s has a caller" % call.id)
		for choice in 2:
			var shots: Array = scenes.get("%s/%d" % [call.id, choice], [])
			t.check(shots.size() == call.choices[choice].shots.size(), "%s/%d has a shot per caption" % [call.id, choice])
			var length := 0.0
			for shot: Dictionary in shots:
				length += float(shot.s)
				t.check(sets.has(shot.set), "%s/%d is set somewhere" % [call.id, choice])
			t.check(length + Cutscene.TAPE_SECONDS + 1.0 < 16.0, "%s/%d ends before the host stops waiting" % [call.id, choice])


func test_every_shot_builds_and_moves(t) -> void:
	for id: String in Cutscene.pack().scenes:
		for shot: Dictionary in Cutscene.pack().scenes[id]:
			var stage := Stage.new()
			t.get_root().add_child(stage)
			stage.build(shot, Cutscene.pack().sets)
			stage.running = true
			for step in 3:
				stage._process(float(shot.s) / 2.0)
			t.check(stage.camera != null, id + " has a camera")
			for row: Array in shot.get("moves", []):
				t.check(stage._nodes.has(row[0]), "%s moves something real: %s" % [id, row[0]])
			stage.free()


func test_unknown_scene_finishes_at_once_and_only_once(t) -> void:
	var seen: Array = []
	var player := _player(t, seen)
	player.play(41, "missing/0", {})
	player.skip()
	t.check(seen == [41], "nothing to show ends the scene once")
	player.free()


func test_skip_and_full_play_finish_once(t) -> void:
	for skipped in [true, false]:
		var seen: Array = []
		var player := _player(t, seen)
		player.play(42, "ceo_boomerang/0", {"symbol": "TYPE", "pct": 38.0, "twist": true, "headline": "x", "shots": [{"caption": "one"}, {"caption": "two"}]})
		t.check(player._caption.text == "one", "the first caption shows")
		if skipped:
			player.skip()
			player.skip()
		else:
			for step in 90:
				player._process(0.5)
		t.check(seen == [42], "one finished signal")
		player.free()
