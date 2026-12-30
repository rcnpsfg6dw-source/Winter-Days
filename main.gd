extends Node3D

const SAVE_PATH := "user://winter_days_save.json"
const PLAYER_SPEED := 5.2
const RUN_SPEED := 8.0

var player: CharacterBody3D
var camera_pivot: Node3D
var camera: Camera3D
var hud: CanvasLayer
var status_label: Label
var message_label: Label
var money := 45
var xp := 0
var level := 1
var inventory: Array[String] = ["Ciepły szalik"]
var bought_items: Array[String] = []
var discovered: Array[String] = ["Domek na obrzeżach"]
var achievements: Array[String] = []
var activity_count := 0
var game_minutes := 17 * 60 + 30
var time_accumulator := 0.0
var day_count := 1
var current_target: Dictionary = {}
var last_save_time := 0.0
var game_started := false
var home_decorated := false
var menu_panel: PanelContainer
var snow: GPUParticles3D
var world_environment: WorldEnvironment
var night_lights: Array[OmniLight3D] = []
var shop_items := {"Sklep spożywczy": {"Bułka": 5, "Kakao": 8, "Czekolada": 7}, "Sklep z dekoracjami": {"Lampki": 18, "Bombki": 12, "Choinka": 35}, "Kawiarnia": {"Gorąca czekolada": 10}}

func _ready() -> void:
	_setup_input()
	_build_world()
	_create_player()
	_create_ui()
	_update_hud()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_show_main_menu()

func _process(delta: float) -> void:
	if not game_started:
		return
	time_accumulator += delta * 2.0
	if time_accumulator >= 1.0:
		var elapsed_minutes := int(time_accumulator)
		time_accumulator -= float(elapsed_minutes)
		game_minutes += elapsed_minutes
	if game_minutes >= 24 * 60:
		game_minutes = 0
		day_count += 1
	_update_daylight()
	_update_target()
	if Time.get_ticks_msec() / 1000.0 - last_save_time >= 30.0:
		_save_game()
		last_save_time = Time.get_ticks_msec() / 1000.0
	_update_hud()

func _physics_process(delta: float) -> void:
	if not game_started or not is_instance_valid(player): return
	var input_dir := Vector2(
		Input.get_action_strength("move_right") - Input.get_action_strength("move_left"),
		Input.get_action_strength("move_back") - Input.get_action_strength("move_forward")
	)
	var direction := Vector3.ZERO
	if input_dir.length() > 0.05:
		input_dir = input_dir.normalized()
		direction = (camera_pivot.global_transform.basis * Vector3(input_dir.x, 0, input_dir.y)).normalized()
		direction.y = 0
		direction = direction.normalized()
	var speed := RUN_SPEED if Input.is_action_pressed("run") else PLAYER_SPEED
	player.velocity.x = direction.x * speed
	player.velocity.z = direction.z * speed
	if not player.is_on_floor():
		player.velocity.y -= 20.0 * delta
	elif Input.is_action_just_pressed("jump"):
		player.velocity.y = 7.0
	player.move_and_slide()
	if direction.length() > 0.1:
		var look := Vector3(direction.x, 0, direction.z)
		player.rotation.y = lerp_angle(player.rotation.y, atan2(-look.x, -look.z), delta * 9.0)
	if Input.is_action_just_pressed("interact"):
		_interact()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		_toggle_pause()
	if event is InputEventMouseButton and event.pressed:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		camera_pivot.rotate_y(-event.relative.x * 0.003)
		camera.rotation.x = clamp(camera.rotation.x - event.relative.y * 0.003, -0.75, 0.45)

func _setup_input() -> void:
	var actions := ["move_forward", "move_back", "move_left", "move_right", "run", "interact", "jump"]
	for action in actions:
		if not InputMap.has_action(action): InputMap.add_action(action)
	_add_key("move_forward", KEY_W); _add_key("move_back", KEY_S)
	_add_key("move_left", KEY_A); _add_key("move_right", KEY_D)
	_add_key("run", KEY_SHIFT); _add_key("interact", KEY_E); _add_key("jump", KEY_SPACE)

func _add_key(action: String, key: Key) -> void:
	var ev := InputEventKey.new(); ev.physical_keycode = key
	if not InputMap.action_get_events(action).any(func(e): return e is InputEventKey and e.physical_keycode == key):
		InputMap.action_add_event(action, ev)

func _build_world() -> void:
	# Hybrid retro: pastelowe niebo zmierzchu, filmowy tonemap i delikatna mgła.
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new(); var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color("18243f")
	sky_mat.sky_horizon_color = Color("c17e78")
	sky_mat.ground_bottom_color = Color("111b30")
	sky_mat.ground_horizon_color = Color("788ba8")
	sky_mat.sun_angle_max = 18.0
	sky.sky_material = sky_mat; env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("9aa8d0"); env.ambient_light_energy = 0.72
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.05
	env.fog_enabled = true
	env.fog_light_color = Color("8794b5")
	env.fog_density = 0.0065
	env.fog_sun_scatter = 0.12
	env.glow_enabled = true
	env.glow_intensity = 0.45
	env.glow_strength = 0.7
	world_environment = WorldEnvironment.new(); world_environment.environment = env; add_child(world_environment)
	var sun := DirectionalLight3D.new(); sun.name = "Słońce"
	sun.rotation_degrees = Vector3(-18, -28, 0)
	sun.light_color = Color("ffd0a1"); sun.light_energy = 0.48
	sun.shadow_enabled = true; sun.directional_shadow_max_distance = 55.0
	add_child(sun)
	var ground := _box("Śnieżny teren", Vector3(0, -0.35, 0), Vector3(150, 0.6, 150), Color("dce8f0"), true)
	ground.name = "Teren"
	# Drogi i centralny plac
	_box("Główna ulica", Vector3(0, -0.02, 0), Vector3(12, 0.08, 100), Color("8795a3"), false)
	_box("Rynek", Vector3(0, 0.015, -18), Vector3(34, 0.1, 28), Color("b7c8d5"), false)
	_box("Droga poprzeczna", Vector3(0, 0, -18), Vector3(100, 0.08, 8), Color("9aa8b5"), false)
	_build_house("Twój domek", Vector3(-13, 0, 22), Color("9b6b55"), true)
	_build_house("Piekarnia", Vector3(-20, 0, -17), Color("d5a45e"), false)
	_build_house("Sklep spożywczy", Vector3(19, 0, -18), Color("719b83"), false)
	_build_house("Kawiarnia", Vector3(20, 0, 2), Color("a86f75"), false)
	_build_house("Sklep z dekoracjami", Vector3(-21, 0, 2), Color("7589b2"), false)
	_build_house("Szkoła", Vector3(34, 0, -40), Color("c4b27c"), false)
	_build_house("Przystanek autobusowy", Vector3(12, 0, 35), Color("6f8792"), false)
	_build_ice_rink(Vector3(0, 0, -43))
	_build_market_stalls()
	_build_park_and_forest()
	_add_street_lamp(Vector3(-8, 0, -18))
	_add_street_lamp(Vector3(8, 0, -18))
	_add_street_lamp(Vector3(-8, 0, 10))
	_add_street_lamp(Vector3(8, 0, 10))
	_add_street_lamp(Vector3(-17, 0, -30))
	_add_street_lamp(Vector3(17, 0, -30))
	_build_christmas_tree(Vector3(0, 0, -18), 1.5)
	_add_interactable("Choinka na rynku", Vector3(0, 0, -11), "dekoruj")
	_add_interactable("Lodowisko", Vector3(0, 0, -43), "lodowisko")
	_add_interactable("Ławka w parku", Vector3(28, 0, 18), "odpocznij")
	_add_interactable("Punkt widokowy w lesie", Vector3(-42, 0, -48), "odkryj")
	_add_interactable("Lepienie bałwana", Vector3(30, 0, -3), "balwan")
	_add_interactable("Bitwa na śnieżki", Vector3(-12, 0, -7), "sniezki")
	_add_npc("Pani Zosia", Vector3(5, 0, -17), Color("#d58b70"), "Miło cię widzieć! W Winterberg zawsze jest coś do zrobienia.")
	_add_npc("Mikołaj", Vector3(-5, 0, -20), Color("#b83b42"), "Pamiętaj o świątecznych dekoracjach na rynku!")
	_add_npc("Bartek", Vector3(22, 0, 7), Color("#4d7899"), "Najlepsze kakao jest w kawiarni.")
	_create_snow()

func _box(label: String, pos: Vector3, size: Vector3, color: Color, collision: bool) -> StaticBody3D:
	var body := StaticBody3D.new(); body.name = label; body.position = pos
	var mesh := MeshInstance3D.new(); var box := BoxMesh.new(); box.size = size
	var mat := StandardMaterial3D.new(); mat.albedo_color = color; mat.roughness = 1.0; mat.metallic = 0.0
	box.material = mat; mesh.mesh = box; body.add_child(mesh)
	if collision:
		var shape := CollisionShape3D.new(); var bs := BoxShape3D.new(); bs.size = size; shape.shape = bs; body.add_child(shape)
	add_child(body); return body

func _build_house(label: String, pos: Vector3, color: Color, home: bool) -> void:
	var root := Node3D.new(); root.name = label; root.position = pos; add_child(root)
	var wall := _make_mesh_box(Vector3(0, 2.0, 0), Vector3(9, 4, 7), color); root.add_child(wall)
	var solid := StaticBody3D.new(); solid.position = Vector3(0, 2.0, 0); root.add_child(solid)
	var solid_shape := CollisionShape3D.new(); var solid_box := BoxShape3D.new(); solid_box.size = Vector3(9, 4, 7); solid_shape.shape = solid_box; solid.add_child(solid_shape)
	# Dwuspadowy dach z dwóch dużych, prostych połaci – charakter retro 3D.
	var roof_left := _make_mesh_box(Vector3(-2.45, 4.35, 0), Vector3(5.7, 0.42, 8.5), Color("e8edf2"))
	roof_left.rotation_degrees.z = -25.0; root.add_child(roof_left)
	var roof_right := _make_mesh_box(Vector3(2.45, 4.35, 0), Vector3(5.7, 0.42, 8.5), Color("f5f6f2"))
	roof_right.rotation_degrees.z = 25.0; root.add_child(roof_right)
	var ridge := _make_mesh_box(Vector3(0, 5.55, 0), Vector3(0.55, 0.45, 8.7), Color("d9e1e9")); root.add_child(ridge)
	var door := _make_mesh_box(Vector3(0, 1.0, -3.56), Vector3(1.35, 2.0, 0.15), Color("49382f")); root.add_child(door)
	for x in [-2.7, 2.7]:
		var frame := _make_mesh_box(Vector3(x, 2.2, -3.61), Vector3(1.55, 1.45, 0.16), Color("4b3b37")); root.add_child(frame)
		var win := _make_mesh_box(Vector3(x, 2.2, -3.72), Vector3(1.28, 1.18, 0.08), Color("ffd28a")); root.add_child(win)
		var window_mat := win.mesh.material as StandardMaterial3D
		window_mat.emission_enabled = true; window_mat.emission = Color("ffb85c"); window_mat.emission_energy_multiplier = 0.65
		var glow := OmniLight3D.new(); glow.position = Vector3(x, 2.25, -4.25)
		glow.light_color = Color("ffbd70"); glow.light_energy = 0.75; glow.omni_range = 6.5; glow.shadow_enabled = false
		root.add_child(glow); night_lights.append(glow)
	if home:
		_add_interactable("Twój domek", pos + Vector3(0, 0, -5), "dom")
	else:
		var kind := "sklep" if label == "Sklep spożywczy" or label == "Sklep z dekoracjami" else ("kawiarnia" if label == "Kawiarnia" else "rozmowa")
		_add_interactable(label, pos + Vector3(0, 0, -5), kind)
	for i in range(5):
		var bulb_color: Color = [Color("#ffdb75"), Color("#e96b70"), Color("#8fd2b2")][i % 3]
		var bulb := _make_mesh_box(Vector3(-3.8 + i * 1.9, 3.65, -3.78), Vector3(0.25, 0.25, 0.25), bulb_color)
		var bulb_mat := bulb.mesh.material as StandardMaterial3D
		bulb_mat.emission_enabled = true; bulb_mat.emission = bulb_color; bulb_mat.emission_energy_multiplier = 1.2
		root.add_child(bulb)

func _make_mesh_box(pos: Vector3, size: Vector3, color: Color) -> MeshInstance3D:
	var m := MeshInstance3D.new(); var b := BoxMesh.new(); b.size = size
	var mat := StandardMaterial3D.new(); mat.albedo_color = color; mat.roughness = 0.9; b.material = mat; m.mesh = b; m.position = pos; return m

func _build_ice_rink(pos: Vector3) -> void:
	_box("Lód lodowiska", pos + Vector3(0, 0.05, 0), Vector3(25, 0.12, 17), Color("#a8d9e8"), false)
	for x in [-13, 13]: _box("Band lodowiska", pos + Vector3(x, 0.6, 0), Vector3(0.5, 1.1, 18), Color("#f5f5f0"), true)
	_add_interactable("Lodowisko", pos + Vector3(0, 0, 11), "lodowisko")

func _build_market_stalls() -> void:
	for i in range(4):
		var p := Vector3(-13 + i * 8.5, 0, -28)
		_box("Stragan jarmarku", p + Vector3(0, 1.5, 0), Vector3(5, 3, 3), [Color("#9e4545"), Color("#4d806a"), Color("#b17b42"), Color("#536d9a")][i], true)
		_box("Dach straganu", p + Vector3(0, 3.2, 0), Vector3(5.5, 0.35, 3.5), Color("#f1e9d8"), false)
		_add_interactable("Stragan jarmarku", p + Vector3(0, 0, 2.8), "jarmark")

func _add_street_lamp(pos: Vector3) -> void:
	var pole := _make_mesh_box(pos + Vector3(0, 2.1, 0), Vector3(0.22, 4.2, 0.22), Color("30394a"))
	var arm := _make_mesh_box(pos + Vector3(0.48, 4.0, 0), Vector3(1.05, 0.16, 0.16), Color("30394a"))
	var lantern := _make_mesh_box(pos + Vector3(0.95, 3.82, 0), Vector3(0.55, 0.5, 0.55), Color("ffd18a"))
	var lantern_mat := lantern.mesh.material as StandardMaterial3D
	lantern_mat.emission_enabled = true; lantern_mat.emission = Color("ffb85c"); lantern_mat.emission_energy_multiplier = 1.6
	var light := OmniLight3D.new(); light.position = pos + Vector3(0.95, 3.75, 0)
	light.light_color = Color("ffbd78"); light.light_energy = 1.25; light.omni_range = 11.0
	light.shadow_enabled = false; add_child(light); night_lights.append(light)

func _build_park_and_forest() -> void:
	for i in range(16):
		var x := float((i * 17) % 70 - 35); var z := float((i * 23) % 75 - 58)
		if abs(x) < 12 and z > -35: continue
		_build_tree(Vector3(x, 0, z))
	for i in range(6):
		var p := Vector3(24 + (i % 3) * 5, 0, 12 + floor(float(i) / 3.0) * 7)
		_box("Pień drzewa", p + Vector3(0, 1.4, 0), Vector3(0.7, 2.8, 0.7), Color("#72513c"), true)
		_build_tree(p)
	_add_interactable("Park", Vector3(27, 0, 25), "odkryj")

func _build_tree(pos: Vector3) -> void:
	_box("Pień", pos + Vector3(0, 1.0, 0), Vector3(0.65, 2, 0.65), Color("#76543d"), true)
	for i in range(3):
		var cone := MeshInstance3D.new(); var cm := CylinderMesh.new(); cm.top_radius = 0.0; cm.bottom_radius = 2.3 - i * 0.45; cm.height = 3.0; cm.radial_segments = 7
		var mat := StandardMaterial3D.new(); mat.albedo_color = Color("#285c4c"); cm.material = mat; cone.mesh = cm; cone.position = pos + Vector3(0, 2.1 + i * 1.25, 0); add_child(cone)

func _build_christmas_tree(pos: Vector3, scale_value: float) -> void:
	var tree := Node3D.new(); tree.position = pos; tree.scale = Vector3.ONE * scale_value; add_child(tree)
	for i in range(4):
		var cone := MeshInstance3D.new(); var cm := CylinderMesh.new(); cm.top_radius = 0; cm.bottom_radius = 2.1 - i * 0.4; cm.height = 2.7; cm.radial_segments = 7
		var mat := StandardMaterial3D.new(); mat.albedo_color = Color("#176344"); cm.material = mat; cone.mesh = cm; cone.position.y = 1.5 + i * 1.0; tree.add_child(cone)
	for i in range(18):
		var orb := MeshInstance3D.new(); var sm := SphereMesh.new(); sm.radius = 0.18; sm.height = 0.36
		var mat := StandardMaterial3D.new(); mat.albedo_color = [Color("#ffdb70"), Color("#df5a61"), Color("#72c6e2")][i % 3]; mat.emission_enabled = true; mat.emission = mat.albedo_color * 0.45; sm.material = mat; orb.mesh = sm
		var a := float(i) * 2.4; orb.position = Vector3(cos(a) * (1.7 - float(i % 3) * 0.25), 0.8 + float(i) * 0.22, sin(a) * (1.7 - float(i % 3) * 0.25)); tree.add_child(orb)

func _add_interactable(label: String, pos: Vector3, kind: String) -> void:
	var area := Area3D.new(); area.name = label; area.position = pos; area.set_meta("kind", kind); area.set_meta("label", label)
	var shape := CollisionShape3D.new(); var sphere := SphereShape3D.new(); sphere.radius = 2.8; shape.shape = sphere; area.add_child(shape); add_child(area)

func _add_npc(label: String, pos: Vector3, color: Color, speech: String) -> void:
	var npc := StaticBody3D.new(); npc.name = label; npc.position = pos; add_child(npc)
	var body := MeshInstance3D.new(); var capsule := CapsuleMesh.new(); capsule.radius = 0.48; capsule.height = 1.8
	var mat := StandardMaterial3D.new(); mat.albedo_color = color; capsule.material = mat; body.mesh = capsule; body.position.y = 0.9; npc.add_child(body)
	var head := MeshInstance3D.new(); var sm := SphereMesh.new(); sm.radius = 0.38; sm.height = 0.76; var skin := StandardMaterial3D.new(); skin.albedo_color = Color("#e5b99b"); sm.material = skin; head.mesh = sm; head.position.y = 2.0; npc.add_child(head)
	var area := Area3D.new(); area.position.y = 1; var cs := CollisionShape3D.new(); var ss := SphereShape3D.new(); ss.radius = 2.4; cs.shape = ss; area.add_child(cs); npc.add_child(area); area.set_meta("kind", "npc"); area.set_meta("label", label); area.set_meta("speech", speech)

func _create_snow() -> void:
	snow = GPUParticles3D.new(); snow.amount = 500; snow.lifetime = 9.0; snow.position = Vector3(0, 10, 0); snow.visibility_aabb = AABB(Vector3(-70, -5, -70), Vector3(140, 30, 140))
	var pm := ParticleProcessMaterial.new(); pm.direction = Vector3(0.1, -1, 0.05); pm.initial_velocity_min = 1.0; pm.initial_velocity_max = 2.8; pm.gravity = Vector3(0, -0.2, 0); pm.scale_min = 0.035; pm.scale_max = 0.09; pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX; pm.emission_box_extents = Vector3(65, 12, 65); snow.process_material = pm
	var mesh := SphereMesh.new(); mesh.radius = 0.045; mesh.height = 0.09; var mat := StandardMaterial3D.new(); mat.albedo_color = Color.WHITE; mesh.material = mat; snow.draw_pass_1 = mesh; add_child(snow); snow.emitting = true

func _create_player() -> void:
	player = CharacterBody3D.new(); player.name = "Gracz"; player.position = Vector3(-13, 1, 13); add_child(player)
	var shape := CollisionShape3D.new(); var capsule := CapsuleShape3D.new(); capsule.radius = 0.45; capsule.height = 1.8; shape.shape = capsule; player.add_child(shape)
	var visual := MeshInstance3D.new(); var cm := CapsuleMesh.new(); cm.radius = 0.45; cm.height = 1.8; var mat := StandardMaterial3D.new(); mat.albedo_color = Color("#496f9a"); cm.material = mat; visual.mesh = cm; visual.position.y = 0.9; player.add_child(visual)
	var head := MeshInstance3D.new(); var sm := SphereMesh.new(); sm.radius = 0.34; sm.height = 0.68; var skin := StandardMaterial3D.new(); skin.albedo_color = Color("#e4b999"); sm.material = skin; head.mesh = sm; head.position.y = 1.95; player.add_child(head)
	camera_pivot = Node3D.new(); camera_pivot.position = Vector3(0, 1.5, 0); player.add_child(camera_pivot)
	camera = Camera3D.new(); camera.position = Vector3(0, 2.5, 7.5); camera.rotation_degrees.x = -12; camera.current = true; camera_pivot.add_child(camera)

func _create_ui() -> void:
	hud = CanvasLayer.new(); add_child(hud)
	var panel := PanelContainer.new(); panel.position = Vector2(18, 18); panel.custom_minimum_size = Vector2(330, 122); hud.add_child(panel)
	var v := VBoxContainer.new(); panel.add_child(v)
	status_label = Label.new(); status_label.add_theme_font_size_override("font_size", 18); v.add_child(status_label)
	message_label = Label.new(); message_label.position = Vector2(18, 620); message_label.custom_minimum_size = Vector2(900, 55); message_label.add_theme_font_size_override("font_size", 18); message_label.add_theme_color_override("font_color", Color("#fff3d4")); hud.add_child(message_label)
	var help := Label.new(); help.text = "WASD – ruch   SHIFT – bieg   E – interakcja   SPACJA – skok   ESC – menu"; help.position = Vector2(18, 690); help.add_theme_font_size_override("font_size", 14); hud.add_child(help)
	_create_touch_controls()

func _show_main_menu() -> void:
	menu_panel = PanelContainer.new(); menu_panel.position = Vector2(390, 105); menu_panel.custom_minimum_size = Vector2(500, 500); hud.add_child(menu_panel)
	var layout := VBoxContainer.new(); layout.add_theme_constant_override("separation", 14); menu_panel.add_child(layout)
	var title := Label.new(); title.text = "WINTER DAYS\nŚWIĄTECZNE MIASTECZKO"; title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; title.add_theme_font_size_override("font_size", 30); layout.add_child(title)
	var subtitle := Label.new(); subtitle.text = "WINTERBERG  •  GRUDZIEŃ"; subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; subtitle.add_theme_font_size_override("font_size", 16); layout.add_child(subtitle)
	var new_game := Button.new(); new_game.text = "NOWA GRA"; new_game.custom_minimum_size.y = 48; new_game.pressed.connect(_start_new_game); layout.add_child(new_game)
	var continue_game := Button.new(); continue_game.text = "KONTYNUUJ"; continue_game.custom_minimum_size.y = 48; continue_game.pressed.connect(_continue_game); layout.add_child(continue_game)
	var stats := Button.new(); stats.text = "STATYSTYKI"; stats.custom_minimum_size.y = 42; stats.pressed.connect(_show_statistics); layout.add_child(stats)
	var settings := Button.new(); settings.text = "USTAWIENIA / STEROWANIE"; settings.custom_minimum_size.y = 42; settings.pressed.connect(_show_settings); layout.add_child(settings)
	var footer := Label.new(); footer.text = "WASD • SHIFT • E • SPACJA • ESC\nNa ekranie dostępne są również przyciski dotykowe."; footer.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; layout.add_child(footer)

func _start_new_game() -> void:
	money = 45; xp = 0; level = 1; inventory = ["Ciepły szalik"]; bought_items.clear(); discovered = ["Domek na obrzeżach"]; achievements.clear(); activity_count = 0; game_minutes = 17 * 60 + 30; day_count = 1; home_decorated = false; time_accumulator = 0.0
	player.position = Vector3(-13, 1, 13)
	game_started = true; menu_panel.queue_free(); Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	show_message("Witaj w Winterberg! Podejdź do mieszkańców i miejsc, a następnie naciśnij E.")
	_save_game(); _update_hud()

func _continue_game() -> void:
	_load_game(); game_started = true; menu_panel.queue_free(); Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	show_message("Witaj ponownie w Winterberg! Miłego dnia."); _update_hud()

func _show_statistics() -> void:
	var dialog := AcceptDialog.new(); dialog.title = "Twoje statystyki"
	dialog.dialog_text = "Poziom: %d\nXP: %d\nPieniądze: %d zł\nKupione przedmioty: %d\nOdkryte miejsca: %d\nOsiągnięcia: %d\nWykonane aktywności: %d" % [level, xp, money, bought_items.size(), discovered.size(), achievements.size(), activity_count]
	hud.add_child(dialog); dialog.popup_centered()

func _show_settings() -> void:
	var dialog := AcceptDialog.new(); dialog.title = "Ustawienia"
	dialog.dialog_text = "Sterowanie komputerowe:\nWASD – ruch, SHIFT – bieg, E – interakcja, SPACJA – skok, mysz – kamera, ESC – menu.\n\nNa ekranie znajdują się przyciski dotykowe do gry na telefonie.\n\nZapis gry: automatycznie co 30 sekund i po ważnych czynnościach."
	hud.add_child(dialog); dialog.popup_centered()

func _create_touch_controls() -> void:
	var positions := {"move_forward": Vector2(105, 525), "move_back": Vector2(105, 635), "move_left": Vector2(48, 580), "move_right": Vector2(162, 580)}
	for action in positions:
		var action_name: String = str(action)
		var b := Button.new(); b.text = {"move_forward":"▲", "move_back":"▼", "move_left":"◀", "move_right":"▶"}[action_name]; b.position = positions[action]; b.size = Vector2(54, 54); b.modulate = Color(1, 1, 1, 0.78); hud.add_child(b)
		b.button_down.connect(func(): Input.action_press(action_name))
		b.button_up.connect(func(): Input.action_release(action_name))
	var run_button := Button.new(); run_button.text = "BIEG"; run_button.position = Vector2(220, 605); run_button.size = Vector2(72, 48); hud.add_child(run_button)
	run_button.button_down.connect(func(): Input.action_press("run")); run_button.button_up.connect(func(): Input.action_release("run"))
	var jump_button := Button.new(); jump_button.text = "SKOK"; jump_button.position = Vector2(1100, 610); jump_button.size = Vector2(78, 48); hud.add_child(jump_button)
	jump_button.button_down.connect(func(): Input.action_press("jump")); jump_button.button_up.connect(func(): Input.action_release("jump"))
	var interact_button := Button.new(); interact_button.text = "E  INTERAKCJA"; interact_button.position = Vector2(1030, 545); interact_button.size = Vector2(150, 52); hud.add_child(interact_button)
	interact_button.pressed.connect(_interact)

func _update_hud() -> void:
	if not is_instance_valid(status_label): return
	var h := int(game_minutes / 60); var m := game_minutes % 60
	status_label.text = "WINTERBERG  •  Dzień %d\nPoziom %d   XP %d/%d\nPortfel: %d zł   |   %02d:%02d\nEkwipunek: %s" % [day_count, level, xp, level * 100, money, h, m, ", ".join(inventory)]

func _update_target() -> void:
	current_target = {}; var best := 999.0
	for node in get_tree().get_nodes_in_group("unused"): pass
	for node in _all_interactables():
		if not is_instance_valid(node): continue
		var d := player.global_position.distance_to(node.global_position)
		if d < 3.2 and d < best:
			best = d; current_target = {"node": node, "kind": node.get_meta("kind", ""), "label": node.get_meta("label", node.name), "speech": node.get_meta("speech", "")}
	if current_target.size() > 0:
		message_label.text = "[E] " + str(current_target.label)
	elif message_label.text.begins_with("[E]"):
		message_label.text = "WASD – spaceruj po Winterberg. Podejdź do miejsc i mieszkańców, aby wejść w interakcję."

func _all_interactables() -> Array:
	var result: Array = []
	for n in find_children("*", "Area3D", true, false):
		if n.has_meta("kind"): result.append(n)
	return result

func _interact() -> void:
	if current_target.is_empty():
		show_message("Rozejrzyj się – podejdź bliżej do mieszkańca lub miejsca, aby wejść w interakcję."); return
	var kind: String = current_target.kind; var label: String = current_target.label
	match kind:
		"npc":
			show_message(str(current_target.speech)); _gain_xp(10); _discover(label)
		"sklep", "kawiarnia": _open_shop(label)
		"jarmark": _open_shop("Sklep z dekoracjami")
		"dom": _home_action()
		"dekoruj": _decorate_tree()
		"balwan": _activity("Ulepiłeś bałwana", 15, 3)
		"sniezki": _activity("Stoczyłeś bitwę na śnieżki", 10, 4)
		"lodowisko": _activity("Pojeździłeś na łyżwach", 12, 5)
		"odpocznij": _activity("Odpocząłeś na ławce", 5, 0)
		"odkryj": _discover(label); _activity("Odkrywasz nowe miejsce", 15, 0)
		_: show_message("To miejsce skrywa jeszcze kilka tajemnic.")
	_save_game(); _update_hud()

func _open_shop(shop: String) -> void:
	var items: Dictionary = shop_items.get(shop, shop_items["Sklep spożywczy"])
	var dialog := AcceptDialog.new(); dialog.title = shop; dialog.dialog_text = "Wybierz produkt, który chcesz kupić.\n"; dialog.dialog_text += "\n".join(items.keys().map(func(k): return "%s – %d zł" % [k, items[k]]))
	for item in items:
		var button := Button.new(); button.text = "Kup: %s (%d zł)" % [item, items[item]]; button.pressed.connect(func(): _buy_item(item, items[item], dialog)); dialog.add_child(button)
	dialog.add_cancel_button("Zamknij"); hud.add_child(dialog); dialog.popup_centered()

func _buy_item(item: String, price: int, dialog: AcceptDialog) -> void:
	if money < price: show_message("Nie masz wystarczająco pieniędzy."); return
	money -= price; inventory.append(item); bought_items.append(item); _gain_xp(8); show_message("Kupiono: %s. (-%d zł)" % [item, price]); dialog.queue_free(); _save_game(); _update_hud()

func _home_action() -> void:
	var dialog := ConfirmationDialog.new(); dialog.title = "Twój domek"; dialog.dialog_text = "Co chcesz zrobić?\nOdpoczynek przywraca dobry nastrój, a dekoracje zmieniają wnętrze." 
	var rest := Button.new(); rest.text = "Odpocznij i prześpij się"; rest.pressed.connect(func(): game_minutes = 7 * 60; day_count += 1; _activity("Dobry sen", 20, 0); dialog.queue_free())
	var decor := Button.new(); decor.text = "Udekoruj dom (15 zł)"; decor.pressed.connect(func():
		if money >= 15 and not home_decorated:
			money -= 15; home_decorated = true; _gain_xp(15); _unlock_achievement("Mój świąteczny dom"); show_message("Udekorowałeś swój domek!")
		elif home_decorated: show_message("Twój domek jest już udekorowany.")
		else: show_message("Potrzebujesz 15 zł na dekoracje.")
		dialog.queue_free(); _save_game(); _update_hud())
	var cook := Button.new(); cook.text = "Przygotuj ciepły posiłek (6 zł)"; cook.pressed.connect(func():
		if money >= 6:
			money -= 6; _activity("Przygotowałeś ciepły posiłek", 12, 0)
		else: show_message("Potrzebujesz 6 zł na składniki.")
		dialog.queue_free(); _save_game(); _update_hud())
	dialog.add_child(rest); dialog.add_child(decor); dialog.add_child(cook); dialog.add_cancel_button("Wróć"); hud.add_child(dialog); dialog.popup_centered()

func _decorate_tree() -> void:
	if inventory.has("Bombki") or inventory.has("Lampki"):
		if inventory.has("Bombki"): inventory.erase("Bombki")
		elif inventory.has("Lampki"): inventory.erase("Lampki")
		_gain_xp(20); _unlock_achievement("Świąteczny nastrój"); show_message("Udekorowałeś choinkę! +20 XP"); _save_game()
	else:
		show_message("Najpierw kup bombki lub lampki w sklepie z dekoracjami.")

func _activity(text_value: String, reward_xp: int, reward_money: int) -> void:
	activity_count += 1; _gain_xp(reward_xp); money += reward_money; show_message("%s. +%d XP%s" % [text_value, reward_xp, " i +%d zł" % reward_money if reward_money > 0 else ""])
	if activity_count >= 5: _unlock_achievement("Pierwsze kroki w Winterberg")
	_save_game(); _update_hud()

func _gain_xp(amount: int) -> void:
	xp += amount
	while xp >= level * 100:
		xp -= level * 100; level += 1; money += 20; show_message("Awans! Masz poziom %d. Bonus: 20 zł." % level)

func _discover(place: String) -> void:
	if not discovered.has(place): discovered.append(place); _gain_xp(15); show_message("Odkryto: %s! +15 XP" % place)

func _unlock_achievement(name_value: String) -> void:
	if not achievements.has(name_value): achievements.append(name_value); show_message("Osiągnięcie: %s" % name_value)

func _update_daylight() -> void:
	var hour := float(game_minutes) / 60.0
	# Zmierzch jako domyślny nastrój; w dzień światło staje się chłodniejsze i mocniejsze.
	var daylight := 0.0
	if hour >= 7.0 and hour <= 17.0:
		daylight = sin((hour - 7.0) / 10.0 * PI)
	var sun := get_node_or_null("Słońce") as DirectionalLight3D
	if sun:
		sun.light_energy = 0.28 + daylight * 0.9
		sun.light_color = Color("ffd0a1").lerp(Color("fff1d8"), daylight)
	if world_environment:
		world_environment.environment.ambient_light_energy = 0.48 + daylight * 0.42
		world_environment.environment.ambient_light_color = Color("8793c1").lerp(Color("c4d7ed"), daylight)
	var lamps_on := hour < 7.0 or hour >= 16.0
	for lamp in night_lights:
		if is_instance_valid(lamp): lamp.visible = lamps_on

func show_message(text_value: String) -> void:
	if is_instance_valid(message_label): message_label.text = text_value

func _toggle_pause() -> void:
	if not game_started:
		return
	game_started = false; _save_game(); Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var dialog := ConfirmationDialog.new(); dialog.title = "WINTER DAYS"; dialog.dialog_text = "Gra wstrzymana. Postęp został zapisany."
	var resume := Button.new(); resume.text = "WRÓĆ DO GRY"; resume.pressed.connect(func(): game_started = true; dialog.queue_free(); Input.mouse_mode = Input.MOUSE_MODE_CAPTURED)
	var menu := Button.new(); menu.text = "MENU GŁÓWNE"; menu.pressed.connect(func(): dialog.queue_free(); _show_main_menu())
	dialog.add_child(resume); dialog.add_child(menu); hud.add_child(dialog); dialog.popup_centered()

func _save_game() -> void:
	if not is_instance_valid(player): return
	var data := {"money": money, "xp": xp, "level": level, "inventory": inventory, "bought_items": bought_items, "discovered": discovered, "achievements": achievements, "activity_count": activity_count, "game_minutes": game_minutes, "day_count": day_count, "home_decorated": home_decorated, "player_position": [player.position.x, player.position.y, player.position.z]}
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file: file.store_string(JSON.stringify(data)); file.close()

func _load_game() -> void:
	if not FileAccess.file_exists(SAVE_PATH): return
	var file := FileAccess.open(SAVE_PATH, FileAccess.READ); if not file: return
	var parsed = JSON.parse_string(file.get_as_text()); file.close()
	if typeof(parsed) != TYPE_DICTIONARY: return
	var d: Dictionary = parsed
	money = int(d.get("money", money)); xp = int(d.get("xp", xp)); level = int(d.get("level", level))
	inventory.assign(d.get("inventory", inventory)); bought_items.assign(d.get("bought_items", [])); discovered.assign(d.get("discovered", discovered)); achievements.assign(d.get("achievements", []))
	activity_count = int(d.get("activity_count", 0)); game_minutes = int(d.get("game_minutes", game_minutes)); day_count = int(d.get("day_count", 1)); home_decorated = bool(d.get("home_decorated", false))
	var p: Array = d.get("player_position", [-13, 1, 13]); player.position = Vector3(float(p[0]), float(p[1]), float(p[2]))

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_APPLICATION_PAUSED:
		_save_game()
