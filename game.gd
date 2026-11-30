extends Node2D

const SAVE := "user://space.cfg"
const SHIPS := [
	{"name": "عقاب", "price": 0, "color": Color("4cc9f0")},
	{"name": "شاهین", "price": 300, "color": Color("ffbe0b")},
	{"name": "سیمرغ", "price": 900, "color": Color("f72585")},
]

var d := {"coins": 0, "unlocked": 1, "ship": 0, "owned": [0], "gun": 0, "armor": 0, "sound": true}
var snd := {}
var buttons: Array = []
var page := "menu"
var sc := Vector2(720, 1280)
var pp := Vector2(360, 1000)
var shots: Array = []
var foes: Array = []
var fire: Array = []
var drops: Array = []
var parts: Array = []
var level := 1
var hp := 3
var kills := 0
var boss_out := false
var t := 0.0
var shot_t := 0.0
var spawn_t := 1.0
var safe_t := 0.0
var triple_t := 0.0

func _ready() -> void:
	randomize()
	var cfg := ConfigFile.new()
	if cfg.load(SAVE) == OK:
		d.merge(cfg.get_value("g", "data", {}), true)
	add_sound("shoot", samples(900, 300, 0.07, 0.05, false))
	add_sound("boom", samples(0, 0, 0.3, 0.25, true))
	add_sound("coin", samples(700, 1500, 0.15, 0.15, false))
	add_sound("hurt", samples(300, 60, 0.4, 0.3, false))
	var music := PackedByteArray()
	for f in [220, 262, 330, 262, 196, 247, 294, 247]:
		music.append_array(samples(f, f, 0.25, 0.04, false))
	add_sound("music", music, true)
	play("music")

func samples(f0: float, f1: float, dur: float, vol: float, noise: bool) -> PackedByteArray:
	var n := int(22050 * dur)
	var data := PackedByteArray()
	data.resize(n * 2)
	var phase := 0.0
	for i in n:
		var k := float(i) / n
		phase += lerpf(f0, f1, k) / 22050.0
		var v := randf_range(-1, 1) if noise else (1.0 if fmod(phase, 1.0) < 0.5 else -1.0)
		data.encode_s16(i * 2, int(v * vol * (1.0 - k) * 32767))
	return data

func add_sound(key: String, data: PackedByteArray, loop := false) -> void:
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = 22050
	s.data = data
	if loop:
		s.loop_mode = AudioStreamWAV.LOOP_FORWARD
		s.loop_end = data.size() / 2
	var p := AudioStreamPlayer.new()
	p.stream = s
	add_child(p)
	snd[key] = p

func play(key: String) -> void:
	if d.sound:
		snd[key].play()

func save() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("g", "data", d)
	cfg.save(SAVE)

func start(n: int) -> void:
	level = n
	page = "play"
	for list in [shots, foes, fire, drops, parts]:
		list.clear()
	pp = Vector2(sc.x / 2, sc.y - 220)
	hp = 3 + d.armor
	kills = 0
	boss_out = false
	spawn_t = 1.0
	safe_t = 1.0
	triple_t = 0.0

func quota() -> int:
	return 10 + level * 4

func _input(e: InputEvent) -> void:
	if e is InputEventScreenDrag and page == "play":
		pp = (pp + e.relative * 1.3).clamp(Vector2(40, 200), sc - Vector2(40, 60))
	elif e is InputEventScreenTouch and e.pressed:
		for b in buttons:
			if b.r.has_point(e.position):
				tap(b.id)
				break

func tap(id: String) -> void:
	var n := int(id.substr(1))
	match id:
		"levels", "shop", "menu", "pause":
			page = id
		"resume":
			page = "play"
		"retry":
			start(level)
		"next":
			start(mini(level + 1, 10))
		"sound":
			d.sound = not d.sound
			if d.sound:
				play("music")
			else:
				snd["music"].stop()
		"gun", "armor":
			var price: int = 100 * (d[id] + 1)
			if d[id] < 5 and d.coins >= price:
				d.coins -= price
				d[id] += 1
				play("coin")
		_:
			if id.begins_with("L") and n <= d.unlocked:
				start(n)
			elif id.begins_with("S"):
				if d.owned.has(n):
					d.ship = n
				elif d.coins >= SHIPS[n].price:
					d.coins -= SHIPS[n].price
					d.owned.append(n)
					d.ship = n
					play("coin")
	save()

func _process(delta: float) -> void:
	sc = get_viewport_rect().size
	t += delta
	if page == "play":
		update(delta)
	queue_redraw()

func boom(p: Vector2, color: Color, count: int) -> void:
	for i in count:
		parts.append({"p": p, "v": Vector2.from_angle(randf() * TAU) * randf_range(50, 350), "c": color, "life": 0.6})

func hurt() -> void:
	if safe_t > 0 or page != "play":
		return
	hp -= 1
	safe_t = 1.2
	play("hurt")
	Input.vibrate_handheld(150)
	boom(pp, Color.ORANGE, 20)
	if hp <= 0:
		page = "lose"
		save()

func update(delta: float) -> void:
	safe_t -= delta
	triple_t -= delta
	shot_t -= delta
	spawn_t -= delta
	if shot_t <= 0:
		shot_t = 0.28 - d.gun * 0.02
		var count: int = 3 if triple_t > 0 else d.ship + 1
		for i in count:
			var off := i - (count - 1) / 2.0
			shots.append({"p": pp + Vector2(off * 28, -40), "v": Vector2(off * 70, -1100)})
		play("shoot")
	if spawn_t <= 0 and not boss_out:
		if kills >= quota():
			boss_out = true
			var life := 50.0 + level * 35
			foes.append({"p": Vector2(sc.x / 2, -120), "type": 3, "hp": life, "max": life, "cd": 2.0, "age": 0.0})
		else:
			var type := randi() % mini(3, 1 + level / 2)
			var life := (type + 1) * (1.0 + level * 0.2)
			foes.append({"p": Vector2(randf_range(60, sc.x - 60), -60), "type": type, "hp": life, "max": life, "cd": 1.0, "age": randf() * 6})
			spawn_t = maxf(1.1 - level * 0.07, 0.4)

	for list in [shots, fire, drops, parts]:
		for i in range(list.size() - 1, -1, -1):
			var o: Dictionary = list[i]
			o.p += o.v * delta
			if o.has("life"):
				o.life -= delta
			if o.p.y < -80 or o.p.y > sc.y + 80 or o.get("life", 1.0) <= 0:
				list.remove_at(i)
	for i in range(fire.size() - 1, -1, -1):
		if fire[i].p.distance_to(pp) < 34:
			fire.remove_at(i)
			hurt()
	for i in range(drops.size() - 1, -1, -1):
		if drops[i].p.distance_to(pp) < 60:
			if drops[i].heal:
				hp = mini(hp + 1, 3 + d.armor)
			else:
				triple_t = 7.0
			drops.remove_at(i)
			play("coin")

	for i in range(foes.size() - 1, -1, -1):
		var f: Dictionary = foes[i]
		var boss: bool = f.type == 3
		var radius := 100.0 if boss else 40.0
		f.age += delta
		f.cd -= delta
		if boss:
			f.p = Vector2(sc.x / 2 + sin(f.age) * (sc.x / 2 - 130), minf(f.p.y + 120 * delta, 340))
		else:
			f.p.y += (150 + level * 12) * delta
			if f.type == 1:
				f.p.x = clampf(f.p.x + sin(f.age * 3) * 220 * delta, 40, sc.x - 40)
		if f.cd <= 0 and (boss or f.type == 2):
			f.cd = maxf(1.5 - level * 0.07, 0.7) if boss else 1.8
			var aim: Vector2 = (pp - f.p).normalized() * (330 + level * 15)
			for a in ([-0.4, -0.2, 0.0, 0.2, 0.4] if boss else [0.0]):
				fire.append({"p": f.p, "v": aim.rotated(a)})
		for j in range(shots.size() - 1, -1, -1):
			if shots[j].p.distance_to(f.p) < radius:
				shots.remove_at(j)
				f.hp -= 1.0 + d.gun * 0.5
		if f.p.distance_to(pp) < radius + 25:
			hurt()
			if not boss:
				f.hp = 0
		if f.hp <= 0:
			foes.remove_at(i)
			boom(f.p, Color.GOLD, 80 if boss else 18)
			play("boom")
			kills += 1
			d.coins += 2
			if randf() < 0.12:
				drops.append({"p": f.p, "v": Vector2(0, 200), "heal": randf() < 0.4})
			if boss and page == "play":
				d.coins += level * 30
				d.unlocked = maxi(d.unlocked, mini(level + 1, 10))
				page = "win"
				save()
		elif f.p.y > sc.y + 60:
			foes.remove_at(i)

func label(text: String, p: Vector2, size: int, color := Color.WHITE) -> void:
	draw_string(ThemeDB.fallback_font, p + Vector2(-340, size * 0.35), text, HORIZONTAL_ALIGNMENT_CENTER, 680, size, color)

func btn(id: String, text: String, y: float, color := Color("3a56d4"), x := -1.0, w := 500.0) -> void:
	var r := Rect2(sc.x / 2 - w / 2 if x < 0 else x, y, w, 100)
	draw_rect(r, color)
	draw_rect(r, Color(1, 1, 1, 0.5), false, 4)
	label(text, r.get_center(), 34)
	buttons.append({"id": id, "r": r})

func ship(p: Vector2, color: Color, s: float, dir := 1.0) -> void:
	var pts := PackedVector2Array()
	for v in [Vector2(0, -45), Vector2(14, -10), Vector2(42, 25), Vector2(12, 18), Vector2(0, 32), Vector2(-12, 18), Vector2(-42, 25), Vector2(-14, -10)]:
		pts.append(p + v * Vector2(s, s * dir))
	draw_circle(p + Vector2(0, 34 * s * dir), (9 + sin(t * 40) * 3) * s, Color.ORANGE)
	draw_colored_polygon(pts, color)
	draw_circle(p, 9 * s, Color.WHITE)

func _draw() -> void:
	buttons.clear()
	draw_rect(Rect2(Vector2.ZERO, sc), Color.from_hsv(fmod(0.62 + level * 0.07, 1.0), 0.7, 0.13))
	for i in 90:
		var depth := 1 + i % 3
		draw_circle(Vector2(fposmod(i * 137.7, sc.x), fposmod(i * 211.3 + t * depth * 60, sc.y)), depth, Color(1, 1, 1, depth * 0.25))
	var mid := sc.x / 2
	if page == "menu":
		label("نبرد ستارگان", Vector2(mid, 160), 72, Color.GOLD)
		ship(Vector2(mid, 430 + sin(t * 2) * 15), SHIPS[d.ship].color, 2.5)
		label("سکه: %d" % d.coins, Vector2(mid, 600), 36)
		btn("levels", "شروع بازی", 700)
		btn("shop", "فروشگاه", 840)
		btn("sound", "صدا: روشن" if d.sound else "صدا: خاموش", 980)
	elif page == "levels":
		label("انتخاب مرحله", Vector2(mid, 100), 56)
		for i in 10:
			var open: bool = i < d.unlocked
			btn("L%d" % (i + 1), "مرحله %d" % (i + 1) if open else "قفل", 200 + (i / 2) * 150, Color("3a56d4") if open else Color("444444"), mid - 290 + (i % 2) * 310, 270)
		btn("menu", "بازگشت", 1080)
	elif page == "shop":
		label("فروشگاه", Vector2(mid, 90), 56)
		label("سکه: %d" % d.coins, Vector2(mid, 180), 36, Color.GOLD)
		for i in 3:
			var state: String = "%d سکه" % SHIPS[i].price
			if d.owned.has(i):
				state = "انتخاب شده" if d.ship == i else "انتخاب"
			btn("S%d" % i, "%s (%d تیر) - %s" % [SHIPS[i].name, i + 1, state], 270 + i * 140, SHIPS[i].color.darkened(0.5), -1.0, 620)
		for i in 2:
			var key: String = ["gun", "armor"][i]
			var price: String = "کامل" if d[key] >= 5 else "%d سکه" % (100 * (d[key] + 1))
			btn(key, "%s %d/5 - %s" % [["قدرت تیر", "زره"][i], d[key], price], 750 + i * 140, Color("2a9d8f"), -1.0, 620)
		btn("menu", "بازگشت", 1080)
	else:
		for s in shots:
			draw_rect(Rect2(s.p - Vector2(4, 14), Vector2(8, 28)), Color("80ffdb"))
		for s in fire:
			draw_circle(s.p, 11, Color("ff4d6d"))
		for o in drops:
			draw_circle(o.p, 28, Color("38b000") if o.heal else Color("ff9e00"))
			label("+" if o.heal else "3", o.p, 36)
		for f in foes:
			var boss: bool = f.type == 3
			ship(f.p, [Color("e63946"), Color("9d4edd"), Color("f77f00"), Color("c1121f")][f.type], 3.0 if boss else 1.0, -1.0)
			if boss:
				draw_rect(Rect2(60, 150, (sc.x - 120) * maxf(f.hp / f.max, 0), 16), Color.RED)
		if safe_t <= 0 or fmod(t, 0.2) < 0.1:
			ship(pp, SHIPS[d.ship].color, 1.1)
		for q in parts:
			draw_circle(q.p, 8 * q.life, q.c)
		label("مرحله %d   جان: %d" % [level, hp], Vector2(mid, 60), 34)
		label("غول مرحله!" if boss_out else "دشمن: %d/%d" % [kills, quota()], Vector2(mid, 110), 28, Color.GOLD)
		if page == "play":
			btn("pause", "II", 30, Color(1, 1, 1, 0.15), sc.x - 110, 90)
			return
		draw_rect(Rect2(Vector2.ZERO, sc), Color(0, 0, 0, 0.7))
		var title: String = {"pause": "توقف", "win": "پیروز شدی!", "lose": "باختی!"}[page]
		if page == "win" and level == 10:
			title = "قهرمان کهکشان!"
		label(title, Vector2(mid, 450), 72, Color.GOLD)
		if page == "pause":
			btn("resume", "ادامه", 650)
		elif page == "win" and level < 10:
			btn("next", "مرحله بعد", 650)
		else:
			btn("retry", "دوباره", 650)
		btn("menu", "منو", 800)
