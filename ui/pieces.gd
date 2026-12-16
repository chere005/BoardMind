extends RefCounted

const HEAD := {
	"p": '<path d="M35 48Q40 44 40 40A16 16 0 1 1 60 40Q60 44 65 48Z"/>',
	"r": '<path d="M29 47L28 36L21 31V13H34V23H43V13H57V23H66V13H79V31L72 36L71 47Z"/><path d="M28 36H72M23 30H77" fill="none" stroke-width="2"/>',
	"b": '<circle cx="50" cy="12" r="6"/><path d="M33 48Q13 29 50 14Q55 16 58 19L46 34L50 37L63 22Q80 36 67 48Z"/><path d="M38 42Q50 39 62 42" fill="none" stroke-width="2"/>',
	"q": '<path d="M30 48L15 18L36 34L33 12L46 30L50 8L55 30L68 12L64 34L85 18L70 48Z"/><circle cx="15" cy="18" r="4"/><circle cx="33" cy="12" r="4"/><circle cx="50" cy="8" r="4"/><circle cx="68" cy="12" r="4"/><circle cx="85" cy="18" r="4"/><path d="M29 42Q50 37 71 42" fill="none" stroke-width="2"/>',
	"k": '<path d="M46 26V17H38V10H46V3H54V10H62V17H54V26Z"/><path d="M31 48C3 24 32 15 45 29Q50 19 55 29C68 15 97 24 69 48Z"/><path d="M45 29L50 43L55 29M31 43Q50 38 69 43" fill="none" stroke-width="2.5"/>',
	"n": '<path d="M22 75Q22 62 45 45L30 48L21 56Q10 56 11 45L30 24L28 10L40 16L48 8L51 15Q84 19 78 75Z"/><path d="M55 23Q73 31 70 62M51 39Q52 49 36 59L30 69M14 50L20 47" fill="none" stroke-width="3"/><path d="M30 31L39 28L35 33Z" fill="EDGE"/>'
}
const BODY := '<path d="M23 76Q37 66 37 49H63Q63 66 77 76Z"/><rect x="27" y="46" width="46" height="8" rx="4"/>'
const BASE := '<path d="M20 83Q19 73 28 73H72Q81 73 80 83Z"/><rect x="15" y="82" width="70" height="10" rx="4"/><path d="M23 86H77" stroke="#c19859" stroke-width="2"/>'

static func make() -> Dictionary:
	var textures := {}
	for white in [true,false]:
		var edge := "#201d21" if white else "#0a1118"
		var tones := ["#c6aa79","#fffef2","#fff5d9","#ccae80"] if white else ["#131d26","#485665","#202a35","#0b1119"]
		var gradient := '<defs><linearGradient id="g"><stop stop-color="%s"/><stop offset=".3" stop-color="%s"/><stop offset=".62" stop-color="%s"/><stop offset="1" stop-color="%s"/></linearGradient></defs>' % tones
		for p: String in HEAD:
			var shape: String = HEAD[p] + ("" if p == "n" else BODY) + BASE
			var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="256" height="256" viewBox="0 0 100 100">' + gradient
			if not white:
				svg += '<g stroke="#e6d4ae" stroke-width="6" stroke-linejoin="round">' + shape + '</g>'
			svg += '<g fill="url(#g)" stroke="%s" stroke-width="3.1" stroke-linejoin="round">' % edge + shape + '</g></svg>'
			var img := Image.new()
			var error := img.load_svg_from_string(svg.replace("EDGE",edge))
			assert(error == OK)
			img.generate_mipmaps()
			textures[p.to_upper() if white else p] = ImageTexture.create_from_image(img)
	return textures
