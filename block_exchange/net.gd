extends RefCounted

## Only the host sends state. Requests never carry a price, account or payout.
const VERSION := 1
const CHANNEL := "exchange_v1"
const CHUNK_BYTES := 24000
const MAX_BYTES := 512 * 1024
var _api
var _ctx
var _mod_id := ""
var _next_id := 0
var _sequence := 0
var _rates := {}
var _last_ids := {}
var _private_hashes := {}
var _assembly := {}


class Mirror extends RefCounted:
	var day := 1
	var _rows: Array[Dictionary] = []
	var _original := {}
	var _symbols := {}
	func assets() -> Array[Dictionary]: return _rows
	func asset(symbol: String) -> Dictionary: return _symbols.get(symbol, {})
	func price(symbol: String) -> float: return float(asset(symbol).get("price", 0.0))
	func can_trade(symbol: String) -> bool:
		var row := asset(symbol)
		return not row.is_empty() and not row.get("dead", false) and not row.get("halted", false)
	func history(symbol: String, points: int = 120) -> PackedFloat32Array:
		var values: PackedFloat32Array = asset(symbol).get("_ticks", PackedFloat32Array())
		return values.slice(maxi(0, values.size() - maxi(0, points)))
	func day_history(symbol: String) -> PackedFloat32Array:
		return asset(symbol).get("_closes", PackedFloat32Array())
	func apply(packet: Dictionary) -> void:
		var next_day := int(packet.get("day", day))
		if packet.get("type") == "snapshot":
			_rows.clear()
			_original.clear()
			_symbols.clear()
			for source: Dictionary in packet.get("assets", []):
				var row := source.duplicate(true)
				_rows.append(row)
				_original[row.key] = row
		else:
			for quote: Array in packet.get("quotes", []):
				if quote.size() != 8 or not _original.has(quote[0]): continue
				var row: Dictionary = _original[quote[0]]
				if next_day > day:
					var closes: PackedFloat32Array = row.get("_closes", PackedFloat32Array())
					closes.append(float(row.price))
					row._closes = closes.slice(maxi(0, closes.size() - 60))
				if row.symbol != quote[1]:
					row._ticks = PackedFloat32Array()
				row.merge({"symbol": quote[1], "price": quote[2], "open": quote[3], "change_pct": quote[4],
					"halted": quote[5], "dead": quote[6], "name": quote[7]}, true)
				if packet.get("advance", false):
					var ticks: PackedFloat32Array = row.get("_ticks", PackedFloat32Array())
					ticks.append(float(row.price))
					row._ticks = ticks.slice(maxi(0, ticks.size() - 240))
		day = next_day
		_symbols.clear()
		for row in _rows: _symbols[row.symbol] = row


func _init(api = null, ctx = null, mod_id: String = "block_exchange") -> void:
	_api = api
	_ctx = ctx
	_mod_id = mod_id
	if _api != null: _api.on(_mod_id, CHANNEL, _receive)


func reset() -> void:
	_rates.clear()
	_last_ids.clear()
	_private_hashes.clear()
	_assembly.clear()
	# Ids only go up, across reloads too: a fresh client world must not reuse
	# ids the host already saw (it would be locked out as "already handled").
	_next_id = int(Time.get_unix_time_from_system() * 1000.0)


func request_sync() -> void:
	_api.send_to_host(_mod_id, CHANNEL, {"v": VERSION, "op": "sync"})


func request(op: String, args: Array) -> Dictionary:
	_next_id += 1
	var message := {"v": VERSION, "id": _next_id, "op": op, "args": args}
	if not valid_request(message): return {"ok": false, "error": "Invalid trade request."}
	if not _api.send_to_host(_mod_id, CHANNEL, message):
		return {"ok": false, "error": "The host could not be reached."}
	return {"ok": true, "pending": true, "request_id": _next_id}


func send(peer: int, packet: Dictionary) -> void:
	_sequence += 1
	for part: Dictionary in encode(packet, _sequence):
		_api.send_to(peer, _mod_id, CHANNEL, part)


func publish(advance: bool = false) -> void:
	if not _api.is_host(): return
	var packet := {"type": "delta", "day": _ctx.day(), "advance": advance, "quotes": []}
	for row: Dictionary in _ctx.market.assets():
		packet.quotes.append([row.get("_original_symbol", row.symbol), row.symbol, row.price, row.open,
			row.change_pct, row.halted, row.dead, row.name])
	for peer: int in _api.peers():
		send(peer, packet)
		var own: Dictionary = _ctx._net_private(peer)
		var fingerprint := hash(own)
		if _private_hashes.get(peer) != fingerprint:
			_private_hashes[peer] = fingerprint
			send(peer, {"type": "private", "own": own})


func _receive(peer: int, data: Variant) -> void:
	if not data is Dictionary: return
	if not _api.is_host():
		# NetUtil.SERVER_ID. Other clients must never mutate this mirror.
		if peer != 1: return
		var packet := decode_part(data)
		if not packet.is_empty(): _ctx._net_apply(packet)
		return
	if not _api.peers().has(peer) or not _version_ok(data.get("v")): return
	var op: Variant = data.get("op")
	if not op is String: return
	if not _ctx.can_play():
		# Answer trade requests so the client UI doesn't wait forever.
		if op != "sync" and data.get("id") is int and allow(peer, "trade", 4, 1000):
			send(peer, {"type": "result", "result": {"ok": false, "error": "The host is still loading. Try again.",
				"request_id": data.id, "op": op}, "own": {}})
		return
	if op == "sync":
		if allow(peer, "sync", 1, 2000): send(peer, _ctx._net_snapshot(peer))
		return
	if op in ["call_answer", "call_choose", "call_hangup"]:
		if not data.get("id") is int or int(data.id) <= 0 or not data.get("args") is Array: return
		if not allow(peer, "call", 4, 1000) or int(data.id) <= int(_last_ids.get(peer, 0)): return
		_last_ids[peer] = int(data.id)
		var args: Array = data.args
		var result: Dictionary = {}
		if op == "call_answer" and args.size() == 1 and args[0] is int: result = _ctx.call_answer(int(args[0]), _ctx._account_for(peer))
		elif op == "call_choose" and args.size() == 2 and args[0] is int and args[1] is int and int(args[1]) in [0, 1]: result = _ctx.call_choose(int(args[0]), int(args[1]), _ctx._account_for(peer))
		elif op == "call_hangup" and args.size() == 1 and args[0] is int: _ctx.call_hangup(int(args[0]), _ctx._account_for(peer)); result = {"ok": true}
		else: result = {"ok": false, "error": "Malformed call request."}
		result["request_id"] = data.id
		result["op"] = op
		send(peer, {"type": "result", "result": result})
		return
	if not valid_request(data): return
	var result: Dictionary
	if not allow(peer, "trade", 4, 1000):
		result = {"ok": false, "error": "Slow down. Wait a second between trades."}
	elif int(data.id) <= int(_last_ids.get(peer, 0)):
		result = {"ok": false, "error": "This trade request was already handled."}
	else:
		_last_ids[peer] = int(data.id)
		result = _ctx._net_trade(peer, data)
	result["request_id"] = data.id
	result["op"] = data.op
	send(peer, {"type": "result", "result": result, "own": _ctx._net_private(peer)})


func allow(peer: int, bucket: String, limit: int, interval: int, now: int = -1) -> bool:
	if now < 0: now = Time.get_ticks_msec()
	var key := "%d:%s" % [peer, bucket]
	var window: Array = _rates.get(key, [now, 0])
	if now - int(window[0]) >= interval: window = [now, 0]
	window[1] = int(window[1]) + 1
	_rates[key] = window
	return int(window[1]) <= limit


static func valid_request(data: Dictionary) -> bool:
	if not _version_ok(data.get("v")) or not data.get("id") is int or int(data.id) <= 0: return false
	var args: Variant = data.get("args")
	if not args is Array: return false
	match data.get("op"):
		"buy": return args.size() == 2 and _symbol(args[0]) and args[1] is int and args[1] > 0 and args[1] <= 1000000000
		"sell": return args.size() == 2 and _symbol(args[0]) and (args[1] is float or args[1] is int) and is_finite(float(args[1])) and float(args[1]) > 0.0 and float(args[1]) <= 1.0e18
		"open_lev": return args.size() == 4 and _symbol(args[0]) and args[1] is int and args[1] > 0 and args[1] <= 1000000000 and args[2] is int and args[2] in [2, 5, 10] and args[3] is int and args[3] in [-1, 1]
		"close_lev": return args.size() == 1 and args[0] is String and args[0].length() > 0 and args[0].length() <= 64
		"call_answer": return args.size() == 1 and args[0] is int and args[0] > 0
		"call_choose": return args.size() == 2 and args[0] is int and args[0] > 0 and args[1] is int and args[1] in [0, 1]
		"call_hangup": return args.size() == 1 and args[0] is int and args[0] > 0
		"rig_buy": return args.size() == 1 and _symbolish(args[0])
		"farm_collect": return args.is_empty()
		"farm_repair": return args.size() == 1 and args[0] is int and args[0] >= 0 and args[0] < 12
		"farm_mode": return args.size() == 1 and args[0] is int and args[0] >= 0 and args[0] <= 2
	return false


## Type-checked first: comparing a String to an int is a script error.
static func _version_ok(value: Variant) -> bool:
	return value is int and value == VERSION


static func _symbol(value: Variant) -> bool:
	return value is String and value.length() >= 2 and value.length() <= 6 and value == value.to_upper() and value.is_valid_identifier()

static func _symbolish(value: Variant) -> bool:
	return value is String and value.length() >= 3 and value.length() <= 12 and value.is_valid_identifier()


static func encode(packet: Dictionary, sequence: int = 1) -> Array[Dictionary]:
	var parts: Array[Dictionary] = []
	var raw := var_to_bytes(packet)
	if raw.size() > MAX_BYTES: return parts
	var bytes := raw.compress(FileAccess.COMPRESSION_DEFLATE)
	if bytes.size() > MAX_BYTES: return parts
	var total := ceili(float(bytes.size()) / CHUNK_BYTES)
	for index in total:
		parts.append({"v": VERSION, "seq": sequence, "index": index, "total": total,
			"bytes": bytes.slice(index * CHUNK_BYTES, (index + 1) * CHUNK_BYTES)})
	return parts


func decode_part(part: Dictionary) -> Dictionary:
	if not _version_ok(part.get("v")) or not part.get("seq") is int or not part.get("index") is int or not part.get("total") is int or not part.get("bytes") is PackedByteArray: return {}
	var total := int(part.total)
	var index := int(part.index)
	if total < 1 or total > ceili(float(MAX_BYTES) / CHUNK_BYTES) or index < 0 or index >= total or part.bytes.size() > CHUNK_BYTES: return {}
	if _assembly.get("seq") != part.seq: _assembly = {"seq": part.seq, "total": total, "parts": {}}
	if _assembly.total != total: return {}
	_assembly.parts[index] = part.bytes
	if _assembly.parts.size() < total: return {}
	var bytes := PackedByteArray()
	for i in total: bytes.append_array(_assembly.parts[i])
	_assembly.clear()
	bytes = bytes.decompress_dynamic(MAX_BYTES, FileAccess.COMPRESSION_DEFLATE)
	if bytes.is_empty(): return {}
	var decoded: Variant = bytes_to_var(bytes) # Object decoding is deliberately disabled.
	return decoded if decoded is Dictionary else {}
