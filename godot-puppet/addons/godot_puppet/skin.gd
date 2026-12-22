extends RefCounted


static func upload(
	kernel: PuppetKernel, id: String, skeleton: Skeleton3D, instance: MeshInstance3D
) -> int:
	var mesh := instance.mesh
	if not mesh or instance.get_node_or_null(instance.skeleton) != skeleton:
		return 0
	var skin := instance.skin
	if not skin and instance.get_skin_reference():
		skin = instance.get_skin_reference().get_skin()
	if not skin:
		return 0
	var joints := []
	var binds := []
	for i in skin.get_bind_count():
		var bone := skin.get_bind_bone(i)
		if not skin.get_bind_name(i).is_empty():
			bone = skeleton.find_bone(skin.get_bind_name(i))
		joints.append(bone)
		binds.append(skin.get_bind_pose(i))
	var count := 0
	for i in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(i)
		if (
			arrays.is_empty()
			or arrays[Mesh.ARRAY_BONES] == null
			or arrays[Mesh.ARRAY_WEIGHTS] == null
		):
			continue
		var positions: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		if positions.is_empty():
			continue
		var bulk := positions.to_byte_array().to_float32_array()
		bulk.append_array(indices.to_byte_array().to_float32_array())
		bulk.append_array(weights)
		var result := kernel.dispatch(
			{
				"op": "skin",
				"id": id,
				"joints": joints,
				"vertices": positions.size(),
				"weights": int(float(weights.size()) / positions.size())
			},
			binds,
			bulk
		)
		if result.has("error"):
			push_warning(result.error)
		else:
			count += positions.size()
	return count
