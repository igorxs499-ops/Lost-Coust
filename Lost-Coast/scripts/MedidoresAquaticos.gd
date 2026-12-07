extends VBoxContainer

const Breath := preload("res://scripts/FolegoArthur.gd")
const BLUE := Color("#7fcbd3")
const AMBER := Color("#d9b879")
const LOW := Color("#ec8e7c")

var air_bar: ProgressBar
var stamina_bar: ProgressBar
var health_bar: ProgressBar
var status: Label


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override("separation", 3)
	status = make_label("")
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(status)
	air_bar = meter("Oxigênio", BLUE)
	stamina_bar = meter("Resistência", AMBER)
	health_bar = meter("Saúde", LOW)
	hide()


func make_label(caption: String) -> Label:
	var label := Label.new()
	label.text = caption
	label.add_theme_font_size_override("font_size", 12)
	label.add_theme_constant_override("outline_size", 5)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func meter(caption: String, color: Color) -> ProgressBar:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_END
	add_child(row)
	row.add_child(make_label(caption))
	var bar := ProgressBar.new()
	bar.custom_minimum_size = Vector2(82, 6)
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.show_percentage = false
	bar.value = 100.0
	bar.add_theme_stylebox_override("background", fill(Color("#17272de8")))
	bar.add_theme_stylebox_override("fill", fill(color))
	row.add_child(bar)
	return bar


func fill(color: Color) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = color
	box.set_corner_radius_all(2)
	return box


func update(breath: Breath, swimming: bool) -> void:
	visible = swimming or breath.oxygen < 99.5 or breath.stamina < 99.5 or breath.health < 99.5
	if not visible:
		return
	air_bar.value = breath.oxygen
	stamina_bar.value = breath.stamina
	health_bar.value = breath.health
	health_bar.get_parent().visible = breath.health < 99.5
	air_bar.modulate = Color(1., .55, .45) if breath.oxygen <= 15.0 else Color.WHITE
	status.visible = breath.health <= 0.0 or (not breath.breathing and breath.oxygen <= 12.0)
	if status.visible:
		status.text = "Arthur perdeu a consciência" if breath.health <= 0.0 else "Suba para respirar"
