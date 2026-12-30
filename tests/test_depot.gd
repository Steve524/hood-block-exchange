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

class ShopSession extends "../block_exchange/main.gd":
	var buyer := Node3D.new()
	func can_play() -> bool: return true
	func _peer_for(_account: String) -> int: return 1
	func _player_for(_peer: int): return buyer

class Cash extends RefCounted:
	var balance := 250
	func ready() -> bool: return true
	func take(amount: int) -> bool:
		if balance < amount:
			return false
		balance -= amount
		return true

class Quote extends RefCounted:
	var current := 100.0
	func price(_symbol: String) -> float: return current

func test_far_purchase_and_collect_at_current_price(t) -> void:
	var session := ShopSession.new()
	session._wallet = Cash.new()
	session.market = Quote.new()
	session.portfolio.setup([{"kind": "crypto", "symbol": "BCRST"}])
	session._depot = Depot.new()
	session.add_child(session.buyer)
	session.add_child(session._depot)
	Engine.get_main_loop().root.add_child(session)
	session.buyer.position.x = 9.0
	t.check(not session.buy_farmer("toaster").ok, "far purchase rejected")
	t.check(session._wallet.balance == 250 and session.farm.count() == 0, "far purchase cannot debit or install")
	session.buyer.position.x = 1.0
	t.check(session.buy_farmer("toaster").ok and session._wallet.balance == 0, "near purchase charges the exact price")
	session.farm.set_mode(0)
	session.farm.advance(1, session.market.current)
	var amount: float = session.farm.silo_coin()
	session.market.current = 62420.0
	t.check(session.farm_collect().ok and not session.farm_collect().ok, "only collect once")
	var holding: Dictionary = session.portfolio.holdings()[0]
	t.check(holding.symbol == "BCRST", "credit the correct asset")
	t.near(holding.shares, amount, 0.000000001, "all mined shares are deposited")
	t.near(holding.cost_basis, amount * 62420, 0.000001, "collection uses today's value")
	session.free()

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

func test_cage_tracks_repair_and_swapped_farms(t) -> void:
	var world := Node3D.new()
	var depot := Depot.new()
	var ctx := FakeContext.new()
	ctx.farm.from_save({"slots": [{"id": "cart", "broken": true}], "silo_coin": 0.001})
	depot.build(world, ctx)
	var bay := depot.get_node("BitcornDepotFurnishing/OwnedRigs/Bay01")
	t.check(bay.has_node("Rig_cart/FaultVapor"), "restored faults smoke")
	t.check(depot._hopper._grain.visible_instance_count > 0, "restored hopper displays corn")
	ctx.farm.repair(0)
	depot.refresh()
	t.check(bay.has_node("Rig_cart") and not bay.has_node("Rig_cart/FaultVapor"), "repair removes smoke")
	var first := bay.get_child(0)
	ctx.farm.buy("fridge")
	depot.refresh()
	t.check(bay.get_child(0) == first, "new purchase does not restart other rigs")
	t.check(bay.get_parent().has_node("Bay02/Rig_fridge"), "new rig is in the next bay")
	ctx.farm = Farm.new()
	depot.refresh()
	t.check(bay.get_child_count() == 0 and depot._hopper._grain.visible_instance_count == 0, "swapping to empty farm clears models and corn")
	var slots := []
	for i in 12:
		slots.append({"id": Farm.TIERS[i % Farm.TIERS.size()].id, "broken": i == 1 or i == 8})
	ctx.farm.from_save({"slots": slots})
	depot.refresh()
	for i in 12:
		var rig := depot.get_node("BitcornDepotFurnishing/OwnedRigs/Bay%02d" % (i + 1)).get_child(0)
		var renderable: bool = rig.visible and rig.find_children("*", "MeshInstance3D", true, false).size() > 0
		for mesh_instance in rig.find_children("*", "MeshInstance3D", true, false):
			for surface in mesh_instance.mesh.get_surface_count() if mesh_instance.mesh else 0:
				renderable = renderable and mesh_instance.get_active_material(surface) != null
		t.check(renderable, "twelve-rig refresh keeps bay %02d renderable" % (i + 1))
	var unchanged := depot.get_node("BitcornDepotFurnishing/OwnedRigs/Bay01").get_child(0)
	depot.refresh()
	t.check(depot.get_node("BitcornDepotFurnishing/OwnedRigs/Bay01").get_child(0) == unchanged, "unchanged refresh reuses rig nodes")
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
	for tier in Farm.TIERS:
		var single := Farm.new()
		single.buy(tier.id)
		t.near(single.daily_coin(13), single.daily_coin(98103), 1e-12, tier.name + " ignores live price")
		t.near(single.daily_coin(), tier.value_day / Farm.COIN_BASE_PRICE, 1e-12, tier.name + " contract rate")
	var coin_at_low := farm.daily_coin(100.0)
	var coin_at_high := farm.daily_coin(100000.0)
	t.near(coin_at_low, 18.0 / 39850.0, 0.00000001, "coin yield uses the contract base price")
	t.near(coin_at_low, coin_at_high, 0.00000001, "coin yield does not change with market quote")
	farm.advance(3, 100.0)
	var stored := farm.silo_coin()
	farm.advance(3, 100000.0)
	t.near(farm.silo_coin(), stored, 0.00000001, "silo capacity is fixed in coin and stored coin never falls")

func test_break_preserves_existing_coin(t) -> void:
	var farm := Farm.new()
	farm.buy("silo")
	farm.set_mode(0)
	farm.advance(1)
	var before := farm.silo_coin()
	var capacity := farm.capacity()
	farm.set_mode(2)
	for seed_value in range(1, 200):
		farm.set_seed(seed_value)
		var snapshot := farm.to_save()
		farm.advance(1)
		if farm.slots()[0].broken:
			break
		farm.from_save(snapshot)
	t.check(farm.slots()[0].broken, "actually experienced a breakdown")
	farm.from_save(JSON.parse_string(JSON.stringify(farm.to_save())))
	t.near(farm.silo_coin(), before, 1e-12, "breaking and loading do not destroy stored coin")
	t.near(farm.capacity(), capacity, 1e-12, "capacity counts installed rigs")

func test_farm_rng_save_is_exact_string(t) -> void:
	var farm := Farm.new()
	farm.buy("toaster")
	farm.set_mode(2)
	farm.advance(2)
	var saved := farm.to_save()
	t.check(saved.get("rng", null) is String, "farm RNG state is serialized as an exact string")
	var restored := Farm.new()
	restored.from_save(JSON.parse_string(JSON.stringify(saved)))
	t.check(restored.to_save().rng == saved.rng, "random state restored exactly")
	for state in ["-9099009007199254741", "0", "8308009007199254741"]:
		restored.from_save({"rng": state})
		t.check(restored.to_save().rng == state, "exact state " + state)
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
