extends RefCounted
## A local RenderingDevice per simulation. All operations stay on the owning thread.
var rd: RenderingDevice
var kernel := ElementsKernel.new()
var buffers: Dictionary = {}
var kinds: Dictionary = {}
var programs: Dictionary = {}
var sets: Dictionary = {}
var calls: Dictionary = {}
var pending := false
var commands: Array = []
var failed := false


func open() -> bool:
	rd = RenderingServer.create_local_rendering_device()
	return rd != null


func program(entry: String) -> Array:
	if programs.has(entry):
		return programs[entry]
	var code := kernel.compute(entry)
	assert(code.size() == 3, entry)
	var spv := RDShaderSPIRV.new()
	spv.bytecode_compute = code[0]
	var shader := rd.shader_create_from_spirv(spv, entry)
	if not shader.is_valid():
		failed = true
		return []
	var pipeline := rd.compute_pipeline_create(shader)
	programs[entry] = [shader, pipeline, code[1], code[2]]
	return programs[entry]


func buffer(key: String, words: int, data := PackedByteArray()) -> void:
	var size := words * 4
	if data.is_empty():
		data.resize(size)
	assert(size == data.size() and not buffers.has(key))
	buffers[key] = rd.storage_buffer_create(size, data)
	kinds[key] = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER


func texture(
	key: String,
	size: Vector3i,
	format: int,
	kind := RenderingDevice.TEXTURE_TYPE_2D,
	bytes := PackedByteArray()
) -> void:
	var t := RDTextureFormat.new()
	t.width = size.x
	t.height = size.y
	t.texture_type = kind
	t.format = format
	if kind == RenderingDevice.TEXTURE_TYPE_3D:
		t.depth = size.z
	else:
		t.array_layers = size.z
	t.usage_bits = (
		RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT
		| RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT
		| RenderingDevice.TEXTURE_USAGE_CAN_UPDATE_BIT
	)
	if bytes.is_empty():
		t.usage_bits |= RenderingDevice.TEXTURE_USAGE_STORAGE_BIT
	var data: Array[PackedByteArray] = []
	if not bytes.is_empty():
		data.append(bytes)
	buffers[key] = rd.texture_create(t, RDTextureView.new(), data)
	kinds[key] = (
		RenderingDevice.UNIFORM_TYPE_IMAGE
		if bytes.is_empty()
		else RenderingDevice.UNIFORM_TYPE_TEXTURE
	)


func write(key: String, bytes: PackedByteArray) -> void:
	if not bytes.is_empty():
		rd.buffer_update(buffers[key], 0, bytes.size(), bytes)


static func pack(rows: Array) -> PackedByteArray:
	var result := PackedByteArray()
	result.resize(rows.size() * 16)
	var off := 0
	for r in rows:
		if r is Vector4i:
			for i in 4:
				result.encode_s32(off + i * 4, r[i])
		else:
			for i in 4:
				result.encode_float(off + i * 4, r[i] if i < r.size() else 0.)
		off += 16
	return result


func uniform(key: String, rows: Array) -> void:
	var data := pack(rows)
	if buffers.has(key):
		write(key, data)
	else:
		buffers[key] = rd.uniform_buffer_create(data.size(), data)
		kinds[key] = RenderingDevice.UNIFORM_TYPE_UNIFORM_BUFFER


func dispatch(entry: String, keys: Array, size: Vector3i) -> void:
	var p := program(entry)
	if p.is_empty():
		return
	var label := entry + str(keys)
	if not sets.has(label):
		var args: Array[RDUniform] = []
		for i in keys.size():
			if (p[2] & (1 << i)) == 0:
				continue
			var k: String = keys[i].trim_prefix("@")
			var u := RDUniform.new()
			u.binding = i
			u.uniform_type = (
				RenderingDevice.UNIFORM_TYPE_TEXTURE if keys[i].begins_with("@") else kinds[k]
			)
			u.add_id(buffers[k])
			args.append(u)
		var bind := rd.uniform_set_create(args, p[0], 0)
		if not bind.is_valid():
			push_error("Descriptor set " + label)
			failed = true
			return
		sets[label] = bind
	var w: Vector3i = p[3]
	commands.append([p[1], sets[label], (size + w - Vector3i.ONE) / w])
	calls[entry] = calls.get(entry, 0) + 1


func submit() -> void:
	if commands.is_empty():
		return
	assert(not pending)
	var list := rd.compute_list_begin()
	for cmd in commands:
		var n: Vector3i = cmd[2]
		rd.compute_list_bind_compute_pipeline(list, cmd[0])
		rd.compute_list_bind_uniform_set(list, cmd[1], 0)
		rd.compute_list_dispatch(list, n.x, n.y, n.z)
		rd.compute_list_add_barrier(list)
	rd.compute_list_end()
	commands.clear()
	rd.submit()
	pending = true


func finish() -> void:
	if not commands.is_empty():
		submit()
	if pending:
		rd.sync()
		pending = false


func read(key: String) -> PackedFloat32Array:
	finish()
	return rd.buffer_get_data(buffers[key]).to_float32_array()


func close() -> void:
	if not rd:
		return
	finish()
	for s in sets.values():
		rd.free_rid(s)
	for p in programs.values():
		rd.free_rid(p[1])
		rd.free_rid(p[0])
	for b in buffers.values():
		rd.free_rid(b)
	sets.clear()
	buffers.clear()
	programs.clear()
	rd.free()
	rd = null


func drop(key: String) -> void:
	finish()
	for s in sets.values():
		rd.free_rid(s)
	sets.clear()
	rd.free_rid(buffers[key])
	buffers.erase(key)
	kinds.erase(key)


func sampler(key: String, repeat := true) -> void:
	var s := RDSamplerState.new()
	s.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	s.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	var mode := (
		RenderingDevice.SAMPLER_REPEAT_MODE_REPEAT
		if repeat
		else RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
	)
	s.repeat_u = mode
	s.repeat_v = mode
	s.repeat_w = mode
	buffers[key] = rd.sampler_create(s)
	kinds[key] = RenderingDevice.UNIFORM_TYPE_SAMPLER


func pixels(key: String, layer := 0) -> PackedByteArray:
	finish()
	return rd.texture_get_data(buffers[key], layer)


## One transfer and one wait for several grids needed in the same host frame.
func gather(key: String, parts: Dictionary) -> PackedByteArray:
	finish()
	var bytes := 0
	for n in parts.values():
		bytes += n * 4
	if not buffers.has(key):
		buffer(key, bytes / 4)
	var offset := 0
	for source in parts:
		var count: int = parts[source] * 4
		rd.buffer_copy(buffers[source], buffers[key], 0, offset, count)
		offset += count
	return rd.buffer_get_data(buffers[key])
