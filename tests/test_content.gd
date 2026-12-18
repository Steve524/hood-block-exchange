extends RefCounted
## Content packs reject broken entries without losing valid neighbors.

const Content = preload("../block_exchange/core/content.gd")


func test_defaults_and_variants(t) -> void:
	var data := Content.load_dir("res://tests/fixtures/engine_valid")
	t.check(data.errors.is_empty(), "valid fixture: " + str(data.errors))
	t.check(data.assets.size() == 3 and data.arcs.size() == 1, "loads assets and arcs")
	t.near(float(data.assets[0].drift), 0.006, 0.000001, "fills growth drift")
	t.near(float(data.assets[1].volatility), 0.07, 0.000001, "fills crypto volatility")


func test_bad_entries_are_skipped(t) -> void:
	var data := Content.load_dir("res://tests/fixtures/engine_invalid")
	t.check(data.assets.size() == 1 and data.arcs.is_empty(), "only valid entries survive")
	t.check(data.errors.size() == 10, "all invalid entries and malformed file reported: " + str(data.errors))
	var errors := " ".join(data.errors)
	t.check("missing step" in errors and "placeholder" in errors and "sum to 1" in errors, "clear reference, placeholder, and chance errors")
	t.check(not Content.load_dir("res://tests/fixtures/no_such_content").errors.is_empty(), "missing directory is reported")


func test_real_content(t) -> void:
	var folder := DirAccess.open("res://block_exchange/data")
	if folder == null or folder.get_files().is_empty():
		print("  NOTE real content not present yet; fixture validation covered")
		return
	var data := Content.load_dir("res://block_exchange/data")
	t.check(data.errors.is_empty(), "real content errors: " + str(data.errors))
	t.check(not data.assets.is_empty(), "real roster exists")


func test_cycles_rug_targets_and_unmatched_templates(t) -> void:
	var data := Content.load_dir("res://tests/fixtures/engine_validation")
	t.check(data.assets.size() == 2 and data.arcs.size() == 2, "valid branching and meme rug survive invalid neighbors")
	t.check(data.errors.size() == 6, "cycles, unsafe rugs and empty template matches each report errors: " + str(data.errors))
	var errors := " ".join(data.errors)
	t.check("cyclic" in errors and "rug targets" in errors and "match no asset" in errors, "new validation errors explain the cause")


func test_tip_validation_and_flavor(t) -> void:
	var data := Content.load_dir("res://tests/fixtures/engine_valid")
	var arc: Dictionary = data.arcs[0].duplicate(true)
	arc.tip = {"text": ["Watch {SYMBOL}"], "lead_days": 0.25, "accuracy": 0.7}
	t.check(Content._arc_error(arc, {"WNGZ": true}, {}, data.assets).is_empty(), "valid tip and optional sender")
	for field in ["text", "from", "lead_days", "accuracy"]:
		var broken := arc.duplicate(true)
		broken.tip[field] = {"text": 9, "from": [], "lead_days": -1, "accuracy": 1.01}[field]
		t.check(not Content._arc_error(broken, {"WNGZ": true}, {}, data.assets).is_empty(), "reject invalid tip " + field)
	var flavor := Content.load_dir("res://tests/fixtures/flavor")
	t.check(flavor.assets.is_empty() and flavor.arcs.is_empty() and flavor.errors.is_empty(), "flavor assets/arcs keys ignored")
	t.check(flavor.flavor.tip_senders == ["Unc"] and flavor.flavor.achievements.is_empty(), "flavor exposed with default empty lists")
