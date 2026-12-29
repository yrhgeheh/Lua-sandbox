extends RigidBody
class_name Part
var size = Vector3(4, 1, 2)
var mesh = MeshInstance.new()
var shape = CollisionShape.new()
var mat = SpatialMaterial.new()

func _init():
	mode = MODE_STATIC
	mesh.mesh = CubeMesh.new()
	shape.shape = BoxShape.new()
	mat.albedo_color = Color(0.64, 0.64, 0.65)
	mat.uv1_triplanar = true
	mesh.material_override = mat
	add_child(mesh)
	add_child(shape)
	resize(size)

func resize(s):
	size = s
	mesh.mesh.size = s
	shape.shape.extents = s / 2

func lua_get(k):
	match k:
		"Position": return translation
		"Size": return size
		"Color": return mat.albedo_color
		"Rotation": return rotation_degrees
		"Anchored": return mode == MODE_STATIC
		"Name": return name
	return null

func lua_set(k, v):
	var t = typeof(v)
	if k in ["Position", "Size", "Rotation"] and t == TYPE_VECTOR3:
		if k == "Position": translation = v
		elif k == "Rotation": rotation_degrees = v
		else: resize(v)
		sleeping = false
	elif k == "Color" and t == TYPE_COLOR:
		mat.albedo_color = v
	elif k == "Anchored" and t == TYPE_BOOL:
		mode = MODE_STATIC if v else MODE_RIGID
		sleeping = false
	elif k == "CanCollide" and t == TYPE_BOOL:
		shape.disabled = not v
	elif k == "Transparency" and t == TYPE_REAL:
		mat.flags_transparent = v > 0
		mat.albedo_color.a = 1 - v
	elif k == "Name":
		name = str(v)
	elif k != "Parent":
		return false
	return true

func lua_call(method, _a):
	if method != "Destroy":
		return false
	queue_free()
	return true
