extends Node

## As mechas acompanham a aceleração da cabeça e voltam à pose de repouso.
## Cadeias conduzem cabelo e cavanhaque, e o shader varia a flexão de cada fio.
const SHADER_FIOS := preload("res://assets/prologo/Fios.gdshader")
const SHADER_DENSIDADE := preload("res://assets/prologo/DensidadeCabelo.gdshader")
const PERFIL_COURO := preload("res://assets/prologo/PerfilCouro.png")
const RIGIDEZ := 52.0
const AMORTECIMENTO := 10.5

@export var modelo_path: NodePath
var vento := false
var esqueleto: Skeleton3D
var cabeca := -1
var ossos := PackedInt32Array()
var repouso: Array[Quaternion] = []
var cadeias := PackedInt32Array()
var segmentos := PackedInt32Array()
var pelo_facial := PackedByteArray()
var eixos_laterais := PackedVector3Array()
var eixos_frontais := PackedVector3Array()
var deflexao := PackedVector2Array()
var velocidades := PackedVector2Array()
var ultima_pose := Quaternion.IDENTITY
var tempo := 0.0
var material_fios: ShaderMaterial
var material_cavanhaque: ShaderMaterial
var material_bigode: ShaderMaterial
var material_densidade: ShaderMaterial
var fios_cabelo: MeshInstance3D
var densidade_cabelo: MeshInstance3D
var repouso_cabeca_inverso: Transform3D
var intensidade_brisa := 0.12
var virada_fios := Vector2.ZERO

func _ready() -> void:
	var modelo := get_node(modelo_path)
	esqueleto = modelo.find_child("Skeleton3D", true, false) as Skeleton3D
	if esqueleto == null:
		set_process(false)
		return
	cabeca = esqueleto.find_bone("head")
	if cabeca == -1:
		push_error("A cabeça está ausente do esqueleto do Arthur.")
		set_process(false)
		return
	registra_cadeias("cabelo", 5, 3, false)
	registra_cadeias("cavanhaque", 3, 2, true)
	deflexao.resize(ossos.size())
	velocidades.resize(ossos.size())
	ultima_pose = esqueleto.get_bone_global_pose(cabeca).basis.get_rotation_quaternion()
	repouso_cabeca_inverso = esqueleto.get_bone_global_rest(cabeca).affine_inverse()
	fios_cabelo = modelo.find_child("Fios_de_cabelo", true, false) as MeshInstance3D
	densidade_cabelo = modelo.find_child("Densidade_cabelo", true, false) as MeshInstance3D
	material_fios = aplica_material(fios_cabelo, 1.0)
	material_cavanhaque = aplica_material(modelo.find_child("Cavanhaque", true, false) as MeshInstance3D, .43)
	material_bigode = aplica_material(modelo.find_child("Bigode", true, false) as MeshInstance3D, .19)
	if material_fios != null:
		material_fios.set_shader_parameter(&"colidir", true)
		material_fios.set_shader_parameter(&"perfil_couro", PERFIL_COURO)
	if densidade_cabelo != null:
		var anterior := densidade_cabelo.get_active_material(0) as BaseMaterial3D
		if anterior != null:
			material_densidade = ShaderMaterial.new()
			material_densidade.shader = SHADER_DENSIDADE
			material_densidade.set_shader_parameter(&"fibras", anterior.albedo_texture)
			material_densidade.set_shader_parameter(&"perfil_couro", PERFIL_COURO)
			densidade_cabelo.set_surface_override_material(0, material_densidade)
	atualiza_couro()
	process_priority = 6

func registra_cadeias(prefixo: String, total: int, profundidade: int, facial: bool) -> void:
	for cadeia in total:
		for segmento in range(1, profundidade + 1):
			var nome := "%s_%d_%d" % [prefixo, cadeia, segmento]
			var id := esqueleto.find_bone(nome)
			if id == -1:
				push_warning("Osso ausente no modelo do Arthur: " + nome)
				continue
			ossos.append(id)
			cadeias.append(cadeia)
			segmentos.append(segmento - 1)
			pelo_facial.append(int(facial))
			repouso.append(esqueleto.get_bone_rest(id).basis.get_rotation_quaternion())
			var inversa := esqueleto.get_bone_global_rest(id).basis.inverse()
			eixos_laterais.append((inversa * Vector3.FORWARD).normalized())
			eixos_frontais.append((inversa * Vector3.RIGHT).normalized())

func aplica_material(fios: MeshInstance3D, escala: float) -> ShaderMaterial:
	if fios == null:
		return null
	var material := ShaderMaterial.new()
	material.shader = SHADER_FIOS
	material.set_shader_parameter(&"amplitude", escala)
	fios.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fios.set_surface_override_material(0, material)
	return material

func atualiza_couro() -> void:
	var da_cabeca := esqueleto.get_bone_global_pose(cabeca) * repouso_cabeca_inverso
	var para_mundo := esqueleto.global_transform * da_cabeca
	var do_mundo := para_mundo.affine_inverse()
	if material_fios != null:
		material_fios.set_shader_parameter(&"mundo_para_couro", do_mundo)
		material_fios.set_shader_parameter(&"couro_para_local", fios_cabelo.global_transform.affine_inverse() * para_mundo)
	if material_densidade != null:
		material_densidade.set_shader_parameter(&"mundo_para_couro", do_mundo)
		material_densidade.set_shader_parameter(&"couro_para_local", densidade_cabelo.global_transform.affine_inverse() * para_mundo)

func _process(delta: float) -> void:
	atualiza_couro()
	tempo += delta
	var pose := esqueleto.get_bone_global_pose(cabeca).basis.get_rotation_quaternion()
	var deslocamento := (pose * ultima_pose.inverse()).get_euler()
	var impulso := Vector2(deslocamento.y * -.32, deslocamento.x * -.26) / maxf(delta, .001)
	impulso = impulso.limit_length(.22)
	ultima_pose = pose
	var mistura := 1.0 - exp(-5.0 * delta)
	intensidade_brisa = lerpf(intensidade_brisa, 1.0 if vento else .12, mistura)
	virada_fios = virada_fios.lerp(impulso, mistura)
	for material: ShaderMaterial in [material_fios, material_cavanhaque, material_bigode]:
		if material != null:
			material.set_shader_parameter(&"tempo", tempo)
			material.set_shader_parameter(&"brisa", intensidade_brisa)
			material.set_shader_parameter(&"virada", virada_fios)
	var passos := clampi(ceili(delta * 120.0), 1, 7)
	var dt := minf(delta, .058) / passos
	for i in ossos.size():
		var segmento := segmentos[i]
		var cadeia := cadeias[i]
		var facial := pelo_facial[i] != 0
		var fase := tempo * 2.35 + cadeia * .41 - segmento * .46
		var rajada := Vector2(.118 * sin(fase) + .047 * sin(fase * .53 + 1.5), .087 * cos(fase * .70))
		var forca := impulso * (.34 + .14 * segmento)
		if vento:
			forca += rajada * (.63 + .18 * segmento)
		var rigidez := RIGIDEZ * (1.62 if facial else 1.0)
		var amortecimento := AMORTECIMENTO * (1.31 if facial else 1.0)
		forca *= .43 if facial else 1.0
		for _passo in passos:
			velocidades[i] += (forca - deflexao[i]) * (rigidez * dt) - velocidades[i] * (amortecimento * dt)
			deflexao[i] = (deflexao[i] + velocidades[i] * dt).limit_length(.125 if facial else .235)
		var balanco := Quaternion(eixos_laterais[i], deflexao[i].x)
		var recuo := Quaternion(eixos_frontais[i], deflexao[i].y)
		esqueleto.set_bone_pose_rotation(ossos[i], repouso[i] * balanco * recuo)
