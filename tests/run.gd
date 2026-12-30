extends SceneTree

## Headless test runner: `godot --headless --path <repo> -s res://tests/run.gd`
## (or `python tools/dev.py unit`). Runs every `func test_*()` in every
## tests/test_*.gd. A test script extends RefCounted and fails by calling
## `t.fail("why")` on the `t` it gets: `func test_x(t) -> void`.

var failures := 0
var passed := 0
var current := ""


func fail(msg: String) -> void:
	failures += 1
	printerr("  FAIL %s: %s" % [current, msg])


func check(cond: bool, msg: String) -> void:
	if not cond:
		fail(msg)


func near(a: float, b: float, eps: float, msg: String) -> void:
	if absf(a - b) > eps:
		fail("%s (got %s, want %s)" % [msg, a, b])


func _initialize() -> void:
	# Run after the root viewport enters the tree so world-space tests can use
	# real global transforms.
	_run_tests.call_deferred()


func _run_tests() -> void:
	var dir := DirAccess.open("res://tests")
	var only := OS.get_cmdline_user_args()
	var files: Array[String] = []
	for f in dir.get_files():
		if only.size() > 0 and not only.has(f.trim_prefix("test_").trim_suffix(".gd")):
			continue
		if f.begins_with("test_") and f.ends_with(".gd"):
			files.append(f)
	files.sort()
	for f in files:
		var script: GDScript = load("res://tests/" + f)
		# A script that failed to parse still loads but can't be instantiated:
		# calling new() on it hangs the run, so fail the file instead.
		if script == null or not script.can_instantiate():
			failures += 1
			printerr("FAIL could not load %s" % f)
			continue
		var obj: Object = script.new()
		for m in script.get_script_method_list():
			var name := String(m.name)
			if not name.begins_with("test_"):
				continue
			current = "%s::%s" % [f, name]
			var before := failures
			obj.call(name, self)
			if failures == before:
				passed += 1
				print("  ok   %s" % current)
	print("\n%d passed, %d failed" % [passed, failures])
	quit(1 if failures > 0 or passed == 0 else 0)
