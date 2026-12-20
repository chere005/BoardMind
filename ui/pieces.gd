## Turned ivory and obsidian. The curved rim, neck and foot have separate reflections.
## Rasterize once with mipmaps for the board, the lobby and the small turn indicator.
extends RefCounted

const FINISH := """
<defs>
 <linearGradient id="lathe">
  <stop stop-color="{rim}"/><stop offset=".12" stop-color="{body}"/>
  <stop offset=".30" stop-color="{high}"/><stop offset=".46" stop-color="{body}"/>
  <stop offset=".82" stop-color="{shade}"/><stop offset="1" stop-color="{rim}"/>
 </linearGradient>
 <linearGradient id="gold">
  <stop stop-color="{bronze}"/><stop offset=".17" stop-color="{gold}"/>
  <stop offset=".32" stop-color="{gleam}"/><stop offset=".55" stop-color="{gold}"/>
  <stop offset=".84" stop-color="{bronze}"/><stop offset="1" stop-color="{gold}"/>
 </linearGradient>
 <radialGradient id="orb" cx=".31" cy=".24" r=".78">
  <stop stop-color="{high}"/><stop offset=".37" stop-color="{body}"/>
  <stop offset=".86" stop-color="{shade}"/><stop offset="1" stop-color="{rim}"/>
 </radialGradient>
</defs>
"""

const FOOT := """
<path d="M19 84 Q20 75 28 72 Q50 67 72 72 Q80 75 81 84 L81 88 Q81 94 50 94 Q19 94 19 88Z"/>
<path d="M19 84 Q47 89 81 84 L81 88 Q49 94 19 88Z" fill="url(#gold)" stroke-width="1"/>
<path d="M25 81 Q28 74 43 74" stroke="{high}" stroke-width="2.4" fill="none"/>
"""

const STEM := """
<path d="M25 74 C37 65 41 54 39 43 H61 C59 54 63 65 75 74 Q50 80 25 74Z"/>
<path d="M40 49 L60 49 Q57 55 40 55Z" fill="{line}" opacity=".36" stroke="none"/>
<path d="M29 45 C29 40 71 40 71 45 V48 C71 53 29 53 29 48Z" fill="url(#gold)" stroke-width="1.7"/>
"""

const HEAD := {
	"p": """
	<circle cx="50" cy="29" r="18" fill="url(#orb)"/>
	<path d="M38 25 Q40 19 46 18" stroke="{high}" stroke-width="3" fill="none"/>
	""",
	"r": """
	<path d="M29 46 L27 31 L21 26 V11 L33 10 V20 L43 19 V9 H57 V19 L67 20 V10 L79 11 V26 L73 31 L71 46 Q50 50 29 46Z"/>
	<path d="M23 26 Q50 23 77 26 L73 31 Q50 28 27 31Z" fill="url(#gold)" stroke-width="1.6"/>
	<path d="M35 34 L36 42" stroke="{high}" stroke-width="3.3"/>
	<path d="M60 43 V37 A3 3 0 0 1 66 37 V43Z" fill="{line}" stroke="none"/>
	""",
	"b": """
	<circle cx="50" cy="10" r="6" fill="url(#gold)"/>
	<path d="M35 45 C23 32 39 21 50 13 L58 19 L45 33 Q44 35 48 37 L63 24 Q76 37 65 45 Q50 42 35 45Z" fill="url(#orb)"/>
	<path d="M36 35 Q36 30 45 23" stroke="{high}" fill="none" stroke-width="3"/>
	""",
	"q": """
	<path d="M30 45 L15 19 Q37 44 32 13 Q46 42 50 9 Q54 42 68 13 Q63 44 85 19 L70 45 Q50 41 30 45Z"/>
	<path d="M30 40 Q50 35 70 40" fill="none" stroke="url(#gold)" stroke-width="4"/>
	<g fill="url(#gold)" stroke-width="1.7">
	<circle cx="15" cy="19" r="4.7"/><circle cx="32" cy="13" r="4.7"/>
	<circle cx="50" cy="9" r="5.4"/><circle cx="68" cy="13" r="4.7"/><circle cx="85" cy="19" r="4.7"/>
	</g>
	""",
	"k": """
	<path d="M46 26 V17 H38 V10 H46 V3 H54 V10 H62 V17 H54 V26Z" fill="url(#gold)"/>
	<path d="M31 46 C4 27 26 12 44 27 Q50 17 56 27 C74 12 96 27 69 46 Q50 41 31 46Z" fill="url(#orb)"/>
	<path d="M44 27 Q46 33 50 40 Q54 33 56 27 M30 42 Q50 35 70 42" fill="none"/>
	<path d="M24 31 Q25 23 36 26" stroke="{high}" stroke-width="3" fill="none"/>
	""",
	"n": """
	<path d="M22 74 C23 60 46 55 43 41 L32 46 L24 55 Q14 57 11 46 L29 21 L28 10 L40 15 L49 7 L51 14 C73 18 83 39 79 74 Q50 78 22 74Z"/>
	<path d="M50 15 C67 28 71 48 63 74 L80 74 Q85 24 50 15Z" fill="url(#orb)"/>
	<path d="M55 22 C69 31 72 45 70 60 M29 69 Q54 51 48 38" stroke="{high}" fill="none" stroke-width="3"/>
	<path d="M24 73 Q47 62 63 71 L78 75 Q51 78 24 73Z" fill="url(#gold)" stroke-width="1.3"/>
	<path d="M29 29 L40 25 Q37 34 29 29 M15 48 L20 45" fill="{line}" stroke-width="2.3"/>
	<path d="M31 20 Q52 36 46 42 M19 36 L32 46" stroke="url(#gold)" stroke-width="3.8" fill="none"/>
	<circle cx="47" cy="40" r="4" fill="url(#gold)" stroke-width="1.6"/>
	"""
}

static func make(colors: Dictionary) -> Dictionary:
	var textures := {}
	for white in [true, false]:
		var prefix := "porcelain_" if white else "obsidian_"
		var palette := {}
		for key in ["rim", "body", "high", "shade", "line"]:
			palette[key] = "#" + colors[prefix + key].to_html(false)
		for key in ["gold", "bronze", "gleam"]:
			palette[key] = "#" + colors["inlay_" + key].to_html(false)
		for piece: String in HEAD:
			var shape: String = FOOT + ("" if piece == "n" else STEM) + HEAD[piece]
			var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="320" height="320" viewBox="0 0 100 100">' + FINISH
			# Seat the shorter pawns on the same baseline as the back rank.
			var placement := 'translate(9 16) scale(.82)' if piece == "p" else ''
			svg += '<g transform="%s" stroke-linecap="round" stroke-linejoin="round">' % placement
			if not white:
				svg += '<g fill="{line}" stroke="{gleam}" stroke-width="7.5">' + shape + '</g>'
			svg += '<g fill="url(#lathe)" stroke="{line}" stroke-width="2.3">' + shape + '</g></g></svg>'
			var img := Image.new()
			var error := img.load_svg_from_string(svg.format(palette))
			assert(error == OK)
			img.generate_mipmaps()
			textures[piece.to_upper() if white else piece] = ImageTexture.create_from_image(img)
	return textures
