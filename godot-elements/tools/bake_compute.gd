extends SceneTree
## Run with the Forward+ renderer after editing a compute shader.
## Keep the packed SPIR-V in source control so a clean build needs no GPU.
const FOLDER := "res://compute/"
const DEST := "res://native/data/compute.inc"


func _init() -> void:
	var rd := RenderingServer.create_local_rendering_device()
	if not rd:
		quit(1)
		return
	var err := compile_all(rd)
	rd.free()
	quit(err)


func compile_all(rd: RenderingDevice) -> int:
	var files := DirAccess.get_files_at(FOLDER)
	files.sort()
	var binding := RegEx.create_from_string(r"binding\s*=\s*(\d+)")
	var group := RegEx.create_from_string(r"local_size_[xyz]\s*=\s*(\d+)")
	var compiled := PackedStringArray(
		["// Generated with tools/bake_compute.gd. Edit compute/*.comp."]
	)
	var entries := PackedStringArray()
	var checks := PackedStringArray()
	for filename in files:
		if not filename.ends_with(".comp"):
			continue
		var code := FileAccess.get_file_as_string(FOLDER + filename)
		var source := RDShaderSource.new()
		source.source_compute = code
		var result := rd.shader_compile_spirv_from_source(source, false)
		if result.bytecode_compute.is_empty() or result.compile_error_compute:
			printerr(filename, " ", result.compile_error_compute)
			return 1
		var mask := 0
		for hit in binding.search_all(code):
			mask |= 1 << hit.get_string(1).to_int()
		var sizes := PackedStringArray()
		for hit in group.search_all(code):
			sizes.append(hit.get_string(1))
		if sizes.size() != 3:
			printerr("Missing workgroup size in ", filename)
			return 1
		var key := filename.get_basename()
		var array := "spv_" + key
		compiled.append("static constexpr uint32_t %s[]={" % array)
		var words := result.bytecode_compute.to_int32_array()
		for i in range(0, words.size(), 24):
			var line := PackedStringArray()
			for j in range(i, mini(i + 24, words.size())):
				line.append(str(words[j] & 0xffffffff))
			compiled.append(",".join(line) + ",")
		compiled.append("};")
		entries.append('{"%s",%s,sizeof(%s),%d,%s},' % [key, array, array, mask, ",".join(sizes)])
		checks.append(FileAccess.get_sha256(FOLDER + filename) + "  compute/" + filename)
	if entries.is_empty():
		return 1
	(
		compiled
		. append(
			"static const struct { const char *name; const uint32_t *code; size_t bytes; int mask,x,y,z; } kernels[]={"
		)
	)
	compiled.append_array(entries)
	compiled.append("};")
	var out := FileAccess.open(DEST, FileAccess.WRITE)
	if not out:
		return 1
	out.store_line("\n".join(compiled))
	out.close()
	checks.append(FileAccess.get_sha256(DEST) + "  native/data/compute.inc")
	var manifest := FileAccess.open(FOLDER + "SHA256SUMS", FileAccess.WRITE)
	if not manifest:
		return 1
	manifest.store_line("\n".join(checks))
	manifest.close()
	print("SPIR-V ", entries.size())
	return 0
