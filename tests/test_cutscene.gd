extends RefCounted

const Cutscene := preload("../block_exchange/ui/cutscene.gd")


func test_unknown_scene_is_skipped_and_finished_once(t) -> void:
	var cutscene := Cutscene.new()
	t.get_root().add_child(cutscene)
	var finished: Array = []
	cutscene.finished.connect(func(token: int): finished.append(token))
	cutscene.play(41, "missing_scene", {})
	t.check(finished == [41], "unknown scene finishes as a skipped cutscene")
	cutscene.skip()
	t.check(finished == [41], "skip does not emit finished twice")
	cutscene.queue_free()


func test_play_then_skip_finishes_once(t) -> void:
	var cutscene := Cutscene.new()
	t.get_root().add_child(cutscene)
	var finished: Array = []
	cutscene.finished.connect(func(token: int): finished.append(token))
	cutscene.play(42, "ceo_boomerang/0", {})
	cutscene.skip()
	cutscene.skip()
	t.check(finished == [42], "played cutscene emits finished once when skipped")
	cutscene.queue_free()
