extends ColorRect
## Пост-обработка Cinder Front (PERF-1: разделена на два прохода).
##
## PostProcessRect (этот узел) — ОБЯЗАТЕЛЬНЫЙ проход: грейдинг + зерно,
## один сэмпл экрана, дешёвый хеш. Всегда включён.
## PostProcessOptional (соседний узел) — ОПЦИОНАЛЬНЫЕ эффекты из Settings:
## виньетка, сканлайны, хроматическая аберрация. Скрыт, пока все три
## выключены, — тогда его шейдер не исполняет ни одного пикселя.
## vertex_snap визуально не реализуется (нет 3D-контента).

const SETTINGS_UNIFORMS := ["vignette", "scanlines", "chromatic"]
const OPTIONAL_NODE := "PostProcessOptional"


func _ready() -> void:
	var settings := get_node_or_null("/root/Settings")
	if settings != null:
		apply_from_settings(settings)


## Принимает автолоад Settings или словарь с полями vignette/scanlines/chromatic.
func apply_from_settings(source) -> void:
	var optional := get_node_or_null(OPTIONAL_NODE) as ColorRect
	var optional_material := optional.material as ShaderMaterial if optional != null else null
	var any_enabled := false
	for uniform_name in SETTINGS_UNIFORMS:
		var flag := _read_flag(source, uniform_name)
		if flag > 0.5:
			any_enabled = true
		if optional_material != null:
			optional_material.set_shader_parameter(uniform_name, flag)
	if optional != null:
		optional.visible = any_enabled


func _read_flag(source, key: String) -> float:
	if source == null:
		return 0.0
	var value = null
	if source is Dictionary:
		value = source.get(key, false)
	else:
		value = source.get(key)
	return 1.0 if bool(value) else 0.0
