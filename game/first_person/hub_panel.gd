extends Control

signal closed

const HUD := preload("res://game/first_person/hud.gd")
const SURFACE := Color("#101e27")

var content: VBoxContainer
var subtitle: Label
var _close_button: Button


func build(title: String) -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var shade := ColorRect.new()
	shade.color = Color(0.02, 0.045, 0.07, 0.68)
	add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var panel := PanelContainer.new()
	var style := UiStyle.panel(SURFACE)
	style.border_color = HUD.BORDER
	style.set_content_margin_all(16.0)
	panel.add_theme_stylebox_override("panel", style)
	add_child(panel)
	panel.anchor_left = 0.13
	panel.anchor_right = 0.87
	panel.anchor_top = 0.10
	panel.anchor_bottom = 0.90

	content = VBoxContainer.new()
	content.add_theme_constant_override("separation", 10)
	panel.add_child(content)
	var heading := HBoxContainer.new()
	heading.add_theme_constant_override("separation", 16)
	content.add_child(heading)
	var title_text := label(title, 36)
	title_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_child(title_text)
	_close_button = Button.new()
	_close_button.name = "Close"
	_close_button.text = "Close  (Esc)"
	_close_button.add_theme_font_size_override("font_size", 24)
	_close_button.pressed.connect(close)
	UiStyle.style_button(_close_button, HUD.BORDER, 8.0)
	heading.add_child(_close_button)
	subtitle = label("", 22, HUD.MUTED)
	content.add_child(subtitle)
	hide()


func open() -> void:
	show()
	_close_button.grab_focus()


func close() -> void:
	hide()
	closed.emit()


static func label(value: String, font_size: int, color := HUD.PAPER) -> Label:
	var result := Label.new()
	result.text = value
	result.add_theme_font_size_override("font_size", font_size)
	result.add_theme_color_override("font_color", color)
	return result


static func scrolled_list(parent: Control, list: Control) -> ScrollContainer:
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	parent.add_child(scroll)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	return scroll


static func clear_children(parent: Node) -> void:
	for child: Node in parent.get_children():
		parent.remove_child(child)
		child.queue_free()
