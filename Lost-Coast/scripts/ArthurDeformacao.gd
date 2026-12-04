extends RefCounted

const PROFILE_PATH := "res://assets/prologo/Rig-Arthur.json"
const UPDATE_STEP := 1.0 / 24.0
const CONTROL_STEP := 1.0 / 64.0

class Motion:
	var indices := PackedInt32Array()
	var deltas := PackedVector3Array()
	var amount := 0.0

static var profile: Dictionary

var _skeleton: Skeleton3D
var _motions: Dictionary[String, Motion]
var _bone_ids := PackedInt32Array()
var _rest := PackedVector3Array()
var _offsets := PackedVector3Array()
var _dirty := PackedByteArray()
var _clock := 0.0
var _last_update := -UPDATE_STEP
var _performance: Dictionary[String, float]
var olhar := Vector2.ZERO


func _init(skeleton: Skeleton3D) -> void:
	_skeleton = skeleton
	if profile.is_empty():
		profile = JSON.parse_string(FileAccess.get_file_as_string(PROFILE_PATH))
	var slots: Dictionary[int, int] = {}
	for key: String in profile.controles:
		var motion := Motion.new()
		for row: Array in profile.controles[key]:
			var bone := skeleton.find_bone(row[0])
			if bone < 0:
				push_error("Junta ausente no rig do Arthur: " + str(row[0]))
				continue
			if not slots.has(bone):
				slots[bone] = _bone_ids.size()
				_bone_ids.append(bone)
				_rest.append(skeleton.get_bone_rest(bone).origin)
			var parent := skeleton.get_bone_parent(bone)
			var inverse_basis := skeleton.get_bone_global_rest(parent).basis.inverse()
			motion.indices.append(slots[bone])
			motion.deltas.append(inverse_basis * Vector3(row[1], row[2], row[3]))
		_motions[key] = motion
	_offsets.resize(_bone_ids.size())
	_dirty.resize(_bone_ids.size())


## A atuação combina a pose da cena, a fala e respirações entre falas.
func atuar(clip: String, phase: float, voice: float, wind: bool, delta: float) -> float:
	_clock += delta
	var cycle := fposmod(_clock + .67 + .21*sin(_clock*.86), 4.69)
	var blink := smoothstep(0.,.061,cycle)*(1.-smoothstep(.066,.192,cycle))
	var breathing := .23 + .27*(.5 + .5*sin(_clock*1.84))
	var left_lid := .035
	var right_lid := .04
	var left_brow := .04
	var right_brow := .04
	var frown := .04
	var mouth_press := 0.
	var mouth_round := .04*voice
	var strain := .075
	var bracing := .13
	var inhale := .025*breathing
	var look := Vector2.ZERO
	var smile := 0.
	match clip:
		"Cais":
			look = Vector2(-.037, -.014)
		"CaisFala":
			var emphasis := sin(phase*PI)**2
			left_brow += emphasis*.27
			right_brow += emphasis*.49
			smile = .13*emphasis
			mouth_round += voice*.19
			look = Vector2(-.07,.01)
		"CaisPensativo":
			var pause := smoothstep(.06,.30,phase)*(1.-smoothstep(.76,.99,phase))
			var lifts := smoothstep(.61,.82,phase)
			left_lid += .35*pause
			right_lid += .47*pause
			right_brow += .28*lifts*pause
			frown += .61*pause
			strain += .43*pause
			mouth_press = .58*pause*(1.-voice)
			blink = maxf(blink,_beat(phase,.43,.026))
			look = Vector2(-.02,.17*pause-.15*lifts*pause)
		"CaisChave":
			left_lid += .25*sin(PI*phase)
			right_lid += .20*sin(PI*phase)
			frown += .21
			mouth_press = .34*sin(PI*phase)
			look = Vector2(-.08,.15)
		"Jornal":
			var scanning := cos(phase*TAU)
			left_lid += .31
			right_lid += .22
			frown += .34
			mouth_round += .24*voice
			blink = maxf(blink,_beat(phase,.64,.044))
			look = Vector2(.11*scanning,.16)
		"Mosca", "Cegonhas":
			var alert := smoothstep(.04,.44,phase)
			left_brow += .56*alert
			right_brow += .39*alert
			right_lid += .17*alert
			look = Vector2(.163*sin(phase*PI),-.091*alert)
			blink = maxf(blink,_beat(phase,.54,.052) if clip == "Mosca" else 0.)
		"CocarPerna", "Ajuste", "ConferirMala":
			bracing = .28
			frown += .25
			right_lid += .24
			mouth_press = .29*(1.-voice)
			look = Vector2(-.09,.11*sin(PI*phase))
		"Temporal", "Quebra", "AgarraProa":
			var shock := _beat(phase,.40,.25) if clip == "Quebra" else .10+.09*sin(phase*TAU*1.2)
			left_lid += .46-shock*.38
			right_lid += .57-shock*.43
			frown += .62-shock*.20
			left_brow += .60*shock
			right_brow += .81*shock
			strain = .57+.26*_beat(phase,.58,.23)
			bracing = .59
			breathing *= 1.55
			inhale += .11+.43*shock
			mouth_round += .22*voice + .10*shock
			blink = maxf(blink,_beat(phase,.21,.051))
			look = Vector2(.041*sin(phase*TAU),-.071)
		"Desperta":
			var daze := 1.-smoothstep(.26,.91,phase)
			left_lid += .49*daze
			right_lid += .63*daze
			left_brow += .29*(1.-daze)
			frown += .41*daze
			strain += .21*daze
			inhale += .15 + .21*_beat(phase,.48,.24)
			blink = maxf(blink,maxf(_beat(phase,.19,.047),_beat(phase,.40,.051)))
			mouth_round += .125*voice
			breathing *= 1.44
			look = Vector2(.17*sin(phase*PI), .075*daze)
	olhar = olhar.lerp(look,1.-exp(-delta*12.))
	var vowel := maxf(0., voice*.84-mouth_press*.11)
	var jaw := clampf(vowel + inhale,0.,1.)
	if _clock - _last_update < UPDATE_STEP:
		return jaw
	var blend := 1.-exp(-minf(_clock-_last_update,.2)*18.)
	_last_update = _clock
	var gust := .29*sin(_clock*2.32)+.135*sin(_clock*3.64+.52)
	var target: Dictionary[String, float] = {
		"Apertar_olho_L": left_lid,
		"Apertar_olho_R": right_lid,
		"Sobrancelha_L": left_brow,
		"Sobrancelha_R": right_brow,
		"Franzir": frown,
		"Fala": jaw*.87,
		"Sorrir_L": smile,
		"Sorrir_R": smile*.53,
		"Selar_labios": mouth_press*(1.-voice),
		"Bico": mouth_round,
		"Dilatar_narinas": breathing*.31+frown*.31,
		"Tensionar_mandibula": strain,
		"Respirar": breathing,
		"Tensao_muscular": strain+voice*.09,
		"Balanco_cabelo": gust*(1. if wind else .15),
		"Balanco_barba": gust*.59+voice*.17,
		"Flexao_roupa": bracing+breathing*.16,
		"Flexao_botas": bracing*.64,
	}
	for key in target:
		_performance[key] = lerpf(_performance.get(key,0.),target[key],blend)
	_performance["Piscar_L"] = blink
	_performance["Piscar_R"] = blink*.97
	aplicar_controles(_performance)
	return jaw


func _beat(phase: float, center: float, width: float) -> float:
	return 1.-smoothstep(0.,width,absf(phase-center))


## Aplica uma pose completa: controles omitidos retornam ao repouso.
func aplicar_controles(values: Dictionary) -> void:
	var updated := false
	for name in _motions:
		var motion := _motions[name]
		var minimum := -1.0 if name.begins_with("Balanco") else 0.0
		var level := snappedf(clampf(float(values.get(name, 0.)), minimum, 1.), CONTROL_STEP)
		var change := level - motion.amount
		if is_zero_approx(change):
			continue
		motion.amount = level
		updated = true
		for i in motion.indices.size():
			var index := motion.indices[i]
			_offsets[index] += motion.deltas[i] * change
			_dirty[index] = 1
	if not updated:
		return
	for i in _bone_ids.size():
		if _dirty[i] != 0:
			_skeleton.set_bone_pose_position(_bone_ids[i], _rest[i] + _offsets[i])
			_dirty[i] = 0
