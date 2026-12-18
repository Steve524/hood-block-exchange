extends RefCounted


func test_runner_works(t) -> void:
	t.check(1 + 1 == 2, "math")
