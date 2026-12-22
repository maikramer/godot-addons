extends RefCounted


static func make() -> Skeleton3D:
	var sk := Skeleton3D.new()
	var data: Array = PuppetKernel.new().dispatch({"op": "skeleton"}).bones
	var positions := []
	for row in data:
		var index := sk.get_bone_count()
		sk.add_bone(row[0])
		var pos := Vector3(row[2][0], row[2][1], row[2][2])
		var rest := Transform3D(Basis.IDENTITY, pos)
		if row[1] >= 0:
			sk.set_bone_parent(index, int(row[1]))
			rest.origin -= positions[int(row[1])]
		sk.set_bone_rest(index, rest)
		positions.append(pos)
	sk.reset_bone_poses()
	return sk
