@tool
extends EditorExportPlugin
## RON is raw data. Include it even for exports that filter by resource type.
func _get_name() -> String:
	return "GodotFauna"


func _export_begin(_features: PackedStringArray, _debug: bool, _path: String, _flags: int) -> void:
	var folders := ["res://"]
	while folders:
		var folder: String = folders.pop_back()
		if FileAccess.file_exists(folder.path_join(".gdignore")):
			continue
		for file: String in DirAccess.get_files_at(folder):
			if file.ends_with(".noetic.ron"):
				var path := folder.path_join(file)
				add_file(path, FileAccess.get_file_as_bytes(path), false)
		var dir := DirAccess.open(folder)
		for sub: String in dir.get_directories():
			if not sub.begins_with(".") and not dir.is_link(sub):
				folders.append(folder.path_join(sub))
