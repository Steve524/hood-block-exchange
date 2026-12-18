extends RefCounted

## Sidecar checkpoints follow the game's saves, never individual trades.
## The read-only _snapshot is needed because autosave emits before its worker
## has finished replacing the disk file. No game-owned data is ever modified.
const SAVE_DIR := "user://block_exchange"
var last_error := ""
var _save: Object
var _account := ""
var _slot_path := ""
var _file_path := ""


func _init(save_game: Object = null, account: String = "") -> void:
	_save = save_game
	_account = account


## False when saving is on but the game's save internals this relies on look
## different (a game update). Trading new money in then would not persist.
func healthy() -> bool:
	if not is_instance_valid(_save) or not bool(_save.get("enabled")):
		return true
	return int(_save.get("slot_index")) > 0 and _save.get("_snapshot") is Dictionary and _save.get("path") is String


func open_slot() -> Dictionary:
	last_error = ""
	_slot_path = ""
	_file_path = ""
	if not _enabled():
		return {}
	_slot_path = str(_save.get("path"))
	_file_path = SAVE_DIR.path_join("slot_%s_%s.json" % [_slot_path.sha256_text().left(16), _account.sha256_text().left(16)])
	# No household file means a new/deleted slot, even if its sidecar remains.
	var game := _read(_slot_path)
	if game.is_empty():
		return {}
	var stamp := _stamp(game)
	if stamp == "":
		last_error = "The game's save format changed; Block Exchange starts fresh."
		return {}
	var checkpoints: Variant = _read(_file_path).get("checkpoints", [])
	if checkpoints is Array:
		for row: Variant in checkpoints:
			if row is Dictionary and row.get("stamp", "") == stamp and row.get("data") is Dictionary:
				var data: Dictionary = row["data"].duplicate(true)
				data["portfolios"] = player_data(data, _account)
				return data
	return {}


func checkpoint(market_data: Dictionary, portfolio_data: Dictionary, feed: Array, last_day: int, portfolios: Dictionary = {}) -> bool:
	last_error = ""
	if not _enabled() or _file_path == "" or str(_save.get("path")) != _slot_path:
		return false
	var snapshot: Variant = _save.get("_snapshot")
	if not snapshot is Dictionary or snapshot.is_empty():
		return _error("The game's save snapshot is missing; holdings were not saved.")
	var stamp := _stamp(snapshot)
	if stamp == "":
		return _error("The game's save format changed; holdings were not saved.")
	var news: Array = feed.slice(0, 50).duplicate(true)
	var rows: Array = [{"stamp": stamp, "data": {"market": market_data,
		"portfolio": portfolio_data, "portfolios": portfolios if not portfolios.is_empty() else {_account: portfolio_data},
		"news": news, "last_day": last_day}}]
	var old: Variant = _read(_file_path).get("checkpoints", [])
	if old is Array:
		for row: Variant in old:
			if row is Dictionary and row.get("stamp", "") != stamp:
				rows.append(row)
				break
	if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SAVE_DIR)) != OK:
		return _error("Cannot create the Block Exchange save folder.")
	var temp := _file_path + ".tmp"
	var file := FileAccess.open(temp, FileAccess.WRITE)
	if file == null:
		return _error("Cannot write the Block Exchange checkpoint.")
	var stored := file.store_string(JSON.stringify({"version": 2, "checkpoints": rows}))
	file.close()
	if not stored or DirAccess.rename_absolute(ProjectSettings.globalize_path(temp), ProjectSettings.globalize_path(_file_path)) != OK:
		return _error("Cannot replace the Block Exchange checkpoint.")
	return true


## M1 held just the host's ledger. Never assign it to a joining player.
static func player_data(data: Dictionary, host_account: String) -> Dictionary:
	var players: Dictionary = {}
	if data.get("portfolios") is Dictionary:
		for account: Variant in data.portfolios:
			if account is String and account != "" and data.portfolios[account] is Dictionary:
				players[account] = data.portfolios[account].duplicate(true)
	elif data.get("portfolio") is Dictionary and host_account != "":
		players[host_account] = data.portfolio.duplicate(true)
	return players


func _enabled() -> bool:
	return is_instance_valid(_save) and bool(_save.get("enabled")) and int(_save.get("slot_index")) > 0


func _stamp(game: Dictionary) -> String:
	# Without these the stamp would match every save in the slot: refuse instead.
	var at: Variant = game.get("saved_at")
	var household: Variant = game.get("household")
	if not (at is float or at is int) or float(at) <= 0.0 or not household is Dictionary or household.is_empty():
		return ""
	# Sort keys and normalize numbers through JSON on both sides of a restart.
	var economy := {"saved_at": game.get("saved_at"), "household": game.get("household", {}),
		"players": game.get("players", {})}
	return JSON.stringify(JSON.parse_string(JSON.stringify(economy)), "", true).sha256_text()


func _read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		last_error = "Cannot read a Block Exchange save or household file."
		return {}
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if not parsed is Dictionary:
		last_error = "Invalid JSON in a Block Exchange save or household file."
		return {}
	return parsed


func _error(message: String) -> bool:
	last_error = message
	return false
