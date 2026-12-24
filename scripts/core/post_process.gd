extends ColorRect
## Пост-обработка Cinder Front — POST-BLIT (один проход, один шейдер).
##
## Два режима одного скрипта:
##   • БОЙ: PostRect в battle.tscn, шейдер post_process_blit.gdshader читает
##     SubViewport.texture через uniform viewport_texture (НЕ hint_screen_texture —
##     без readback экрана). UI рисуется слоем ВЫШЕ (HUD, layer=10) и постом
##     не затрагивается.
##   • МЕНЮ: автолоад PostProcess, экранный шейдер post_process.gdshader.
##
## Грейдинг (серо-жёлтый, десатурация) и плёночное зерно — ОБЯЗАТЕЛЬНЫЕ,
## захардкожены в шейдере, тумблеров нет. Плёночное зерно в автолоаде
## выключено (grain_amount = 0); зерно живёт только на фоне главного меню
## (MenuBackdropGrain в main_menu.tscn). Опциональные эффекты (виньетка,
## сканлайны, хроматическая аберрация) — uniform-IF в том же шейдере:
## выключенный эффект = дешёвая coherent-ветка; отдельных ColorRect-слоёв нет.
##
## CINDER_NO_POST=1 или --no-post (user args) — dev-диагностика: шейдер
## переходит в passthrough (блит мира без грейдинга/зерна), мир виден.

const AMOUNT_UNIFORMS := {
	"vignette": "vignette_amount",
	"scanlines": "scanlines_amount",
	"chromatic": "chromatic_amount",
}
const NO_POST_ENV := "CINDER_NO_POST"
const NO_POST_ARG := "--no-post"


func _ready() -> void:
	var settings := get_node_or_null("/root/Settings")
	if settings != null:
		apply_from_settings(settings)
	_apply_passthrough_flag()
	var mat := material as ShaderMaterial
	if mat != null:
		mat.set_shader_parameter("grain_amount", 0.0)


## Привязать текстуру 3D-мира (WorldViewport.texture). Вызывается один раз из
## battle.gd; ресурс ViewportTexture стабилен на всё время жизни сцены.
func bind_viewport(tex: Texture2D) -> void:
	var mat := material as ShaderMaterial
	if mat != null and tex != null:
		mat.set_shader_parameter("viewport_texture", tex)


## Принимает автолоад Settings или словарь с полями vignette/scanlines/chromatic.
## Логика чтения прежняя; меняется только способ применения — uniform'ы
## выставляются на СВОЙ материал (PostRect.material), а не на старый слой.
func apply_from_settings(source) -> void:
	var mat := material as ShaderMaterial
	if mat == null:
		return
	for key in AMOUNT_UNIFORMS.keys():
		mat.set_shader_parameter(String(AMOUNT_UNIFORMS[key]), _read_flag(source, key))


## Dev-флаг: CINDER_NO_POST=1 или --no-post в user args → passthrough.
func _apply_passthrough_flag() -> void:
	var mat := material as ShaderMaterial
	if mat == null:
		return
	mat.set_shader_parameter("passthrough_amount", 1.0 if _no_post_requested() else 0.0)


func _no_post_requested() -> bool:
	if OS.get_environment(NO_POST_ENV) == "1":
		return true
	for arg in OS.get_cmdline_user_args():
		if String(arg) == NO_POST_ARG:
			return true
	return false


func _read_flag(source, key: String) -> float:
	if source == null:
		return 0.0
	var value = null
	if source is Dictionary:
		value = source.get(key, false)
	else:
		value = source.get(key)
	return 1.0 if bool(value) else 0.0
