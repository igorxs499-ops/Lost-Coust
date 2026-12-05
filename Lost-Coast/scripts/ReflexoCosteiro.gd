extends SubViewport

const Ocean := preload("res://scripts/Ocean.gd")
const SKIP_REFLECTION := 1 << 19
const UPDATE_INTERVAL := 1.0 / 30.0

var mirror := Camera3D.new()
var materials: Array[ShaderMaterial] = []
var elapsed := UPDATE_INTERVAL
var enabled := false


func _ready() -> void:
	name = "ReflexoCosteiro"
	render_target_update_mode = SubViewport.UPDATE_DISABLED
	positional_shadow_atlas_size = 0
	mesh_lod_threshold = 2.0
	mirror.cull_mask = 0xfffff & ~SKIP_REFLECTION
	add_child(mirror)
	mirror.make_current()
	var image := get_texture()
	for material in materials:
		material.set_shader_parameter("reflection_image", image)


func follow(view: Camera3D, delta: float) -> void:
	var active := view != null and view.global_position.y > Ocean.LEVEL + .065
	if enabled != active:
		enabled = active
		for material in materials:
			material.set_shader_parameter("reflection_visible", enabled)
		elapsed = UPDATE_INTERVAL
	if not active:
		render_target_update_mode = SubViewport.UPDATE_DISABLED
		return

	elapsed += delta
	if elapsed < UPDATE_INTERVAL:
		return
	elapsed = fmod(elapsed, UPDATE_INTERVAL)
	var source_size := view.get_viewport().get_visible_rect().size
	var max_side := 540.0 if OS.has_feature("mobile") else 760.0
	var scale := minf(.72, max_side / maxf(1.0, maxf(source_size.x, source_size.y)))
	var target_size := Vector2i((source_size * scale).round()).max(Vector2i(2, 2))
	if size != target_size:
		size = target_size
	mirror.projection = view.projection
	mirror.keep_aspect = view.keep_aspect
	mirror.fov = view.fov
	mirror.size = view.size
	mirror.near = view.near
	mirror.far = minf(view.far, 660.0)
	var original := view.get_camera_transform()
	var point := original.origin
	point.y = 2.0 * Ocean.LEVEL - point.y
	var forward := (-original.basis.z).bounce(Vector3.UP)
	var up := -original.basis.y.bounce(Vector3.UP)
	mirror.global_transform = Transform3D(Basis.looking_at(forward, up), point)
	var world_to_clip := mirror.get_camera_projection() * Projection(mirror.get_camera_transform().affine_inverse())
	for material in materials:
		material.set_shader_parameter("reflection_projection", world_to_clip)
	render_target_update_mode = SubViewport.UPDATE_ONCE
