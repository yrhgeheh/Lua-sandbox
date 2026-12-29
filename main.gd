extends Spatial
const LuaVM = preload("res://lua.gd")
const DEMO = """for i = 1, 8 do
  local p = Instance.new("Part")
  p.Size = Vector3.new(3, 1, 3)
  p.Position = Vector3.new(i * 3, i, -8)
  p.Color = Color3.fromRGB(math.random(0,255), 120, 200)
  wait(0.2)
end
print("Stairs done!")"""
var world = Spatial.new()
var player = KinematicBody.new()
var cam = Camera.new()
var editor = TextEdit.new()
var panel = Control.new()
var output = Label.new()
var lines = []
var buttons = {}
var stick
var knob
var vm
var vel = Vector3()
var yaw = 0.0
var pitch = -0.4
var move_id = -1
var look_id = -1
var move = Vector2()
var want_jump = false

func box(parent, size, pos, color):
	var m = MeshInstance.new()
	m.mesh = CubeMesh.new()
	m.mesh.size = size
	m.translation = pos
	var mat = SpatialMaterial.new()
	mat.albedo_color = color
	m.material_override = mat
	parent.add_child(m)

func _ready():
	randomize()
	add_child(world)
	var sun = DirectionalLight.new()
	sun.rotation_degrees = Vector3(-55, 30, 0)
	add_child(sun)
	var env = WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.5, 0.75, 1)
	env.environment.ambient_light_color = Color(0.5, 0.5, 0.5)
	add_child(env)
	var floor_part = Part.new()
	floor_part.resize(Vector3(120, 1, 120))
	floor_part.translation.y = -0.5
	floor_part.mat.albedo_color = Color(0.3, 0.6, 0.3)
	floor_part.mat.albedo_texture = load("res://stud_top.png")
	add_child(floor_part)
	var col = CollisionShape.new()
	col.shape = CapsuleShape.new()
	col.shape.radius = 0.8
	col.shape.height = 2.4
	col.rotation_degrees.x = 90
	col.translation.y = 2
	player.add_child(col)
	box(player, Vector3(2, 2, 1), Vector3(0, 2.5, 0), Color(0.1, 0.4, 0.9))
	box(player, Vector3(1.2, 1.2, 1.2), Vector3(0, 4.1, 0), Color(1, 0.8, 0.2))
	for x in [-1.5, 1.5]:
		box(player, Vector3(1, 2, 1), Vector3(x, 2.5, 0), Color(1, 0.8, 0.2))
	for x in [-0.5, 0.5]:
		box(player, Vector3(0.95, 1.5, 1), Vector3(x, 0.75, 0), Color(0.2, 0.7, 0.3))
	add_child(player)
	add_child(cam)
	make_ui()

func make_button(parent, id, text, rect):
	var b = Button.new()
	b.text = text
	b.rect_position = rect.position
	b.rect_size = rect.size
	parent.add_child(b)
	buttons[id] = b

func picture(path, pos, size):
	var t = TextureRect.new()
	t.texture = load(path)
	t.expand = true
	t.rect_position = pos
	t.rect_size = size
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(t)
	return t

func make_ui():
	stick = picture("res://body.png", Vector2(60, 460), Vector2(200, 200))
	knob = picture("res://button.png", Vector2(120, 520), Vector2(80, 80))
	make_button(self, "script", "SCRIPT", Rect2(20, 20, 140, 70))
	make_button(self, "stop", "STOP", Rect2(175, 20, 120, 70))
	make_button(self, "clear", "CLEAR", Rect2(310, 20, 120, 70))
	make_button(self, "jump", "JUMP", Rect2(1090, 540, 150, 120))
	output.rect_position = Vector2(20, 105)
	add_child(output)
	panel.visible = false
	add_child(panel)
	editor.rect_position = Vector2(140, 100)
	editor.rect_size = Vector2(1000, 250)
	editor.text = DEMO
	panel.add_child(editor)
	make_button(panel, "run", "RUN", Rect2(1140, 100, 120, 80))
	make_button(panel, "close", "CLOSE", Rect2(1140, 190, 120, 80))
	for id in buttons:
		buttons[id].connect("pressed", self, "pressed", [id])

func pressed(id):
	match id:
		"script": panel.visible = true
		"close": hide_editor()
		"jump": want_jump = true
		"stop": stop()
		"clear":
			stop()
			for c in world.get_children():
				c.queue_free()
		"run":
			hide_editor()
			stop()
			lines.clear()
			output.text = ""
			vm = LuaVM.new()
			vm.host = self
			add_child(vm)
			vm.start(editor.text)

func hide_editor():
	panel.visible = false
	editor.release_focus()
	OS.hide_virtual_keyboard()

func stop():
	if vm:
		vm.queue_free()
		vm = null

func new_part():
	if world.get_child_count() >= 1000:
		log_line("Part limit reached")
	var part = Part.new()
	part.translation = Vector3(0, 5, -8)
	if world.get_child_count() < 1000:
		world.add_child(part)
	return part

func log_line(s):
	lines.append(s)
	while lines.size() > 8:
		lines.pop_front()
	output.text = PoolStringArray(lines).join("\n")

func _input(e):
	if e is InputEventScreenTouch:
		if e.pressed and not panel.visible:
			# second finger on JUMP while moving
			if e.index > 0 and buttons["jump"].get_rect().has_point(e.position):
				want_jump = true
			elif e.position.x < 500 and e.position.y > 300:
				move_id = e.index
			elif e.position.y > 100 and not buttons["jump"].get_rect().has_point(e.position):
				look_id = e.index
		elif not e.pressed:
			if e.index == move_id:
				move_id = -1
				move = Vector2()
				knob.rect_position = Vector2(120, 520)
			if e.index == look_id:
				look_id = -1
	elif e is InputEventScreenDrag:
		if e.index == move_id:
			move = ((e.position - Vector2(160, 560)) / 80).clamped(1)
			knob.rect_position = Vector2(120, 520) + move * 60
		elif e.index == look_id:
			yaw -= e.relative.x * 0.006
			pitch = clamp(pitch - e.relative.y * 0.004, -1.3, 0.2)

func _physics_process(dt):
	var dir = Vector3(move.x, 0, move.y).rotated(Vector3.UP, yaw)
	vel.x = dir.x * 14
	vel.z = dir.z * 14
	vel.y -= 50 * dt
	if want_jump and player.is_on_floor():
		vel.y = 20
	want_jump = false
	vel = player.move_and_slide(vel, Vector3.UP)
	if dir.length() > 0.1:
		player.rotation.y = atan2(-dir.x, -dir.z)
	if player.translation.y < -30:
		player.translation = Vector3(0, 5, 0)
		vel = Vector3()
	cam.rotation = Vector3(pitch, yaw, 0)
	cam.translation = player.translation + Vector3(0, 4, 0) + cam.transform.basis.z * 18
