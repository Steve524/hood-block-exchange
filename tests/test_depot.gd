extends RefCounted

const Farm := preload("../block_exchange/core/farm.gd")
const Depot := preload("../block_exchange/world/depot.gd")

class FakeContext extends RefCounted:
	var farm := Farm.new()
	var hood = null
	func farm_rigs() -> Array[Dictionary]: return farm.all()
	func farm_slots() -> Array[Dictionary]: return farm.slots()
	func farm_stats() -> Dictionary: return {"silo": farm.silo_coin(), "capacity": farm.capacity()}
	func farm_collect() -> Dictionary: return farm.collect()
	func buy_farmer(_id: String) -> Dictionary: return {"ok": false, "error": "headless"}

func test_every_mod_script_loads(t) -> void:
	var files: Array[String] = []
	_collect_scripts("res://block_exchange", files)
	for path in files:
		t.check(load(path) != null, "mod script loads: %s" % path)

func test_depot_builds_headless(t) -> void:
	var depot := Depot.new()
	var ctx := FakeContext.new()
	ctx.farm.buy("toaster")
	var world := Node3D.new()
	depot.build(world, ctx)
	t.check(depot.get_node_or_null("BitcornDepotFurnishing") != null, "depot furnishing root is built")
	t.check(depot.get_node("BitcornDepotFurnishing").get_child_count() > 10, "depot builds lights, fixtures and displays without the game")
	depot.free()
	world.free()

func test_rig_models(t) -> void:
	for tier in Farm.TIERS:
		for broken in [false, true]:
			var model := Depot.Rigs.build(tier.id, broken)
			t.check(model.get_child_count() > 0, "%s produces a rig" % tier.id)
			t.check(model.has_node("FaultVapor") == broken, "%s smoke follows damage" % tier.id)
			model.free()
	var unknown := Depot.Rigs.build("unknown", false)
	t.check(unknown is Node3D, "unknown rigs have a safe empty root")
	unknown.free()

func test_farm_price_independent_coin_and_capacity(t) -> void:
	var farm := Farm.new()
	farm.buy("toaster")
	var coin_at_low := farm.daily_coin(100.0)
	var coin_at_high := farm.daily_coin(100000.0)
	t.near(coin_at_low, 18.0 / 39850.0, 0.00000001, "coin yield uses the contract base price")
	t.near(coin_at_low, coin_at_high, 0.00000001, "coin yield does not change with market quote")
	farm.advance(3, 100.0)
	var stored := farm.silo_coin()
	farm.advance(3, 100000.0)
	t.near(farm.silo_coin(), stored, 0.00000001, "silo capacity is fixed in coin and stored coin never falls")

func test_farm_rng_save_is_exact_string(t) -> void:
	var farm := Farm.new()
	farm.buy("toaster")
	farm.set_mode(2)
	farm.advance(2)
	var saved := farm.to_save()
	t.check(saved.get("rng", null) is String, "farm RNG state is serialized as an exact string")
	var restored := Farm.new()
	restored.from_save(JSON.parse_string(JSON.stringify(saved)))
	farm.advance(4)
	restored.advance(4)
	t.check(JSON.stringify(farm.slots()) == JSON.stringify(restored.slots()) and is_equal_approx(farm.silo_coin(), restored.silo_coin()), "farm random state survives JSON")

func _collect_scripts(path: String, out: Array[String]) -> void:
	var dir := DirAccess.open(path)
	if dir == null: return
	for file in dir.get_files():
		if file.ends_with(".gd"): out.append(path.path_join(file))
	for folder in dir.get_directories(): _collect_scripts(path.path_join(folder), out)
