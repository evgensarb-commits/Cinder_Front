extends ColorRect
## Пост-обработка меню. Грейдинг и зерно живут в шейдере и всегда включены.
## Здесь только опциональные эффекты из Settings: виньетка, сканлайны, аберрация.
## vertex_snap визуально не реализуется (нет 3D-контента).

const SETTINGS_UNIFORMS := ["vignette", "scanlines", "chromatic"]


func _ready() -> void:
	var settings := get_node_or_null("/root/Settings")
	if settings != null:
		apply_from_settings(settings)


## Принимает автолоад Settings или словарь с полями vignette/scanlines/chromatic.
func apply_from_settings(source) -> void:
	var shader_material := material as ShaderMaterial
	if shader_material == null:
		return
	for uniform_name in SETTINGS_UNIFORMS:
		shader_material.set_shader_parameter(uniform_name, _read_flag(source, uniform_name))


func _read_flag(source, key: String) -> float:
	if source == null:
		return 0.0
	var value = null
	if source is Dictionary:
		value = source.get(key, false)
	else:
		value = source.get(key)
	return 1.0 if bool(value) else 0.0