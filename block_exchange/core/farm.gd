extends RefCounted

## Pure Bitcorn miner ledger. The game boundary charges the wallet and credits
## the returned payout. Keeping this here makes the goofy hardware testable.
const TIERS := [
	{"id": "toaster", "name": "Basement Toaster Rig", "cost": 250, "daily": 8, "hash": 12},
	{"id": "shopping_cart", "name": "Shopping Cart ASIC", "cost": 1200, "daily": 48, "hash": 75},
	{"id": "warehouse", "name": "Abandoned Warehouse", "cost": 6000, "daily": 290, "hash": 520},
	{"id": "moon_base", "name": "Lunar Bitcorn Farm", "cost": 25000, "daily": 1450, "hash": 2800},
]
const MAX_UNITS := 25
var _units: Dictionary = {}
var _carry := 0.0

func count(tier_id: String = "") -> int:
	if tier_id.is_empty():
		var total := 0
		for value: Variant in _units.values(): total += int(value)
		return total
	return maxi(0, int(_units.get(tier_id, 0)))

func all() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for tier: Dictionary in TIERS:
		result.append({"id": tier.id, "name": tier.name, "cost": tier.cost,
			"daily": tier.daily, "hash": tier.hash, "owned": count(tier.id)})
	return result

func buy(tier_id: String) -> Dictionary:
	var tier := _tier(tier_id)
	if tier.is_empty(): return {"ok": false, "error": "Unknown miner rig."}
	if count() >= MAX_UNITS: return {"ok": false, "error": "The farm is full. The landlord has feelings."}
	_units[tier_id] = count(tier_id) + 1
	return {"ok": true, "id": tier_id, "cost": int(tier.cost), "daily": int(tier.daily), "error": ""}

func refund(tier_id: String) -> bool:
	if count(tier_id) <= 0: return false
	_units[tier_id] = count(tier_id) - 1
	return true

func advance(days: int) -> int:
	if days <= 0: return 0
	var daily := 0
	for tier: Dictionary in TIERS: daily += count(tier.id) * int(tier.daily)
	_carry += float(daily * days)
	var payout := int(floor(_carry))
	_carry -= payout
	return payout

func daily_income() -> int:
	var total := 0
	for tier: Dictionary in TIERS: total += count(tier.id) * int(tier.daily)
	return total

func hash_rate() -> int:
	var total := 0
	for tier: Dictionary in TIERS: total += count(tier.id) * int(tier.hash)
	return total

func to_save() -> Dictionary:
	return {"units": _units.duplicate(), "carry": _carry}

func from_save(data: Variant) -> void:
	_units.clear()
	_carry = 0.0
	if not data is Dictionary: return
	var raw: Variant = data.get("units", {})
	if raw is Dictionary:
		var remaining := MAX_UNITS
		for tier: Dictionary in TIERS:
			var amount := mini(clampi(int(raw.get(tier.id, 0)), 0, MAX_UNITS), remaining)
			if amount > 0: _units[tier.id] = amount
			remaining -= amount
			if remaining <= 0: break
	_carry = clampf(float(data.get("carry", 0.0)), 0.0, 0.99)

func _tier(id: String) -> Dictionary:
	for tier: Dictionary in TIERS:
		if tier.id == id: return tier
	return {}
