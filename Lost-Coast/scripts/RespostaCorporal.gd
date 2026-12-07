extends RefCounted

const Attention := preload("res://scripts/AtencaoArthur.gd")
var stamina := 1.0
var effort := 0.0
var slope := Vector2.ZERO
var terrain_normal := Vector3.UP
var balance := 0.0
var guard := 0.0
var clock := 0.0
var locks := PackedInt32Array()
var springs := PackedVector2Array()
var rates := PackedVector2Array()
var brow := -1
var eye := -1
var head := -1
var head_bind := Basis.IDENTITY
var previous_orientation := Quaternion.IDENTITY
var previous_velocity := Vector3.ZERO
var sampled := false
var brow_tension := 0.0

func _init(s: Skeleton3D) -> void:
	for name in ["MechaL","MechaR","MechaNuca"]:
		locks.append(s.find_bone(name))
		springs.append(Vector2.ZERO)
		rates.append(Vector2.ZERO)
	brow = s.find_bone("Supercilios")
	eye = s.find_bone("FocoOcular")
	head = s.find_bone("Head")
	head_bind = s.get_bone_global_rest(head).basis.orthonormalized()

func measure(actor: CharacterBody3D, model: Node3D, speed: float, climate: Attention, dt: float) -> void:
	clock = fmod(clock+dt,600.)
	if actor.is_on_floor():
		terrain_normal = actor.get_floor_normal()
	var ground := model.global_basis.inverse()*terrain_normal
	var target := Vector2(-ground.z,ground.x) if actor.is_on_floor() else Vector2.ZERO
	slope = slope.lerp(target.limit_length(.60),1.-exp(-5.*dt))
	var load := clampf(speed/6.5 + maxf(0.,slope.x)*.55,0.,1.2)
	stamina = clampf(stamina+dt*(.031*(1.-smoothstep(.18,.44,load))-.060*pow(smoothstep(.19,1.03,load),1.35)),0.,1.)
	var demand := clampf(.84*load+.53*(1.-stamina)+.10*climate.heat,0.,1.)
	effort = lerpf(effort,demand,1.-exp(-dt*(1.3 if demand>effort else .32)))
	guard = lerpf(guard,maxf(climate.obstacle,climate.alarm),1.-exp(-7.*dt))

func pose(gait, actor: CharacterBody3D, model: Node3D, attention: Attention, dt: float, hair_water := 0.0) -> void:
	var s: Skeleton3D = gait.skeleton
	var gait_weight: float = gait.movement
	var target_load := -sin(TAU*gait.step_phase)*gait_weight*(1.-float(gait.run_weight))*(1.-.50*float(gait.running))
	balance = lerpf(balance,target_load,1.-exp(-8.*dt))
	var wind := model.global_basis.inverse()*attention.wind
	var h: int = gait.hips
	var hip := s.get_bone_pose_position(h)
	hip.x += .006*balance
	hip.y -= .008*absf(slope.x)*gait_weight
	s.set_bone_pose_position(h,hip)
	var inhale: float = gait.repose.inhale
	gait.rotate_spine(gait.spine,.16*slope.x*gait_weight+.018*guard,0.,.08*slope.y+.012*balance)
	gait.rotate_spine(gait.chest,.09*slope.x*gait_weight+.024*attention.cold-.020*attention.heat-.025*inhale*effort,attention.look.x*.12,-.025*wind.x)
	gait.rotate_spine(gait.head,attention.look.y+.036*attention.rain+.028*guard,attention.look.x*.78,.012*wind.x)
	var eye_offset := attention.eyes - attention.look*.85
	eye_offset += Vector2(gait.repose.gaze.x*.012,-gait.repose.gaze.y*.010)
	var eye_motion := Vector3(clampf(eye_offset.x*0.006,-.0019,.0019),clampf(-eye_offset.y*.006,-.001,.001),0.)*(1.-float(gait.repose.blink))
	s.set_bone_pose_position(eye,s.get_bone_rest(eye).origin+head_bind.inverse()*eye_motion)
	brow_tension = lerpf(brow_tension,.55*guard+.32*attention.rain+.20*effort,1.-exp(-5.*dt))
	var brow_motion := Vector3(0.,-.0017*brow_tension-.00055*gait.repose.blink,.0004*brow_tension)
	s.set_bone_pose_position(brow,s.get_bone_rest(brow).origin+head_bind.inverse()*brow_motion)
	var orientation := (model.global_basis*s.get_bone_global_pose(head).basis).orthonormalized()
	var q := orientation.get_rotation_quaternion()
	var vel := actor.get_real_velocity()
	var accel := Vector3.ZERO
	var turn := Vector3.ZERO
	if sampled:
		accel = orientation.inverse()*((vel-previous_velocity)/dt).limit_length(14.)
		var diff := previous_orientation.inverse()*q
		if diff.w < 0.: diff = -diff
		turn = Vector3(diff.x,diff.y,diff.z)*2./dt
	previous_velocity = vel
	previous_orientation = q
	sampled = true
	var air := orientation.inverse()*(attention.wind*1.7-vel*.42)
	var gravity := orientation.inverse()*Vector3.DOWN
	for i in locks.size():
		var gust := 1.+.12*sin(clock*2.4+.8*i)
		var target := Vector2(air.x,air.z)*(.031*gust)+Vector2(gravity.x,gravity.z)*.18-Vector2(accel.x,accel.z)*.004
		target += Vector2(-turn.y*.012,turn.x*.009)
		target = target.limit_length(.145 if i<2 else .11)
		# A água aumenta a inércia dos fios e reduz o movimento produzido pelo ar.
		target *= lerpf(1.0, .54, hair_water)
		var stiffness := lerpf(95.0, 48.0, hair_water)
		var damping := lerpf(16.0, 14.0, hair_water)
		var rate := rates[i] + ((target - springs[i]) * stiffness - rates[i] * damping) * dt
		rates[i] = rate
		springs[i] = (springs[i]+rate*dt).limit_length(.16)
		var offset := Basis.from_euler(Vector3(-springs[i].y,0.,springs[i].x))
		var local := head_bind.inverse()*offset*head_bind
		s.set_bone_pose_rotation(locks[i],(s.get_bone_rest(locks[i]).basis.orthonormalized()*local).get_rotation_quaternion())
