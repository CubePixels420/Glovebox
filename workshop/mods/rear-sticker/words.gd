extends RefCounted
# Writes one or two words in the metal letters, one above the other: taller towards both ends, with long tusks at the sides. The letters are
# drawn for this (metal.png), letters.json says where each one is, and how deep a tusk has to go to reach it.

const DIR := "res://glovebox/mods/rear-sticker/"
const OWN := "GLOVE\nBOX"        # these two are a picture of their own, glovebox.png
const MOST := 14             # letters in a row
const METAL := "
// How high the metal is there is in the picture's brightness: a ridge along the middle of every blade. This is what it mirrors.
vec3 forged(sampler2D pic, vec2 uv, float lod, vec2 lean, vec3 tint) {
	vec2 px = 1.5 / vec2(textureSize(pic, 0));
	vec2 g = vec2(textureLod(pic, uv + vec2(px.x, 0.0), lod).r - textureLod(pic, uv - vec2(px.x, 0.0), lod).r, textureLod(pic, uv + vec2(0.0, px.y), lod).r - textureLod(pic, uv - vec2(0.0, px.y), lod).r);
	vec3 n = normalize(vec3(-g * 6.5, 1.0));
	float t = clamp(0.5 - n.y * 0.55 + (0.5 - uv.y) * 0.08 - n.x * 0.12 + clamp(lean.y, -0.6, 0.6) * 0.10 + lean.x * n.x * 0.35, 0.0, 1.0);
	float c = mix(0.04, 0.16, smoothstep(0.0, 0.2, t));
	c = mix(c, 0.40, smoothstep(0.2, 0.38, t));
	c = mix(c, 0.07, smoothstep(0.38, 0.47, t));
	c = mix(c, 0.66, smoothstep(0.47, 0.53, t));
	c = mix(c, 1.0, smoothstep(0.53, 0.62, t));
	c = mix(c, 0.72, smoothstep(0.62, 0.8, t));
	c = mix(c, 1.0, smoothstep(0.8, 1.0, t));
	float glint = pow(clamp(dot(n, normalize(vec3(-0.45 + lean.x * 0.9, -0.65 + lean.y * 0.6, 0.55))), 0.0, 1.0), 14.0);
	// Far off it's mostly bright, or you couldn't read it.
	c = mix(0.15 + 0.85 * c, 0.86, 0.45 * smoothstep(1.2, 3.4, lod));
	return clamp(c + glint * 1.0, 0.0, 1.2) * vec3(0.93, 0.97, 1.03) * tint;
}
"

static var _sheet: Image
static var _info := {}
static var _made := {}

static func _ready_() -> bool:
	if _sheet == null:
		var i := Image.new()
		var j: Variant = JSON.parse_string(FileAccess.get_file_as_string(DIR + "letters.json"))
		if not j is Dictionary or i.load_png_from_buffer(FileAccess.get_file_as_bytes(DIR + "metal.png")) != OK:
			return false
		_sheet = i
		_info = j
	return true

# Only what there are letters for, in one or two rows.
static func clean(t: String) -> String:
	if not _ready_():
		return ""
	var rows := PackedStringArray()
	for r in t.to_upper().split("\n"):
		var out := ""
		for c in r.strip_edges():
			if c != "_" and (_info.at as Dictionary).has(_info.same.get(c, c)):
				out += c
			elif c == " " and not out.ends_with(" "):
				out += " "
		out = out.left(MOST).strip_edges()
		if out != "" and rows.size() < 2:
			rows.append(out)
	return "\n".join(rows)

static func picture(t: String) -> ImageTexture:
	if _made.has(t):
		return _made[t]
	if t == "" or not _ready_():
		return null
	if t == OWN:
		var i := Image.new()
		if i.load_png_from_buffer(FileAccess.get_file_as_bytes(DIR + "glovebox.png")) == OK:
			i.convert(Image.FORMAT_RGBA8)
			i.generate_mipmaps()
			_made[t] = ImageTexture.create_from_image(i)
			return _made[t]
	var u: float = _info.cap
	var at: Dictionary = _info.at
	var put := []            # [where in the sheet, x, y, how wide, how tall, turned left-right]
	var back := []
	var hang := func(k: String, x: float, y: float, wide: float, tall: float, flip: bool) -> void:
		var q: Array = at["_" + k]
		back.append([q, x - (float(q[4]) + float(q[2])) * wide if flip else x + float(q[4]) * wide, y + float(q[5]) * tall, wide, tall, flip])
	var rows := t.split("\n")
	var one := rows.size() == 1
	var all_ := []
	var most := 0.0
	for i in rows.size():
		var r := rows[i]
		var n := r.length()
		var grow := 0.5 if one else 1.0 if i == 0 else 0.0
		var x := 0.0
		var o := []
		for k in n:
			if r[k] == " ":
				x += float(_info.space)
				continue
			var q: Array = at[_info.same.get(r[k], r[k])]
			var e := absf(k - (n - 1) * 0.5) / maxf((n - 1) * 0.5, 1.0)
			var tall := 1.0 + (0.3 * pow(e, 1.6) if n > 2 else 0.12 * e)
			var wide := 1.0 + (tall - 1.0) * 0.35
			o.append([q, x, wide, tall, -(tall - 1.0) * u * grow])
			x += float(q[6]) * wide
		all_.append([o, x - 0.115 * u])
		most = maxf(most, x - 0.115 * u)
	var y := 0.0
	for i in rows.size():
		var o: Array = all_[i][0]
		var w: float = all_[i][1]
		var z := 1.0 if one else minf(most * (1.0 if i == 0 else 1.04) / w, 1.45)
		var left := -w * z * 0.5
		for e: Array in o:
			put.append([e[0], left + (float(e[1]) + float(e[0][4]) * float(e[2])) * z, y + (float(e[4]) + float(e[0][5]) * float(e[3])) * z, float(e[2]) * z, float(e[3]) * z, false])
		for right: bool in [false, true]:
			var e: Array = o[-1] if right else o[0]
			var tall: float = e[3]
			var top := y - (tall - 1.0) * u * (0.5 if one else 1.0 if i == 0 else 0.0) * z
			var h := tall * z
			var list := []       # [which, which height, where its foot is, how wide, how tall]
			var s := (0.75 if not one and i == 0 else 0.9) * z
			var c := rows[i][-1] if right else rows[i][0]
			if not _info.same.get(c, c) in ["S", "C"]:          # with one in the middle these look like an E
				list.append(["side", 1, 0.48, s, s, 0.48])
			if one or i == 0:
				list.append(["up", 0, 0.13, 1.05 * z, 1.05 * z, 0.14])
			if one or i == 1:
				list.append(["low", 2, 0.9, 0.85 * z, 0.85 * z, 0.9])
				list.append(["leg", 3, 0.97, z, z * (0.8 if one else 1.0), 0.97])
			for q: Array in list:
				var deep := float(e[0][7][int(q[1]) + (4 if right else 0)]) * float(e[2]) * z
				if deep < 0.42 * u * z:
					hang.call(q[0], left + w * z - deep + 0.02 * u if right else left + deep - 0.02 * u, top + float(q[2]) * u * h - float(q[5]) * u * float(q[4]), q[3], q[4], not right)
		if o.size() % 2 == 1 and not rows[i].contains(" "):
			if i == 0:
				hang.call("top", 0.0, y, z, 0.9 * z, false)
			if i == rows.size() - 1:
				hang.call("drop", 0.0, y + u * z, z, 0.9 * z, false)
		y += u * z + 0.27 * u
	put = back + put
	var box := Rect2(put[0][1], put[0][2], 1, 1)
	for p: Array in put:
		box = box.merge(Rect2(p[1], p[2], float(p[0][2]) * p[3], float(p[0][3]) * p[4]))
	box = box.grow(3.0)
	var all := Image.create_empty(int(ceil(box.size.x)), int(ceil(box.size.y)), false, Image.FORMAT_RGBA8)
	all.fill(Color(1, 1, 1, 0))
	for p: Array in put:
		var r := _sheet.get_region(Rect2i(int(p[0][0]), int(p[0][1]), int(p[0][2]), int(p[0][3])))
		r.convert(Image.FORMAT_RGBA8)
		if p[5]:
			r.flip_x()
		if p[3] != 1.0 or p[4] != 1.0:
			r.resize(maxi(roundi(r.get_width() * float(p[3])), 1), maxi(roundi(r.get_height() * float(p[4])), 1), Image.INTERPOLATE_BILINEAR)
		all.blend_rect(r, Rect2i(Vector2i.ZERO, r.get_size()), Vector2i(roundi(p[1] - box.position.x), roundi(p[2] - box.position.y)))
	all.generate_mipmaps()
	if _made.size() > 40:
		_made.clear()
	_made[t] = ImageTexture.create_from_image(all)
	return _made[t]
