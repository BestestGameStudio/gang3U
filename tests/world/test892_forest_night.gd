extends SceneTree
var failures := 0
func _initialize() -> void:call_deferred("run")
func check(ok: bool, label: String) -> void:
 print("PASS " if ok else "FAIL ",label)
 if not ok:failures += 1
func run() -> void:
 var main: Node=load("res://game/core/main.tscn").instantiate()
 root.add_child(main)
 current_scene=main
 for i in 10:await process_frame
 var loader: AreaLoader=main.area_loader
 var world := loader.current_area
 var clock := DayNightClock.find_clock(self)
 clock.set_process(false)
 clock.time_of_day = 0.5
 var passage: ForestPassage=world.get_node("ForestEntrance/Opening")
 loader._on_forest_passage(passage)
 for i in 5:await process_frame
 var forest := loader.current_area
 check(forest.name==&"ForestPlaceholder","forest entered")
 var night := forest.get_node("PermanentNight") as CanvasModulate
 check(night.get_script()==null,"night tint has no cycle driver")
 check(night.visible,"forest night tint visible")
 var floor: Node2D=forest.get_node("Floor")
 var mat := floor.material as ShaderMaterial
 check(mat.shader.resource_path=="res://game/world/terrain/ground_paint.gdshader","exact overworld ground shader reused")
 check(mat.get_shader_parameter("types").get_image().get_pixel(0,0).r==0.0,"grass-only lattice")
 var player := loader.player
 player.global_position = Vector2(730, 0)
 Input.action_press(&"move_right")
 for i in 24:await physics_frame
 Input.action_release(&"move_right")
 check(player.global_position.x > 800.0, "player can walk through the old perimeter")
 player.global_position = Vector2(20000, -16000)
 var camera := main.get_node("FollowCamera") as Camera2D
 camera.global_position = player.global_position
 camera.force_update_scroll()
 for i in 3:await process_frame
 var view := floor.get_global_transform_with_canvas().affine_inverse() * root.get_visible_rect()
 check(view.get_center().distance_to(player.global_position) < 1.0, "camera reached the distant field")
 check(floor._paint_rect.encloses(view), "painted grass covers the view beyond the old grass rectangle")
 for time in [0.0,0.18,0.29,0.5,0.72,0.9]:
  clock.time_of_day=time
  await process_frame
  check(night.color.is_equal_approx(DayNightClock._sample_tint(0.0)),"forest stays midnight at clock "+str(time))
 check(is_equal_approx(clock.time_of_day,0.9),"scene did not rewrite shared clock")
 clock.advance(60.0)
 check(is_zero_approx(clock.time_of_day),"shared clock can still advance in forest")
 await check_raptor_fight(forest, player)
 var exit: ForestPassage=forest.get_node("Return")
 loader._on_forest_passage(exit)
 for i in 5:await process_frame
 check(loader.current_area==world,"same overworld resumed")
 check(not is_instance_valid(forest),"forest and local night tint freed on return")
 check(world.get_node("DayNightTint").color.is_equal_approx(clock.tint_color()),"overworld follows shared clock after return")
 main.queue_free()
 for i in 5:await process_frame
 quit(failures)

func check_raptor_fight(forest: Node, player: Player) -> void:
 var darkness := forest.get_node("RaptorEncounter/Darkness") as Node2D
 check(not darkness.visible, "gradient is hidden while exploring")
 Input.action_press(&"move_right")
 for i in 180:
  if darkness.visible:break
  await physics_frame
 Input.action_release(&"move_right")
 await process_frame
 check(darkness.is_visible_in_tree(), "walking starts the fight and shows the gradient")

 var boss: Enemy
 var pack_count := 0
 for child in forest.get_children():
  if child.scene_file_path == "res://game/enemies/bosses/raptor_boss.tscn":
   boss = child as Enemy
  elif child.scene_file_path == "res://game/enemies/enemy_raptor.tscn":
   pack_count += 1
 check(pack_count == 4, "four small raptors spawn with the boss")
 check(boss != null, "forest raptor boss spawned")
 if boss == null:return

 var mat := darkness.material as ShaderMaterial
 Input.action_press(&"move_right")
 for i in 12:await physics_frame
 Input.action_release(&"move_right")
 await process_frame
 check(mat.get_shader_parameter("vision_origin").is_equal_approx(darkness.to_local(player.global_position)), "gradient follows the player")
 boss.global_position = player.global_position + Vector2(350.0, 0.0)
 boss.set_physics_process(false)
 var caster := player.get_node("SpellCaster") as SpellCaster
 var spell := load("res://data/spells/seismic_sense.tres") as Spell
 var pulse := SeismicSense.spawn(caster, spell)
 pulse._process(spell.seismic_expand_seconds)
 for i in 2:await process_frame
 check(boss.seismic_revealed(), "Seismic Sense detects the boss beyond the sight radius")
 var outline_visible := false
 var body_behind_darkness := false
 for child in boss.get_children():
  if child is SeismicRevealSprite and child.is_visible_in_tree() and child.z_index > darkness.z_index and child.material.get_shader_parameter("outline_only") == true:
   outline_visible = true
   var body := child.get_child(0, true) as Node2D
   body_behind_darkness = body.is_visible_in_tree() and not body.z_as_relative and body.z_index < darkness.z_index
 check(outline_visible, "only the white outline draws above the active gradient")
 check(body_behind_darkness, "the revealed sprite body stays behind the gradient")
 boss.apply_damage(boss.hp)
 check(not darkness.visible, "defeating the boss removes the gradient")
