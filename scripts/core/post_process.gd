extends ColorRect
## Пост-обработка Cinder Front (PERF-2: разделена на обязательный и
## опциональные проходы).
##
## PostProcessRect (этот узел) — ОБЯЗАТЕЛЬНЫЙ проход: грейдинг + зерно
## (зерно блоками 2x2 px, PS2-стиль). Всегда включён, не имеет тумблера.
##
## Опциональные эффекты из Settings — КАЖДЫЙ своим узлом:
##   PostProcessChromatic — хроматическая аберрация;
##   PostProcessVignette  — виньетка;
##   PostProcessScanlines — сканлайны.
## Узел скрыт (visible = false), пока его эффект выключен, — тогда его шейдер
## не исполняет ни одного пикселя. Порядок узлов в сцене задаёт порядок
## применения: Chromatic → Vignette → Scanlines.
## vertex_snap визуально не реализуется (нет 3D-контента).

## uniform-имя Settings → имя узла-прохода в этой сцене.
const OPTIONAL_NODES := {
	"chromatic": "PostProcessChromatic",
	"vignette": "PostProcessVignette",
	"scanlines": "PostProcessScanlines",
}


func _ready() -> void:
	var settings := get_node_or_null("/root/Settings")
	if settings != null:
		apply_from_settings(settings)


## Принимает автолоад Settings или словарь с полями vignette/scanlines/chromatic.
func apply_from_settings(source) -> void:
	var parent := get_parent()
	if parent == null:
		return
	for uniform_name in OPTIONAL_NODES.keys():
		# Узлы-проходы — СОСЕДИ этого ColorRect внутри CanvasLayer PostProcess.
		var node := parent.get_node_or_null(String(OPTIONAL_NODES[uniform_name])) as ColorRect
		if node == null:
			continue
		var flag := _read_flag(source, uniform_name)
		var mat := node.material as ShaderMaterial
		if mat != null:
			mat.set_shader_parameter(uniform_name, flag)
		# Выключенный эффект не исполняет пиксели вообще.
		node.visible = flag > 0.5


func _read_flag(source, key: String) -> float:
	if source == null:
		return 0.0
	var value = null
	if source is Dictionary:
		value = source.get(key, false)
	else:
		value = source.get(key)
	return 1.0 if bool(value) else 0.0
