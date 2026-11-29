extends SceneTree
## Scratch-only input-driven bot for the first-person Forest Raptor fight.
## It plays only through input events (keys, mouse buttons, relative mouse motion),
## exactly like a player. It reads the arena only for what the screen shows:
## raptor positions, the orange/cyan charge rings, the roar and the bite/tail poses.
## Env: GANG3U_OUT (log dir), GANG3U_MAX_S (give-up time, default 240).

const SENS := 0.0023
const CONTACT := {true: 56.0 / 80.0, false: 35.0 / 80.0}

var OUT: String = OS.get_environment("GANG3U_OUT") if OS.get_environment("GANG3U_OUT") != "" else "/tmp/gang3u"
var MAX_S: float = float(OS.get_environment("GANG3U_MAX_S")) if OS.get_environment("GANG3U_MAX_S") != "" else 240.0
var log_file: FileAccess
var t := 0.0
var phase := "boot"
var phase_t := 0.0
var arena: Node3D
var last_pos := {}
var vel := {}
var buttons := {}
var keys := {}
var last_hp := 100
var last_boss_hp := -1
var end_t := -1.0
var strafe_sign := 1.0
var strafe_flip_t := 0.0
var last_state := {}
var dashed_beat := -1.0
var counters := 0
var hits_taken := []
# tunables (env GANG3U_PARAMS='{"key":value}')
var P := {"counter_boss_with_pack": 1, "wall": 12.0, "dash_dist": 1.9, "flee_side": 0.25, "beat_dash_from": 0.03}

func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	log_file = FileAccess.open(OUT.path_join("bot.log"), FileAccess.WRITE)
	randomize()
	var pj = JSON.parse_string(OS.get_environment("GANG3U_PARAMS")) if OS.get_environment("GANG3U_PARAMS") != "" else null
	if pj is Dictionary:
		P.merge(pj, true)
	var menu: Node = load("res://game/first_person/launch_menu.tscn").instantiate()
	root.add_child(menu)
	current_scene = menu

func _log(msg: String) -> void:
	var line := "[%7.2f] %s" % [t, msg]
	print(line)
	log_file.store_line(line)
	log_file.flush()

# ---------- raw input helpers (what a player's hands do) ----------
func _key(code: Key, pressed: bool) -> void:
	if keys.get(code, false) == pressed:
		return
	keys[code] = pressed
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.pressed = pressed
	Input.parse_input_event(e)

func _tap_key(code: Key) -> void:
	_key(code, true)
	_key(code, false)

func _button(index: MouseButton, pressed: bool) -> void:
	if buttons.get(index, false) == pressed:
		return
	buttons[index] = pressed
	var e := InputEventMouseButton.new()
	e.button_index = index
	e.pressed = pressed
	e.position = Vector2(root.size) / 2.0
	e.global_position = e.position
	Input.parse_input_event(e)

func _mouse_move(rel: Vector2) -> void:
	if rel.length_squared() < 0.0001:
		return
	var e := InputEventMouseMotion.new()
	e.relative = rel
	e.screen_relative = rel
	e.position = Vector2(root.size) / 2.0
	Input.parse_input_event(e)

func _release_all() -> void:
	for k in keys.keys():
		_key(k, false)
	for b in buttons.keys():
		_button(b, false)

# ---------- main loop ----------
func _physics_process(delta: float) -> bool:
	t += delta
	phase_t += delta
	match phase:
		"boot":
			if phase_t > 0.5:
				_tap_key(KEY_DOWN)   # focus moves Sunbound -> Forest Raptor
				_set_phase("menu")
		"menu":
			if phase_t > 0.3:
				_tap_key(KEY_ENTER)
				_set_phase("loading")
		"loading":
			if current_scene != null and current_scene.name == "ForestArena" and phase_t > 0.6:
				arena = current_scene
				_button(MOUSE_BUTTON_LEFT, true)   # click to capture the mouse
				_button(MOUSE_BUTTON_LEFT, false)
				_set_phase("approach")
		"approach":
			_key(KEY_W, true)
			if not arena.get("_raptors").is_empty():
				_key(KEY_W, false)
				_log("fight started")
				_set_phase("fight")
		"fight":
			_fight(delta)
		"end":
			_release_all()
			if phase_t > 3.0:
				_finish()
	if t > MAX_S and phase != "end":
		_log("TIMEOUT")
		_set_phase("end")
	return false

func _set_phase(p: String) -> void:
	phase = p
	phase_t = 0.0

func _finish() -> void:
	var res := {"result": str(arena.get("_run")) if arena else "?", "hp": last_hp, "boss_hp": last_boss_hp, "t": t, "counters": counters, "hits": hits_taken}
	var f := FileAccess.open(OUT.path_join("result.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(res))
	f.close()
	_log("RESULT " + JSON.stringify(res))
	quit()

# ---------- perception (on-screen information only) ----------
func _alive() -> Array:
	var out := []
	for r in arena.get("_raptors"):
		if is_instance_valid(r) and int(r.state) != 4:
			out.append(r)
	return out

func _eye() -> Vector3:
	return (arena.get_node("Player/Camera") as Camera3D).global_position

func _flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z)

func _charging(r) -> bool:
	# orange ring (charge wind-up) or cyan ring (counter window): visible on screen
	return bool(r.counter_open) or bool(r.counter_approaching)

func _update_velocities(delta: float) -> void:
	for r in _alive():
		var id: int = r.get_instance_id()
		var p: Vector3 = r.position
		if last_pos.has(id):
			var v: Vector3 = (p - last_pos[id]) / delta
			vel[id] = vel.get(id, v).lerp(v, 0.5)
		last_pos[id] = p

# ---------- aiming ----------
func _aim_at(point: Vector3) -> float:
	var player: Node3D = arena.get_node("Player")
	var eye := _eye()
	var d := point - eye
	var want_yaw := atan2(-d.x, -d.z)
	var want_pitch := atan2(d.y, Vector2(d.x, d.z).length())
	var dyaw := wrapf(player.rotation.y - want_yaw, -PI, PI)
	var dpitch: float = arena.get("_pitch") - want_pitch
	_mouse_move(Vector2(dyaw, dpitch) / SENS)
	return absf(dyaw) + absf(dpitch)

func _lead(r, speed: float) -> Vector3:
	# intercept point for a projectile of `speed` m/s against the raptor's current velocity
	var c: Vector3 = r.hit_center
	var v: Vector3 = vel.get(r.get_instance_id(), Vector3.ZERO)
	var eye := _eye()
	var tt := 0.0
	for i in 6:
		tt = eye.distance_to(c + v * tt) / speed
	return c + v * minf(tt, 0.8)

# ---------- fight policy ----------
func _fight(delta: float) -> void:
	var run := int(arena.get("_run"))
	_track_events()
	if run >= 2:
		_log("RUN OVER: " + ("WON" if run == 2 else "LOST"))
		end_t = t
		_set_phase("end")
		return
	_update_velocities(delta)
	var player: Node3D = arena.get_node("Player")
	var me := _flat(player.position)
	var alive := _alive()
	if alive.is_empty():
		return
	var boss = arena.get("_boss")
	var boss_close_combat: bool = is_instance_valid(boss) and int(boss.state) in [2, 3]

	# --- pick target + spell ---
	var target = null
	var aim_point := Vector3.ZERO
	var fire := []          # spells to fire this frame: 0 LMB fireball, 1 RMB mana, 2 Q water
	var threat = null       # raptor whose bite we must avoid
	var soonest := 99.0
	var pack_alive := alive.size() - (1 if alive.has(boss) else 0)
	for r in alive:
		if r == boss and pack_alive > 0 and not P.counter_boss_with_pack:
			continue
		if _charging(r):
			var dist: float = _flat(r.position).distance_to(me)
			var eta: float = dist / (r._behavior.charge_speed / 80.0)
			if eta < soonest:
				soonest = eta
				threat = r
	var cds: PackedFloat32Array = arena.get("_cooldowns")
	if threat != null:
		target = threat
		aim_point = threat.hit_center   # charging straight at us: aim at it, no lead
		for s in [1, 2, 0]:
			if cds[s] <= 0.0:
				fire = [s]
				break
	elif boss_close_combat:
		target = boss
		aim_point = _lead(boss, 520.0 / 80.0)
		fire = [0]                          # fireball is too slow to be sidestepped
	else:
		# kill the pack first (nearest), then the boss; fireball with lead
		var best = null
		for r in alive:
			if r == boss and alive.size() > 1:
				continue
			if best == null or _flat(r.position).distance_to(me) < _flat(best.position).distance_to(me):
				best = r
		target = best
		aim_point = _lead(best, 520.0 / 80.0)
		fire = [0]
	var aim_err := _aim_at(aim_point)

	# fire (aim snaps within one frame of mouse motion; fire from the next frame)
	var want_lmb := 0 in fire and aim_err < 0.05
	var want_rmb := 1 in fire and aim_err < 0.08
	_button(MOUSE_BUTTON_LEFT, want_lmb)
	_button(MOUSE_BUTTON_RIGHT, want_rmb)
	if 2 in fire and aim_err < 0.08:
		_tap_key(KEY_Q)

	# --- movement ---
	var move_world := Vector3.ZERO
	var danger = threat if threat != null else (boss if boss_close_combat else target)
	var away: Vector3 = (me - _flat(danger.position)).normalized()
	if away.is_zero_approx():
		away = Vector3.RIGHT
	var side: Vector3 = Vector3.UP.cross(away) * strafe_sign
	if boss_close_combat and threat == null:
		move_world = away + side * P.flee_side   # back-pedal straight away from the brawling boss
	else:
		move_world = side
	if t > strafe_flip_t:
		strafe_flip_t = t + randf_range(1.5, 3.0)
		strafe_sign *= -1.0
	# stay off the wall
	var r_me := me.length()
	if r_me > P.wall:
		var inward: Vector3 = -me.normalized()
		if move_world.dot(inward) < 0.0:   # slide along the wall instead of into it
			move_world = (move_world - inward * move_world.dot(inward)).normalized() + inward * 0.3
	move_world = move_world.normalized()
	var local := player.basis.inverse() * move_world   # world dir -> WASD relative to facing
	_key(KEY_D, local.x > 0.3)
	_key(KEY_A, local.x < -0.3)
	_key(KEY_S, local.z > 0.3)
	_key(KEY_W, local.z < -0.3)

	# --- dash ---
	# i-frames last only DASH_TIME (0.09s), cooldown 0.6s: spend dashes where a bite is certain.
	var dash := false
	var brawling: bool = is_instance_valid(boss) and int(boss.state) == 3
	if not brawling:
		for r in alive:
			if _charging(r) and not r.get("_bitten") and _flat(r.position).distance_to(me) < P.dash_dist:
				dash = true
	else:
		# brawl beat: bite/tail pose starts, impact lands 0.12s later -> dash inside that window
		if boss.get("_brawl_hit_pending"):
			var since: float = 0.55 - float(boss.get("_brawl_beat_left"))
			if since >= P.beat_dash_from and since <= 0.11 and dashed_beat != boss.get("_brawl_attacks"):
				dash = true
	if dash and float(arena.get("_dash_cooldown_left")) <= 0.0 and float(arena.get("_roar_left")) <= 0.0:
		_tap_key(KEY_SHIFT)
		if brawling:
			dashed_beat = boss.get("_brawl_attacks")
		_log("dash" + (" (beat)" if brawling else ""))

var _dbg_pending := false
var _dbg_state := -1
func _track_events() -> void:
	var b = arena.get("_boss")
	if is_instance_valid(b):
		var me := _flat(arena.get_node("Player").position)
		var d: float = _flat(b.position).distance_to(me)
		if int(b.state) != _dbg_state:
			_dbg_state = int(b.state)
			_log("boss state -> %d dist=%.2f me=%s" % [_dbg_state, d, str(me)])
		var pend: bool = b.get("_brawl_hit_pending")
		if pend != _dbg_pending:
			_dbg_pending = pend
			_log("  beat %s attacks=%d dist=%.2f dash_left=%.3f dash_cd=%.2f me_r=%.1f" % ["START" if pend else "IMPACT", b.get("_brawl_attacks"), d, arena.get("_dash_left"), arena.get("_dash_cooldown_left"), me.length()])
	var hp: int = arena.get("_player_health")
	if hp < last_hp:
		var who := ""
		for r in arena.get("_raptors"):
			if is_instance_valid(r) and _flat(r.position).distance_to(_flat(arena.get_node("Player").position)) < 1.3:
				who += "%s(st%d) " % [r.name, r.state]
		hits_taken.append([snappedf(t, 0.01), last_hp - hp, who])
		_log("HIT -%d hp=%d by %s" % [last_hp - hp, hp, who])
	last_hp = hp
	var boss = arena.get("_boss")
	if is_instance_valid(boss):
		if boss.health != last_boss_hp and (int(t * 4) != int((t - 0.0167) * 4) or boss.health == 0):
			last_boss_hp = boss.health
	if float(arena.get("_counter_left")) > 0.64:
		counters += 1
		_log("COUNTER")
	if int(t * 2) != int((t - 0.0167) * 2):
		var pack := 0
		for r in _alive():
			if r != boss:
				pack += 1
		_log("hp=%d boss=%d pack_alive=%d boss_state=%s" % [hp, boss.health if is_instance_valid(boss) else -1, pack, str(boss.state) if is_instance_valid(boss) else "-"])
