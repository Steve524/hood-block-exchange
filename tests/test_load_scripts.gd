extends RefCounted
func test_every_block_exchange_script_loads(t) -> void:
 var files: Array[String] = []
 _walk("res://block_exchange", files)
 for path in files:
  var script = load(path)
  t.check(script != null, "script loads: " + path)
func _walk(path: String, out: Array[String]) -> void:
 var dir := DirAccess.open(path)
 if dir == null: return
 for file in dir.get_files():
  if file.ends_with(".gd"): out.append(path.path_join(file))
 for sub in dir.get_directories(): _walk(path.path_join(sub), out)
