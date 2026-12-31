extends "res://addons/tld_items/tld_hud.gd"
# The game's own code can store and show as many as there are, but its keys only reach the first four. To pick one after that, they
# trade places with the first four for a moment, so everything the game does with a slot (hoses, the left hand) also happens here.

const OWN := SLOTS
const MOST := 4
const KEY := "glovebox_extra_slots"
const NONE := "[[], -1]"

static var extra := 1
static var _keys_page: Array = []

var _four := {}             # host: what each guest has in the first four, [paths, selected]
var _more := {}             # and in the rest, [paths, selected or -1]
var _more_told := NONE
var _more_t := 0.0
var _look_t := 0.0

static func action(i: int) -> StringName:
	return StringName("tld_slot_%d" % (OWN + i + 1))

func _ready() -> void:
	super()
	for i in MOST:
		InputSetup.add_action(action(i), [InputSetup.key((KEY_1 + OWN + i) as Key)])
		InputSetup.set_label(action(i), "Slot %d" % (OWN + i + 1))
	_how_many()
	Net.big_message.connect(_heard)
	Net.player_left.connect(func(peer: int) -> void:
		_four.erase(peer)
		_more.erase(peer))

# The controls page lists them right after the first four. The game sets that page up again now and then.
func _list_keys() -> void:
	if not _keys_page.is_empty() and is_same(InputSetup.layout(), _keys_page):
		return
	var page := InputSetup.layout().duplicate(true)
	for section: Array in page:
		var at := (section[2] as Array).find(Controls.SLOTS[-1])
		if at >= 0 and not (section[2] as Array).has(action(0)):
			for i in MOST:
				(section[2] as Array).insert(at + 1 + i, action(i))
			_keys_page = page
			InputSetup.set_layout(page, Controls.ALSO)
			return

func _there(i: int) -> bool:
	return i < slots.size() and is_instance_valid(slots[i])

# --- How many there are ---

func _how_many() -> void:
	if on_body:
		return                   # in VR they hang on your body, and there are four of those
	var want := OWN + clampi(extra, 0, MOST)
	var was := slots.size()
	if was < want:
		slots.resize(want)
	while slots.size() > want:
		var last := slots.size() - 1
		if _there(last) or _missing.has(last):
			break
		if selected == last:
			# Your empty hand is on the one that goes. Move to another empty one, or wait until you do it yourself.
			var free := range(want).filter(func(i: int) -> bool: return not _there(i))
			if free.is_empty() or interactor == null or interactor.held:
				break
			select(free[0])
		slots.resize(last)
	if slots.size() != was:
		_slots_view.queue_redraw()

func _process(dt: float) -> void:
	super(dt)
	for i in range(OWN, slots.size()):
		if slots[i] != null and not is_instance_valid(slots[i]):
			slots[i] = null
			_slots_view.queue_redraw()
	if not on_body and slots.size() != OWN + clampi(extra, 0, MOST):
		_how_many()
	_look_t -= dt
	if _look_t <= 0.0:
		_look_t = 1.0
		_list_keys()

# --- Trading places ---

# `filler` stands in the places there aren't, so that nothing is put there.
func _trade(filler: Object = null) -> int:
	var n := slots.size()
	slots.resize(OWN * 2)
	for i in range(n, OWN * 2):
		slots[i] = filler
	slots = slots.slice(OWN) + slots.slice(0, OWN)
	selected = (selected + OWN) % (OWN * 2)
	return n

func _trade_back(n: int) -> void:
	slots = slots.slice(OWN) + slots.slice(0, OWN)
	slots.resize(n)
	selected = (selected + OWN) % (OWN * 2)

func select(i: int) -> void:
	if i < OWN or on_body:
		super(i)
	elif i < slots.size():
		var n := _trade()
		super(i - OWN)
		_trade_back(n)

func _unhandled_input(event: InputEvent) -> void:
	for i in 0 if on_body else slots.size() - OWN:
		if event.is_action_pressed(action(i), false):
			select(OWN + i)
			get_viewport().set_input_as_handled()
			return
	super(event)

# --- Saving ---

# Without this mod only the first four count. Then the hand should be on an empty one of those if there is one.
func _stand_in() -> int:
	for i in OWN:
		if not _there(i):
			return i
	return 0

# The first four are saved as always, so a save also works without the mod: what's in the others then lies at your feet.
func save_data() -> Dictionary:
	var d := super()
	if on_body:
		return d
	var all: Array = d.slots
	var rest := all.slice(OWN)
	d.slots = all.slice(0, OWN)
	if selected >= OWN or rest.any(func(p: String) -> bool: return p != ""):
		d["more"] = rest
		d["more_selected"] = selected if selected >= OWN else -1
	if selected >= OWN:
		d.selected = _stand_in()
	return d

func _before_save() -> void:
	super()
	for i in range(OWN, slots.size()):
		if i != selected:
			_bring(slots[i], interactor.controller if interactor else null)

func load_data(d: Dictionary) -> void:
	if d.get("more") is Array:
		d = d.duplicate()
		var all: Array = (d.get("slots", []) as Array).duplicate()
		all.resize(OWN)
		d["slots"] = (all + (d.more as Array)).slice(0, OWN + MOST).map(func(p: Variant) -> String: return str(p) if p != null else "")
		if int(d.get("more_selected", -1)) >= OWN:
			d["selected"] = int(d.more_selected)
	super(d)

func _restore_slots(list: Variant, sel: int, tab := false) -> void:
	if not list is Array or (sel < OWN and not (list as Array).slice(OWN).any(func(p: Variant) -> bool: return str(p) != "")):
		super(list, sel, tab)
		return
	for i in 3:
		await get_tree().physics_frame
	if not is_inside_tree() or interactor == null:
		return
	if interactor.held:
		_switching = true
		interactor.drop()
		_switching = false
	var paths := (list as Array).slice(0, OWN + MOST)
	slots.resize(maxi(slots.size(), clampi(maxi(paths.size(), sel + 1), OWN, OWN + MOST)))
	selected = clampi(sel, 0, slots.size() - 1)
	var late := {}
	for i in paths.size():
		var path := str(paths[i])
		var b := get_tree().current_scene.get_node_or_null(NodePath(path)) as RigidBody3D if path != "" else null
		slots[i] = b
		if b == null and path != "":
			late[i] = path
		elif b and i != selected:
			_put_away(b)
	_missing = late
	if _there(selected):
		_into_hands(slots[selected], tab)
	_slots_view.queue_redraw()
	if not late.is_empty():
		_late_slots(late, 0, tab)

# --- Playing together ---

# The host remembers what guests carry. A host without this mod turns down more than four, so the rest is told apart from those.
func _tell_slots(dt: float) -> void:
	if not Net.is_connected_session() or Net.is_hosting() or on_body:
		_more_told = NONE
		super(dt)
		return
	var all := slots
	var sel := selected
	slots = all.slice(0, OWN)
	if sel >= OWN:
		selected = _stand_in()
	super(dt)
	slots = all
	selected = sel
	_more_t += dt
	if _more_t < TELL_EVERY:
		return
	var scene := get_tree().current_scene
	var list := []
	for b: Variant in slots.slice(OWN):
		list.append(str(scene.get_path_to(b)) if scene and is_instance_valid(b) and (b as Node).is_inside_tree() else "")
	while not list.is_empty() and list[-1] == "":
		list.pop_back()
	var what := [list, selected if selected >= OWN else -1]
	if str(what) == _more_told and (_more_t < TELL_AGAIN or _more_told == NONE):
		return
	_more_told = str(what)
	_more_t = 0.0
	Net.send_big(1, KEY, what)

func _heard(sender: int, kind: String, value: Variant) -> void:
	if kind != KEY or not Net.is_hosting() or not Net.players.has(sender) or not value is Array or (value as Array).size() != 2:
		return
	if not value[0] is Array or not value[1] is int or (value[0] as Array).size() > MOST or not (value[0] as Array).all(func(p: Variant) -> bool: return p is String):
		return
	_more[sender] = [value[0], int(value[1])]
	_put_together(sender)

@rpc("any_peer", "call_remote", "reliable")
func _my_slots(list: Array, sel: int) -> void:
	super(list, sel)
	var peer := multiplayer.get_remote_sender_id()
	if _theirs.has(peer) and list.size() <= OWN:
		_four[peer] = _theirs[peer]
		_put_together(peer)

func _put_together(peer: int) -> void:
	if not _four.has(peer) or not _more.has(peer):
		return
	var first: Array = (_four[peer][0] as Array).duplicate()
	first.resize(OWN)
	var sel := int(_more[peer][1])
	_theirs[peer] = [(first + (_more[peer][0] as Array)).map(func(p: Variant) -> String: return str(p) if p != null else ""),
			sel if sel >= OWN and sel < OWN + MOST else int(_four[peer][1])]
