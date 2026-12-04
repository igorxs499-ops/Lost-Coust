extends RefCounted

const PAPER := Color("#f4ebd6")
const INK := Color("#182820")
const LINE := Color("#ccddcca6")
const MARKS := {
	"explore": '<path d="m12 3 6 15-6-3-6 3z"/><circle cx="12" cy="12" r="9" opacity=".42"/>',
	"overlook": '<path d="m2 19 7-11 4 6 3-4 6 9M6 19h12"/><circle cx="17" cy="5" r="1.5" />',
	"shore": '<path d="M3 15c3-1 4-5 8-5 2.5 0 4 1.5 4 3-2-1-3 0-3 1 0 1.6 5 2.4 9 1M3 20c4-1 5.5-1.5 8 0 2 1 5 1.5 10 0"/>',
	"sky": '<path d="M6 17a4 4 0 1 1 .9-7.9A5.5 5.5 0 0 1 17.5 11H19a3 3 0 1 1 0 6zM12 5V2m6 4 2-2"/>',
	"dig": '<path d="m16 3 5 5-3 3-5-5zm0 5-6 6m-3-1 5 5-2 2c-1.7 1.7-5 1.7-7 1.7-.3-2-.4-5.2 1.4-7z"/>',
	"reset": '<path d="M4 11a8 8 0 1 1 2 6M4 5v6h6"/>',
	"wreck": '<path d="m2 13 11 1 7-2-3 6H6zM7 13 8 4l7 8M2 21c3 0 3-1 5-1s3 1 5 1 3-1 5-1 2 1 5 1"/>',
	"up": '<path d="m4 14 8-8 8 8m-8-8v13"/>',
	"down": '<path d="m4 10 8 8 8-8m-8 8V5"/>',
	"continue": '<path d="M4 12h15m-6-6 6 6-6 6"/>',
	"land": '<path d="M2 18h20M2 22c4-2 6 2 10 0s6-2 10 0M5 14h4l3-4h4l3-4h3M4 9l5-5m-5 0h5v5"/>',
	"settings": '<path d="M4 5h16M4 12h16M4 19h16"/><path fill="#183029" d="M8 3h4v4H8zM14 10h4v4h-4zM7 17h4v4H7z"/>',
	"salvage": '<path d="M3 9h18v11H3zM5 9V6l3-2h8l3 2v3M3 12h18m-13-3v11m8-11v11m-6-7h4v4h-4z"/>',
	"back": '<path d="M20 12H5m6-6-6 6 6 6"/>',
	"gear": '<path d="M7 6h10l2 4v10H5V10Zm2 0V4h6v2M5 11h14m-10 4h6v3H9z"/>',
	"clothes": '<path d="m8 4-5 3-1 5 4 1 1-2v9h10v-9l1 2 4-1-1-5-5-3a4 4 0 0 1-8 0Z"/>',
	"run": '<circle cx="16" cy="4" r="2"/><path d="m10 21 3-5-3-3 3-6 3 4 4 1M4 13l4-3 5-3m-5 7-2 4H2"/>',
	"crouch": '<circle cx="16" cy="6" r="2"/><path d="m6 21 2-5 4-2-2-3 5-2 4 3h3m-10 2 4 2-1 5h4"/>',
	"camera": '<path d="M3 8h4l2-3h6l2 3h4v12H3z"/><circle cx="12" cy="13.5" r="3"/>',
	"exit": '<path d="M12 20H4V4h8m-2 8h11m-4-4 4 4-4 4"/>',
	"close": '<path d="m6 6 12 12M18 6 6 18"/>',
	"head": '<path d="M16 19v-3l3-1v-3l-2-2V8a5 5 0 0 0-10 0v5c0 2 2 3 2 4v2m-1 1h9"/>',
	"hat": '<path d="M3 15c2-4 16-4 18 0 1 3-19 3-18 0Zm4-2 2-7c2 1 4 1 6 0l2 7"/>',
	"hood": '<path d="M3 18c1-5 2-13 9-14 7 1 8 9 9 14l-9 3Zm4-2c0-3 1.5-6 5-8 3.5 2 5 5 5 8l-5 3z"/>',
	"no_pack": '<path d="M7 6h10l2 4v10H5V10Zm2 0V4h6v2M3 21 21 3"/>',
	"lantern": '<path d="M9 5V4a3 3 0 0 1 6 0v1M7 6h10m-9 0-1 3 2 9m7-12 1 3-2 9m-7 0h8l2 3H6zM8 9h8m-4 8c-2 0-2-3 0-4 2 1 2 4 0 4Z"/>',
	"axe": '<path d="m11 8 2 2-8 11-2-2Zm1-5 3 2 4-2 3 5-2 3-7-1-2-2Z"/>',
}
static var icons: Dictionary[String, Texture2D] = {}

static func make(mark: String, caption: String, primary := false, font_size := 15) -> Button:
	var control := Button.new()
	control.text = caption
	apply(control, mark, primary, font_size)
	return control

static func apply(control: Button, mark: String, primary := false, font_size := 15) -> void:
	control.icon = texture(mark)
	control.custom_minimum_size.y = maxf(control.custom_minimum_size.y, 49)
	control.add_theme_font_size_override("font_size", font_size)
	control.add_theme_constant_override("icon_max_width", 21 if font_size > 15 else 19)
	control.add_theme_constant_override("h_separation", 7)
	control.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var text_color := INK if primary else PAPER
	for key in ["font_color", "font_pressed_color", "font_hover_color", "font_hover_pressed_color", "font_focus_color"]:
		control.add_theme_color_override(key, text_color)
	for key in ["icon_normal_color", "icon_hover_color", "icon_pressed_color", "icon_hover_pressed_color", "icon_focus_color"]:
		control.add_theme_color_override(key, text_color)
	control.add_theme_color_override("font_disabled_color", Color("#c4ccbf99"))
	control.add_theme_color_override("icon_disabled_color", Color("#c4ccbf99"))
	control.add_theme_stylebox_override("normal", border(PAPER if primary else Color("#10221fe3"), LINE, 1))
	control.add_theme_stylebox_override("hover", border(Color("#fff5da") if primary else Color("#28423a"), PAPER, 1))
	control.add_theme_stylebox_override("pressed", border(Color("#d9bb83") if primary else Color("#405a47"), Color("#edce8f"), 3))
	control.add_theme_stylebox_override("hover_pressed", border(Color("#e2c793") if primary else Color("#476150"), Color("#edce8f"), 3))
	control.add_theme_stylebox_override("disabled", border(Color("#1b2a27ba"), Color("#c4ccbf45"), 1))
	var focus := border(Color.TRANSPARENT, PAPER, 2)
	focus.set_border_width_all(2)
	focus.set_expand_margin_all(2)
	control.add_theme_stylebox_override("focus", focus)

static func border(fill: Color, edge: Color, bottom: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = edge
	style.border_width_bottom = bottom
	style.set_corner_radius_all(5)
	style.content_margin_left = 11.0
	style.content_margin_right = 11.0
	return style

static func texture(mark: String) -> Texture2D:
	if not icons.has(mark):
		var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24"><g fill="none" stroke="#fff" stroke-width="1.65" stroke-linecap="round" stroke-linejoin="round">%s</g></svg>' % MARKS[mark]
		icons[mark] = rasterize(svg, 2.0)
	return icons.get(mark)

static func apply_switch(control: CheckButton, mark: String) -> void:
	apply(control, mark, false, 17)
	control.add_theme_constant_override("check_v_offset", 0)
	for state in ["checked", "unchecked", "checked_disabled", "unchecked_disabled"]:
		if not icons.has(state):
			var selected: bool = state.begins_with("checked")
			var opacity := ".48" if state.ends_with("_disabled") else "1"
			var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="38" height="22" viewBox="0 0 38 22"><g opacity="%s"><rect x="1" y="3" width="36" height="16" rx="8" fill="%s" stroke="#e6d9b6"/><circle cx="%d" cy="11" r="5" fill="%s"/></g></svg>' % [opacity, "#efdaaa" if selected else "#12241d", 28 if selected else 10, "#253b2d" if selected else "#e6d9b6"]
			icons[state] = rasterize(svg, 1.0)
		control.add_theme_icon_override(state, icons[state])

static func rasterize(svg: String, scale: float) -> Texture2D:
	var pixels := Image.new()
	if pixels.load_svg_from_string(svg, scale) != OK:
		return null
	return ImageTexture.create_from_image(pixels)
