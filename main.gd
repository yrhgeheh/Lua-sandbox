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
var avatar = preload("res://avatar.gd").new()
var files = ItemList.new()
var path_label = Label.new()
var file_name = LineEdit.new()
var browser = VBoxContainer.new()
var backdrop = ColorRect.new()
var root_dir = ""
var folder = ""
var ui_scale = 0
var look_speed = 1.0
var vel = Vector3()
var yaw = 0.0
var pitch = -0.4
var move_id = -1
var look_id = -1
var move = Vector2()
var want_jump = false

func _ready():
	randomize()
	add_child(world)
	var sun = DirectionalLight.new()
	sun.rotation_degrees = Vector3(-55, 30, 0)
	add_child(sun)
	var env = WorldEnvironment.new()
	var e = Environment.new()
	var sky = ProceduralSky.new()
	sky.sky_top_color = Color("#7cb2e5")
	sky.sky_horizon_color = Color("#96c1ea")
	sky.ground_bottom_color = Color("#96c1ea")
	sky.ground_horizon_color = Color("#96c1ea")
	e.background_mode = Environment.BG_SKY
	e.background_sky = sky
	e.ambient_light_color = Color(0.5, 0.5, 0.5)
	env.environment = e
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
	player.add_child(avatar)
	add_child(player)
	add_child(cam)
	make_ui()
	setup_storage()

func make_button(parent, id, text):
	var b = Button.new()
	b.text = text
	b.rect_min_size = Vector2(110, 64)
	parent.add_child(b)
	buttons[id] = b
	return b

func picture(path, size):
	var t = TextureRect.new()
	t.texture = load(path)
	t.expand = true
	t.rect_size = size
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(t)
	return t

func row(parent, list):
	var h = HBoxContainer.new()
	parent.add_child(h)
	for item in list:
		make_button(h, item[0], item[1])
	return h

func full(c):
	c.set_anchors_and_margins_preset(Control.PRESET_WIDE)

func make_ui():
	stick = picture("res://body.png", Vector2(200, 200))
	knob = picture("res://button.png", Vector2(80, 80))
	row(self, [["script", "SCRIPT"], ["files", "FILES"], ["stop", "STOP"], ["clear", "CLEAR"], ["size", "UI SIZE"], ["contrast", "CONTRAST"], ["look", "LOOK x1"]]).rect_position = Vector2(10, 10)
	var jump = make_button(self, "jump", "JUMP")
	for side in [MARGIN_LEFT, MARGIN_TOP, MARGIN_RIGHT, MARGIN_BOTTOM]:
		jump.set_anchor(side, 1)
	jump.margin_left = -180
	jump.margin_top = -150
	jump.margin_right = -30
	jump.margin_bottom = -30
	output.rect_position = Vector2(20, 85)
	add_child(output)
	add_child(backdrop)
	full(backdrop)
	backdrop.color = Color(0.1, 0.1, 0.12, 0.95)
	backdrop.visible = false
	add_child(panel)
	full(panel)
	panel.visible = false
	var page = VBoxContainer.new()
	panel.add_child(page)
	full(page)
	row(page, [["run", "RUN"], ["save", "SAVE"], ["close", "CLOSE"]])
	file_name.placeholder_text = "script.lua"
	page.add_child(file_name)
	editor.size_flags_vertical = Control.SIZE_EXPAND_FILL
	editor.show_line_numbers = true
	editor.text = DEMO
	page.add_child(editor)
	add_child(browser)
	full(browser)
	browser.visible = false
	row(browser, [["up", "UP"], ["refresh", "REFRESH"], ["allow", "ALLOW ACCESS"], ["closefiles", "CLOSE"]])
	browser.add_child(path_label)
	files.size_flags_vertical = Control.SIZE_EXPAND_FILL
	files.add_constant_override("vseparation", 36)
	files.connect("item_selected", self, "open_item")
	browser.add_child(files)
	for id in buttons:
		buttons[id].connect("pressed", self, "pressed", [id])
	get_viewport().connect("size_changed", self, "place_stick")
	place_stick()

func stick_origin():
	return Vector2(60, get_viewport().get_visible_rect().size.y - 260)

func place_stick():
	stick.rect_position = stick_origin()
	knob.rect_position = stick_origin() + Vector2(60, 60)

func setup_storage():
	if OS.get_name() == "Android":
		root_dir = "/storage/emulated/0/Delta"
		OS.request_permissions()
	else:
		root_dir = OS.get_user_data_dir() + "/Delta"
	folder = root_dir
	avatar.base_dir = root_dir
	Directory.new().make_dir_recursive(root_dir)

func refresh():
	Directory.new().make_dir_recursive(root_dir)
	files.clear()
	path_label.text = folder
	var d = Directory.new()
	if d.open(folder) != OK:
		path_label.text = "No access. Tap ALLOW ACCESS, turn on 'All files access', then REFRESH."
		return
	var dirs = []
	var found = []
	d.list_dir_begin(true, true)
	var n = d.get_next()
	while n != "":
		if d.current_is_dir():
			dirs.append(n)
		elif n.get_extension().to_lower() in ["lua", "txt"]:
			found.append(n)
		n = d.get_next()
	d.list_dir_end()
	dirs.sort()
	found.sort()
	for x in dirs:
		files.add_item("[folder] " + x)
		files.set_item_metadata(files.get_item_count() - 1, [x, true])
	for x in found:
		files.add_item(x)
		files.set_item_metadata(files.get_item_count() - 1, [x, false])
	if files.get_item_count() == 0:
		path_label.text = folder + "  (empty: put .lua files here)"

func open_item(i):
	var item = files.get_item_metadata(i)
	var path = folder.plus_file(item[0])
	if item[1]:
		folder = path
		call_deferred("refresh")
		return
	var f = File.new()
	if f.open(path, File.READ) != OK:
		path_label.text = "Cannot read " + item[0]
		return
	editor.text = f.get_as_text()
	f.close()
	file_name.text = item[0]
	show_only(panel)

func save_script():
	Directory.new().make_dir_recursive(root_dir)
	var n = file_name.text.get_file()
	if n == "":
		n = "script.lua"
	if not n.get_extension().to_lower() in ["lua", "txt"]:
		n += ".lua"
	var f = File.new()
	if f.open(folder.plus_file(n), File.WRITE) != OK:
		file_name.placeholder_text = "Save failed: allow access in FILES"
		file_name.text = ""
		return
	f.store_string(editor.text)
	f.close()
	file_name.text = n
	log_line("Saved " + n)

func show_only(c):
	hide_editor()
	browser.visible = c == browser
	panel.visible = c == panel
	backdrop.visible = c != null

func set_ui_scale():
	ui_scale = (ui_scale + 1) % 3
	get_tree().set_screen_stretch(SceneTree.STRETCH_MODE_2D, SceneTree.STRETCH_ASPECT_EXPAND, Vector2(1280, 720), [1.0, 1.2, 1.4][ui_scale])
	call_deferred("place_stick")

func pressed(id):
	match id:
		"script": show_only(panel)
		"files":
			show_only(browser)
			refresh()
		"close", "closefiles": show_only(null)
		"save": save_script()
		"refresh": refresh()
		"allow": OS.request_permissions()
		"up":
			if folder != root_dir:
				folder = folder.get_base_dir()
				refresh()
		"size": set_ui_scale()
		"contrast":
			var high = backdrop.color.a < 1
			backdrop.color = Color.black if high else Color(0.1, 0.1, 0.12, 0.95)
			for c in [output, editor]:
				c.add_color_override("font_color", Color.yellow if high else Color.white)
		"look":
			look_speed = 2.0 if look_speed == 1.0 else (0.5 if look_speed == 2.0 else 1.0)
			buttons["look"].text = "LOOK x" + str(look_speed)
		"jump": want_jump = true
		"stop": stop()
		"clear":
			stop()
			for c in world.get_children():
				c.queue_free()
		"run":
			show_only(null)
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
		return null
	var part = Part.new()
	part.translation = Vector3(0, 5, -8)
	world.add_child(part)
	return part

func log_line(s):
	lines.append(s)
	while lines.size() > 8:
		lines.pop_front()
	output.text = PoolStringArray(lines).join("\n")

func _input(e):
	if e is InputEventScreenTouch:
		if e.pressed and not backdrop.visible:
			# second finger on JUMP while moving
			if e.index > 0 and buttons["jump"].get_rect().has_point(e.position):
				want_jump = true
			elif e.position.x < 500 and e.position.y > stick_origin().y - 100:
				move_id = e.index
			elif e.position.y > 100 and not buttons["jump"].get_rect().has_point(e.position):
				look_id = e.index
		elif not e.pressed:
			if e.index == move_id:
				move_id = -1
				move = Vector2()
				knob.rect_position = stick_origin() + Vector2(60, 60)
			if e.index == look_id:
				look_id = -1
	elif e is InputEventScreenDrag:
		if e.index == move_id:
			move = ((e.position - stick_origin() - Vector2(100, 100)) / 80).clamped(1)
			knob.rect_position = stick_origin() + Vector2(60, 60) + move * 60
		elif e.index == look_id:
			yaw -= e.relative.x * 0.006 * look_speed
			pitch = clamp(pitch - e.relative.y * 0.004 * look_speed, -1.3, 0.2)

func _physics_process(dt):
	var dir = Vector3(move.x, 0, move.y).rotated(Vector3.UP, yaw)
	vel.x = dir.x * avatar.walk_speed
	vel.z = dir.z * avatar.walk_speed
	vel.y -= 50 * dt
	if want_jump and player.is_on_floor():
		vel.y = avatar.jump_power
	want_jump = false
	vel = player.move_and_slide(vel, Vector3.UP)
	var state = "walk" if dir.length() > 0.1 else "idle"
	if not player.is_on_floor():
		state = "jump" if vel.y > 0 else "fall"
	avatar.animate(state, dt)
	if dir.length() > 0.1:
		player.rotation.y = atan2(-dir.x, -dir.z)
	if player.translation.y < -30:
		player.translation = Vector3(0, 5, 0)
		vel = Vector3()
	cam.rotation = Vector3(pitch, yaw, 0)
	cam.translation = player.translation + Vector3(0, 4, 0) + cam.transform.basis.z * 18
