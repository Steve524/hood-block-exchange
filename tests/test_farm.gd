extends RefCounted
const Farm := preload("../block_exchange/core/farm.gd")

func test_bitcorn_farm(t) -> void:
	var farm := Farm.new()
	t.check(farm.count() == 0 and farm.daily_income() == 0, "new farm starts empty")
	var bought := farm.buy("toaster")
	t.check(bought.ok and farm.count() == 1 and farm.hash_rate() == 12, "toaster rig installs")
	t.check(farm.advance(1) == 8, "one day pays toaster income")
	farm.buy("warehouse")
	t.check(farm.daily_income() == 298, "tier incomes stack")
	var saved: Dictionary = farm.to_save()
	var restored := Farm.new()
	restored.from_save(JSON.parse_string(JSON.stringify(saved)))
	t.check(JSON.stringify(restored.to_save()) == JSON.stringify(saved), "farm JSON round trip")
	for i in range(30): restored.buy("toaster")
	t.check(restored.count() == 25, "farm caps at twenty five rigs")
