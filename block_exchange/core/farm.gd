extends RefCounted

## Pure Bitcorn farm state. Mining is measured in BCRST, never dollars.
const MAX_SLOTS := 12
const SILO_DAYS := 3
const MODES := ["chill", "normal", "cooking"]
const MODE_MULTIPLIERS := [0.6, 1.0, 1.7]
const BREAK_CHANCES := [0.0, 0.02, 0.12]
const TIERS := [
	{"id":"toaster", "name":"Toaster Rig", "price":250, "value_day":16, "hash":12},
	{"id":"cart", "name":"Shopping Cart Rig", "price":1200, "value_day":80, "hash":64},
	{"id":"arcade", "name":"Arcade Cabinet Rig", "price":4000, "value_day":280, "hash":230},
	{"id":"fridge", "name":"Quantum Fridge", "price":12000, "value_day":880, "hash":760},
	{"id":"hottub", "name":"Liquid Cooled Hot Tub", "price":35000, "value_day":2700, "hash":2400},
	{"id":"silo", "name":"The Corn Silo", "price":90000, "value_day":7300, "hash":6600},
]
var _slots: Array[Dictionary] = []
var _silo_coin := 0.0
var _mode := 1
var _rng := RandomNumberGenerator.new()

func _init() -> void:
	_rng.seed = 173
func tiers() -> Array[Dictionary]: return TIERS.duplicate(true)
func set_seed(value: int) -> void: _rng.seed = maxi(1, value)
func mode() -> int: return _mode
func mode_name() -> String: return MODES[_mode]
func silo_coin() -> float: return _silo_coin
func slot_count() -> int: return _slots.size()
func count(tier_id: String = "") -> int:
	if tier_id.is_empty(): return _slots.size()
	var total := 0
	for row: Dictionary in _slots:
		if String(row.id) == tier_id: total += 1
	return total
func slots() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for i in _slots.size():
		var row := _slots[i].duplicate(true); row["slot"] = i; out.append(row)
	return out
func all() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for tier: Dictionary in TIERS:
		out.append({"id":tier.id, "name":tier.name, "cost":tier.price, "price":tier.price,
			"daily":tier.value_day, "value_day":tier.value_day, "hash":tier.hash, "owned":count(tier.id)})
	return out
func set_mode(value: int) -> Dictionary:
	if value < 0 or value >= MODES.size(): return {"ok":false, "error":"Unknown farm mode."}
	_mode = value; return {"ok":true, "mode":_mode, "name":mode_name()}
func buy(tier_id: String) -> Dictionary:
	var tier := _tier(tier_id)
	if tier.is_empty(): return {"ok":false, "error":"Unknown miner rig."}
	if _slots.size() >= MAX_SLOTS: return {"ok":false, "error":"The 12-slot cage is full."}
	_slots.append({"id":tier.id, "broken":false})
	return {"ok":true, "id":tier.id, "cost":int(tier.price), "slot":_slots.size()-1}
func refund(tier_id: String) -> bool:
	for i in range(_slots.size()-1, -1, -1):
		if String(_slots[i].id) == tier_id: _slots.remove_at(i); return true
	return false
func repair(slot: int) -> Dictionary:
	if slot < 0 or slot >= _slots.size(): return {"ok":false, "error":"That cage slot is empty."}
	var row := _slots[slot]
	if not bool(row.get("broken", false)): return {"ok":false, "error":"That rig is already running."}
	var tier := _tier(String(row.id)); row["broken"] = false
	return {"ok":true, "cost":ceili(float(tier.price) * 0.15), "slot":slot}
func repair_cost(slot: int) -> int:
	if slot < 0 or slot >= _slots.size(): return 0
	return ceili(float(_tier(String(_slots[slot].id)).get("price", 0)) * 0.15)
## Advance by whole market days. Returns the silo balance after mining.
func advance(days: int, coin_price: float = 39850.0) -> float:
	if days <= 0: return _silo_coin
	var capacity := _capacity(coin_price)
	if capacity <= 0.0: return _silo_coin
	for _day in days:
		if _silo_coin >= capacity: break
		var mined := 0.0
		for row: Dictionary in _slots:
			if bool(row.get("broken", false)): continue
			if _mode > 0 and _rng.randf() < BREAK_CHANCES[_mode]: row["broken"] = true; continue
			mined += _daily_coin_for(String(row.id), MODE_MULTIPLIERS[_mode], coin_price)
		_silo_coin = minf(capacity, _silo_coin + mined)
	return _silo_coin
func collect() -> Dictionary:
	var amount := _silo_coin; _silo_coin = 0.0
	return {"ok":amount > 0.0, "coin":amount, "error":"The silo is empty." if amount <= 0.0 else ""}
func daily_coin(coin_price: float = 39850.0) -> float: return _daily_coin(MODE_MULTIPLIERS[_mode], coin_price)
func daily_income(coin_price: float = 39850.0) -> int: return int(floor(daily_coin(coin_price) * coin_price))
func hash_rate() -> int:
	var total := 0
	for row: Dictionary in _slots:
		if not bool(row.get("broken", false)): total += int(_tier(String(row.id)).get("hash", 0))
	return total
func to_save() -> Dictionary: return {"version":2, "slots":_slots.duplicate(true), "silo_coin":_silo_coin, "mode":_mode, "rng":_rng.state}
func from_save(data: Variant) -> void:
	_slots.clear(); _silo_coin = 0.0; _mode = 1
	if not data is Dictionary: return
	_mode = clampi(int(data.get("mode", 1)), 0, MODES.size()-1)
	var raw: Variant = data.get("slots", [])
	if raw is Array:
		for item: Variant in raw:
			if _slots.size() >= MAX_SLOTS or not item is Dictionary: break
			var tier := _tier(String(item.get("id", "")))
			if tier.is_empty(): continue
			_slots.append({"id":tier.id, "broken":bool(item.get("broken", false))})
	_silo_coin = maxf(0.0, float(data.get("silo_coin", 0.0)))
	var cap := _capacity(39850.0)
	_silo_coin = minf(_silo_coin, cap)
	var saved_rng: Variant = data.get("rng", 0)
	if saved_rng is String and String(saved_rng).is_valid_int(): saved_rng = int(saved_rng)
	if saved_rng is int and int(saved_rng) > 0: _rng.state = int(saved_rng)
func _daily_coin(mult: float, coin_price: float) -> float:
	if not is_finite(coin_price) or coin_price <= 0.0: coin_price = 39850.0
	var total := 0.0
	for row: Dictionary in _slots:
		if not bool(row.get("broken", false)): total += _daily_coin_for(String(row.id), mult, coin_price)
	return total

func _capacity(coin_price: float) -> float:
	var total := 0.0
	for row: Dictionary in _slots:
		total += _daily_coin_for(String(row.id), 1.0, coin_price)
	return total * SILO_DAYS
func _daily_coin_for(id: String, mult: float, coin_price: float) -> float:
	var tier := _tier(id)
	return float(tier.get("value_day", 0)) * mult / coin_price if not tier.is_empty() else 0.0
func _tier(id: String) -> Dictionary:
	for tier: Dictionary in TIERS:
		if String(tier.id) == id: return tier
	return {}
