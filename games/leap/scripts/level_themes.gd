class_name LevelThemes
extends RefCounted
## The palettes that dress a level. The ground, its grass cap and the backdrop
## silhouettes are drawn near white and tinted with these, so six levels share
## one set of textures and still look like six places.

const DEFAULT := "meadow"
## Colour roles: the sky's top and bottom, the far and near silhouettes, the
## clouds, the ground's body and the cap on top of it.
const THEMES: Dictionary[String, Dictionary] = {
	"meadow":
	{
		"sky_top": Color(0.36, 0.62, 0.94),
		"sky_bottom": Color(0.78, 0.9, 0.98),
		"far": Color(0.56, 0.74, 0.86),
		"near": Color(0.4, 0.66, 0.56),
		"cloud": Color(1.0, 1.0, 1.0, 0.9),
		"ground": Color(0.62, 0.47, 0.36),
		"cap": Color(0.42, 0.8, 0.36),
	},
	"sunset":
	{
		"sky_top": Color(0.33, 0.24, 0.5),
		"sky_bottom": Color(0.98, 0.62, 0.42),
		"far": Color(0.72, 0.42, 0.5),
		"near": Color(0.46, 0.28, 0.42),
		"cloud": Color(1.0, 0.82, 0.7, 0.85),
		"ground": Color(0.5, 0.36, 0.4),
		"cap": Color(0.94, 0.66, 0.3),
	},
	"cavern":
	{
		"sky_top": Color(0.07, 0.07, 0.14),
		"sky_bottom": Color(0.16, 0.13, 0.26),
		"far": Color(0.2, 0.18, 0.34),
		"near": Color(0.13, 0.12, 0.24),
		"cloud": Color(0.4, 0.36, 0.6, 0.0),
		"ground": Color(0.42, 0.4, 0.56),
		"cap": Color(0.52, 0.76, 0.84),
	},
	"frost":
	{
		"sky_top": Color(0.3, 0.46, 0.72),
		"sky_bottom": Color(0.84, 0.92, 0.98),
		"far": Color(0.7, 0.82, 0.94),
		"near": Color(0.52, 0.68, 0.86),
		"cloud": Color(1.0, 1.0, 1.0, 0.8),
		"ground": Color(0.56, 0.66, 0.82),
		"cap": Color(0.96, 0.98, 1.0),
	},
	"forge":
	{
		"sky_top": Color(0.12, 0.06, 0.08),
		"sky_bottom": Color(0.46, 0.16, 0.1),
		"far": Color(0.36, 0.14, 0.12),
		"near": Color(0.22, 0.09, 0.1),
		"cloud": Color(0.9, 0.4, 0.2, 0.25),
		"ground": Color(0.4, 0.34, 0.36),
		"cap": Color(0.96, 0.52, 0.22),
	},
	"skyline":
	{
		"sky_top": Color(0.2, 0.3, 0.66),
		"sky_bottom": Color(0.72, 0.8, 0.98),
		"far": Color(0.9, 0.92, 1.0),
		"near": Color(0.8, 0.84, 0.98),
		"cloud": Color(1.0, 1.0, 1.0, 0.95),
		"ground": Color(0.6, 0.56, 0.74),
		"cap": Color(0.98, 0.84, 0.4),
	},
}


## Names of every theme, in alphabetical order.
static func names() -> PackedStringArray:
	var result := PackedStringArray(THEMES.keys())
	result.sort()
	return result


## True when [param theme_name] is a theme.
static func has(theme_name: String) -> bool:
	return THEMES.has(theme_name)


## The palette called [param theme_name], or the default one when the name is
## unknown, so a typo in a level file gives a wrongly coloured level and not a
## crash.
static func palette(theme_name: String) -> Dictionary:
	return THEMES[theme_name] if THEMES.has(theme_name) else THEMES[DEFAULT]
