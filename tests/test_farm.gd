extends RefCounted
const Farm := preload("../block_exchange/core/farm.gd")

func test_bitcorn_farm(t) -> void:
	var farm := Farm.new()
	t.check(farm.slot_count() == 0 and farm.mode() == 1, "new farm starts empty and normal")
	t.check(farm.buy("toaster").ok and farm.buy("cart").ok, "display rigs install")
	t.check(farm.slot_count() == 2 and farm.hash_rate() == 76, "two rigs occupy cage slots")
	farm.advance(1)
	t.check(farm.silo_coin() > 0.0 and farm.silo_coin() < 0.01, "one day mines fractional BCRST")
	var collected := farm.collect()
	t.check(collected.ok and farm.collect().ok == false, "collecting twice is empty")
	var saved: Dictionary = farm.to_save()
	var restored := Farm.new(); restored.from_save(JSON.parse_string(JSON.stringify(saved)))
	t.check(restored.slot_count() == farm.slot_count() and is_equal_approx(restored.silo_coin(), farm.silo_coin()) and restored.mode() == farm.mode(), "farm JSON round trip")
	var seeded := Farm.new(); seeded.buy("toaster"); seeded.set_mode(2); seeded.advance(2)
	var seeded_save := seeded.to_save(); var seeded_restored := Farm.new(); seeded_restored.from_save(JSON.parse_string(JSON.stringify(seeded_save))); seeded.advance(1); seeded_restored.advance(1)
	t.check(is_equal_approx(seeded.silo_coin(), seeded_restored.silo_coin()) and JSON.stringify(seeded.slots()) == JSON.stringify(seeded_restored.slots()), "random breakdown state survives JSON")
	var full := Farm.new()
	for i in 12: full.buy("toaster")
	t.check(full.buy("cart").ok == false and full.slot_count() == 12, "farm caps at twelve slots")
	var corrupt_data := []
	for i in 20:
		corrupt_data.append({"id":"toaster"} if i % 2 == 0 else {"id":"bogus"})
	var corrupt := Farm.new()
	corrupt.from_save({"slots":corrupt_data, "silo_coin":999, "mode":99})
	t.check(corrupt.slot_count() <= 12 and corrupt.mode() == 2, "corrupt save is bounded")
	t.check(Farm.new().set_mode(3).ok == false, "malformed mode rejected")
	var hot := Farm.new()
	for i in 12: hot.buy("toaster")
	hot.set_mode(2); hot.advance(20)
	var broken := 0
	for row in hot.slots(): broken += 1 if row.broken else 0
	t.check(broken > 0, "cooking mode can break rigs")
	for row in hot.slots():
		if row.broken: t.check(hot.repair(row.slot).ok and not hot.slots()[row.slot].broken, "broken rig repairs")
	var capped := Farm.new(); capped.buy("silo"); capped.advance(100)
	t.check(capped.silo_coin() <= 3.0 + 0.00001, "silo caps at three normal days")





