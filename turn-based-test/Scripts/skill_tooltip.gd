class_name SkillTooltip
extends CanvasLayer
## Compact hover tooltip for ability buttons. Install with one line in CombatUI:
##     SkillTooltip.install(self)
## Shows name, type, description (damage multipliers / bypass / buffs highlighted),
## a prominent DMG chip, CD, range and mechanic tags. Mouse-filter IGNORE so
## clicks pass straight through to the button.

const DELAY := 0.10
const CARD_W := 250.0

const C_BG := Color(0.10, 0.085, 0.07, 0.98)
const C_BORDER := Color(0.83, 0.62, 0.24)
const C_TITLE := Color(0.98, 0.86, 0.55)
const C_BODY := Color(0.90, 0.87, 0.80)
const C_MUTED := Color(0.74, 0.68, 0.57)
const C_CHIP_BG := Color(0.19, 0.16, 0.12, 1.0)
const C_AMBER := Color(0.95, 0.72, 0.30)
const C_GREEN := Color(0.55, 0.82, 0.45)
const C_BLUE := Color(0.50, 0.72, 0.95)
const C_PURPLE := Color(0.78, 0.60, 0.95)
const C_GRAY := Color(0.70, 0.68, 0.64)
const C_DMG := Color(1.00, 0.64, 0.22)   # damage multiplier
const C_BYPASS := Color(0.96, 0.46, 0.44) # armor bypass %
const C_BUFF := Color(0.58, 0.84, 0.48)   # +Armor / +ATK

var _host: Node = null
var _panel: PanelContainer
var _content: VBoxContainer
var _timer: Timer
var _hover_btn: Button = null
var _tween: Tween = null
var _re: RegEx


static func install(host: Node) -> SkillTooltip:
	if host.has_node("SkillTooltip"):
		return host.get_node("SkillTooltip") as SkillTooltip
	var t := SkillTooltip.new()
	t.name = "SkillTooltip"
	host.add_child(t)
	return t


func _ready() -> void:
	layer = 100
	_host = get_parent()
	_re = RegEx.new()
	_re.compile("(\\d+(?:\\.\\d+)?x)|(\\d+%)|(\\+\\d+\\s*(?:Armor|ATK|Move|Initiative))")
	_build_shell()

	_timer = Timer.new()
	_timer.wait_time = DELAY
	_timer.one_shot = true
	_timer.timeout.connect(_on_delay_timeout)
	add_child(_timer)

	get_tree().node_added.connect(_on_node_added)
	var tm := get_tree().get_first_node_in_group("turn_manager")
	if tm and tm.has_signal("turn_changed"):
		tm.turn_changed.connect(_on_turn_changed)
	_wire_existing(_host)


func _build_shell() -> void:
	_panel = PanelContainer.new()
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.visible = false
	_panel.z_index = 100
	var sb := StyleBoxFlat.new()
	sb.bg_color = C_BG
	sb.border_color = C_BORDER
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 9
	sb.content_margin_bottom = 9
	sb.shadow_color = Color(0, 0, 0, 0.5)
	sb.shadow_size = 6
	_panel.add_theme_stylebox_override("panel", sb)
	add_child(_panel)

	_content = VBoxContainer.new()
	_content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_content.add_theme_constant_override("separation", 5)
	_panel.add_child(_content)


# --- wiring -----------------------------------------------------------------

func _wire_existing(node: Node) -> void:
	if node is Button:
		_wire_button(node as Button)
	for c in node.get_children():
		_wire_existing(c)


func _on_node_added(node: Node) -> void:
	if node is Button and _host != null and _host.is_ancestor_of(node):
		_wire_button.call_deferred(node as Button)


func _on_turn_changed(_is_player_turn: bool) -> void:
	_hide()
	_wire_existing.call_deferred(_host)


func _wire_button(btn: Button) -> void:
	if not is_instance_valid(btn) or btn.has_meta("stt_wired"):
		return
	btn.set_meta("stt_wired", true)
	btn.mouse_entered.connect(_on_enter.bind(btn))
	btn.mouse_exited.connect(_on_exit.bind(btn))


# --- hover lifecycle --------------------------------------------------------

func _on_enter(btn: Button) -> void:
	_hover_btn = btn
	_timer.start()


func _on_exit(btn: Button) -> void:
	if _hover_btn == btn:
		_hover_btn = null
		_timer.stop()
		_hide()


func _on_delay_timeout() -> void:
	if _hover_btn == null or not is_instance_valid(_hover_btn):
		return
	var info := _resolve(_hover_btn)
	if info.is_empty():
		return
	_build_card(info["skill"], info["basic"])
	_panel.reset_size()
	await get_tree().process_frame
	if _hover_btn == null or not is_instance_valid(_hover_btn):
		return
	_place_near(_hover_btn)
	_panel.modulate.a = 0.0
	_panel.visible = true
	if _tween and _tween.is_valid():
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(_panel, "modulate:a", 1.0, 0.10)


func _hide() -> void:
	if _tween and _tween.is_valid():
		_tween.kill()
	_panel.visible = false


# --- resolve which skill a button represents --------------------------------

func _resolve(btn: Button) -> Dictionary:
	# 🆕 Прямая ссылка через мета-ключ (combat_ui устанавливает его на каждой кнопке)
	if btn.has_meta("skill_ref"):
		return {"skill": btn.get_meta("skill_ref"), "basic": false}
	if btn.has_meta("basic_attack"):
		return {"skill": null, "basic": true}

	# Fallback: поиск по тексту (для старых кнопок)
	var text := btn.text.strip_edges()
	var lookup := _skill_lookup()
	for skill_name in lookup:
		if text == skill_name or text.ends_with(skill_name):
			return {"skill": lookup[skill_name], "basic": false}
	var low := text.to_lower()
	if "attack" in low or "атак" in low or "удар" in low:
		return {"skill": null, "basic": true}
	return {}


func _skill_lookup() -> Dictionary:
	var out: Dictionary = {}
	var tm := get_tree().get_first_node_in_group("turn_manager")
	if tm == null:
		return out
	var pools: Array = []
	if tm.get("friendly_actors") != null:
		pools.append(tm.get("friendly_actors"))
	if tm.get("enemy_actors") != null:
		pools.append(tm.get("enemy_actors"))
	for pool in pools:
		for a in pool:
			if is_instance_valid(a) and a.class_data != null:
				for s in a.class_data.skills:
					if s != null:
						out[s.display_name] = s
	return out


# --- card content -----------------------------------------------------------

func _build_card(skill: SkillData, is_basic: bool) -> void:
	# Free immediately (not queue_free) so the container's minimum size is
	# recomputed from the NEW content only — no leftover empty space.
	for c in _content.get_children():
		_content.remove_child(c)
		c.free()

	var title := "Basic Attack" if is_basic else skill.display_name
	var badge := _badge(skill, is_basic)

	var header := HBoxContainer.new()
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_theme_constant_override("separation", 8)
	_content.add_child(header)
	var name_lbl := _label(title, 15, C_TITLE, true)
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(name_lbl)
	header.add_child(_chip(badge["text"], badge["color"]))

	var raw := "Standard weapon strike: 1.0x ATK physical damage to one target within your attack shape. Does not end your turn early." if is_basic else skill.description
	var desc := RichTextLabel.new()
	desc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	desc.bbcode_enabled = true
	desc.fit_content = true
	desc.scroll_active = false
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.custom_minimum_size = Vector2(CARD_W, 0)
	desc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	desc.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	desc.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	desc.add_theme_color_override("default_color", C_BODY)
	desc.add_theme_font_size_override("normal_font_size", 12)
	desc.add_theme_font_size_override("bold_font_size", 12)
	desc.text = _highlight(raw)
	_content.add_child(desc)

	var stats := HBoxContainer.new()
	stats.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stats.add_theme_constant_override("separation", 6)
	_content.add_child(stats)
	var dmg := _damage_text(skill, is_basic)
	if dmg != "":
		stats.add_child(_chip(dmg, C_DMG))
	stats.add_child(_chip("CD: " + ("—" if is_basic else str(skill.cooldown)), C_MUTED))
	stats.add_child(_chip(_range_text(skill, is_basic), C_BLUE))

	var tags := _tags(skill, is_basic)
	if not tags.is_empty():
		var tag_row := HBoxContainer.new()
		tag_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tag_row.add_theme_constant_override("separation", 6)
		_content.add_child(tag_row)
		for t in tags:
			tag_row.add_child(_chip(t["text"], t["color"]))


## Bold + colour every damage multiplier, bypass percentage and stat buff.
func _highlight(text: String) -> String:
	var out := ""
	var last := 0
	for m in _re.search_all(text):
		out += text.substr(last, m.get_start() - last)
		var tok := m.get_string()
		var col := C_DMG
		if tok.ends_with("%"):
			col = C_BYPASS
		elif tok.begins_with("+"):
			col = C_BUFF
		out += "[b][color=#%s]%s[/color][/b]" % [col.to_html(false), tok]
		last = m.get_end()
	out += text.substr(last)
	return out


func _damage_text(skill: SkillData, is_basic: bool) -> String:
	if is_basic:
		return "DMG: 1.0x"
	var mult := 0.0
	var hits := 1
	var bypass := 0.0
	for e in skill.effects:
		if e is DamageEffect:
			mult = e.damage_multiplier
			hits = e.hit_count
			bypass = e.armor_bypass_percent
		elif e is DamageAndSlowEffect:
			mult = e.damage_multiplier
		elif e is DisarmEffect:
			mult = e.damage_multiplier
			bypass = e.armor_bypass_percent
		elif e is HookEffect:
			mult = e.damage_multiplier
		elif e is ShieldBashEffect:
			mult = e.damage_multiplier
			bypass = e.armor_bypass_percent
		elif e is ThrustAndStanceEffect:
			mult = e.damage_multiplier
			bypass = e.armor_bypass_percent
		elif e is OverwatchEffect:
			mult = e.damage_multiplier
	if mult <= 0.0:
		return ""
	var s := "DMG: " + _fmt(mult) + "x"
	if hits > 1:
		s += " ×" + str(hits)
	if bypass > 0.0:
		s += " · " + str(int(round(bypass * 100.0))) + "% bypass"
	return s


func _fmt(v: float) -> String:
	var s := "%.2f" % v
	s = s.rstrip("0")
	if s.ends_with("."):
		s += "0"
	return s


func _badge(skill: SkillData, is_basic: bool) -> Dictionary:
	if is_basic:
		return {"text": "BASIC", "color": C_GRAY}
	if _is_move_style(skill):
		return {"text": "MOVE", "color": C_BLUE}
	if not skill.requires_target:
		return {"text": "STANCE", "color": C_PURPLE}
	return {"text": "ACTIVE", "color": C_AMBER}


func _tags(skill: SkillData, is_basic: bool) -> Array:
	var out: Array = []
	if is_basic:
		return out
	if skill.ends_attack_phase:
		out.append({"text": "Ends Attack phase", "color": C_AMBER})
	if not skill.blocked_by_disarm:
		out.append({"text": "Ignores Disarm", "color": C_GREEN})
	if not skill.requires_target:
		if _is_move_style(skill):
			out.append({"text": "Tile target", "color": C_BLUE})
		else:
			out.append({"text": "Self-cast", "color": C_BLUE})
	return out


func _range_text(skill: SkillData, is_basic: bool) -> String:
	if is_basic:
		var r := _basic_range()
		return "Range: " + ("Adjacent" if r <= 1 else str(r))
	if _is_move_style(skill):
		return "Dash: up to 2 tiles"
	if not skill.requires_target:
		return "Zone: " + str(skill.cast_range)
	var lo := skill.min_range
	var hi := skill.cast_range
	if hi <= 1 and lo <= 1:
		return "Range: Adjacent"
	if lo == hi:
		return "Range: " + str(hi)
	return "Range: " + str(lo) + "–" + str(hi)


func _basic_range() -> int:
	var tm := get_tree().get_first_node_in_group("turn_manager")
	if tm == null or tm.get("current_actor") == null:
		return 1
	var a = tm.get("current_actor")
	var pattern = a.current_basic_attack_pattern
	if pattern == null:
		return 1
	var m := 0
	for o in pattern.relative_cells:
		m = maxi(m, absi(o.x) + absi(o.y))
	return maxi(m, 1)


func _is_move_style(skill: SkillData) -> bool:
	for e in skill.effects:
		if e is IroncladAdvanceEffect:
			return true
	return false


# --- ui helpers -------------------------------------------------------------

func _label(text: String, size: int, color: Color, bold: bool) -> Label:
	var l := Label.new()
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if bold:
		l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.6))
		l.add_theme_constant_override("outline_size", 3)
	return l


func _chip(text: String, color: Color) -> PanelContainer:
	var p := PanelContainer.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = C_CHIP_BG
	sb.border_color = Color(color.r, color.g, color.b, 0.6)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(4)
	sb.content_margin_left = 6
	sb.content_margin_right = 6
	sb.content_margin_top = 2
	sb.content_margin_bottom = 2
	p.add_theme_stylebox_override("panel", sb)
	p.add_child(_label(text, 10, color, false))
	return p


func _place_near(btn: Button) -> void:
	_panel.reset_size()
	var sz := _panel.get_combined_minimum_size()
	_panel.size = sz
	var r := btn.get_global_rect()
	var vp := get_viewport().get_visible_rect().size
	var x := r.position.x
	var y := r.position.y - sz.y - 8.0
	if y < 6.0:
		y = r.position.y + r.size.y + 8.0
	x = clampf(x, 6.0, vp.x - sz.x - 6.0)
	y = clampf(y, 6.0, vp.y - sz.y - 6.0)
	_panel.position = Vector2(x, y)
