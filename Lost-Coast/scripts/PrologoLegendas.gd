extends Control

const CUES_PATH := "res://assets/prologo/legendas-mobile.json"

var nameplate := Label.new()
var context := Label.new()
var dialogue := Label.new()
var cues: Array = []
var active := -1


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	nameplate.text = "Arthur Meigan"
	context.text = "32 anos · Cais do Estuário"
	for line in [nameplate, context, dialogue]:
		line.mouse_filter = MOUSE_FILTER_IGNORE
		line.add_theme_color_override("font_color", Color("#fff9ed"))
		line.add_theme_color_override("font_outline_color", Color("#101717"))
		line.add_theme_constant_override("outline_size", 5)
		add_child(line)
	nameplate.add_theme_font_size_override("font_size", 31)
	context.add_theme_font_size_override("font_size", 18)
	dialogue.add_theme_font_size_override("font_size", 27)
	dialogue.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	dialogue.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	dialogue.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(CUES_PATH))
	if data is Array:
		cues = data
	hide()


func fit(video_rect: Rect2) -> void:
	position = video_rect.position
	size = video_rect.size
	var inset := size.x * .045
	nameplate.position = Vector2(inset, size.y*.067)
	context.position = nameplate.position + Vector2(0., 39.)
	var width := size.x*.82
	dialogue.position = Vector2((size.x-width)*.5, size.y*.74)
	dialogue.size = Vector2(width, size.y*.19)


func update_at(seconds: float) -> void:
	var show_title := seconds >= .54 and seconds < 3.10
	nameplate.visible = show_title
	context.visible = show_title
	var visible_cue := -1
	for i in cues.size():
		var cue: Dictionary = cues[i]
		if seconds < float(cue.start):
			break
		if seconds <= float(cue.end):
			visible_cue = i
			break
	if visible_cue == active:
		return
	active = visible_cue
	if active < 0:
		dialogue.text = ""
	else:
		var cue: Dictionary = cues[active]
		var speaker := String(cue.get("speaker", ""))
		dialogue.text = String(cue.text) if speaker.is_empty() else speaker + "   " + String(cue.text)
