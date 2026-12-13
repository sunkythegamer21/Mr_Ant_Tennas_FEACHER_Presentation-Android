class_name Prewarm
extends RefCounted
## Gets rid of first-use hitches (very noticeable on phones in a rhythm game).
##  - startup(): background-loads transitions and small sounds the songs load() in the middle of playing
##  - song(): called when a song scene starts; keeps those resources alive and renders every rating / combo
##    particle once (tiny and almost transparent) so their shaders, buffers and textures are ready before the first hit.

const COMMON: Array[String] = [
	"res://deltamod/deltamod/assets/sounds/snd_hurt1.wav",
	"res://deltamod/deltamod/assets/sounds/snd_heal_c.wav",
	"res://deltamod/deltamod/assets/sounds/snd_ominous_cancel.wav",
	"res://deltamod/deltamod/playable_songs/feacher/resources/snd_weaponpull.wav",
	"res://deltamod/deltamod/assets/resources/tenna_attack_decal.tres",
	"res://deltamod/deltamod/assets/resources/berdly_attack_decal.tres",
	"res://deltamod/deltamod/assets/resources/knight_attack_decal.tres",
	"res://deltamod/deltamod/assets/game/heal_particles.tscn",
	"res://deltamod/deltamod/assets/scenes/gameovers/general/gameover_common.tscn",
]

const RATINGS: Array[String] = ["sick", "good", "bad", "shit", "miss", "fc_sick", "fc_good", "fc_bad", "fc_shit"]

static var _requested: bool = false
static var _held: Array = []


static func startup() -> void:
	if _requested:
		return
	_requested = true
	for k in Constants.TRANSITIONS:
		_request(Constants.TRANSITIONS[k])
	for p in COMMON:
		_request(p)


static func _request(path: String) -> void:
	if ResourceLoader.exists(path):
		ResourceLoader.load_threaded_request(path)


static func _collect() -> void:
	var paths: Array = Constants.TRANSITIONS.values() + COMMON
	for p in paths:
		if ResourceLoader.exists(p) and ResourceLoader.load_threaded_get_status(p) != ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			var r = ResourceLoader.load_threaded_get(p)
			if r and not _held.has(r):
				_held.append(r)


## Call from a song scene once its playstate is ready.
static func song(song_node: BasicSong) -> void:
	startup()
	_collect()
	var skin: UISkin = song_node.playstate.ui_skin if song_node.playstate else null
	if not skin or not song_node.rating_node or not song_node.combo_numbers_node:
		return

	var holder := Node2D.new()
	holder.position = Vector2(4, 4)
	holder.scale = Vector2(0.02, 0.02)
	holder.modulate.a = 0.02
	holder.z_index = -100
	song_node.add_child(holder)

	var names: Array[String] = []
	for r in RATINGS:
		names.append(r)
	var digit_names: Array[String] = []
	for d in 10:
		digit_names.append(str(d))
		digit_names.append("fc_" + str(d))

	for n in names:
		if skin.rating_texture and skin.rating_texture.has_animation(n):
			var inst: GPUParticles2D = song_node.rating_node.instantiate()
			inst.ui_skin = skin
			inst.animation = n
			holder.add_child(inst)
	for n in digit_names:
		if skin.numbers_texture and skin.numbers_texture.has_animation(n):
			var inst: GPUParticles2D = song_node.combo_numbers_node.instantiate()
			inst.ui_skin = skin
			inst.animation = n
			holder.add_child(inst)

	# let a few frames render them, then clean up
	var tree := song_node.get_tree()
	for i in 4:
		await tree.process_frame
	if is_instance_valid(holder):
		holder.queue_free()
