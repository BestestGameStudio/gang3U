extends SceneTree
## Scratch-only input-driven bot for the first-person Sunbound Sanctum fight (statue ring -> Sand General).
## It plays only through input events (keys, mouse buttons, relative mouse motion), exactly like a player.
## It reads the arena only for what the screen shows: statue/general positions and poses, the red spear-lane
## warnings, flying spears, the purple transfer line and star, the attack telegraphs, the shield and the
## bombardment circle. No state edits, no buffs.
## Env: GANG3U_OUT (log dir), GANG3U_MAX_S (give-up time, default 300), GANG3U_PARAMS (JSON tunables).

const SENS := 0.0023
const SPEAR_SPEED := 29.0
const FIRE_SPEED := 520.0 / 40.0
const MANA_SPEED := 650.0 / 40.0
const WATER_SPEED := 750.0 / 40.0
const ATTACK_NAMES := ["fan", "triple_dash", "sweep", "slam", "bash", "great_spear", "shield_plant"]
const WINDUP := [0.8, 0.7, 0.95, 1.0, 0.75, 0.85, 0.75]

var OUT: String = OS.get_environment("GANG3U_OUT") if OS.get_environment("GANG3U_OUT") != "" else "/tmp/gang3u"
var MAX_S: float = float(OS.get_environment("GANG3U_MAX_S")) if OS.get_environment("GANG3U_MAX_S") != "" else 300.0
var log_file: FileAccess
var t := 0.0
var phase := "boot"
var phase_t := 0.0
var arena: Node3D
var enc: Node3D
var buttons := {}
var keys := {}
var last_hp := 100
var last_boss_hp := -1
var hits_taken := []
var strafe_sign := 1.0
var strafe_flip_t := 0.0
var goal := Vector3.ZERO
var boss_last := Vector3.ZERO
var boss_vel := Vector3.ZERO
var last_attack := -1
var last_attack_time := 0.0
var attack_counter := 0
var dashed_for := ""
var p2_start := -1.0
var star_aim_frames := 0
var dashes := 0
# tunables (env GANG3U_PARAMS='{"key":value}')
var P := {
	"p1_radius": 4.0,      # stay this close to the centre in phase 1 (statues "see" you from r > 4.8)
	"p1_home": 2.5,        # preferred radius toward the host (Fire Ball reach)
	"lane_w": 0.85,        # half width of a spear lane to avoid (real hit band ~0.52)
	"star_w": 1.1,         # half width of the star path to avoid (real 0.73)
	"p2_dist": 8.5,        # orbit distance from the general
	"zone_margin": 1.0,    # stay this far inside the bombardment circle
	"fan_gap_deg": 5.0,    # stand between two fan spears (10 deg apart)
	"spear_dash_lo": 0.6,  # dash when a spear is this many metres (lo..hi) before its hit point on us
	"spear_dash_hi": 1.6,
	"dash_lead": 0.04,     # dash this long before a single-frame hit (slam / sweep)
	"shoot_star": 1,
}

func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	log_file = FileAccess.open(OUT.path_join("bot.log"), FileAccess.WRITE)
	randomize()
	var pj = JSON.parse_string(OS.get_environment("GANG3U_PARAMS")) if OS.get_environment("GANG3U_PARAMS") != "" else null
	if pj is Dictionary:
		P.merge(pj, true)
	_log("params " + JSON.stringify(P))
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
			if phase_t > 0.8:
				_tap_key(KEY_ENTER)   # focus starts on the Sunbound button
				_set_phase("loading")
		"loading":
			if current_scene != null and current_scene.name == "SunboundSanctum" and phase_t > 0.6:
				arena = current_scene
				enc = arena.get_node("Encounter")
				_button(MOUSE_BUTTON_LEFT, true)   # click to capture the mouse
				_button(MOUSE_BUTTON_LEFT, false)
				_set_phase("approach")
		"approach":
			_key(KEY_W, true)
			if int(arena.get("_run")) == 1:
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
	var res := {"result": str(arena.get("_run")) if arena else "?", "hp": last_hp, "boss_hp": last_boss_hp, "t": t,
		"p2_t": (t - p2_start) if p2_start >= 0.0 else -1.0, "phase": int(enc.phase) if enc else -1,
		"dashes": dashes, "star_aim_frames": star_aim_frames, "hits": hits_taken}
	var f := FileAccess.open(OUT.path_join("result.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(res))
	f.close()
	_log("RESULT " + JSON.stringify(res))
	quit()

# ---------- perception helpers ----------
func _player() -> Node3D:
	return arena.get_node("Player")

func _eye() -> Vector3:
	return (arena.get_node("Player/Camera") as Camera3D).global_position

func _flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z)

func _seg_dist(p: Vector3, a: Vector3, b: Vector3) -> float:
	return _flat(p).distance_to(_flat(Geometry3D.get_closest_point_to_segment(_flat(p), _flat(a), _flat(b))))

func _aim_at(point: Vector3) -> float:
	var eye := _eye()
	var d := point - eye
	var want_yaw := atan2(-d.x, -d.z)
	var want_pitch := atan2(d.y, Vector2(d.x, d.z).length())
	var dyaw := wrapf(_player().rotation.y - want_yaw, -PI, PI)
	var dpitch: float = arena.get("_pitch") - want_pitch
	_mouse_move(Vector2(dyaw, dpitch) / SENS)
	return absf(dyaw) + absf(dpitch)

func _intercept(pos: Vector3, vel: Vector3, speed: float) -> Vector3:
	var eye := _eye()
	var tt := 0.0
	for i in 8:
		tt = eye.distance_to(pos + vel * tt) / speed
	return pos + vel * minf(tt, 1.5)

func _live_water() -> bool:
	for s in arena.get("_shots"):
		if s.spell.recast_redirect and not s.redirected:
			return true
	return false

func _fire(aim_err: float, dist: float, allow := true) -> void:
	var ok := allow and aim_err < 0.04
	_button(MOUSE_BUTTON_LEFT, ok and dist < 10.6)
	_button(MOUSE_BUTTON_RIGHT, ok and dist < 15.5)
	var cds: PackedFloat32Array = arena.get("_cooldowns")
	if ok and cds[2] <= 0.0:
		var live := _live_water()
		_tap_key(KEY_Q)          # redirects a live Water Shot toward the aim (harmless)...
		if live:
			_tap_key(KEY_Q)      # ...so the second tap casts a fresh one

func _walk(move_world: Vector3) -> void:
	var local := Vector3.ZERO
	if move_world.length() > 0.01:
		local = _player().basis.inverse() * move_world.normalized()
	_key(KEY_D, local.x > 0.38)
	_key(KEY_A, local.x < -0.38)
	_key(KEY_S, local.z > 0.38)
	_key(KEY_W, local.z < -0.38)

func _dash(why: String) -> bool:
	if float(arena.get("_dash_cooldown_left")) > 0.0 or float(arena.get("_dash_left")) > 0.0:
		return false
	_tap_key(KEY_SHIFT)
	dashes += 1
	_log("dash (%s)" % why)
	return true

## Flying spears visible on screen: dash when one is about to reach us.
func _spear_dash() -> void:
	var me := _player().position + Vector3.UP * 1.08
	for s in enc.spears:
		if s.hit_player:
			continue
		var pos: Vector3 = s.model.position
		var dir: Vector3 = s.direction
		var off: Vector3 = me - pos
		var front := off.dot(dir)
		var gap: float = pow(0.56 + s.radius + 0.06, 2) - (off - dir * front).length_squared()
		if gap < 0.0 or front <= 0.0 or front > s.distance + 0.5:
			continue
		var entry := front - sqrt(gap)
		if entry >= P.spear_dash_lo and entry <= P.spear_dash_hi:
			if _dash("spear %.2fm" % entry):
				return

# ---------- fight policy ----------
func _fight(delta: float) -> void:
	var run := int(arena.get("_run"))
	_track_events()
	if run >= 2:
		_log("RUN OVER: " + ("WON" if run == 2 else "LOST"))
		_set_phase("end")
		return
	if int(enc.phase) == 1:
		_phase_ring(delta)
	elif int(enc.phase) == 2:
		if p2_start < 0.0:
			p2_start = t
			_log("PHASE 2 boss=%d" % enc.health)
		_phase_general(delta)
	else:
		_release_all()

# ----- phase 1: stand near the centre (statues only target you near the ring), dodge the lanes, shoot the host -----
func _lane_hazards() -> Array:
	# [start, end, hit_time_fn origin speed, fires_in, width]
	var out := []
	var clock: float = enc.get("_clock")
	for lane in enc.get("_lanes"):
		if clock < lane.warning_from or lane.shooter.broken:
			continue   # warning not drawn yet
		out.append([lane.start, lane.target, lane.fires_at - clock, SPEAR_SPEED, P.lane_w])
	for s in enc.spears:
		if s.hit_player:
			continue
		var pos: Vector3 = s.model.position
		out.append([pos, pos + s.direction * s.distance, 0.0, SPEAR_SPEED, P.lane_w])
	var star = enc.get("_star")
	if star != null and not enc.get("_star_returned"):
		var tgt = enc.get("_star_target")
		out.append([star.position, tgt.ring_position, 0.0, 9.5, P.star_w])
	var tw = enc.get("_transfer_warning")
	var tt = enc.get("_transfer_target")
	if tw != null and tt != null and enc.possessed != null:
		out.append([enc.possessed.position, tt.position, float(enc.get("_transfer_at")) - clock, 9.5, P.star_w])
	return out

func _danger_at(p: Vector3, time: float, hz: Array, path: bool) -> float:
	var cost := 0.0
	for h in hz:
		var a: Vector3 = h[0]
		var b: Vector3 = h[1]
		var d := _seg_dist(p, a, b)
		if d >= h[4]:
			continue
		var along := _flat(a).distance_to(_flat(Geometry3D.get_closest_point_to_segment(_flat(p), _flat(a), _flat(b))))
		var hit_t: float = h[2] + along / h[3]
		if path:
			if absf(hit_t - time) < 0.25:
				cost += 10.0
		elif hit_t > time - 0.2 and hit_t < 3.0:
			cost += 10.0 / (1.0 + maxf(0.0, hit_t - time)) + (h[4] - d)
	return cost

func _phase_ring(_delta: float) -> void:
	var me := _flat(_player().position)
	var host = enc.possessed
	var star = enc.get("_star")
	# --- aim ---
	var aim_point := Vector3.ZERO
	var dist := 99.0
	var allow := true
	var star_live: bool = star != null and not enc.get("_star_returned")
	if star_live and P.shoot_star:
		var tgt: Vector3 = enc.get("_star_target").ring_position + Vector3(0, 1.45, 0)
		var vel: Vector3 = star.position.direction_to(tgt) * 9.5
		aim_point = _intercept(star.position, vel, MANA_SPEED)
		dist = _eye().distance_to(aim_point)
	elif host != null:
		aim_point = host.hit_center
		dist = _eye().distance_to(aim_point) - 0.9
	elif star != null:
		var origin = enc.get("_star_origin")
		aim_point = origin.hit_center
		dist = _eye().distance_to(aim_point) - 0.9
		allow = false
	else:
		allow = false
	if aim_point != Vector3.ZERO:
		var err := _aim_at(aim_point)
		_fire(err, dist, allow)
		if star_live and err < 0.04:
			star_aim_frames += 1
	# --- move: pick the safest nearby spot ---
	var hz := _lane_hazards()
	var home := Vector3.ZERO
	if host != null:
		home = _flat(host.position).normalized() * P.p1_home
	var best := me
	var best_cost := INF
	var cands: Array[Vector3] = [me, goal]
	for ring in [0.5, 1.0, 1.6, 2.3, 3.0]:
		for k in 16:
			cands.append(me + Vector3.FORWARD.rotated(Vector3.UP, TAU * k / 16.0) * ring)
	for c in cands:
		if c.length() > P.p1_radius:
			c = c.normalized() * P.p1_radius
		var travel := me.distance_to(c) / 4.0
		var cost := _danger_at(c, travel, hz, false)
		for k in range(1, 4):
			var p := me.lerp(c, k / 4.0)
			cost += _danger_at(p, travel * k / 4.0, hz, true)
		cost += 0.15 * c.distance_to(home) + 0.25 * me.distance_to(c) + 0.3 * c.distance_to(goal)
		if cost < best_cost:
			best_cost = cost
			best = c
	goal = best
	if me.distance_to(goal) > 0.12:
		_walk(goal - me)
	else:
		_walk(Vector3.ZERO)
	_spear_dash()

# ----- phase 2: orbit the general at range, per-move dodges -----
func _phase_general(delta: float) -> void:
	var player := _player()
	var me := _flat(player.position)
	var boss = enc.possessed
	var g := _flat(boss.position)
	var v: Vector3 = (g - boss_last) / delta
	boss_vel = boss_vel.lerp(v, 0.4)
	boss_last = g
	var idx: int = enc.attack_index
	var at: float = enc.attack_time
	if idx != last_attack or at < last_attack_time - 0.3:
		attack_counter += 1
		dashed_for = ""
		_log("move %s (boss=%d d=%.1f safe=%.1f)" % [ATTACK_NAMES[idx], enc.health, me.distance_to(g), enc.get("_safe_radius")])
	last_attack = idx
	last_attack_time = at
	var windup: float = WINDUP[idx]
	var active: bool = at >= 0.0
	var locked: bool = enc.attack_locked and active
	var origin: Vector3 = _flat(enc.get("_attack_origin"))
	var adir: Vector3 = enc.attack_direction
	var aim: Vector3 = _flat(enc.attack_aim)
	var safe_r: float = enc.get("_safe_radius")
	var d := me.distance_to(g)

	# --- aim + fire ---
	var hc: Vector3 = boss.position + Vector3.UP * 1.42
	var airborne: bool = boss.position.y > 2.5
	var target := _intercept(hc, boss_vel, FIRE_SPEED)
	var err := _aim_at(target)
	var blocked := false
	var shield = enc.get("_shield")
	if shield != null:
		var local: Vector3 = shield.to_local(_eye())
		var dir: Vector3 = shield.global_basis.inverse() * _eye().direction_to(hc)
		var box := AABB(Vector3(-1.2, 0.0, -0.4), Vector3(2.4, 1.95, 0.8))
		blocked = box.intersects_ray(local, dir) != null and _eye().distance_to(shield.global_position) < _eye().distance_to(hc)
	_fire(err, _eye().distance_to(hc) - 0.9, not airborne and not blocked)

	# --- base movement: orbit at P.p2_dist inside the safe circle ---
	var away := (me - g).normalized() if d > 0.01 else Vector3.BACK
	var tangent := Vector3.UP.cross(away) * strafe_sign
	var want: float = P.p2_dist
	var move := tangent + away * clampf((want - d) * 0.6, -1.0, 1.0)
	if blocked:
		move = tangent * 1.5 + away * clampf((want - d) * 0.3, -0.5, 0.5)
	# never flip the strafe while an aimed move is locking
	var can_flip := not active or idx == 6
	var limit: float = safe_r - P.zone_margin
	var nxt := me + move.normalized() * 1.2
	if nxt.length() > limit and can_flip and t > strafe_flip_t:
		# heading out of the circle: try the other way round
		var other := -tangent + away * clampf((want - d) * 0.6, -1.0, 1.0)
		if (me + other.normalized() * 1.2).length() < nxt.length():
			strafe_sign *= -1.0
			strafe_flip_t = t + 1.0
			move = other
	if me.length() > limit - 0.3:
		var inward := -me.normalized()
		if move.dot(inward) < 0.0:
			move = move - inward * move.dot(inward)
		move += inward * clampf((me.length() - (limit - 0.8)), 0.0, 1.5)

	# --- per-move dodges ---
	match idx:
		0:  # Spear Fan: after the lock, stand 5 deg off the locked ray (between two spears)
			if locked:
				var rel := (me - origin)
				var ang := atan2(adir.cross(rel.normalized()).y, adir.dot(rel.normalized()))
				var side := signf(ang) if absf(ang) > 0.001 else strafe_sign
				var gap := deg_to_rad(P.fan_gap_deg)
				# nearest gap centre: 5, 15, 25 ... deg
				var k := floorf(absf(ang) / deg_to_rad(10.0))
				var gap_ang := side * (k * deg_to_rad(10.0) + gap)
				var spot := origin + adir.rotated(Vector3.UP, -gap_ang) * maxf(rel.length(), 6.0)
				if absf(ang) < deg_to_rad(80.0):
					var check := origin + adir.rotated(Vector3.UP, gap_ang) * rel.length()
					if check.distance_to(me) < spot.distance_to(me):
						spot = check
					move = spot - me if me.distance_to(spot) > 0.07 else Vector3.ZERO
		2:  # Charged Sweep: cone reach 6.1 m, single-frame hit at windup + 0.12
			var off := me - origin
			if off.length() < 6.6:
				move = away * 1.0 + tangent * 0.4
				if locked and off.length() < 6.5 and adir.dot(off.normalized()) > 0.25:
					_timed_dash(at, windup + 0.12, "sweep")
		3:  # Skybreak Slam: lands where we stood at the lock, single-frame hit r 3.6 at windup + 0.4
			if locked:
				var from := me - aim
				var run_dir := from.normalized() if from.length() > 0.3 else tangent
				move = run_dir
				if me.distance_to(aim) < 4.2:
					_timed_dash(at, windup + 0.4, "slam")
			else:
				move = tangent   # keep a steady sideways run so the lock point is behind us
		1, 4:  # Triple Dash / Shield Bash: lunges along the locked line, keep far and sideways
			if d < 6.5:
				move = away + tangent * 0.7
		5:  # Great Spear: sideways
			move = tangent
	if me.length() > limit - 0.1:
		var inward := -me.normalized()
		if move.dot(inward) < 0.0:
			move = move - inward * move.dot(inward) * 1.2
	_walk(move)
	_spear_dash()

func _timed_dash(at: float, hit_at: float, why: String) -> void:
	if dashed_for == why + str(attack_counter):
		return
	var rate := 1.0 + int(enc.get("_broken_count")) * 0.06
	var until := (hit_at - at) / rate
	if until <= P.dash_lead and until > -0.02:
		if _dash(why):
			dashed_for = why + str(attack_counter)

func _track_events() -> void:
	var hp: int = arena.get("_player_health")
	if hp < last_hp:
		var src := "?"
		if int(enc.phase) == 1:
			src = "star" if enc.get("_star_touched") and enc.get("_star") != null else "lane"
		elif int(enc.phase) == 2:
			src = "bombard" if enc.get("_outside_safe_zone") else ATTACK_NAMES[enc.attack_index]
		hits_taken.append([snappedf(t, 0.01), last_hp - hp, src])
		_log("HIT -%d hp=%d by %s" % [last_hp - hp, hp, src])
	last_hp = hp
	if enc.health != last_boss_hp and (int(t * 4) != int((t - 0.0167) * 4) or enc.health == 0):
		last_boss_hp = enc.health
	if int(t) != int(t - 0.0167):
		var host = enc.possessed
		_log("hp=%d boss=%d phase=%d host=%s me=%s" % [hp, enc.health, enc.phase, host.name if host else "-", str(_flat(_player().position).snapped(Vector3.ONE * 0.1))])
