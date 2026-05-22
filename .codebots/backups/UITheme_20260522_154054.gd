class_name UITheme

# ── Cyberpunk Color System ─────────────────────────────────────────────────────
# Single source of truth. Dialogs reference these via UITheme.CONSTANT.

# Backgrounds
const BG_DEEP    = Color("#08060f")   # Scene deep-space background
const PANEL_BG   = Color("#0c0b1e")   # Panel / dialog background
const HEADER_BG  = Color("#100e28")   # Header / topbar background
const SECTION_BG = Color("#090818")   # Content section background

# Primary neon palette
const NEON_CYAN   = Color("#00e5ff")   # Primary accent — holographic cyan
const NEON_PINK   = Color("#ff0077")   # Write-confirm / warning accent
const NEON_PURPLE = Color("#9500ff")   # Character-select accent
const NEON_GREEN  = Color("#00ffaa")   # Add-project / success accent
const NEON_ORANGE = Color("#ff6600")   # Alert accent

# Text hierarchy
const TEXT_BRIGHT = Color("#c8e8ff")   # Primary text (near-white, cyan tint)
const TEXT_MID    = Color("#4a7090")   # Secondary / body text
const TEXT_DIM    = Color("#182535")   # Ghost / hint text

# Risk levels
const RISK_CRITICAL = Color("#ff1040")
const RISK_HIGH     = Color("#ff5500")
const RISK_MEDIUM   = Color("#ffaa00")
const RISK_LOW      = Color("#00ffaa")

# ── Font helpers ──────────────────────────────────────────────────────────────

static var _orbitron: FontFile = null

static func get_orbitron() -> FontFile:
	if _orbitron == null:
		_orbitron = load("res://assets/fonts/Orbitron.ttf") as FontFile
	return _orbitron

# Call once on the root Window to cascade Orbitron to every Label/Button in the tree.
static func apply_global_font(root_window: Window, base_size: int = 12) -> void:
	var font := get_orbitron()
	if font == null:
		return
	var t := Theme.new()
	t.default_font = font
	t.default_font_size = base_size
	root_window.theme = t

# Apply a neon-depth StyleBox to an action button (normal + hover + pressed states).
static func style_action_button(btn: Button, accent: Color) -> void:
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(accent.r * 0.06, accent.g * 0.06, accent.b * 0.06, 1.0)
	normal.border_width_left = 1; normal.border_width_right = 1
	normal.border_width_top = 1; normal.border_width_bottom = 2
	normal.border_color = accent
	normal.shadow_color = Color(accent.r, accent.g, accent.b, 0.35)
	normal.shadow_size = 4
	normal.shadow_offset = Vector2(0, 2)
	btn.add_theme_stylebox_override("normal", normal)

	var hover := StyleBoxFlat.new()
	hover.bg_color = Color(accent.r * 0.14, accent.g * 0.14, accent.b * 0.14, 1.0)
	hover.border_width_left = 1; hover.border_width_right = 1
	hover.border_width_top = 1; hover.border_width_bottom = 2
	hover.border_color = accent.lightened(0.15)
	hover.shadow_color = Color(accent.r, accent.g, accent.b, 0.55)
	hover.shadow_size = 6
	hover.shadow_offset = Vector2(0, 2)
	btn.add_theme_stylebox_override("hover", hover)

	var pressed := StyleBoxFlat.new()
	pressed.bg_color = Color(accent.r * 0.18, accent.g * 0.18, accent.b * 0.18, 1.0)
	pressed.border_width_left = 1; pressed.border_width_right = 1
	pressed.border_width_top = 2; pressed.border_width_bottom = 1
	pressed.border_color = accent
	btn.add_theme_stylebox_override("pressed", pressed)

	btn.add_theme_color_override("font_color", accent)
	btn.add_theme_color_override("font_hover_color", accent.lightened(0.2))
	btn.add_theme_color_override("font_pressed_color", accent.darkened(0.1))

# ── Readability ───────────────────────────────────────────────────────────────

## Brightens a colour just enough to stay legible on the dark indigo / deep-space
## backgrounds. Hue is preserved — only lightness is raised. Worker accent
## colours are user-picked and some (deep purple, magenta) are otherwise too
## dark to read as floating text; this guarantees a minimum contrast.
static func legible(c: Color) -> Color:
	var lum := c.get_luminance()
	if lum >= 0.5:
		return c
	var boost: float = clampf((0.5 - lum) * 1.25, 0.0, 0.62)
	var out := c.lerp(Color.WHITE, boost)
	out.a = c.a
	return out
