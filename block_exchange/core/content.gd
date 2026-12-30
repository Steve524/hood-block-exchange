extends RefCounted
## Validates independent JSON packs before they reach the simulation.

const Market = preload("market.gd")
const STOCK_CLASSES := ["dividend", "growth", "volatile", "penny"]
const COIN_CLASSES := ["major_coin", "alt_coin", "meme_coin"]
const TOKENS := ["SYMBOL", "NAME", "CEO", "SECTOR"]


static func load_dir(dir: String) -> Dictionary:
	var result := {"assets": [], "arcs": [], "errors": PackedStringArray(), "flavor": {"tip_senders": [], "tip_busted": [], "liquidation": [], "achievements": []}}
	var folder := DirAccess.open(dir)
	if folder == null:
		result.errors.append("Cannot open content directory: " + dir)
		return result
	var pending: Array = []
	var symbols := {}
	var ids := {}
	var files := folder.get_files()
	files.sort()
	for file in files:
		if not file.ends_with(".json"):
			continue
		# Cutscenes are a UI pack. The cutscene player validates and loads them
		# separately so a visual scene never becomes a market arc.
		if file == "cutscenes.json":
			continue
		var parser := JSON.new()
		var handle := FileAccess.open(dir.path_join(file), FileAccess.READ)
		if handle == null:
			result.errors.append(file + ": cannot read file")
			continue
		if parser.parse(handle.get_as_text()) != OK or not parser.data is Dictionary:
			result.errors.append(file + ": expected a JSON object")
			continue
		if file == "flavor.json":
			for key in result.flavor:
				if parser.data.get(key) is Array:
					result.flavor[key] = parser.data[key].duplicate(true)
			continue
		for field in ["assets", "arcs"]:
			var entries: Variant = parser.data.get(field, [])
			if not entries is Array:
				result.errors.append(file + ": " + field + " must be an array")
				continue
			for entry in entries:
				if field == "arcs":
					pending.append({"entry": entry, "file": file})
					continue
				var error := _asset_error(entry, symbols)
				if not error.is_empty():
					result.errors.append(file + ": " + error)
					continue
				var asset_data: Dictionary = entry.duplicate(true)
				for key in Market.DEFAULTS[asset_data["class"]]:
					if not asset_data.has(key):
						asset_data[key] = Market.DEFAULTS[asset_data["class"]][key]
				symbols[asset_data.symbol] = true
				result.assets.append(asset_data)
	for item in pending:
		var error := _arc_error(item.entry, symbols, ids, result.assets)
		if not error.is_empty():
			result.errors.append(item.file + ": " + error)
		else:
			ids[item.entry.id] = true
			result.arcs.append(item.entry.duplicate(true))
	return result


static func _number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value))


static func _strings(value: Variant, allow_empty: bool = true) -> bool:
	if not value is Array or (not allow_empty and value.is_empty()):
		return false
	for part in value:
		if not part is String or part.is_empty():
			return false
	return true


static func _symbol(value: Variant) -> bool:
	if not value is String or value.length() < 2 or value.length() > 6:
		return false
	for byte in value.to_ascii_buffer():
		if byte < 65 or byte > 90:
			return false
	return true


static func _asset_error(value: Variant, symbols: Dictionary) -> String:
	if not value is Dictionary:
		return "asset must be an object"
	var label := "asset %s: " % str(value.get("symbol", "?"))
	if not _symbol(value.get("symbol")) or symbols.has(value.get("symbol")):
		return label + "invalid or duplicate symbol"
	if not value.get("name") is String or str(value.get("name", "")).is_empty():
		return label + "name is required"
	var kind: Variant = value.get("kind")
	var category: Variant = value.get("class")
	if (kind != "stock" or not STOCK_CLASSES.has(category)) and (kind != "crypto" or not COIN_CLASSES.has(category)):
		return label + "class must match kind"
	if not _number(value.get("price")) or float(value.price) <= 0:
		return label + "price must be positive"
	for key in ["drift", "volatility", "dividend", "rug_chance", "moon_chance"]:
		if not value.has(key):
			continue
		if not _number(value[key]):
			return label + key + " must be finite numeric data"
		if key != "drift" and float(value[key]) < 0:
			return label + key + " must be nonnegative"
		if key.ends_with("chance") and float(value[key]) > 1:
			return label + key + " must be between 0 and 1"
		if key in ["rug_chance", "moon_chance"] and category != "meme_coin":
			return label + key + " is meme-only"
	if category != "dividend" and float(value.get("dividend", 0)) != 0:
		return label + "only dividend stocks pay dividends"
	for key in ["tagline", "bio", "ceo", "founder", "sector"]:
		if value.has(key) and not value[key] is String:
			return label + key + " must be text"
	if value.has("tags") and not _strings(value.tags):
		return label + "tags must be strings"
	if value.has("relaunch_names"):
		if category != "meme_coin" or not value.relaunch_names is Array:
			return label + "relaunch_names is a meme-only list"
		for name in value.relaunch_names:
			if not name is Dictionary or not _symbol(name.get("symbol")) or not name.get("name") is String or str(name.get("name", "")).is_empty():
				return label + "invalid relaunch name"
	return ""


static func _text_error(value: Variant, market_scope: bool) -> String:
	var variants: Array = [value] if value is String else (value if value is Array else [])
	if variants.is_empty():
		return "text must be a string or nonempty string list"
	var pattern := RegEx.new()
	pattern.compile("[{]([^{}]*)[}]")  # no leading backslashes: the game's scanner reads them as a network path
	for text in variants:
		if not text is String:
			return "text variants must be strings"
		for found in pattern.search_all(text):
			if market_scope or not TOKENS.has(found.get_string(1)):
				return "invalid placeholder " + found.get_string()
		var stripped := pattern.sub(text, "", true)
		if "{" in stripped or "}" in stripped:
			return "unmatched placeholder braces"
	return ""


static func _arc_error(value: Variant, symbols: Dictionary, ids: Dictionary, assets: Array) -> String:
	if not value is Dictionary:
		return "arc must be an object"
	var label := "arc %s: " % str(value.get("id", "?"))
	if not value.get("id") is String or str(value.get("id", "")).is_empty() or ids.has(value.id):
		return label + "invalid or duplicate id"
	for key in ["weight", "cooldown_days", "min_day"]:
		if value.has(key) and (not _number(value[key]) or float(value[key]) < 0):
			return label + key + " must be nonnegative"
	var targets: Variant = value.get("targets")
	if not targets is Dictionary or targets.is_empty():
		return label + "targets required"
	for key in targets:
		if key == "scope":
			if targets[key] != "market":
				return label + "unknown target scope"
			continue
		if key not in ["symbols", "classes", "kinds", "sectors", "tags"] or not _strings(targets[key], false):
			return label + "invalid target selector " + str(key)
		for item in targets[key]:
			if key == "symbols" and not symbols.has(item):
				return label + "unknown target symbol " + item
			if key == "classes" and not Market.DEFAULTS.has(item):
				return label + "unknown target class " + item
			if key == "kinds" and item not in ["stock", "crypto"]:
				return label + "unknown target kind " + item
	if value.has("tip"):
		var tip: Variant = value.tip
		if not tip is Dictionary:
			return label + "tip must be an object"
		if not _text_error(tip.get("text"), targets.get("scope") == "market").is_empty():
			return label + "invalid tip text"
		if tip.has("from") and not _strings(tip["from"], false):
			return label + "tip from must be a nonempty string list"
		if not _number(tip.get("lead_days")) or float(tip.lead_days) < 0:
			return label + "tip lead_days must be nonnegative"
		if not _number(tip.get("accuracy")) or float(tip.accuracy) < 0 or float(tip.accuracy) > 1:
			return label + "tip accuracy must be between 0 and 1"
	var steps: Variant = value.get("steps")
	if not steps is Dictionary or not value.get("start") is String or not steps.has(value.start):
		return label + "start references a missing step"
	if value.has("phone_call"):
		var call: Variant = value.phone_call
		if not call is Dictionary or not call.get("caller") is String or not call.get("prompt") is String:
			return label + "phone_call requires caller and prompt text"
		var choices: Variant = call.get("choices", [])
		if not choices is Array or choices.size() != 2:
			return label + "phone_call requires exactly two choices"
		for choice: Variant in choices:
			if not choice is Dictionary or not choice.get("label") is String or not choice.get("step") is String or not steps.has(choice.step):
				return label + "phone_call has an invalid choice"
		if value.has("cutscene"):
			var cutscene: Variant = value.cutscene
			if not cutscene is Dictionary or not cutscene.get("title") is String or not cutscene.get("beats") is Array or cutscene.beats.is_empty() or not _number(cutscene.get("duration")) or float(cutscene.duration) < 0:
				return label + "cutscene requires title, beats, and nonnegative duration"
	for key in steps:
		var step: Variant = steps[key]
		if not step is Dictionary or not step.has("headline"):
			return label + str(key) + " requires a headline"
		for field in ["headline", "body"]:
			if step.has(field):
				var error := _text_error(step[field], targets.get("scope") == "market")
				if not error.is_empty():
					return label + str(key) + ": " + error
		var effect: Variant = step.get("effect", {})
		if not effect is Dictionary:
			return label + "effect must be an object"
		for field in effect:
			if field == "rug":
				if not effect[field] is bool:
					return label + "rug must be boolean"
			elif field in ["jump", "drift", "vol_mult", "days", "halt_ticks"]:
				if not _number(effect[field]) or (field in ["vol_mult", "days", "halt_ticks"] and float(effect[field]) < 0):
					return label + "invalid effect " + str(field)
				if field == "halt_ticks" and float(effect[field]) != floorf(float(effect[field])):
					return label + "halt_ticks must be an integer"
			else:
				return label + "unknown effect " + str(field)
		var next: Variant = step.get("next", [])
		if not next is Array:
			return label + "next must be an array"
		for follow in next:
			if not follow is Dictionary or not _number(follow.get("after_days")) or float(follow.after_days) < 0 or not follow.get("options") is Array or follow.options.is_empty():
				return label + "invalid follow-up"
			var total := 0.0
			for option in follow.options:
				if not option is Dictionary or not _number(option.get("chance")) or float(option.chance) < 0 or float(option.chance) > 1:
					return label + "invalid branch chance"
				if not option.get("step") is String or not steps.has(option.step):
					return label + "branch references a missing step"
				total += float(option.chance)
			if absf(total - 1.0) > 0.0001:
				return label + "branch chances must sum to 1"
	var visited := {}
	for key in steps:
		if _cyclic(key, steps, visited):
			return label + "cyclic steps are not allowed"
	var matches: Array = []
	for asset in assets:
		if _matches(asset, targets):
			matches.append(asset)
	if matches.is_empty():
		return label + "targets match no asset"
	for step in steps.values():
		if step.get("effect", {}).get("rug", false):
			for asset in matches:
				if asset["class"] != "meme_coin":
					return label + "rug targets must only match meme coins"
	return ""


static func _cyclic(key: String, steps: Dictionary, visited: Dictionary) -> bool:
	if visited.has(key):
		return visited[key] == 1
	visited[key] = 1
	for follow in steps[key].get("next", []):
		for option in follow.options:
			if _cyclic(option.step, steps, visited):
				return true
	visited[key] = 2
	return false


static func _matches(asset: Dictionary, targets: Dictionary) -> bool:
	for key in ["symbols", "classes", "kinds", "sectors"]:
		var field: String = {"symbols": "symbol", "classes": "class", "kinds": "kind", "sectors": "sector"}[key]
		if targets.has(key) and not targets[key].has(asset.get(field, "")):
			return false
	if targets.has("tags"):
		for tag in targets.tags:
			if asset.get("tags", []).has(tag):
				return true
		return false
	return true
