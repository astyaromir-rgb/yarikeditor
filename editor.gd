extends Node3D

const GAME_MAPS_SUB := "Godot/app_userdata/Yarik Strike/maps"
const MAPS_DIR := "user://maps"
const BLOCKS := "Blocks"
const VERSION := "1.1.0"

var blocks: Array = []
var selected := -1
var map_name := "mymap"
var has_spawn := false
var spawn := Vector3.ZERO

var cam: Camera3D
var blocks_root: Node3D
var sun: DirectionalLight3D

var orbit_yaw := 0.0
var orbit_pitch := -0.45
var orbit_dist := 40.0
var orbit_target := Vector3.ZERO

var sel_box: MeshInstance3D
var spawn_marker: MeshInstance3D
var mat_cache: Dictionary = {}
var mesh_cache: Dictionary = {}

var ui: Control
var lbl_status: Label
var lbl_hover: Label
var list_blocks: ItemList
var spin_x: SpinBox
var spin_y: SpinBox
var spin_z: SpinBox
var spin_w: SpinBox
var spin_h: SpinBox
var spin_d: SpinBox
var spin_rot: SpinBox
var line_name: LineEdit
var line_color: LineEdit
var log_box: RichTextLabel
var chk_shadows: CheckBox
var drag_axis := -1
var drag_start := Vector3.ZERO
var drag_mouse := Vector2.ZERO
var dragging := false
var undo_stack: Array = []
var snap_on := true
var auto_save := true
var auto_timer := 0.0
var redo_stack: Array = []
var fly_mode := false
var fly_speed := 18.0
var cam_euler := Vector3(0, 0, 0)


func _ready() -> void:
	cam = $Camera
	blocks_root = $Blocks
	sun = $Sun
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(MAPS_DIR))
	_import_game_maps()
	_build_ui()
	_make_helpers()
	_build_grid()
	_update_camera()
	_log("редактор карт Yarik Strike " + VERSION)

	_log("ЛКМ — выбрать · G — двигать · Del — удалить · C — копия · P — спавн · F — полёт")
	_ensure_dirs()
	_fill_from_dir()
	get_tree().set_auto_accept_quit(false)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_save_settings()
		get_tree().quit()


func _settings_path() -> String:
	return ProjectSettings.globalize_path("user://editor_settings.cfg")


func _save_settings() -> void:
	if blocks.is_empty():
		return
	_save_map()
	var f := FileAccess.open(_settings_path(), FileAccess.WRITE)
	if f == null:
		return
	f.store_string("last_map=" + map_name + "\n")
	f.close()


func _load_settings() -> String:
	if not FileAccess.file_exists(_settings_path()):
		return ""
	var f := FileAccess.open(_settings_path(), FileAccess.READ)
	if f == null:
		return ""
	var res := ""
	while not f.eof_reached():
		var ln := f.get_line().strip_edges()
		if ln.begins_with("last_map="):
			res = ln.substr(9).strip_edges()
	f.close()
	return res

func _game_maps_dir() -> String:
	var appdata := OS.get_environment("APPDATA")
	if appdata == "":
		return ""
	return appdata.replace("\\", "/") + "/" + GAME_MAPS_SUB


func _import_game_maps() -> void:
	var src := _game_maps_dir()
	if not DirAccess.dir_exists_absolute(src):
		return
	var d := DirAccess.open(src)
	if d == null:
		return
	d.list_dir_begin()
	var fn := d.get_next()
	while fn != "":
		if not d.current_is_dir() and fn.ends_with(".txt"):
			var dst := ProjectSettings.globalize_path(MAPS_DIR) + "/" + fn
			if not FileAccess.file_exists(dst):
				DirAccess.copy_absolute(src + "/" + fn, dst)
		fn = d.get_next()
	d.list_dir_end()


func _ensure_dirs() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(MAPS_DIR))


func _make_helpers() -> void:
	sel_box = MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3.ONE
	sel_box.mesh = bm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.4, 1.0, 0.6)
	m.emission_enabled = true
	m.emission = Color(0.3, 0.9, 0.5)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color.a = 0.18
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sel_box.material_override = m
	sel_box.visible = false
	add_child(sel_box)

	spawn_marker = MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.35
	cm.bottom_radius = 0.35
	cm.height = 2.2
	spawn_marker.mesh = cm
	var sm := StandardMaterial3D.new()
	sm.albedo_color = Color(1.0, 0.35, 0.35)
	sm.emission_enabled = true
	sm.emission = Color(0.6, 0.1, 0.1)
	spawn_marker.material_override = sm
	spawn_marker.visible = false
	add_child(spawn_marker)

	var gmat_x := StandardMaterial3D.new()
	gmat_x.albedo_color = Color(1.0, 0.3, 0.3)
	gmat_x.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var gmat_y := StandardMaterial3D.new()
	gmat_y.albedo_color = Color(0.35, 1.0, 0.4)
	gmat_y.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var gmat_z := StandardMaterial3D.new()
	gmat_z.albedo_color = Color(0.35, 0.6, 1.0)
	gmat_z.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var axes := [
		[Vector3(1, 0, 0), gmat_x],
		[Vector3(0, 1, 0), gmat_y],
		[Vector3(0, 0, 1), gmat_z],
	]
	for a in axes:
		var mi := MeshInstance3D.new()
		var bm2 := BoxMesh.new()
		bm2.size = Vector3.ONE
		mi.mesh = bm2
		var dirv: Vector3 = a[0]
		mi.scale = Vector3(2.4 if dirv.x != 0 else 0.18, 2.4 if dirv.y != 0 else 0.18, 2.4 if dirv.z != 0 else 0.18)
		mi.position = dirv * 1.5
		mi.material_override = a[1]
		mi.set_meta("axis", 0 if dirv.x != 0 else (1 if dirv.y != 0 else 2))
		sel_box.add_child(mi)


func _box_mesh(sz: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm: BoxMesh = mesh_cache.get("box")
	if bm == null:
		bm = BoxMesh.new()
		bm.size = Vector3.ONE
		mesh_cache["box"] = bm
	mi.mesh = bm
	mi.scale = sz
	return mi


func _mat(hex: String) -> StandardMaterial3D:
	if mat_cache.has(hex):
		return mat_cache[hex]
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(hex)
	m.roughness = 0.9
	m.metallic = 0.0
	mat_cache[hex] = m
	return m


func _rebuild_visuals() -> void:
	for c in blocks_root.get_children():
		c.queue_free()
	for i in range(blocks.size()):
		var b: Dictionary = blocks[i]
		var holder := StaticBody3D.new()
		holder.collision_layer = 1
		holder.collision_mask = 0
		holder.position = Vector3(b["x"], b["y"], b["z"])
		holder.rotation.y = deg_to_rad(b["rot"])
		holder.set_meta("idx", i)

		var mi := _box_mesh(Vector3(b["w"], b["h"], b["d"]))
		mi.material_override = _mat(b["color"])
		holder.add_child(mi)

		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3(b["w"], b["h"], b["d"])
		cs.shape = bs
		holder.add_child(cs)

		blocks_root.add_child(holder)
	_refresh_list()
	_update_selection_visual()


func _update_selection_visual() -> void:
	if selected >= 0 and selected < blocks.size():
		var b: Dictionary = blocks[selected]
		sel_box.visible = true
		sel_box.scale = Vector3(b["w"] + 0.06, b["h"] + 0.06, b["d"] + 0.06)
		sel_box.position = Vector3(b["x"], b["y"], b["z"])
		sel_box.rotation.y = deg_to_rad(b["rot"])
		_sync_fields(b)
	else:
		sel_box.visible = false
	spawn_marker.visible = has_spawn
	if has_spawn:
		spawn_marker.position = spawn + Vector3(0, 1.1, 0)


func _sync_fields(b: Dictionary) -> void:
	spin_x.set_value_no_signal(b["x"])
	spin_y.set_value_no_signal(b["y"])
	spin_z.set_value_no_signal(b["z"])
	spin_w.set_value_no_signal(b["w"])
	spin_h.set_value_no_signal(b["h"])
	spin_d.set_value_no_signal(b["d"])
	spin_rot.set_value_no_signal(b["rot"])
	line_color.text = b["color"]


func _refresh_list() -> void:
	list_blocks.clear()
	for i in range(blocks.size()):
		var b: Dictionary = blocks[i]
		list_blocks.add_item("%d  (%.1f, %.1f, %.1f)" % [i + 1, b["x"], b["y"], b["z"]])
	if selected >= 0 and selected < list_blocks.item_count:
		list_blocks.select(selected)
	lbl_status.text = "блоков: %d    карта: %s" % [blocks.size(), map_name]


func _log(t: String) -> void:
	if log_box:
		log_box.append_text(t + "\n")


func _process(delta: float) -> void:
	_update_camera()
	_update_hover()
	_autosave_tick(delta)


func _update_camera() -> void:
	if cam == null:
		return
	var dir := Vector3(
		cos(orbit_pitch) * sin(orbit_yaw),
		sin(orbit_pitch),
		cos(orbit_pitch) * cos(orbit_yaw))
	cam.position = orbit_target + dir * orbit_dist
	cam.look_at(orbit_target, Vector3.UP)


func _update_hover() -> void:
	var m := get_viewport().get_mouse_position()
	var from := cam.project_ray_origin(m)
	var to := from + cam.project_ray_normal(m) * 600.0
	var q := PhysicsRayQueryParameters3D.create(from, to, 0xFFFFFFFF, [])
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit:
		var col = hit.get("collider")
		if col != null and col.has_meta("idx"):
			var b: Dictionary = blocks[int(col.get_meta("idx"))]
			lbl_hover.text = "под курсором #%d  (%.1f, %.1f, %.1f)" % [int(col.get_meta("idx")) + 1, b["x"], b["y"], b["z"]]
			return
	lbl_hover.text = ""


func _unhandled_input(event):
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			orbit_dist = maxf(4.0, orbit_dist * 0.9)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			orbit_dist = minf(260.0, orbit_dist * 1.1)
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			dragging = event.pressed
			drag_mouse = event.position
		elif event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			if not _try_pick_axis():
				_pick()
	if fly_mode and event is InputEventKey and event.pressed:
		_fly_step(event)
		return
	if event is InputEventMouseMotion:
		if dragging and (event.button_mask & MOUSE_BUTTON_MASK_RIGHT):
			var d: Vector2 = event.position - drag_mouse
			drag_mouse = event.position
			orbit_yaw -= d.x * 0.006
			orbit_pitch = clampf(orbit_pitch - d.y * 0.006, -1.45, 1.45)
		elif drag_axis >= 0:
			_drag_move(event)
	if event is InputEventKey and event.pressed and not event.echo:
		_handle_key(event)


func _handle_key(e: InputEventKey) -> void:
	if e.ctrl_pressed and e.keycode == KEY_Z:
		_undo()
		return
	if e.ctrl_pressed and e.keycode == KEY_Y:
		_redo()
		return
	match e.keycode:
		KEY_DELETE:
			_delete_selected()
		KEY_G:
			_start_drag()
		KEY_C:
			_duplicate()
		KEY_F:
			_toggle_fly()
		KEY_P:
			has_spawn = true
			spawn = orbit_target
			_log("точка спавна: (%.1f, %.1f, %.1f)" % [spawn.x, spawn.y, spawn.z])
			_update_selection_visual()
		KEY_ESCAPE:
			selected = -1
			_update_selection_visual()
			_refresh_list()
		KEY_S:
			if e.ctrl_pressed:
				if e.shift_pressed:
					_save_map_to_game()
				else:
					_save_map()
		KEY_L:
			_open_map_picker()
		KEY_HOME:
			_fit_camera_to_map()
		KEY_N:
			if e.ctrl_pressed:
				_clear_map()
		KEY_EQUAL:
			orbit_dist = maxf(4.0, orbit_dist * 0.85)
		KEY_MINUS:
			orbit_dist = minf(260.0, orbit_dist * 1.15)
		KEY_O:
			if e.ctrl_pressed:
				_load_map(map_name)


func _push_undo() -> void:
	undo_stack.append(blocks.duplicate(true))
	if undo_stack.size() > 60:
		undo_stack.pop_front()
	redo_stack.clear()


func _undo() -> void:
	if undo_stack.is_empty():
		_log("отменять нечего")
		return
	redo_stack.append(blocks.duplicate(true))
	blocks = undo_stack.pop_back()
	selected = -1
	_rebuild_visuals()
	_log("отменено · блоков: " + str(blocks.size()))


func _redo() -> void:
	if redo_stack.is_empty():
		_log("повторять нечего")
		return
	undo_stack.append(blocks.duplicate(true))
	blocks = redo_stack.pop_back()
	selected = -1
	_rebuild_visuals()
	_log("повторено · блоков: " + str(blocks.size()))


func _toggle_fly() -> void:
	fly_mode = not fly_mode
	_log("полёт камеры: " + ("вкл" if fly_mode else "выкл") + " · WASD + QE, Shift — быстрее")


func _pick() -> void:
	var m := get_viewport().get_mouse_position()
	var from := cam.project_ray_origin(m)
	var to := from + cam.project_ray_normal(m) * 600.0
	var q := PhysicsRayQueryParameters3D.create(from, to, 0xFFFFFFFF, [])
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit:
		var col = hit.get("collider")
		if col != null and col.has_meta("idx"):
			selected = int(col.get_meta("idx"))
			_update_selection_visual()
			_refresh_list()
			return
	selected = -1
	_update_selection_visual()


func _start_drag() -> void:
	if selected < 0:
		_log("сначала выбери блок")
		return
	_push_undo()
	drag_axis = 0
	drag_start = Vector3(blocks[selected]["x"], blocks[selected]["y"], blocks[selected]["z"])
	drag_mouse = get_viewport().get_mouse_position()
	_log("движение по X: веди мышью, G снова — по Y/Z")


func _drag_move(e: InputEventMouseMotion) -> void:
	var d: Vector2 = e.position - drag_mouse
	var k := 0.06 * (orbit_dist / 30.0)
	var b: Dictionary = blocks[selected]
	if drag_axis == 0:
		b["x"] = drag_start.x + d.x * k
	elif drag_axis == 1:
		b["y"] = drag_start.y - d.y * k
	else:
		b["z"] = drag_start.z - d.x * k
	if snap_on and Input.is_key_pressed(KEY_CTRL):
		b["x"] = snappedf(float(b["x"]), 0.5)
		b["y"] = snappedf(float(b["y"]), 0.5)
		b["z"] = snappedf(float(b["z"]), 0.5)
	_update_selection_visual()
	_move_node(selected)


func _move_node(i: int) -> void:
	var kids := blocks_root.get_children()
	for c in kids:
		if c.has_meta("idx") and int(c.get_meta("idx")) == i:
			var b: Dictionary = blocks[i]
			c.position = Vector3(b["x"], b["y"], b["z"])
			c.rotation.y = deg_to_rad(b["rot"])
			return


func _delete_selected() -> void:
	if selected < 0:
		return
	_push_undo()
	blocks.remove_at(selected)
	selected = -1
	_rebuild_visuals()


func _duplicate() -> void:
	if selected < 0:
		return
	_push_undo()
	var b: Dictionary = blocks[selected].duplicate()
	b["x"] = float(b["x"]) + float(b["w"]) + 0.2
	blocks.append(b)
	selected = blocks.size() - 1
	_rebuild_visuals()


func _add_block() -> void:
	_push_undo()
	var b := {"x": 0.0, "y": 0.0, "z": 0.0, "w": 2.0, "h": 2.0, "d": 2.0, "color": "a0a8b0", "rot": 0.0}
	blocks.append(b)
	selected = blocks.size() - 1
	_rebuild_visuals()


func _apply_fields() -> void:
	if selected < 0 or selected >= blocks.size():
		return
	_push_undo()
	var b: Dictionary = blocks[selected]
	b["x"] = spin_x.value
	b["y"] = spin_y.value
	b["z"] = spin_z.value
	b["w"] = maxf(0.05, spin_w.value)
	b["h"] = maxf(0.05, spin_h.value)
	b["d"] = maxf(0.05, spin_d.value)
	b["rot"] = spin_rot.value
	b["color"] = line_color.text.strip_edges()
	_update_selection_visual()
	_rebuild_visuals()


func _save_map() -> void:
	map_name = line_name.text.strip_edges()
	if map_name == "":
		map_name = "mymap"
	var path := MAPS_DIR + "/" + map_name + ".txt"
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		_log("не могу записать: " + path)
		return
	f.store_line("# Yarik Strike map v2: x y z w h d hex rot_y")
	if has_spawn:
		f.store_line("# spawn %.2f %.2f %.2f" % [spawn.x, spawn.y, spawn.z])
	for b in blocks:
		f.store_line("%.2f %.2f %.2f %.2f %.2f %.2f %s %.2f" % [
			b["x"], b["y"], b["z"], b["w"], b["h"], b["d"], b["color"], b["rot"]])
	f.close()
	_log("сохранено: " + ProjectSettings.globalize_path(path) + "  блоков: " + str(blocks.size()))


func _load_map(n: String) -> void:
	map_name = n
	var path := MAPS_DIR + "/" + map_name + ".txt"
	if not FileAccess.file_exists(path):
		_log("нет файла: " + path)
		return
	blocks.clear()
	has_spawn = false
	var f := FileAccess.open(path, FileAccess.READ)
	var idx := 0
	while not f.eof_reached():
		var ln := f.get_line().strip_edges()
		idx += 1
		if ln == "":
			continue
		if ln.begins_with("# spawn"):
			var sp := ln.substr(7).strip_edges().split(" ", false)
			if sp.size() >= 3:
				spawn = Vector3(float(sp[0]), float(sp[1]), float(sp[2]))
				has_spawn = true
			continue
		if ln.begins_with("#"):
			continue
		var p := ln.split(" ", false)
		if p.size() < 7:
			continue
		blocks.append({
			"x": float(p[0]), "y": float(p[1]), "z": float(p[2]),
			"w": maxf(0.05, float(p[3])), "h": maxf(0.05, float(p[4])), "d": maxf(0.05, float(p[5])),
			"color": p[6], "rot": float(p[7]) if p.size() > 7 else 0.0
		})
	line_name.text = map_name
	selected = -1
	_rebuild_visuals()
	_log("загружено: %s  блоков: %d" % [map_name, blocks.size()])


func _fill_from_dir() -> void:
	var list := list_maps()
	_log("карт найдено: " + str(list.size()))
	for n in list:
		_log("  " + n)
	var last := _load_settings()
	if last != "" and list.has(last):
		_load_map(last)
		line_name.text = last
		_log("открыта последняя карта: " + last)
	elif list.size() > 0:
		_load_map(list[0])


func list_maps() -> Array:
	var out := []
	var d := DirAccess.open(MAPS_DIR)
	if d == null:
		return out
	d.list_dir_begin()
	var fn := d.get_next()
	while fn != "":
		if not d.current_is_dir() and fn.ends_with(".txt"):
			out.append(fn.get_basename())
		fn = d.get_next()
	d.list_dir_end()
	out.sort()
	return out



func _fly_step(e: InputEventKey) -> void:
	var speed := 6.0 if e.shift_pressed else fly_speed
	var fwd := (orbit_target - cam.position).normalized()
	var right := fwd.cross(Vector3.UP).normalized()
	match e.keycode:
		KEY_W: orbit_target += fwd * speed
		KEY_S: orbit_target -= fwd * speed
		KEY_A: orbit_target -= right * speed
		KEY_D: orbit_target += right * speed
		KEY_E: orbit_target += Vector3.UP * speed
		KEY_Q: orbit_target -= Vector3.UP * speed
		KEY_ESCAPE: fly_mode = false


func _try_pick_axis() -> bool:
	if selected < 0:
		return false
	var m := get_viewport().get_mouse_position()
	var from := cam.project_ray_origin(m)
	var to := from + cam.project_ray_normal(m) * 600.0
	var q := PhysicsRayQueryParameters3D.create(from, to, 0xFFFFFFFF, [])
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return false
	var col = hit.get("collider")
	if col == null or not col.has_meta("axis"):
		return false
	drag_axis = int(col.get_meta("axis"))
	drag_start = Vector3(blocks[selected]["x"], blocks[selected]["y"], blocks[selected]["z"])
	drag_mouse = m
	_push_undo()
	_log("тяни по оси " + ["X", "Y", "Z"][drag_axis])
	return true


func _build_grid() -> void:
	var grid := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(200, 200)
	pm.subdivide_width = 20
	pm.subdivide_depth = 20
	grid.mesh = pm
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.16, 0.20, 0.17)
	gm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	gm.wireframe = true
	grid.material_override = gm
	grid.position = Vector3(0, -0.01, 0)
	add_child(grid)


func _game_data_dir() -> String:
	var appdata := OS.get_environment("APPDATA")
	if appdata == "":
		return ""
	return appdata.replace("\\", "/") + "/Godot/app_userdata/Yarik Strike"


func _cc_dir() -> String:
	var base := _game_data_dir()
	if base == "":
		return "custom-commands"
	var d := base + "/custom-commands"
	DirAccess.make_dir_recursive_absolute(d)
	return d


func _open_cmd_dialog() -> void:
	var dlg := AcceptDialog.new()
	dlg.title = "Заявка на консольную команду"
	dlg.size = Vector2i(760, 620)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	dlg.add_child(vb)

	vb.add_child(_label("ИМЯ КОМАНДЫ (латиница, без пробелов)"))
	var f_name := LineEdit.new()
	f_name.placeholder_text = "my_command"
	vb.add_child(f_name)

	vb.add_child(_label("ПАРАМЕТРЫ через запятую"))
	var f_params := LineEdit.new()
	f_params.placeholder_text = "число, текст..."
	vb.add_child(f_params)

	vb.add_child(_label("ЧТО ДОЛЖНА ДЕЛАТЬ — подробно"))
	var f_desc := TextEdit.new()
	f_desc.custom_minimum_size = Vector2(0, 110)
	vb.add_child(f_desc)

	vb.add_child(_label("ПРИМЕРЫ — по одному в строке"))
	var f_ex := TextEdit.new()
	f_ex.custom_minimum_size = Vector2(0, 70)
	vb.add_child(f_ex)

	vb.add_child(_label("ИНСТРУКЦИЯ (обновляется кнопкой)"))
	var f_out := TextEdit.new()
	f_out.custom_minimum_size = Vector2(0, 180)
	f_out.editable = false
	vb.add_child(f_out)

	var hb := HBoxContainer.new()
	var b_prev := Button.new()
	b_prev.text = "СОБРАТЬ"
	hb.add_child(b_prev)
	var b_save := Button.new()
	b_save.text = "СОХРАНИТЬ В custom-commands"
	hb.add_child(b_save)
	vb.add_child(hb)

	b_prev.pressed.connect(func():
		f_out.text = _build_cmd_instruction(f_name.text, f_params.text, f_desc.text, f_ex.text))
	b_save.pressed.connect(func():
		var body := f_out.text
		if body.strip_edges() == "":
			body = _build_cmd_instruction(f_name.text, f_params.text, f_desc.text, f_ex.text)
		var nm := _safe_cmd_name(f_name.text)
		var path := _cc_dir() + "/" + nm + ".txt"
		var f := FileAccess.open(path, FileAccess.WRITE)
		if f != null:
			f.store_string(body)
			f.close()
			_log("заявка сохранена: " + path)
			dlg.hide()
		else:
			_log("не записать: " + path))

	add_child(dlg)
	dlg.popup_centered()


func _safe_cmd_name(n: String) -> String:
	var out := ""
	for ch in n.strip_edges().to_lower():
		if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9") or ch == "_" or ch == "-" or ch == ".":
			out += ch
	out = out.strip_edges().trim_prefix("_").trim_suffix("_")
	return out if out != "" else "cmd"


func _build_cmd_instruction(nm: String, prm: String, desc: String, ex: String) -> String:
	var name := nm.strip_edges().to_lower().replace(" ", "_")
	if name == "":
		name = "<придумай>"
	var sb := ""
	sb += "=== ЗАЯВКА НА КОНСОЛЬНУЮ КОМАНДУ YARIK STRIKE ===\n"
	sb += "версия формата: 1\n\n"
	sb += "### Название\n"
	sb += "имя: " + name + "\n"
	sb += "параметры: " + (prm.strip_edges() if prm.strip_edges() != "" else "(нет)") + "\n\n"
	sb += "### Описание\n"
	sb += (desc.strip_edges() if desc.strip_edges() != "" else "(заполни, что должна делать команда)") + "\n\n"
	sb += "### Примеры использования\n"
	sb += (ex.strip_edges() if ex.strip_edges() != "" else "(по одному в строке: что пишешь в консоли)") + "\n\n"
	sb += "### Заметки\n"
	sb += "- консоль открывается клавишей ~, закрывается Esc\n"
	sb += "- команда должна работать через обработчик в main.gd (список help)\n"
	sb += "- имя команды: латиница, без пробелов; параметры через пробел\n\n"
	sb += "### Что делать разработчику\n"
	sb += "1. добавить команду в список help и в обработчик консоли main.gd;\n"
	sb += "2. реализовать поведение по описанию и примерам;\n"
	sb += "3. собрать новую версию игры и проверить, что команда работает в консоли.\n"
	return sb


func _import_from_blender() -> void:
	var candidates := ["C:/Program Files/Blender Foundation/Blender 4.4/blender.exe", "C:/Program Files/Blender Foundation/Blender 4.3/blender.exe", "C:/Program Files/Blender Foundation/Blender 4.2/blender.exe", "C:/Program Files/Blender Foundation/Blender 4.1/blender.exe", "C:/Program Files/Blender Foundation/Blender 4.0/blender.exe", "C:/Program Files/Blender Foundation/Blender 3.6/blender.exe", "C:/Program Files/Blender Foundation/Blender 3.9/blender.exe"]
	var blender := ""
	for c in candidates:
		if FileAccess.file_exists(c):
			blender = c
			break
	if blender == "":
		var fd := FileDialog.new()
		fd.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		fd.filters = PackedStringArray(["*.exe ; Blender"])
		fd.access = FileDialog.ACCESS_FILESYSTEM
		fd.file_selected.connect(func(path):
			if path.ends_with(".exe"):
				_blender_import_file(path))
		add_child(fd)
		fd.popup_centered()
		return

	var fdd := FileDialog.new()
	fdd.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	fdd.filters = PackedStringArray(["*.blend ; Blender файл", "*.obj ; Wavefront OBJ"])
	fdd.access = FileDialog.ACCESS_FILESYSTEM
	fdd.file_selected.connect(func(path): _blender_import_file(path))
	add_child(fdd)
	fdd.popup_centered()


func _blender_import_file(path: String) -> void:
	if path.ends_with(".obj"):
		_import_obj(path)
		return
	var out_csv := ProjectSettings.globalize_path("user://blend_import.csv")
	var py := ProjectSettings.globalize_path("user://blend_export.py")
	var py_src := "import bpy, csv\n" + "objs = [o for o in bpy.data.objects if o.type == 'MESH' and o.data and len(o.data.vertices) > 0]\n" + "with open(r'" + out_csv.replace("\\", "\\\\") + "', 'w', newline='', encoding='utf-8') as f:\n" + "    w = csv.writer(f)\n" + "    for o in objs:\n" + "        loc = o.location\n" + "        w.writerow([o.name, round(loc.x, 3), round(loc.z, 3), round(loc.y, 3)])\n"
	FileAccess.open(py, FileAccess.WRITE).store_string(py_src)
	DirAccess.remove_absolute(out_csv)
	var out := []
	var blender := ""
	for c in ["C:/Program Files/Blender Foundation/Blender 4.4/blender.exe", "C:/Program Files/Blender Foundation/Blender 4.3/blender.exe", "C:/Program Files/Blender Foundation/Blender 4.2/blender.exe", "C:/Program Files/Blender Foundation/Blender 4.1/blender.exe", "C:/Program Files/Blender Foundation/Blender 4.0/blender.exe", "C:/Program Files/Blender Foundation/Blender 3.6/blender.exe", "C:/Program Files/Blender Foundation/Blender 3.9/blender.exe"]:
		if FileAccess.file_exists(c):
			blender = c
			break
	var p_proc := []
	p_proc.append(blender)
	p_proc.append("--background")
	p_proc.append("--factory-startup")
	p_proc.append("-o")
	p_proc.append(ProjectSettings.globalize_path("user://export")) 
	p_proc.append("--")
	p_proc.append(path)
	p_proc.append("--python")
	p_proc.append(py)
	var err := OS.execute("cmd.exe", ["/c", "\"" + blender + "\" --background --factory-startup \"" + path + "\" --python \"" + py + "\""], out, true)
	if err != 0:
		_log("ошибка запуска Blender")
		return
	if not FileAccess.file_exists(out_csv):
		_log("Blender ничего не экспортировал")
		return
	var f := FileAccess.open(out_csv, FileAccess.READ)
	var added := 0
	while not f.eof_reached():
		var line := f.get_csv_line()
		if line.size() >= 4:
			var b := {"x": float(line[1]), "y": float(line[2]), "z": float(line[3]), "w": 1.0, "h": 1.0, "d": 1.0, "color": "a0a8b0", "rot": 0.0}
			blocks.append(b)
			added += 1
	f.close()
	_push_undo()
	_rebuild_visuals()
	_log("импортировано объектов: " + str(added))


func _import_obj(path: String) -> void:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		_log("не открыть: " + path)
		return
	var verts: Array = []
	while not f.eof_reached():
		var ln := f.get_line()
		if ln.begins_with("v "):
			var parts := ln.split(" ")
			if parts.size() >= 4:
				verts.append(Vector3(float(parts[1]), float(parts[2]), float(parts[3])))
	f.close()
	if verts.is_empty():
		_log("нет вершин в OBJ")
		return
	var min_v: Vector3 = verts[0]
	var max_v: Vector3 = verts[0]
	for v in verts:
		var vv: Vector3 = v
		min_v = Vector3(min(min_v.x, vv.x), min(min_v.y, vv.y), min(min_v.z, vv.z))
		max_v = Vector3(max(max_v.x, vv.x), max(max_v.y, vv.y), max(max_v.z, vv.z))
		min_v = Vector3(min(min_v.x, v.x), min(min_v.y, v.y), min(min_v.z, v.z))
		max_v = Vector3(max(max_v.x, v.x), max(max_v.y, v.y), max(max_v.z, v.z))
	var b := {
		"x": (min_v.x + max_v.x) * 0.5, "y": 0.0, "z": (min_v.z + max_v.z) * 0.5,
		"w": maxf(0.2, max_v.x - min_v.x), "h": maxf(0.2, max_v.y - min_v.y), "d": maxf(0.2, max_v.z - min_v.z),
		"color": "a0a8b0", "rot": 0.0}
	blocks.append(b)
	selected = blocks.size() - 1
	_push_undo()
	_rebuild_visuals()
	_log("импортирован OBJ: блок " + str(verts.size()) + " вершин")
func _camera_reset() -> void:
	orbit_target = Vector3.ZERO
	orbit_dist = 40.0
	orbit_yaw = 0.0
	orbit_pitch = -0.45


func _focus_selected() -> void:
	if selected < 0:
		return
	var b: Dictionary = blocks[selected]
	orbit_target = Vector3(b["x"], b["y"], b["z"])
	orbit_dist = maxf(6.0, float(b["w"]) * 3.0 + float(b["h"]) * 2.0)


func _toggle_shadows(on: bool) -> void:
	sun.shadow_enabled = on


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(root)

	var tools := Panel.new()
	tools.position = Vector2(0, 0)
	tools.size = Vector2(64, 900)
	tools.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	tools.custom_minimum_size = Vector2(64, 0)
	var tsz := StyleBoxFlat.new()
	tsz.bg_color = Color(0.07, 0.09, 0.08, 0.97)
	tsz.border_color = Color(0.19, 0.24, 0.20)
	tsz.border_width_right = 1
	tools.add_theme_stylebox_override("panel", tsz)
	root.add_child(tools)

	var tv := VBoxContainer.new()
	tv.position = Vector2(6, 10)
	tv.custom_minimum_size = Vector2(52, 0)
	tv.add_theme_constant_override("separation", 4)
	tools.add_child(tv)
	for tdef in [
		["+", "+ БЛОК", _add_block],
		["✕", "УДАЛИТЬ", _delete_selected],
		["⧉", "КОПИЯ", _duplicate],
		["⇄", "ЗЕРКАЛО", _mirror_selected],
		["◎", "СПАВН", func(): has_spawn = true; spawn = orbit_target; _update_selection_visual()],
		["⟲", "ОТМЕНА", _undo],
		["⟳", "ПОВТОР", _redo],
		["⛶", "ОХВАТ", _fit_camera_to_map],
		["▲", "ПОЛЁТ", _toggle_fly],
	]:
		var tb := Button.new()
		tb.text = str(tdef[0])
		tb.tooltip_text = str(tdef[1])
		tb.custom_minimum_size = Vector2(52, 44)
		tb.pressed.connect(tdef[2])
		tv.add_child(tb)

	var side := PanelContainer.new()
	side.position = Vector2(64, 0)
	side.size = Vector2(320, 900)
	side.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	side.offset_left = 64
	side.custom_minimum_size = Vector2(320, 0)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.09, 0.11, 0.10, 0.96)
	sb.border_color = Color(0.19, 0.24, 0.20)
	sb.border_width_left = 0
	sb.border_width_right = 1
	side.add_theme_stylebox_override("panel", sb)
	root.add_child(side)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	side.add_child(v)

	var title := Label.new()
	title.text = "YARIK STRIKE MAP EDITOR  v" + VERSION
	title.add_theme_color_override("font_color", Color(0.55, 0.94, 0.65))
	v.add_child(title)

	lbl_status = Label.new()
	lbl_status.text = "блоков: 0"
	lbl_status.add_theme_color_override("font_color", Color(0.72, 0.85, 0.75))
	v.add_child(lbl_status)

	lbl_hover = Label.new()
	lbl_hover.add_theme_color_override("font_color", Color(0.55, 0.62, 0.58))
	v.add_child(lbl_hover)

	v.add_child(HSeparator.new())

	var row := HBoxContainer.new()
	line_name = LineEdit.new()
	line_name.text = "mymap"
	line_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(line_name)
	v.add_child(row)

	var btn_save := Button.new()
	btn_save.text = "СОХРАНИТЬ (Ctrl+S)"
	btn_save.pressed.connect(_save_map)
	v.add_child(btn_save)

	var rowl := HBoxContainer.new()
	var btn_load := Button.new()
	btn_load.text = "ЗАГРУЗИТЬ"
	btn_load.pressed.connect(func(): _load_map(line_name.text.strip_edges()))
	rowl.add_child(btn_load)
	var btn_pick := Button.new()
	btn_pick.text = "СПИСОК"
	btn_pick.pressed.connect(_open_map_picker)
	rowl.add_child(btn_pick)
	v.add_child(rowl)

	var rowmode := HBoxContainer.new()
	var btn_save_game := Button.new()
	btn_save_game.text = "В ПАПКУ ИГРЫ"
	btn_save_game.pressed.connect(_save_map_to_game)
	rowmode.add_child(btn_save_game)
	var chk_snap := CheckBox.new()
	chk_snap.text = "сетка 1м"
	chk_snap.button_pressed = true
	chk_snap.toggled.connect(func(on): snap_on = on)
	rowmode.add_child(chk_snap)
	v.add_child(rowmode)

	v.add_child(HSeparator.new())

	var hb := HBoxContainer.new()
	var btn_new := Button.new()
	btn_new.text = "+ БЛОК"
	btn_new.pressed.connect(_add_block)
	hb.add_child(btn_new)
	var btn_del := Button.new()
	btn_del.text = "УДАЛИТЬ"
	btn_del.pressed.connect(_delete_selected)
	hb.add_child(btn_del)
	v.add_child(hb)

	var hb2 := HBoxContainer.new()
	var btn_dup := Button.new()
	btn_dup.text = "КОПИЯ"
	btn_dup.pressed.connect(_duplicate)
	hb2.add_child(btn_dup)
	var btn_spawn := Button.new()
	btn_spawn.text = "СПАВН"
	btn_spawn.pressed.connect(func(): has_spawn = true; spawn = orbit_target; _update_selection_visual())
	hb2.add_child(btn_spawn)
	v.add_child(hb2)

	v.add_child(HSeparator.new())

	v.add_child(_label("позиция и размер"))
	spin_x = _spin("x", -500, 500, 0.5)
	spin_y = _spin("y", -100, 200, 0.5)
	spin_z = _spin("z", -500, 500, 0.5)
	spin_w = _spin("ширина", 0.05, 200, 0.1)
	spin_h = _spin("высота", 0.05, 200, 0.1)
	spin_d = _spin("глубина", 0.05, 200, 0.1)
	spin_rot = _spin("поворот°", -180, 180, 5)
	for s in [spin_x, spin_y, spin_z, spin_w, spin_h, spin_d, spin_rot]:
		v.add_child(s)

	line_color = LineEdit.new()
	line_color.text = "a0a8b0"
	line_color.placeholder_text = "цвет hex"
	v.add_child(line_color)

	var pal := HBoxContainer.new()
	var palette := ["a0a8b0", "b3a06d", "c2ae7d", "8a6134", "5f7a4b", "6f7b79", "c23a2a", "4a7ad0"]
	for hex in palette:
		var pb := Button.new()
		pb.text = " "
		pb.custom_minimum_size = Vector2(28, 24)
		pb.add_theme_stylebox_override("normal", _palette_style(hex))
		var hv: String = hex
		pb.pressed.connect(func():
			line_color.text = hv
			if selected >= 0:
				var b: Dictionary = blocks[selected]
				b["color"] = hv
				_update_selection_visual()
				_rebuild_visuals())
		pal.add_child(pb)
	v.add_child(pal)

	var hbx := HBoxContainer.new()
	var btn_dup3 := Button.new()
	btn_dup3.text = "КОПИЯ ×3"
	btn_dup3.pressed.connect(_duplicate_line)
	hbx.add_child(btn_dup3)
	var btn_mirror := Button.new()
	btn_mirror.text = "ЗЕРКАЛО ⇄"
	btn_mirror.pressed.connect(_mirror_selected)
	hbx.add_child(btn_mirror)
	v.add_child(hbx)

	var btn_apply := Button.new()
	btn_apply.text = "ПРИМЕНИТЬ"
	btn_apply.pressed.connect(_apply_fields)
	v.add_child(btn_apply)

	chk_shadows = CheckBox.new()
	chk_shadows.text = "тени"
	chk_shadows.button_pressed = true
	chk_shadows.toggled.connect(_toggle_shadows)
	v.add_child(chk_shadows)

	v.add_child(HSeparator.new())

	list_blocks = ItemList.new()
	list_blocks.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list_blocks.item_selected.connect(func(i):
		selected = i
		_update_selection_visual())
	v.add_child(list_blocks)

	var hb3 := HBoxContainer.new()
	var btn_cam := Button.new()
	btn_cam.text = "КАМЕРА"
	btn_cam.pressed.connect(_camera_reset)
	hb3.add_child(btn_cam)
	var btn_focus := Button.new()
	btn_focus.text = "ФОКУС"
	btn_focus.pressed.connect(_focus_selected)
	hb3.add_child(btn_focus)
	v.add_child(hb3)

	v.add_child(HSeparator.new())

	var btn_blend := Button.new()
	btn_blend.text = "ИМПОРТ BLENDER (.blend/.obj)"
	btn_blend.pressed.connect(_import_from_blender)
	v.add_child(btn_blend)

	var btn_cmd := Button.new()
	btn_cmd.text = "ЗАЯВКА НА КОМАНДУ"
	btn_cmd.pressed.connect(_open_cmd_dialog)
	v.add_child(btn_cmd)

	var btn_cc := Button.new()
	btn_cc.text = "ПАПКА custom-commands"
	btn_cc.pressed.connect(func(): OS.shell_open(_cc_dir()))
	v.add_child(btn_cc)

	var rowx := HBoxContainer.new()
	var btn_clear := Button.new()
	btn_clear.text = "ОЧИСТИТЬ"
	btn_clear.pressed.connect(_clear_map)
	rowx.add_child(btn_clear)
	var btn_count := Button.new()
	btn_count.text = "СТАТИСТИКА"
	btn_count.pressed.connect(_show_stats)
	rowx.add_child(btn_count)
	v.add_child(rowx)

	var btn_stock := Button.new()
	btn_stock.text = "ОСНОВНЫЕ КАРТЫ ИГРЫ"
	btn_stock.pressed.connect(_open_stock_picker)
	v.add_child(btn_stock)

	var btn_launch := Button.new()
	btn_launch.text = "ЗАПУСТИТЬ ИГРУ"
	btn_launch.pressed.connect(_launch_game)
	v.add_child(btn_launch)

	var rowh := HBoxContainer.new()
	var btn_import := Button.new()
	btn_import.text = "ИМПОРТ КАРТ ИЗ ИГРЫ"
	btn_import.pressed.connect(_force_import_game_maps)
	rowh.add_child(btn_import)
	var rowc := HBoxContainer.new()
	var btn_dupall := Button.new()
	btn_dupall.text = "ДУБЛЬ ВСЕХ"
	btn_dupall.pressed.connect(_duplicate_all)
	rowc.add_child(btn_dupall)
	var btn_group := Button.new()
	btn_group.text = "ГРУППА"
	btn_group.pressed.connect(_group_selected)
	rowc.add_child(btn_group)
	v.add_child(rowc)

	var rowe := HBoxContainer.new()
	var btn_export := Button.new()
	btn_export.text = "ЭКСПОРТ В ФАЙЛ"
	btn_export.pressed.connect(_export_map_file)
	rowe.add_child(btn_export)
	var btn_mats := Button.new()
	btn_mats.text = "ТЕКСТУРЫ"
	btn_mats.pressed.connect(_open_texture_panel)
	rowe.add_child(btn_mats)
	v.add_child(rowe)

	var rowv := HBoxContainer.new()
	var btn_valid := Button.new()
	btn_valid.text = "ПРОВЕРИТЬ"
	btn_valid.pressed.connect(_validate_map)
	rowv.add_child(btn_valid)
	var chk_auto := CheckBox.new()
	chk_auto.text = "автосохр."
	chk_auto.button_pressed = true
	chk_auto.toggled.connect(func(on): auto_save = on)
	rowv.add_child(chk_auto)
	v.add_child(rowv)

	var btn_help := Button.new()
	btn_help.text = "?"
	btn_help.custom_minimum_size = Vector2(36, 0)
	btn_help.pressed.connect(_show_help)
	rowh.add_child(btn_help)
	v.add_child(rowh)

	log_box = RichTextLabel.new()
	log_box.custom_minimum_size = Vector2(0, 130)
	log_box.scroll_following = true
	log_box.add_theme_color_override("default_color", Color(0.62, 0.80, 0.66))
	v.add_child(log_box)



func _open_stock_picker() -> void:
	var names := ["dust", "arena", "maze", "nuke"]
	var dlg := AcceptDialog.new()
	dlg.title = "Основные карты игры"
	dlg.size = Vector2i(360, 300)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	dlg.add_child(v)
	v.add_child(_label("правка перезапишет карту в игре"))
	for n in names:
		var b := Button.new()
		b.text = n.to_upper()
		b.custom_minimum_size = Vector2(0, 40)
		var key: String = n
		b.pressed.connect(func():
			_edit_stock_map(key)
			dlg.hide())
		v.add_child(b)
	add_child(dlg)
	dlg.popup_centered()


func _edit_stock_map(key: String) -> void:
	var src := _game_maps_dir() + "/" + key + ".txt"
	if not FileAccess.file_exists(src):
		_log("нет файла основной карты: " + src + " — запусти игру один раз")
		return
	var dst := ProjectSettings.globalize_path(MAPS_DIR) + "/" + key + ".txt"
	DirAccess.copy_absolute(src, dst)
	_load_map(key)
	_log("открыта основная карта: " + key + " — сохрани, чтобы изменить игру")


func _launch_game() -> void:
	var base := _game_maps_dir()
	if base == "":
		_log("не найден APPDATA")
		return
	var game_dir := base.replace("/maps", "")
	var exe := game_dir.replace("/app_userdata", "") + "/YarikStrike.exe"
	if not FileAccess.file_exists(exe):
		exe = game_dir + "/../../../YarikStrike.exe"
	if not FileAccess.file_exists(exe):
		_log("не нашёл YarikStrike.exe рядом с данными игры")
		return
	OS.create_process(exe, [])
	_log("игра запущена")


func _open_map_picker() -> void:
	var names := list_maps()
	if names.is_empty():
		_log("карт в папке редактора нет")
		return
	var dlg := AcceptDialog.new()
	dlg.title = "Выбрать карту"
	dlg.size = Vector2i(360, 420)
	var v := VBoxContainer.new()
	dlg.add_child(v)
	for n in names:
		var b := Button.new()
		b.text = str(n)
		b.custom_minimum_size = Vector2(0, 36)
		var key: String = str(n)
		b.pressed.connect(func():
			_load_map(key)
			line_name.text = key
			dlg.hide())
		v.add_child(b)
	add_child(dlg)
	dlg.popup_centered()


func _map_text() -> String:
	var sb := "# Yarik Strike map v2: x y z w h d hex rot_y\n"
	if has_spawn:
		sb += "# spawn %.2f %.2f %.2f\n" % [spawn.x, spawn.y, spawn.z]
	for b in blocks:
		sb += "%.2f %.2f %.2f %.2f %.2f %.2f %s %.2f\n" % [
			b["x"], b["y"], b["z"], b["w"], b["h"], b["d"], b["color"], b["rot"]]
	return sb


func _save_map_to_game() -> void:
	map_name = line_name.text.strip_edges()
	if map_name == "":
		map_name = "mymap"
	var dir := _game_maps_dir()
	if dir == "":
		_log("не найден APPDATA")
		return
	DirAccess.make_dir_recursive_absolute(dir)
	var path := dir + "/" + map_name + ".txt"
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		_log("не записать: " + path)
		return
	f.store_string(_map_text())
	f.close()
	_log("сохранено в игру: " + path + "  блоков: " + str(blocks.size()))


func _palette_style(hex: String) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(hex)
	sb.border_color = Color(0.35, 0.42, 0.38)
	sb.border_width_left = 1
	sb.border_width_right = 1
	sb.border_width_top = 1
	sb.border_width_bottom = 1
	return sb


func _duplicate_line() -> void:
	if selected < 0:
		_log("сначала выбери блок")
		return
	_push_undo()
	var src: Dictionary = blocks[selected].duplicate()
	var axis := "y"
	var step := float(src["h"]) if axis == "y" else float(src["w"])
	for k in range(1, 4):
		var b: Dictionary = src.duplicate()
		b["y"] = float(src["y"]) + step * k
		blocks.append(b)
	selected = blocks.size() - 1
	_rebuild_visuals()
	_log("создано ещё 3 блока вверх")


func _mirror_selected() -> void:
	if selected < 0:
		_log("сначала выбери блок")
		return
	_push_undo()
	var src: Dictionary = blocks[selected].duplicate()
	src["x"] = -float(src["x"])
	src["rot"] = -float(src["rot"])
	blocks.append(src)
	selected = blocks.size() - 1
	_rebuild_visuals()
	_log("зеркальная копия по X")


func _apply_color_to_all() -> void:
	if selected < 0:
		return
	var col: String = str(blocks[selected]["color"])
	_push_undo()
	for b in blocks:
		if b["color"] == col:
			b["color"] = line_color.text.strip_edges()
	_rebuild_visuals()
	_log("цвет блока обновлён для всех с тем же hex")


func _clear_map() -> void:
	if blocks.is_empty():
		return
	_push_undo()
	blocks.clear()
	selected = -1
	_rebuild_visuals()
	_log("карта очищена")


func _show_stats() -> void:
	if blocks.is_empty():
		_log("блоков нет")
		return
	var mn := Vector3(INF, INF, INF)
	var mx := Vector3(-INF, -INF, -INF)
	var colors: Dictionary = {}
	for b in blocks:
		var p := Vector3(b["x"], b["y"], b["z"])
		var h: Vector3 = Vector3(b["w"], b["h"], b["d"]) * 0.5
		mn = Vector3(min(mn.x, p.x - h.x), min(mn.y, p.y - h.y), min(mn.z, p.z - h.z))
		mx = Vector3(max(mx.x, p.x + h.x), max(mx.y, p.y + h.y), max(mx.z, p.z + h.z))
		var c: String = str(b["color"])
		colors[c] = int(colors.get(c, 0)) + 1
	var size := mx - mn
	_log("блоков: %d · габарит %.1f × %.1f × %.1f м" % [blocks.size(), size.x, size.y, size.z])
	_log("от (%.1f, %.1f, %.1f) до (%.1f, %.1f, %.1f)" % [mn.x, mn.y, mn.z, mx.x, mx.y, mx.z])
	_log("цветов: %d" % colors.size())
	_log("спавн: " + ("(%.1f, %.1f, %.1f)" % [spawn.x, spawn.y, spawn.z] if has_spawn else "не задан"))


func _fit_camera_to_map() -> void:
	if blocks.is_empty():
		_camera_reset()
		return
	var mn := Vector3(INF, INF, INF)
	var mx := Vector3(-INF, -INF, -INF)
	for b in blocks:
		mn = Vector3(min(mn.x, float(b["x"])), min(mn.y, float(b["y"])), min(mn.z, float(b["z"])))
		mx = Vector3(max(mx.x, float(b["x"])), max(mx.y, float(b["y"])), max(mx.z, float(b["z"])))
	orbit_target = (mn + mx) * 0.5
	orbit_dist = maxf(12.0, (mx - mn).length() * 0.9)
	_log("камера охватила всю карту")


func _force_import_game_maps() -> void:
	var src := _game_maps_dir()
	if src == "" or not DirAccess.dir_exists_absolute(src):
		_log("папка карт игры не найдена: " + src)
		return
	var d := DirAccess.open(src)
	if d == null:
		_log("не открыть папку игры")
		return
	var cnt := 0
	d.list_dir_begin()
	var fn := d.get_next()
	while fn != "":
		if not d.current_is_dir() and fn.ends_with(".txt"):
			var dst := ProjectSettings.globalize_path(MAPS_DIR) + "/" + fn
			DirAccess.copy_absolute(src + "/" + fn, dst)
			cnt += 1
		fn = d.get_next()
	d.list_dir_end()
	_refresh_list()
	_log("импортировано карт из игры: " + str(cnt))


func _show_help() -> void:
	var dlg := AcceptDialog.new()
	dlg.title = "Управление и горячие клавиши"
	dlg.size = Vector2i(560, 520)
	var txt := RichTextLabel.new()
	txt.bbcode_enabled = false
	txt.text = "МЫШЬ\n" + "  ЛКМ — выбрать блок или ось перемещения\n" + "  ПКМ (зажать) — вращение камеры\n" + "  колесо — приблизить/отдалить\n\n" + "КЛАВИАТУРА\n" + "  G — двигать по оси\n  C — копия\n  Del — удалить\n  P — точка спавна\n  F — полёт камеры (WASD + QE, Shift быстрее)\n  Ctrl+Z / Ctrl+Y — отмена и повтор\n  Ctrl+S — сохранить карту\n  Ctrl+Shift+S — сохранить в папку игры\n  Ctrl+N — очистить карту\n  L — список карт\n  Home — охватить всю карту\n  + / - — масштаб\n  Esc — снять выделение\n\n" + "СОВЕТЫ\n" + "  Ctrl во время перетаскивания — привязка 0.5 м\n" + "  Кнопка ? рядом с импортом открывает это окно\n" + "  Импорт Blender: .blend через установленный Blender, .obj — напрямую"
	txt.custom_minimum_size = Vector2(520, 460)
	dlg.add_child(txt)
	add_child(dlg)
	dlg.popup_centered()


func _duplicate_all() -> void:
	if blocks.is_empty():
		_log("нечего дублировать")
		return
	_push_undo()
	var copy: Array = blocks.duplicate(true)
	var dx: float = 0.0
	for b in blocks:
		dx = maxf(dx, float(b["x"]) + float(b["w"]) * 0.5)
	for b in copy:
		var nb: Dictionary = b.duplicate()
		nb["x"] = float(nb["x"]) + dx + 2.0
		blocks.append(nb)
	_rebuild_visuals()
	_log("продублировано блоков: " + str(copy.size()))


func _group_selected() -> void:
	if selected < 0:
		_log("сначала выбери блок")
		return
	var src: Dictionary = blocks[selected]
	var target: String = str(src["color"])
	var same: Array = []
	for b in blocks:
		if str(b["color"]) == target:
			same.append(b)
	if same.size() < 2:
		_log("других блоков того же цвета нет")
		return
	_log("блоков с цветом " + target + ": " + str(same.size()))
	for b in same:
		_log("  (%.1f, %.1f, %.1f)  %.1f×%.1f×%.1f" % [b["x"], b["y"], b["z"], b["w"], b["h"], b["d"]])


func _validate_map() -> void:
	if blocks.is_empty():
		_log("карта пустая")
		return
	var issues := 0
	var seen: Dictionary = {}
	for i in range(blocks.size()):
		var b: Dictionary = blocks[i]
		var key := "%.2f|%.2f|%.2f|%.2f|%.2f|%.2f" % [b["x"], b["y"], b["z"], b["w"], b["h"], b["d"]]
		if seen.has(key):
			issues += 1
			_log("дубликат блока %d и %d" % [int(seen[key]) + 1, i + 1])
		else:
			seen[key] = i
		if float(b["w"]) < 0.1 or float(b["h"]) < 0.1 or float(b["d"]) < 0.1:
			issues += 1
			_log("очень тонкий блок %d: %.2f×%.2f×%.2f" % [i + 1, b["w"], b["h"], b["d"]])
		if absf(float(b["x"])) > 400.0 or absf(float(b["z"])) > 400.0 or float(b["y"]) < -50.0 or float(b["y"]) > 300.0:
			issues += 1
			_log("блок %d далеко за пределами: (%.1f, %.1f, %.1f)" % [i + 1, b["x"], b["y"], b["z"]])
	if not has_spawn:
		issues += 1
		_log("точка спавна не задана (P)")
	if issues == 0:
		_log("проверка пройдена: ошибок нет")
	else:
		_log("найдено проблем: " + str(issues))


func _autosave_tick(delta: float) -> void:
	if not auto_save or blocks.is_empty():
		return
	auto_timer += delta
	if auto_timer < 30.0:
		return
	auto_timer = 0.0
	_save_map()
	_log("автосохранение: " + map_name)


func _export_map_file() -> void:
	if blocks.is_empty():
		_log("экспортировать нечего")
		return
	map_name = line_name.text.strip_edges()
	if map_name == "":
		map_name = "mymap"
	var fd := FileDialog.new()
	fd.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	fd.access = FileDialog.ACCESS_FILESYSTEM
	fd.filters = PackedStringArray(["*.txt ; Карта"])
	fd.current_file = map_name + ".txt"
	fd.current_dir = OS.get_environment("USERPROFILE") + "/Desktop"
	fd.file_selected.connect(func(path):
		var f := FileAccess.open(path, FileAccess.WRITE)
		if f == null:
			_log("не записать: " + path)
			return
		f.store_string(_map_text())
		f.close()
		_log("экспорт: " + path))
	add_child(fd)
	fd.popup_centered()


func _open_texture_panel() -> void:
	var dlg := AcceptDialog.new()
	dlg.title = "Текстуры и материалы"
	dlg.size = Vector2i(520, 480)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	dlg.add_child(v)
	v.add_child(_label("цвет выделенного блока"))
	var f_hex := LineEdit.new()
	f_hex.text = "a0a8b0"
	if selected >= 0 and selected < blocks.size():
		f_hex.text = str(blocks[selected]["color"])
	v.add_child(f_hex)
	var b_apply := Button.new()
	b_apply.text = "ПРИМЕНИТЬ ЦВЕТ"
	b_apply.pressed.connect(func():
		if selected < 0:
			_log("сначала выбери блок")
			return
		_push_undo()
		blocks[selected]["color"] = f_hex.text.strip_edges()
		_rebuild_visuals()
		_log("цвет применён: " + f_hex.text))
	v.add_child(b_apply)
	var b_all := Button.new()
	b_all.text = "ЦВЕТ — ВСЕМ БЛОКАМ"
	b_all.pressed.connect(func():
		if blocks.is_empty():
			return
		_push_undo()
		for b in blocks:
			b["color"] = f_hex.text.strip_edges()
		_rebuild_visuals()
		_log("перекрашено блоков: " + str(blocks.size())))
	v.add_child(b_all)
	v.add_child(HSeparator.new())
	v.add_child(_label("текстуры игры (%APPDATA%/.../textures)"))
	var dir := _game_maps_dir().replace("/maps", "/textures")
	var lst := ItemList.new()
	lst.custom_minimum_size = Vector2(0, 180)
	if DirAccess.dir_exists_absolute(dir):
		var d := DirAccess.open(dir)
		if d != null:
			d.list_dir_begin()
			var fn := d.get_next()
			while fn != "":
				if not d.current_is_dir() and (fn.ends_with(".png") or fn.ends_with(".jpg") or fn.ends_with(".bmp")):
					lst.add_item(fn)
				fn = d.get_next()
			d.list_dir_end()
	else:
		_log("папка текстур не найдена: " + dir)
	v.add_child(lst)
	var b_open := Button.new()
	b_open.text = "ОТКРЫТЬ ПАПКУ ТЕКСТУР"
	b_open.pressed.connect(func(): OS.shell_open(dir))
	v.add_child(b_open)
	add_child(dlg)
	dlg.popup_centered()

func _label(t: String) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_color_override("font_color", Color(0.55, 0.94, 0.65))
	return l


func _spin(t: String, lo: float, hi: float, step: float) -> SpinBox:
	var s := SpinBox.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.prefix = t + " "
	s.value_changed.connect(func(_v): pass)
	return s
