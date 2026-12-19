extends Control
class_name TutorialMenu

# ---------------------------------------------------------------------------
# Signal Rider — Tutorial
# ---------------------------------------------------------------------------
# One scrolling page. The first screen is the story; below it come four
# how-to cards (screenshot on top, explanation and controls underneath) and a
# list of shorter tips. Every control is shown for keyboard and controller.
# Opens from the main menu, and once by itself the first time Play is pressed.
# ---------------------------------------------------------------------------

signal closed

const THEME := preload("res://src/ui/themes/game_theme.tres")
const GOLD := Color(1.0, 0.86, 0.56)
const MUTED := Color(0.72, 0.65, 0.78)

const LORE_TITLE := "THE SIGNAL"
const LORE: Array[String] = [
	"The towers have gone dark, and one last message is still waiting to be heard.",
	"You are the Signal Rider. You carry it across the open road before the silence swallows it.",
	"Your signal lives in the Signal Orb. Ride with the beat: every note you land pours life back into the orb. Miss the rhythm and it bleeds away.",
	"If the signal dies completely, the message is lost and the ride is over.",
	"Keep the rhythm. Keep the signal alive.",
]

const CARDS: Array[Dictionary] = [
	{
		"title": "Hit the Notes",
		"image": "res://assets/tutorial/hit.png",
		"text": "Dots slide in toward the ring. Press the pedal just as a dot reaches it. The closer to the beat, the more signal you earn. Early or late hits cost a little, a missed note costs a lot, and mashing the pedal with no note nearby drains the orb too.",
		"keys": [["Pedal", "P", "X  (Square)"]],
	},
	{
		"title": "Long Notes",
		"image": "res://assets/tutorial/long.png",
		"text": "A long note is drawn as a bar. Press as its head reaches the ring, keep holding along the whole bar, and let go at the end. Letting go early breaks the note and costs signal.",
		"keys": [["Hold the pedal", "Hold P", "Hold X  (Square)"]],
	},
	{
		"title": "Tucking",
		"image": "res://assets/tutorial/tuck.png",
		"text": "Crosswinds push you toward the edge of the road. Crouch low into a tuck while you are inside the wind zone to cut the push, then stand up again once you are through.",
		"keys": [["Tuck", "Hold S  or  Down", "Hold B  (Circle)"]],
	},
	{
		"title": "Jumping",
		"image": "res://assets/tutorial/jump.png",
		"text": "Before a ramp the notes pause and the ring becomes an effort gauge. Tap the pedal as fast as you can. Enough effort launches you over the gap; too little and you only hop, or stumble.",
		"keys": [["Build speed", "Tap P quickly", "Tap X quickly  (Square)"]],
	},
]

const TIPS: Array[Dictionary] = [
	{"title": "Steer", "text": "Move between the three lanes to dodge rocks, potholes, carts, wrecks and trees.",
		"keys": [["Steer", "A / D", "Left stick"]]},
	{"title": "Near misses", "text": "Slip close past a hazard, or an oncoming car or animal, without touching it for a signal bonus and a bright \"ching\"."},
	{"title": "Fragments", "text": "Ride through the glowing fragments for a small top-up of the orb. Collecting them all also counts toward your grade."},
	{"title": "Crashing", "text": "Hitting an obstacle stuns you and drains the orb, so a crash is worse than a missed note."},
	{"title": "Grades", "text": "Accuracy and fragments decide your grade, from F up to S. Finish the song with near-perfect timing for an S. Your best score and grade for each level are saved."},
	{"title": "Pause and restart", "text": "Pause at any time, or restart the run if it is going badly.",
		"keys": [["Pause", "Esc", "Start"], ["Restart", "R", "Back / Select"]]},
]

var _scroll: ScrollContainer
var _lore_card: Control
var _close_btn: Button
var _is_closing := false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	theme = THEME
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build()
	_close_btn.grab_focus()
	resized.connect(_fit_lore_card)
	_fit_lore_card.call_deferred()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		_close()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_cancel"):
		_close()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_down", true):
		_scroll.scroll_vertical += 100
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_up", true):
		_scroll.scroll_vertical -= 100
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_page_down", true):
		_scroll.scroll_vertical += int(_scroll.size.y)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_page_up", true):
		_scroll.scroll_vertical -= int(_scroll.size.y)
		get_viewport().set_input_as_handled()

func _close() -> void:
	if _is_closing:
		return
	_is_closing = true
	SettingsStore.set_value("tutorial_seen", true)
	closed.emit()
	queue_free()

# --- building --------------------------------------------------------------

func _build() -> void:
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.035, 0.018, 0.065, 0.86)
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(backdrop)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	panel.theme_type_variation = &"overlay_panel"
	panel.custom_minimum_size = Vector2(820, 0)
	center.add_child(panel)
	var margin := MarginContainer.new()
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 24)
	for side in ["top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 18)
	panel.add_child(margin)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 12)
	margin.add_child(content)

	var header := HBoxContainer.new()
	content.add_child(header)
	var title := Label.new()
	title.text = "HOW TO PLAY"
	title.theme_type_variation = &"title"
	title.add_theme_font_size_override("font_size", 26)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	_close_btn = Button.new()
	_close_btn.text = "Close"
	_close_btn.theme_type_variation = &"primary"
	_close_btn.custom_minimum_size = Vector2(96, 38)
	_close_btn.pressed.connect(_close)
	header.add_child(_close_btn)

	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_ALWAYS
	_scroll.follow_focus = true
	_scroll.custom_minimum_size = Vector2(0, 470)
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.get_v_scroll_bar().custom_minimum_size.x = 14
	content.add_child(_scroll)

	var page := VBoxContainer.new()
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.add_theme_constant_override("separation", 18)
	_scroll.add_child(page)

	page.add_child(_make_lore())
	var how := _heading("HOW TO RIDE")
	page.add_child(how)
	for card in CARDS:
		page.add_child(_make_card(card))
	page.add_child(_heading("GOOD TO KNOW"))
	for tip in TIPS:
		page.add_child(_make_tip(tip))

	var ride := Button.new()
	ride.text = "Let's ride"
	ride.theme_type_variation = &"primary"
	ride.custom_minimum_size = Vector2(0, 46)
	ride.pressed.connect(_close)
	page.add_child(ride)

## The story fills the first screen so it is the first thing you see.
func _fit_lore_card() -> void:
	if _lore_card != null and _scroll != null:
		_lore_card.custom_minimum_size.y = maxf(_scroll.size.y - 8.0, 300.0)

func _make_lore() -> Control:
	var card := PanelContainer.new()
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 14)
	var m := MarginContainer.new()
	for side in ["left", "right"]:
		m.add_theme_constant_override("margin_" + side, 36)
	for side in ["top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, 24)
	m.add_child(box)
	card.add_child(m)
	card.add_theme_stylebox_override("panel", _card_style(Color(0.09, 0.05, 0.14, 0.9)))
	var eyebrow := Label.new()
	eyebrow.text = "KEEP THE SIGNAL ALIVE"
	eyebrow.theme_type_variation = &"eyebrow"
	eyebrow.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(eyebrow)
	var t := Label.new()
	t.text = LORE_TITLE
	t.theme_type_variation = &"title"
	t.add_theme_font_size_override("font_size", 40)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(t)
	for i in LORE.size():
		var l := Label.new()
		l.text = LORE[i]
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.add_theme_font_size_override("font_size", 17)
		if i == LORE.size() - 1:
			l.add_theme_color_override("font_color", GOLD)
			l.add_theme_font_size_override("font_size", 20)
		box.add_child(l)
	var hint := Label.new()
	hint.text = "Scroll down to learn how to ride"
	hint.theme_type_variation = &"small_note"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(hint)
	_lore_card = card
	return card

func _heading(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.theme_type_variation = &"eyebrow"
	return l

func _card_style(color: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.set_corner_radius_all(10)
	sb.border_color = Color(1.0, 0.86, 0.56, 0.16)
	sb.set_border_width_all(1)
	return sb

## Screenshot on top, explanation below.
func _make_card(card: Dictionary) -> Control:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _card_style(Color(0.08, 0.05, 0.12, 0.9)))
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)
	var tex := load(String(card["image"])) as Texture2D
	if tex != null:
		var pic := TextureRect.new()
		pic.texture = tex
		pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		pic.custom_minimum_size = Vector2(0, 432)   # 16:9 at the card width
		pic.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		box.add_child(pic)
	var inner := MarginContainer.new()
	for side in ["left", "right"]:
		inner.add_theme_constant_override("margin_" + side, 18)
	inner.add_theme_constant_override("margin_bottom", 16)
	box.add_child(inner)
	var text_box := VBoxContainer.new()
	text_box.add_theme_constant_override("separation", 8)
	inner.add_child(text_box)
	var t := Label.new()
	t.text = String(card["title"])
	t.add_theme_color_override("font_color", GOLD)
	t.add_theme_font_size_override("font_size", 20)
	text_box.add_child(t)
	text_box.add_child(_body(String(card["text"])))
	for k in card.get("keys", []):
		text_box.add_child(_key_row(k))
	return panel

func _make_tip(tip: Dictionary) -> Control:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _card_style(Color(0.08, 0.05, 0.12, 0.7)))
	var inner := MarginContainer.new()
	for side in ["left", "right"]:
		inner.add_theme_constant_override("margin_" + side, 18)
	for side in ["top", "bottom"]:
		inner.add_theme_constant_override("margin_" + side, 12)
	panel.add_child(inner)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	inner.add_child(box)
	var t := Label.new()
	t.text = String(tip["title"])
	t.add_theme_color_override("font_color", GOLD)
	t.add_theme_font_size_override("font_size", 16)
	box.add_child(t)
	box.add_child(_body(String(tip["text"])))
	for k in tip.get("keys", []):
		box.add_child(_key_row(k))
	return panel

func _body(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", 14)
	l.custom_minimum_size.x = 200
	return l

## "Pedal   KEYBOARD [P]   CONTROLLER [X]"
func _key_row(k: Array) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var lbl := Label.new()
	lbl.text = String(k[0])
	lbl.add_theme_font_size_override("font_size", 13)
	lbl.add_theme_color_override("font_color", MUTED)
	lbl.custom_minimum_size.x = 110
	row.add_child(lbl)
	row.add_child(_chip("KEYBOARD", String(k[1])))
	row.add_child(_chip("CONTROLLER", String(k[2])))
	return row

func _chip(kind: String, key: String) -> Control:
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	var l := Label.new()
	l.text = kind
	l.theme_type_variation = &"eyebrow"
	l.add_theme_font_size_override("font_size", 9)
	box.add_child(l)
	var chip := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(1.0, 0.86, 0.56, 0.14)
	sb.set_corner_radius_all(6)
	sb.border_color = Color(1.0, 0.86, 0.56, 0.5)
	sb.set_border_width_all(1)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 3
	sb.content_margin_bottom = 3
	chip.add_theme_stylebox_override("panel", sb)
	var kl := Label.new()
	kl.text = key
	kl.add_theme_font_size_override("font_size", 13)
	chip.add_child(kl)
	box.add_child(chip)
	return box
