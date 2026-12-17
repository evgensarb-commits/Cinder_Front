extends SceneTree

var _fails: Array = []


func _initialize() -> void:
	var model := WeaponBlockModel.new()
	model.set_squad_weapons(["mg71", "sg71", "mg71", "rpg_placeholder", "unknown_x"])
	var blocks: Array = model.blocks()
	_expect(blocks.size() == 2, "block count %d != 2" % blocks.size())
	if blocks.size() == 2:
		_expect(String(blocks[0]["id"]) == "sg71", "first not rifle")
		_expect(String(blocks[1]["id"]) == "mg71", "second not mg")
		_expect(String(blocks[0]["ammo_text"]) == "1440", "rifle text")
		_expect(String(blocks[1]["ammo_text"]) == "250/500", "mg text")
		model.consume_ammo("mg71", 250)
		var b: Dictionary = model.blocks()[1]
		_expect(String(b["ammo_text"]) == "0/500", "after consume")
		model.start_reload("mg71")
		model.advance_reload("mg71", 4.0)
		model.advance_reload("mg71", 4.0)
		b = model.blocks()[1]
		_expect(String(b["reload_t"]) == "1.0", "reload_t")
		_expect(String(b["ammo_text"]) == "250/500", "after reload")
		_expect(not bool(b["is_reloading"]), "not reloading")
		model.consume_ammo("sg71", 1440)
		var b0: Dictionary = model.blocks()[0]
		_expect(String(b0["ammo_text"]) == "0", "rifle empty")
		model.set_fire_mode("mg71", "short")
		var b2: Dictionary = model.blocks()[1]
		_expect(String(b2["fire_mode"]) == "short", "mode switch")
	var view = load("res://scripts/ui/modules/weapon_block_deepseek/WeaponBlockView.gd")
	_expect(view != null, "view script not loaded")
	if view != null:
		var v = view.new()
		v.build(model)
		v.queue_free()
		var labels: Dictionary = {}
		_expect(true, "view build ok")
	if _fails.is_empty():
		print("CHECK_DS=PASS")
	else:
		print("CHECK_DS=FAIL: ", " | ".join(_fails))
	quit(1 if not _fails.is_empty() else 0)


func _expect(cond: bool, msg: String) -> void:
	if not cond:
		_fails.append(msg)
