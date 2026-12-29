extends Spatial
# Player2 (Brick Hill) block rig. The original skeleton file was not in the
# upload, so each mesh surface hangs on its own joint and follows the .anim keys.
const ObjParser = preload("res://assets/obj_parser.gd")
const PARTS = ["torso", "L_arm", "L_leg", "R_arm", "R_leg", "head"]
const ANIMS = {"idle": "figure_idle-loop", "walk": "figure_walk-loop", "jump": "figure_jump",
	"fall": "figure_fall-loop", "land": "figure_land", "tool": "figure_tool"}
var joints = {}
var mats = {}
var anims = {}
var current = "idle"
var forced = ""
var time = 0.0
var hat
var tool_mesh
var base_dir = ""
var walk_speed = 14.0
var jump_power = 20.0

func _ready():
	var figure = load("res://assets/figure.tres")
	for i in 6:
		var src = figure if i < 5 else load("res://assets/head.tres")
		var arrays = src.surface_get_arrays(i if i < 5 else 0)
		arrays[ArrayMesh.ARRAY_BONES] = null
		arrays[ArrayMesh.ARRAY_WEIGHTS] = null
		var mesh = ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var box = mesh.get_aabb()
		var pivot = box.position + box.size / 2
		if i == 5:
			pivot.y = box.position.y
		elif i > 0:
			pivot.y = box.end.y - box.size.x / 2
		var joint = Spatial.new()
		joint.translation = pivot + Vector3(0, 2.6, 0)
		var m = MeshInstance.new()
		m.mesh = mesh
		m.translation = -pivot
		var mat = ShaderMaterial.new()
		mat.shader = load("res://assets/overlap.shader")
		m.material_override = mat
		joint.add_child(m)
		add_child(joint)
		joints[PARTS[i]] = joint
		mats[PARTS[i]] = mat
	for n in PARTS:
		set_color(n, Color("#f3b700"))
	set_color("torso", Color("#1c5bd0"))
	set_color("L_leg", Color("#3c9a45"))
	set_color("R_leg", Color("#3c9a45"))
	for n in ["L_arm", "R_arm"]:
		mats[n].set_shader_param("studs", load("res://assets/arm_studs.png"))
		mats[n].set_shader_param("studs_enabled", true)
	for n in ANIMS:
		anims[n] = load("res://assets/anim/%s.anim" % ANIMS[n])
	tool_mesh = MeshInstance.new()
	tool_mesh.translation = Vector3(0, -1.6, -0.2)
	joints["R_arm"].add_child(tool_mesh)

func set_color(part, c):
	mats[part].set_shader_param("tint", c)

func animate(state, dt):
	var next = forced if forced != "" else state
	if next != current:
		current = next
		time = 0.0
	time += dt
	apply(anims[current])
	if tool_mesh.mesh:
		joints["R_arm"].rotation.x = PI / 2

func apply(a):
	if a == null:
		return
	var t = fmod(time, a.length) if a.loop else min(time, a.length)
	for i in a.get_track_count():
		var bone = str(a.track_get_path(i)).get_slice(":", 1)
		if joints.has(bone):
			var key = a.transform_track_interpolate(i, t)
			if key.size() > 1:
				var q = key[1]
				joints[bone].rotation.x = -2.0 * atan2(q.x, q.w)

func texture(file):
	var img = Image.new()
	if file == "" or img.load(base_dir.plus_file(file)) != OK:
		return null
	var t = ImageTexture.new()
	t.create_from_image(img)
	return t

func model(file):
	var path = base_dir.plus_file(file)
	if not File.new().file_exists(path):
		return null
	return ObjParser.parse_obj(path)

func wear(kind, parts, file):
	var t = texture(file)
	for n in parts:
		if t:
			mats[n].set_shader_param(kind, t)
		mats[n].set_shader_param(kind + "_enabled", t != null)
	return t != null or file == ""

func textured(node, tex):
	var mat = SpatialMaterial.new()
	mat.params_cull_mode = SpatialMaterial.CULL_DISABLED
	mat.albedo_texture = tex
	node.material_override = mat

func lua_get(k):
	match k:
		"Position": return get_parent().translation
		"WalkSpeed": return walk_speed
		"JumpPower": return jump_power
	return null

func lua_set(k, v):
	if k == "Position" and typeof(v) == TYPE_VECTOR3:
		get_parent().translation = v
	elif k == "WalkSpeed" and typeof(v) == TYPE_REAL:
		walk_speed = v
	elif k == "JumpPower" and typeof(v) == TYPE_REAL:
		jump_power = v
	else:
		return false
	return true

# returns false when the method or its arguments are wrong
func lua_call(method, a):
	var x = a[0] if a.size() > 0 else ""
	var y = a[1] if a.size() > 1 else ""
	match method:
		"SetColor":
			if typeof(y) != TYPE_COLOR or not mats.has(str(x)):
				return false
			set_color(str(x), y)
		"SetShirt": return wear("shirt", ["torso", "L_arm", "R_arm"], str(x))
		"SetPants": return wear("pants", ["torso", "L_leg", "R_leg"], str(x))
		"SetTShirt": return wear("shirt", ["torso"], str(x))
		"SetFace": return wear("pants", ["head"], str(x))
		"SetTool":
			tool_mesh.mesh = model(str(x)) if str(x) != "" else null
			textured(tool_mesh, texture(str(y)))
			return tool_mesh.mesh != null or str(x) == ""
		"SetHat":
			if hat:
				hat.queue_free()
				hat = null
			if str(x) == "":
				return true
			var mesh = model(str(x))
			if mesh == null:
				return false
			hat = MeshInstance.new()
			hat.mesh = mesh
			textured(hat, texture(str(y)))
			var head = joints["head"]
			hat.translation = Vector3(0, -2.75 + 2.6, 0) - head.translation
			hat.rotation.y = PI
			head.add_child(hat)
		"PlayAnimation":
			if str(x) != "" and not anims.has(str(x)):
				return false
			forced = str(x)
			time = 0.0
		_: return false
	return true
