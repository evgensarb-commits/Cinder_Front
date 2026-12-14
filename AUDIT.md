# AUDIT — доказательный аудит репозитория Cinder Front

HEAD на момент аудита: `63d24ed` (POST-BLIT). Рабочее дерево на старте аудита: чистое.
Область: `scripts/`, `scenes/`, `data/`, `assets/`, `maps/`, `docs/`, `project.godot`, `README.md`, `.gitignore`.
Исключено: `.godot/`, `*.import`, `*.uid`, `*.tmp`. Всего файлов в области: **93**.
Задача только читающая: ни один существующий файл не изменён и не удалён; создан только `AUDIT.md`.

## 6.1 Заголовок-правда

Текущее состояние = **оболочка** (меню + плоский мир + макет HUD, рендер-конвейер боя = блит POST-BLIT); боевых систем (стрельба/ИИ/юниты) в активном коде **НЕТ**; `docs/` = спеки, значительная часть **SUPERSEDED** разворотом R1/R2/R3.

## Методика и доказательства

- **refs** — число совпадений имени класса (`class_name`) и/или имени файла (stem) в `*.gd`, `*.tscn`, `*.tres`, `project.godot`, исключая сам файл; в скобках — кто ссылается. Для файлов без `class_name` — по stem. Комментарии/упоминания входят в число; где счёт зашумлён общим словом — это отмечено.
- **Активный путь** = `project.godot` → `main_scene` (`scenes/ui/main_menu.tscn`) → `main_menu.gd` (`preload`: settings_window, wip_screen, skirmish_setup) → `skirmish_setup.gd:74` (`change_scene_to_file("res://scenes/battle/battle.tscn")`) → `battle.tscn` → `battle.gd` → `battle_hud.tscn`/`battle_hud.gd`, `terrain.gd`, `free_camera.gd`, `post_process.gd`, `post_process_blit.gdshader`, `sky_dunes.gdshader`; плюс autoload `Settings` (`scripts/core/settings.gd`) и `PostProcess` (`scenes/ui/post_process.tscn` → `post_process.gd` + `post_process.gdshader`).
- **Runtime (headless, Godot 4.7.2, `--quit-after 60`):** (a) меню — `exit 0`, строк `error/failed/warning` нет; (b) `res://scenes/battle/battle.tscn` — `exit 0`, строк `error/failed/warning` нет; (c) `battle.tscn -- --no-post` — `exit 0`, ошибок нет; (d) меню `-- --no-post` — `exit 0`, ошибок нет.
- **Вне активного пути:** `scenes/test_polygon.tscn` — грузится, `exit 0`, **0 error**, **3 warning** (`squad_roster_bar.gd:109`, «Nodes with non-equal opposite anchors…»). `scenes/tools/map_generator.tscn` не запускался (пишет в `res://maps/`, аудит только читающий).
- **Решения-детекторы:**
  - **R1** — огонь = пер-выстрел, БЕЗ пакетов и БЕЗ модели компрессии (`damage_per_cycle` / подпакеты / интервал от числа стволов — ОТМЕНЕНО).
  - **R2** — масштаб до 200 бойцов на сторону (обычно ≤100 + техника), карта 2×2 км, отряд = набор индивидуальных бойцов.
  - **R3** — полное разрешение (`render_scale=1.0`), стилизация шейдерами/текстурами/постом; `terrain.gd` плоский, `height_at()=0`.
  - **R4** — рендер-конвейер боя = блит (POST-BLIT): `battle.tscn` = `WorldViewport` (SubViewport) + `PostLayer` (CanvasLayer 5, `PostRect`, `post_process_blit.gdshader`, `uniform viewport_texture`, НЕ `hint_screen_texture`) + `HUD` (CanvasLayer 10).

## 6.2 Матрица файлов

Колонки: путь | строк | категория | доказательство | действие | заметка. «—» = нет.

### Корень

| Путь | Строк | Категория | Доказательство | Действие | Заметка |
|---|---|---|---|---|---|
| `.gitignore` | 7 | ACTIVE | игнорит `.godot/`, `.import/`, `*.tmp` | оставить | — |
| `project.godot` | 38 | ACTIVE | main_scene L14; autoload Settings L21, PostProcess L22; max_fps 60 L17; gl_compatibility L36-37 | оставить | L38 `rendering_device/driver.windows="d3d12"` при gl_compatibility — фактически работает через ANGLE-фолбэк |
| `README.md` | 234 | ACTIVE | источник правды; R2 §0 L19-20; R3/R4 §7 L202-219; UI §5 L111-181 | оставить | — |

### scenes/ (9)

| Путь | Строк | Категория | Доказательство | Действие | Заметка |
|---|---|---|---|---|---|
| `scenes/battle/battle.tscn` | 98 | ACTIVE | refs: `skirmish_setup.gd:74` (change_scene), root script `battle.gd`; headless OK; R4: WorldViewport L46, PostLayer=5 L84-85, PostRect L87-96, HUD L98 | оставить | POST-BLIT-конвейер |
| `scenes/test_polygon.tscn` | 309 | TEST/DEBUG | refs=0 из активного пути (только `REPORT_*.md`); headless: грузится, 3 warning; спавнит тестовые отряды (runtime-лог) | гейтнуть (dev-флаг) | тестовый полигон M1/M2/POLY/INF |
| `scenes/tools/map_generator.tscn` | 6 | FROZEN-DESIGN | refs=0 (запуск вручную); README §7 L213-215: генератор сохранён для будущих карт | оставить | CLI-инструмент map-gen |
| `scenes/ui/battle_hud.tscn` | 8 | ACTIVE | instanced в `battle.tscn:98`; script `battle_hud.gd` | оставить | HUD-слой (CanvasLayer 10) |
| `scenes/ui/main_menu.tscn` | 84 | ACTIVE | `project.godot:14` main_scene | оставить | — |
| `scenes/ui/post_process.tscn` | 25 | ACTIVE | `project.godot:22` autoload PostProcess; script `post_process.gd`; shader `post_process.gdshader` | оставить | экранный пост меню |
| `scenes/ui/settings_window.tscn` | 173 | ACTIVE | `main_menu.gd:6` preload | оставить | — |
| `scenes/ui/skirmish_setup.tscn` | 91 | ACTIVE | `main_menu.gd:8` preload | оставить | — |
| `scenes/ui/wip_screen.tscn` | 57 | ACTIVE | `main_menu.gd:7` preload | оставить | — |

### scripts/ (52)

| Путь | Строк | Категория | Доказательство | Действие | Заметка |
|---|---|---|---|---|---|
| `scripts/battle/battle.gd` | 189 | ACTIVE | root `battle.tscn`; refs=25 (прямые: `battle.tscn`, `skirmish_setup.gd:74`; остальное — упоминания); headless OK; R4-оркестратор (`bind_viewport` L72-73) | оставить | латентно: `height_at=0` L50; приватные поля/методы L59-66, 81-91 — см. 6.4; по R4 остаётся ACTIVE |
| `scripts/camera/free_camera.gd` | 284 | ACTIVE | class `FreeCameraRig` refs=4 (`battle.gd`×4) + `battle.tscn:82`; headless OK | оставить | `collision_enabled=false` в `battle.tscn:81` → `_ground_height_under_camera=0` (L231-234); Q/E убран (L172) |
| `scripts/combat/aim_fx.gd` | 141 | FROZEN-DESIGN | class `AimFx` refs=5 (`selection_controller.gd:1`, `test_polygon.gd:4`) | оставить | заморожено (геймплей §8) |
| `scripts/combat/combat_director.gd` | 194 | FROZEN-DESIGN | class `CombatDirector` refs=10 (`test_polygon.gd:5`, `squad.gd:4`, `los_overlay.gd:1`); R1-терминов нет | оставить | конвейер M2; зовёт `squad.perform_attack` (R1-модель внутри `squad.gd`) |
| `scripts/combat/combat_log.gd` | 202 | SUPERSEDED-SPEC | R1: «подпакет» L7, L29, L91-92 (`log_subpacket`); class refs=4 (`squad.gd:1`, `test_polygon.gd:3`) | пометить-маркером | журнал подпакетов отменённой модели |
| `scripts/combat/combat_math.gd` | 274 | SUPERSEDED-SPEC | R1: «ЦИКЛ И ПОДПАКЕТЫ» L44; `damage_per_cycle` L14, L65; `subpacket_*` L60-70; class refs=22 | пометить-маркером | — |
| `scripts/combat/fire_policy.gd` | 52 | FROZEN-DESIGN | class `FirePolicy` refs=25 (`squad.gd:8`, `squad_panel.gd:6`, `squad_action_panel.gd:8`, `range_track.gd:2`, `test_polygon.gd:1`) | оставить | режимы огня (README §5.3 их упоминает как WIP-кнопки) |
| `scripts/combat/muzzle_flash_fx.gd` | 111 | FROZEN-DESIGN | class `MuzzleFlashFx` refs=4 (`squad.gd:1`, `test_polygon.gd:3`) | оставить | R1-слово только в комментарии L8 (визуал отвязан) |
| `scripts/combat/supply_point.gd` | 24 | FROZEN-DESIGN | class `SupplyPoint` refs=2 (`combat_director.gd:1`, `test_polygon.gd:1`) | оставить | M2.3 |
| `scripts/combat/tracer_fx.gd` | 151 | FROZEN-DESIGN | class `TracerFx` refs=7 (`muzzle_flash_fx.gd:2`, `squad.gd:1`, `test_polygon.gd:4`) | оставить | R1-слово только в комментарии L75 |
| `scripts/combat/weapon_group.gd` | 607 | SUPERSEDED-SPEC | R1: `RIFLE_COMPRESSION` L35, L49, L132, L200; `damage_per_cycle` L11, L52, L139; `rounds_per_subpacket` L68, L144; `subpacket_*`; class refs=26 | пометить-маркером | — |
| `scripts/combat/weapon_set.gd` | 116 | FROZEN-DESIGN | class `WeaponSet` refs=3 (`squad.gd:3`) | оставить | R1-терминов нет |
| `scripts/combat/weapon_state.gd` | 215 | FROZEN-DESIGN | class `WeaponState` refs=4 (`weapon_set.gd:3`, `squad.gd:1`) | оставить | — |
| `scripts/core/post_process.gd` | 79 | ACTIVE | autoload PostProcess + script `PostRect` (`battle.tscn:96`); refs=12 (`post_process.tscn`, `battle.tscn`, `battle.gd`, `settings.gd`, `project.godot`); headless OK | оставить | R4; содержит DEV-TOOL `CINDER_NO_POST`/`--no-post` L24-25, L54-68 |
| `scripts/core/settings.gd` | 122 | ACTIVE | autoload `project.godot:21`; refs=28; headless OK; `RENDER_SCALE_DEFAULT := 1.0` L11; `scaling_3d_scale = 1.0` L77 | оставить | `fog` L28 — тумблера в settings_window нет |
| `scripts/data/data_loader.gd` | 106 | FROZEN-DESIGN | class `DataLoader` refs=11 (`test_polygon.gd:11`) | оставить | загрузчик data/ для отложенного геймплея |
| `scripts/game/selection_controller.gd` | 606 | FROZEN-DESIGN | class `SelectionController` refs=9 (`test_polygon.gd:5`, `test_polygon.tscn:1`, `squad_roster_bar.gd:1`, `target_line.gd:1`, `squad.gd:1`); выбор отряда в бою отложен | оставить | зависит от `Squad`/`WeaponGroup` (R1-модель) |
| `scripts/map/alt_overlay.gd` | 541 | FROZEN-DESIGN | class `AltOverlay` refs=6 (`test_polygon.gd:5`, `test_polygon.tscn:1`) | оставить | завязан на R2-сетку 10 км (`grid.origin.y`, L328) |
| `scripts/map/cover_def.gd` | 138 | FROZEN-DESIGN | class `CoverDef` refs=23 (`cover_field.gd:9`, `cover_park.gd:2`, `storm_field.gd:2`, `cover_place.gd:6`, `combat_math.gd:1`, `combat_inspector.gd:2`, `squad.gd:1`) | оставить | POLY-1 |
| `scripts/map/cover_field.gd` | 185 | FROZEN-DESIGN | class `CoverField` refs=10 (`selection_controller.gd:1`, `cover_park.gd:3`, `radiation_system.gd:1`, `squad.gd:1`, `test_polygon.gd:4`) | оставить | зависит от R2-сетки |
| `scripts/map/cover_park.gd` | 386 | FROZEN-DESIGN | class `CoverPark` refs=5 (`test_polygon.gd:4`, `grid_obstacle.gd:1`) | оставить | POLY-1 |
| `scripts/map/cover_place.gd` | 128 | FROZEN-DESIGN | class `CoverPlace` refs=34 | оставить | POLY-1 |
| `scripts/map/grid_data.gd` | 1158 | SUPERSEDED-SPEC | R2: «10×10 км» L8-9, «20 000 × 20 000 = 400 млн» L9, `CHUNK`/`MAX_WINDOW` L23-29; class refs=20; данные `data/grid.json` | пометить-маркером | сетка 10 км отменена R2 (карта 2×2 км) |
| `scripts/map/grid_obstacle.gd` | 55 | FROZEN-DESIGN | class `GridObstacle` refs=3 (`cover_park.gd:2`, `test_polygon.gd:1`) + `test_polygon.tscn:10` | оставить | — |
| `scripts/map/grid_overlay.gd` | 208 | FROZEN-DESIGN | class `GridOverlay` refs=6 (`test_polygon.gd:5`, `test_polygon.tscn:1`) | оставить | — |
| `scripts/map/los_overlay.gd` | 196 | FROZEN-DESIGN | class `LosOverlay` refs=6 (`test_polygon.gd:5`, `test_polygon.tscn:1`) | оставить | — |
| `scripts/map/radiation_system.gd` | 104 | FROZEN-DESIGN | class `RadiationSystem` refs=4 (`test_polygon.gd:4`) | оставить | — |
| `scripts/map/range_track.gd` | 155 | FROZEN-DESIGN | class `RangeTrack` refs=4 (`test_polygon.gd:4`) | оставить | — |
| `scripts/map/storm_field.gd` | 362 | FROZEN-DESIGN | class `StormField` refs=6 (`test_polygon.gd:4`, `radiation_system.gd:1`, `squad.gd:1`, `combat_inspector.gd:3`) | оставить | — |
| `scripts/test_polygon.gd` | 669 | TEST/DEBUG | root `test_polygon.tscn`; headless: спавн `squad_nsr_rifle` (10 бойцов, 4 группы), 5×`squad_dummy_5`, `supply_depot`, 5 мишеней; 3 warning (`squad_roster_bar.gd:109`) | гейтнуть | стенд M1/M2/POLY/INF |
| `scripts/tools/map_generator.gd` | 92 | FROZEN-DESIGN | root `map_generator.tscn`; пишет `heightmap.res`, `terrain_albedo.png`, `terrain_normal.png`, `thumb.png`, `map_meta.json` | оставить | README §7 L213-215 |
| `scripts/ui/battle_hud.gd` | 1032 | LATENT-BROKEN | class `BattleHUD` refs=3 (`battle.gd:2`, `battle_hud.tscn:1`); headless OK; R4 HUD; НО: `setup()` читает удалённые поля Terrain (L89-90), боковые панели против README §5.3 (L265-266, 432-433, 541-544), WIP-данные SquadStrip (L877-880) | оставить + исправить | см. 6.4/6.6; по R4 это HUD, не пост-код |
| `scripts/ui/combat_inspector.gd` | 405 | SUPERSEDED-SPEC | R1: `_step_subpacket` L98, L154-156; `subpacket_*` L191-197, L250-255; «ЛОГ ПОСЛЕДНИХ ПОДПАКЕТОВ» L255; class refs=4 (`test_polygon.gd:4`) | пометить-маркером | debug-инспектор F4 |
| `scripts/ui/debug_hud.gd` | 89 | TEST/DEBUG | class `DebugHUD` refs=3 (`test_polygon.gd:3`) + `test_polygon.tscn:1`; help_text L12-16 про F1-F4 | гейтнуть | debug-счётчик FPS стенда |
| `scripts/ui/main_menu.gd` | 53 | ACTIVE | root `main_menu.tscn`; `project.godot:14` main_scene; refs=3 | оставить | «Схватка» → `_open_skirmish` L47-49 |
| `scripts/ui/selection_box.gd` | 35 | FROZEN-DESIGN | class `SelectionBox` refs=3 (`selection_controller.gd:3`) | оставить | — |
| `scripts/ui/settings_window.gd` | 121 | ACTIVE | `main_menu.gd:1`, `settings_window.tscn:1`; headless OK | оставить | shadows: только low/high L31-32; «off» не выводится, при синхронизации «off»→«low» L50; `fog` не выведен |
| `scripts/ui/skirmish_setup.gd` | 84 | ACTIVE | `main_menu.gd:1`, `skirmish_setup.tscn:1`; `change_scene_to_file(battle.tscn)` L74 | оставить | — |
| `scripts/ui/squad_action_panel.gd` | 385 | FROZEN-DESIGN | class `SquadActionPanel` refs=5 (`test_polygon.gd:4`, `squad_panel.gd:1`) | оставить | старый правый блок действий; в активном HUD свой |
| `scripts/ui/squad_panel.gd` | 317 | FROZEN-DESIGN | class `SquadPanel` refs=9 (`test_polygon.gd:6`, `test_polygon.tscn:1`, `debug_hud.gd:1`, `battle_hud.gd:1` — только имя узла) | оставить | старая панель; README §5.3 переопределил раскладку |
| `scripts/ui/squad_roster_bar.gd` | 558 | SUPERSEDED-SPEC | R1: `subpacket`-анимация L61-62, L131-145, L178-190, L363; class refs=6 (`test_polygon.gd:4`, `squad_panel.gd:2`); runtime warning L109 | пометить-маркером | также 3 warning в test_polygon |
| `scripts/ui/target_line.gd` | 209 | FROZEN-DESIGN | class `TargetLine` refs=4 (`test_polygon.gd:4`) | оставить | — |
| `scripts/ui/ui_corner.gd` | 68 | ACTIVE | refs=1 (`ui_skin.gd:1` load) | оставить | угловые скобки панелей |
| `scripts/ui/ui_skin.gd` | 71 | ACTIVE | class `UISkin` refs=4 (`main_menu.gd`, `skirmish_setup.gd`, `settings_window.gd`, `wip_screen.gd`) | оставить | — |
| `scripts/ui/wip_screen.gd` | 31 | ACTIVE | `main_menu.gd:1`, `wip_screen.tscn:1` | оставить | — |
| `scripts/units/squad.gd` | 2902 | SUPERSEDED-SPEC | R1: `_fire_subpacket` L912, `subpackets_total` L992, `damage_per_cycle` L622, `rounds_per_subpacket` L2524; class `Squad` refs=87; R2: «отделение-агент» с HP-пулом | пометить-маркером | также R2-модель «отделение-агент» |
| `scripts/units/squad_marker_3d.gd` | 190 | FROZEN-DESIGN | class `SquadMarker3D` refs=2 (`squad.gd:2`) | оставить | — |
| `scripts/world/map_gen.gd` | 193 | FROZEN-DESIGN | class `MapGen` refs=10 (`map_generator.gd:10`); README §7 L213-215: «сохранён для будущих карт» | оставить | генератор дюн/рельефа (R3: дюны отложены) |
| `scripts/world/map_meta.gd` | 29 | ACTIVE | class `MapMeta` refs=4 (`battle.gd:1`, `skirmish_setup.gd:1`, `map_generator.gd:2`); читает `maps/wasteland_dunes/map_meta.json` | оставить | — |
| `scripts/world/map_selection.gd` | 5 | ACTIVE | class `MapSelection` refs=3 (`skirmish_setup.gd:2`, `battle.gd:1`) | оставить | передача выбранной карты |
| `scripts/world/rts_camera.gd` | 98 | DEAD | class `RTSCamera` refs=0; 2 совпадения `RTSCamera` — это имя узла в `battle.gd:12`/`battle.tscn:72`, чей скрипт — `free_camera.gd` | удалить (после подтверждения) | мёртвая старая камера; внутри `height_at` L49-50 |
| `scripts/world/terrain.gd` | 94 | ACTIVE | class `Terrain` refs=4 (`battle.gd:3`, `battle.tscn:69-70`); headless OK; R3: `PlaneMesh` L38-41, `height_at()=0` L93, `UNSHADED` L57 | оставить | `height_at()=0` — осознанное состояние R3, не баг |

### data/ (7)

| Путь | Строк | Категория | Доказательство | Действие | Заметка |
|---|---|---|---|---|---|
| `data/cover.json` | 171 | FROZEN-DESIGN | POLY-1; refs: `cover_def.gd:1`, `cover_field.gd:2`, `storm_field.gd:1`, `combat_math.gd:1`, `combat_director.gd:1`, `data_loader.gd:1` | оставить | — |
| `data/grid.json` | 11 | SUPERSEDED-SPEC | R2: «Карта 10×10 км» L4, `width/height=20000` L7-8, `cell_size=0.5` L9, `origin=-5000` L10; refs: `test_polygon.tscn:1`, `data_loader.gd:2`, `grid_data.gd:1`, `test_polygon.gd:3` | пометить-маркером | — |
| `data/soldiers.json` | 281 | FROZEN-DESIGN | refs: `data_loader.gd:1`, `squad.gd:2` | оставить | — |
| `data/squads.json` | 111 | FROZEN-DESIGN | refs: `data_loader.gd:1`, `squad.gd:2`, `test_polygon.gd:1`; содержит `squad_dummy_5` L66-109 и `spawn_position` L52-57, L96-100 | оставить | тестовые фикстуры внутри — 6.6 |
| `data/structures.json` | 17 | FROZEN-DESIGN | refs: `data_loader.gd:1`, `supply_point.gd:1`, `test_polygon.gd:3` | оставить | M2.3 supply |
| `data/target_dummy.json` | 185 | TEST/DEBUG | refs: `data_loader.gd:1`, `test_polygon.gd:1`; `_meta.note` = «статичная цель-заглушка» | гейтнуть | тестовая мишень |
| `data/weapons.json` | 168 | SUPERSEDED-SPEC | R1: `damage_per_cycle` L21, L105, L141; `rounds_per_subpacket` L41, L125, L161; `ammo_pool=1440` L42; `suppression_per_subpacket` L44; `damage_per_packet` L57; `rifle_math` L5 | пометить-маркером | — |

### assets/ (11)

| Путь | Строк | Категория | Доказательство | Действие | Заметка |
|---|---|---|---|---|---|
| `assets/fonts/OFL.txt` | 97 | ACTIVE | лицензия Terminus | оставить | обязательная атрибутика |
| `assets/fonts/README.txt` | 1 | ACTIVE | атрибутика шрифта | оставить | — |
| `assets/fonts/terminus.ttf` | бинарный 488,9 КБ | ACTIVE | refs: `battle_theme.tres:1`, `ui_skin.gd:1` | оставить | основной шрифт |
| `assets/fonts/terminus_bold.ttf` | бинарный 488,8 КБ | DEAD | refs=0 | удалить (после подтверждения) | запасной жирный, нигде не подключён |
| `assets/fonts/terminus_bold_italic.ttf` | бинарный 533,9 КБ | DEAD | refs=0 | удалить (после подтверждения) | запасной жирный курсив |
| `assets/fonts/terminus_italic.ttf` | бинарный 513,7 КБ | ACTIVE | refs: `battle_hud.gd:1` (`FONT_ITALIC`, журнал) | оставить | — |
| `assets/shaders/post_process.gdshader` | 65 | ACTIVE | меню/autoload; refs: `post_process.tscn:1`, `post_process.gd:1`; `hint_screen_texture` | оставить | пост-шейдер №1 — экранный, контекст МЕНЮ (не дублирование) |
| `assets/shaders/post_process_blit.gdshader` | 77 | ACTIVE | бой; refs: `battle.tscn:1`, `battle.gd:1`, `post_process.gd:1`; `viewport_texture` L20 (не `hint_screen_texture`); R4 | оставить | пост-шейдер №2 — блит, контекст БОЙ |
| `assets/shaders/sky_dunes.gdshader` | 27 | ACTIVE | refs: `battle.tscn:1`, `battle.gd:1` | оставить | дешёвое небо боя |
| `assets/theme/battle_theme.tres` | 104 | ACTIVE | refs: `battle_hud.gd:2` | оставить | тема боя |
| `assets/theme/cinder_theme.tres` | 124 | ACTIVE | refs: `main_menu.tscn:1`, `settings_window.tscn:1`, `wip_screen.tscn:1`, `battle_hud.gd:2`, `ui_skin.gd:1` | оставить | базовая тема |

### maps/wasteland_dunes/ (5)

| Путь | Строк | Категория | Доказательство | Действие | Заметка |
|---|---|---|---|---|---|
| `maps/wasteland_dunes/heightmap.res` | бинарный 1024,4 КБ | FROZEN-DESIGN | refs: только `map_generator.gd` (запись); `terrain.gd` НЕ читает (FLAT-1) | оставить | мёртвый груз для будущих карт (README §7) |
| `maps/wasteland_dunes/map_meta.json` | 10 | ACTIVE | refs: `battle.gd:2`, `skirmish_setup.gd:1`, `map_meta.gd:2`, `terrain.gd:1`, `map_generator.gd:2` | оставить | `size_m`, `hm_res`, `wind_dir_deg` |
| `maps/wasteland_dunes/terrain_albedo.png` | бинарный 316,5 КБ | FROZEN-DESIGN | refs: только `map_generator.gd`; `terrain.gd` НЕ читает | оставить | — |
| `maps/wasteland_dunes/terrain_normal.png` | бинарный 563,1 КБ | FROZEN-DESIGN | refs: только `map_generator.gd`; `terrain.gd` НЕ читает | оставить | — |
| `maps/wasteland_dunes/thumb.png` | бинарный 113,3 КБ | ACTIVE | refs: `battle.gd:1`, `battle_hud.gd:1`, `skirmish_setup.gd:1`, `map_generator.gd:3` | оставить | миникарта + превью в выборе карты |

### docs/ (6)

| Путь | Строк | Категория | Доказательство | Действие | Заметка |
|---|---|---|---|---|---|
| `docs/CAMERA.md` | 35 | ACTIVE | спека активной камеры (`free_camera.gd`); R1-R4 не противоречит; расхождения с кодом — 6.5 | оставить | Q/E, СКМ-пан, F/Space/G, магнитизм не реализованы |
| `docs/CONCEPT.md` | 210 | SUPERSEDED-SPEC | R1 L148, L210; R2 L19, L153, L163; R3 L176 | пометить-маркером | — |
| `docs/MECHANICS.md` | 490 | SUPERSEDED-SPEC | R1 L7, L25, L50-52, L81-82; R2 L23, L313; противоречие по клетке L33 (1.0 м) vs `data/grid.json` (0.5 м) | пометить-маркером | — |
| `docs/TESTS.md` | 78 | SUPERSEDED-SPEC | R1 L20; R2 L55-57; R3 L7; сетка L49 (1 м vs 2 м) vs `data/grid.json` 0.5 м | пометить-маркером | — |
| `docs/TESTS_COVER.md` | 86 | FROZEN-DESIGN | спека отложенной POLY-1 (укрытия/буря/окопка); R1-R4 не противоречит | оставить | — |
| `docs/TESTS_INF3.md` | 186 | SUPERSEDED-SPEC | R1 L9-17, L32, L47-48, L72, L79-80, L87, L95, L101, L107, L122, L146-148, L164 | пометить-маркером | — |

## 6.3 Счётчики категорий

| Категория | Файлов |
|---|---|
| ACTIVE | 35 |
| FROZEN-DESIGN | 37 |
| SUPERSEDED-SPEC | 13 |
| LATENT-BROKEN | 1 |
| TEST/DEBUG | 4 |
| DEAD | 3 |
| DEV-TOOL (отдельные файлы) | 0 |
| **Итого** | **93** |

DEV-TOOL-флаг `CINDER_NO_POST`/`--no-post` встроен в ACTIVE-файлы (`scripts/core/post_process.gd`, `post_process_blit.gdshader`, `post_process.gdshader`) — отдельных DEV-TOOL-файлов нет.

## 6.4 LATENT-BROKEN (отдельный список)

Категория LATENT-BROKEN присвоена одному файлу — `scripts/ui/battle_hud.gd` (грузится и достижим, но зависит от удалённого/заглушённого и расходится с README). Остальные латентные дефекты находятся внутри ACTIVE/FROZEN/SUPERSEDED-файлов и перечислены ниже. Файлы `battle.gd` и пост-код боя по R4 остаются ACTIVE.

### A. `height_at() = 0` (R3) и производные

| # | Файл:строка | Суть | Статус |
|---|---|---|---|
| A1 | `scripts/battle/battle.gd:50` | `center.y = terrain.height_at(center.x, center.z)` → всегда 0; фокус камеры ставится на y=0 | ACTIVE-файл; на плоской карте корректно, при реальном рельефе камера не подстроится |
| A2 | `scripts/world/rts_camera.gd:49-50` | `if terrain.has_method("height_at"): ground = terrain.height_at(...) + 2.0` → клэмп камеры к y≥2 | файл DEAD; зависимость от `height_at` |
| A3 | `scripts/camera/free_camera.gd:212, 231-234` | `_ground_height_under_camera = 0.0` при `collision_enabled=false` (`battle.tscn:81`); `desired.y = maxf(..., 0 + ground_clearance)`; raycast-коллизия не выполняется | ACTIVE-файл; на плоской карте ОК, с рельефом камера может провалиться (R3-латентно) |
| A4 | `scripts/map/alt_overlay.gd:328` | `var y := grid.origin.y + 0.4` — высота подписи от `grid.origin` (y=0), не от `height_at` | FROZEN; плоскостное допущение |
| A5 | `scripts/test_polygon.gd:331, 338, 354, 431` | жёсткие `Vector3(..., 0.0, ...)`: `park_center`, `own_position`, `storm.setup`, `relocate(-6,0,-40)` | TEST/DEBUG; плоскостное допущение |
| A6 | `scripts/units/squad.gd` / `data/squads.json:52-57, 96-100` | `spawn_position` и движение в плоскости XZ; рельеф не учитывается | FROZEN/SUPERSEDED; плоскостное допущение |
| A7 | `scripts/map/cover_field.gd`, `grid_data.gd`, `los_overlay.gd` | 2D-сетка (XZ) без высот; LOS/укрытия/размещение не зависят от `height_at` (это не производные, но при реальном рельефе потребуют высот) | FROZEN/SUPERSEDED; латентно при возврате рельефа |

Производных, читающих `height_at` напрямую, всего 2: `battle.gd:50` (ACTIVE) и `rts_camera.gd:49-50` (DEAD). Остальные — плоскостные допущения (y=0).

### B. Приватные методы/поля (вызовы извне класса)

| # | Файл:строка | Суть |
|---|---|---|
| B1 | `scripts/battle/battle.gd:66` | `_camera_rig.call("_apply_transform")` — приватный метод `FreeCameraRig` (`free_camera.gd:196`) |
| B2 | `scripts/battle/battle.gd:59-65` | `set("_focus"/"_distance"/"_target_distance"/"_pitch"/"_yaw"/"_max_boom_length"/"_smoothed_boom")` — приватные поля `FreeCameraRig` |
| B3 | `scripts/battle/battle.gd:81-82, 91` | `hud.set("_map_size", ...)`, `hud.get("_minimap")`, `hud.set("_camera", camera)` — приватные поля `BattleHUD` |
| B4 | `scripts/ui/battle_hud.gd:113-114` | `_camera = get_viewport().get_camera_3d()` — в бою камера в `WorldViewport`, в root viewport её нет; работает только потому, что `battle.gd:91` выставил `_camera` явно |

### C. Несоответствие README после DOC-HIDE / FLAT-1 / POST-BLIT

| # | Файл:строка | README | Суть |
|---|---|---|---|
| C1 | `scripts/ui/battle_hud.gd:89-90` | FLAT-1: у `Terrain` нет `size_m`/`map_dir` (есть `map_size`) | `setup(map_name, terrain)` читает удалённые поля; `battle.gd:80` передаёт `null`, ветка мертва; при передаче реального Terrain — `size_m`/`map_dir` не заданы |
| C2 | `scripts/ui/battle_hud.gd:265-266, 432-433, 541-544` | README §5.3 L135-136: «Боковых панелей командира и действий больше нет — всё внутри этой полосы» | `CommanderPanel` и `ActionsPanel` — отдельные боковые панели над нижней полосой (раскладка UI-2) |
| C3 | `scripts/ui/battle_hud.gd:877-880` | README §5.3 L155-156 (SG-71 первым), L163-164 (пул ~ammo_pool), L167-168 (пулемёт ОДИН блок) | `WEAPONS` = MG-71 ДЛИННЫЕ, MG-71 КОРОТКИЕ, SG-71 42/42 — два блока MG, SG-71 последним, пул 42 (см. 6.6) |
| C4 | `scripts/ui/battle_hud.gd:154, 497` | README §5.2 L131-132: панель только при выбранном отряде | `set_squad_selected(false)` в `_build`; `set_squad_selected(true)` не вызывается нигде (выбор отряда в бою отложен) → панель не показывается; механизм готов, триггера нет |
| C5 | `scripts/ui/settings_window.gd:31-32, 50` | README §3 L92-95: тени — настройка (low/high); в `settings.gd:14, 19` есть `SHADOWS_OFF` и пресет `potato` с `"off"` | в UI только low/high; значение `"off"` отображается как «low» (`_sync_from_settings` L50); тумблера `Settings.fog` (`settings.gd:28`) нет |
| C6 | `scripts/battle/battle.gd:154-176` + `scripts/world/terrain.gd:50-57` | README §7 L206-208: земля unshaded при low, shaded при high | режим материала Terrain выбирается один раз в `_build()`; при смене `Settings.shadows` в рантайме (только из меню) — ок; смена в бою не обрабатывается (в бою «НАСТРОЙКИ» disabled, `battle_hud.gd:657-658`) |
| C7 | `scripts/world/rts_camera.gd` | README §7: активная камера — `free_camera.gd` (`battle.tscn:82`) | старый скрипт камеры с классом `RTSCamera` не используется (DEAD) |
| C8 | `scripts/ui/battle_hud.gd:16, 82` | README §5.2 | комментарии «Вызывается из battle.gd после загрузки рельефа» / «set_squad_selected» — устаревшие формулировки после FLAT-1/DOC-HIDE |

### D. Прочее (warning / мёртвые пути)

| # | Файл:строка | Суть |
|---|---|---|
| D1 | `scripts/ui/squad_roster_bar.gd:109` | 3 warning при загрузке `test_polygon.tscn`: «Nodes with non-equal opposite anchors will have their size overridden after _ready()» (anchors + ручной `size`) |
| D2 | `scripts/ui/debug_hud.gd:12-16` | help_text описывает управление M1 (F1-F4), которого в активном бою нет |
| D3 | `scripts/test_polygon.gd` / `scenes/test_polygon.tscn` | тестовый полигон использует R2-сетку 10×10 км (`grid.json`) и R1-модель (`squad.gd`), т.е. латентно несовместим с активной картой 2×2 км |
| D4 | `scripts/map/grid_data.gd:8-9` + `data/grid.json:4,10` | origin −5000…+5000 (10 км), активная карта 0…2000 (2 км) — координатное несоответствие при возврате отложенных систем |
| D5 | `scripts/world/map_gen.gd` | дюны/рельеф отложены R3; `heightmap.res`/`terrain_*.png` не читаются `terrain.gd` — «мёртвый груз для будущих карт» (README §7) |

## 6.5 Противоречия docs/ ↔ README/решениям (R1/R2/R3/R4)

| Док:строка | Что сказано | Противоречит | Решение |
|---|---|---|---|
| `docs/CONCEPT.md:19` | «масштаб ростера: от ~50 до ~1000 «мяса»» | R2 (≤200 на сторону, обычно ≤100) | SUPERSEDED (R2) |
| `docs/CONCEPT.md:148` | «очередь = ОДНА атака (пакетный расчёт)» | R1 (пер-выстрел, без пакетов) | SUPERSEDED (R1) |
| `docs/CONCEPT.md:153` | «Агент = отделение/единица техники» | R2 (отряд = набор индивидуальных бойцов) | SUPERSEDED (R2) |
| `docs/CONCEPT.md:163` | «рендер ≥120 FPS при 300–600 юнитах; 1000 — stretch» | R2 (≤200) | SUPERSEDED (R2) |
| `docs/CONCEPT.md:176` | «ровный участок + дюны» | R3 (карта плоская) | SUPERSEDED (R3) |
| `docs/CONCEPT.md:210` | «очередь = одна атака» (история решений) | R1 | SUPERSEDED (R1) |
| `docs/MECHANICS.md:7` | «Очередь = ОДНА атака (пакетный расчёт)» | R1 | SUPERSEDED (R1) |
| `docs/MECHANICS.md:23` | «Агент симуляции = отделение» | R2 | SUPERSEDED (R2) |
| `docs/MECHANICS.md:25` | «Очереди/залпы считаются ПАКЕТАМИ» | R1 | SUPERSEDED (R1) |
| `docs/MECHANICS.md:33` | «Размер клетки: 1.0 м [РЕШЕНО]» | `data/grid.json:3,9` и `grid_data.gd` — 0.5 м (внутреннее противоречие docs↔data) | SUPERSEDED (R2/данные) |
| `docs/MECHANICS.md:50-52` | «АТАКА (очередь = ОДНА атака)… пакетный расчёт (§3c)» | R1 | SUPERSEDED (R1) |
| `docs/MECHANICS.md:81-82` | «3c. Пакетный расчёт очереди… Очередь = N патронов = ОДНО событие» | R1 | SUPERSEDED (R1) |
| `docs/MECHANICS.md:313` | «1–3 бури на карту 10×10 км» | R2 (карта 2×2 км) | SUPERSEDED (R2) |
| `docs/TESTS.md:7` | «полигон: ровный участок + дюны» | R3 | SUPERSEDED (R3) |
| `docs/TESTS.md:20` | «БК: отделение стреляет очередями…» | R1 | SUPERSEDED (R1) |
| `docs/TESTS.md:49` | «Разрешение сетки: 1 м vs 2 м» | `data/grid.json` — 0.5 м | SUPERSEDED (R2/данные) |
| `docs/TESTS.md:55-57` | «100 / 300 / 600 / 1000 юнитов… MultiMesh» | R2 (≤200) | SUPERSEDED (R2) |
| `docs/TESTS_INF3.md:9-17` | `damage_per_cycle`, `rounds_per_subpacket`, `suppression_per_subpacket`, `ammo_pool` | R1 | SUPERSEDED (R1) |
| `docs/TESTS_INF3.md:32` | «Компрессия стволов (винтовки)» | R1 | SUPERSEDED (R1) |
| `docs/TESTS_INF3.md:47-48` | «Дробление на подпакеты» (таблица N/подпакетов) | R1 | SUPERSEDED (R1) |
| `docs/TESTS_INF3.md:72` | «B5. Компрессия: DPS(4)/DPS(8)…» | R1 | SUPERSEDED (R1) |
| `docs/TESTS_INF3.md:79-80` | «long: 12 патронов/пакет… short: 6 патронов/пакет» | R1 | SUPERSEDED (R1) |
| `docs/TESTS_INF3.md:87` | «C7. Лента 10 патронов при пакете 12…» | R1 | SUPERSEDED (R1) |
| `docs/TESTS_INF3.md:95,101,107,122,146-148,164` | «Урон/пакет», «DPS», «+2.5% за пакет», «пакеты идут» | R1 | SUPERSEDED (R1) |
| `README.md:135-136` ↔ `battle_hud.gd:265-266,432-433,541-544` | «Боковых панелей командира и действий больше нет» ↔ панели есть | README (текущее решение) | код не догнал README — LATENT-BROKEN (6.4 C2) |
| `README.md:155-156,163-164,167-168` ↔ `battle_hud.gd:877-880` | SG-71 первым / пул ~ammo_pool / один блок MG ↔ MG, MG, SG 42/42 | README §5.3 | TEST/DEBUG-артефакт + LATENT (6.4 C3, 6.6) |
| `README.md:131-132` ↔ `battle_hud.gd:154,497` | панель только при выборе ↔ триггер не вызывается | README §5.2 | выбор отряда отложен (FROZEN) |
| `docs/CAMERA.md:8,25` ↔ `free_camera.gd:172` | «Высота: Q/E» ↔ «ручное управление высотой (Q/E) УБРАНО» | активный код камеры | docs не догнал код (вне R1-R4) |
| `docs/CAMERA.md:5` ↔ `free_camera.gd:101-125` | «Pan: средняя кнопка drag» ↔ СКМ = вращение | активный код камеры | docs не догнал код |
| `docs/CAMERA.md:26-28` ↔ активный бой | «F/double-click фокус», «Пробел: пауза», «МГ режим G» | в активном бою не реализовано (пауза — Esc/кнопка) | docs не догнал код |
| `docs/CAMERA.md:13-18` ↔ активный бой | «Магнитизм (follow-cam)» | не реализовано; `free_camera.gd:277` — «пригодится магнитизму» | FROZEN (отложено) |
| `docs/CONCEPT.md:22, MECHANICS.md:7` и др. | R4 (блит) | — | R4: противоречий в docs/ нет; `docs/` рендер-конвейер не описывают |

## 6.6 TEST/DEBUG-артефакты

| # | Путь:строка | Артефакт | Признак |
|---|---|---|---|
| 1 | `scripts/ui/battle_hud.gd:878` | `{"name": "MG-71 ДЛИННЫЕ", "ammo": 250, "max": 500}` | (i) ДВА блока MG-71 в одном отряде (README §5.3: пулемёт ОДИН блок) |
| 2 | `scripts/ui/battle_hud.gd:879` | `{"name": "MG-71 КОРОТКИЕ", "ammo": 180, "max": 500}` | (i) второй MG-блок; режимы должны быть кнопкой в блоке действий |
| 3 | `scripts/ui/battle_hud.gd:880` | `{"name": "SG-71", "ammo": 42, "max": 42}` | (ii) винтовочный пул 42 вместо величины порядка `ammo_pool` (в `data/weapons.json:42` — 1440); SG-71 не первым |
| 4 | `scripts/ui/battle_hud.gd:877-880` | `SquadStrip.WEAPONS` — захардкоженный WIP-набор | панель скрыта до выбора (`set_squad_selected(false)`), но данные в активном коде |
| 5 | `scenes/test_polygon.tscn` (root) | `squad_definition_id="squad_nsr_rifle"`, `dummy_definition_id="squad_dummy_5"`, `target_definition_id="target_dummy"`, `weapon_definition_id="sg71"` | тестовые спавны/отряды |
| 6 | `scripts/test_polygon.gd:417-431` | `_spawn_combat()`: `squad_nsr_rifle` + `squad_dummy_5` + `relocate(-6,0,-40)` | тестовый спавн |
| 7 | `scripts/test_polygon.gd:527+` | `_spawn_supply()` — `supply_depot` | тестовое строение |
| 8 | `scripts/test_polygon.gd:383-431` | дорожка мишеней (5×`squad_dummy_5`) | тестовые мишени |
| 9 | `scripts/ui/debug_hud.gd` | FPS/frame-time/proc/draw-calls + help_text F1-F4 | debug-счётчик/стенд |
| 10 | `scripts/ui/combat_inspector.gd` | инспектор F4, «шаг 1 подпакет», лог подпакетов | debug-стенд R1-модели |
| 11 | `data/target_dummy.json:1-13` | `_meta.note`: «статичная цель-заглушка. НЕ лор, НЕ ИИ» | тестовая мишень |
| 12 | `data/squads.json:66-109` | `squad_dummy_5` (5 бойцов, `infantry_dummy`) | тестовое отделение в данных |
| 13 | `data/squads.json:52-57, 96-100` | `spawn_position` (−6, 0, 14), `spawn_facing_deg` | тестовые спавны |
| 14 | `scripts/test_polygon.gd:331,338,354,431` | жёсткие координаты `Vector3(..., 0.0, ...)` | тестовые позиции |
| 15 | `scripts/ui/squad_roster_bar.gd:109` | runtime warning при загрузке `test_polygon` (3 шт.) | латентный warning стенда |

Предложение: гейтнуть под dev-флаг (или удалить после подтверждения оператора): `scenes/test_polygon.tscn`, `scripts/test_polygon.gd`, `scripts/ui/debug_hud.gd`, `scripts/ui/combat_inspector.gd`, `data/target_dummy.json`; в `battle_hud.gd:877-880` — убрать/заменить WIP-данные (панель скрыта, но данные противоречат README §5.3).

## 6.7 DEV-TOOL

| Путь:строка | Что | Статус |
|---|---|---|
| `scripts/core/post_process.gd:24-25, 54-68` | `CINDER_NO_POST=1` / `--no-post` → `passthrough_amount=1` (блит мира без грейдинга/зерна; мир виден, UI чистый) | DEV-TOOL, сохранить |
| `assets/shaders/post_process_blit.gdshader:15, 22, 38` | `uniform passthrough_amount`, ветка passthrough | DEV-TOOL, сохранить |
| `assets/shaders/post_process.gdshader:14, 29` | `uniform passthrough_amount`, ветка passthrough (меню) | DEV-TOOL, сохранить |
| `scenes/battle/battle.tscn:41`, `scenes/ui/post_process.tscn:11` | `shader_parameter/passthrough_amount = 0.0` | DEV-TOOL, сохранить |

Подтверждение: `CINDER_NO_POST`/`--no-post` — DEV-TOOL, не SUPERSEDED и не DEAD; сохраняется. Проверено runtime: `battle.tscn -- --no-post` — `exit 0`, без ошибок; в POST-BLIT passthrough даёт мир без грейдинга/зерна.

## 6.8 Предложения по судьбе (без исполнения)

| Действие | Файлы |
|---|---|
| **удалить** (после подтверждения) | `scripts/world/rts_camera.gd`; `assets/fonts/terminus_bold.ttf`; `assets/fonts/terminus_bold_italic.ttf` |
| **пометить-маркером** «SUPERSEDED by R1» | `scripts/combat/combat_log.gd`, `combat_math.gd`, `weapon_group.gd`, `scripts/ui/combat_inspector.gd`, `scripts/ui/squad_roster_bar.gd`, `scripts/units/squad.gd`, `data/weapons.json`, `docs/TESTS_INF3.md` |
| **пометить-маркером** «SUPERSEDED by R2» | `scripts/map/grid_data.gd`, `data/grid.json` |
| **пометить-маркером** «SUPERSEDED by R1/R2/R3» | `docs/CONCEPT.md`, `docs/MECHANICS.md`, `docs/TESTS.md` |
| **пометить-маркером** (docs↔код, вне R1-R4) | `docs/CAMERA.md` (Q/E, СКМ-пан, F/Space/G, магнитизм) — либо обновить §«Контролы» под `free_camera.gd` |
| **гейтнуть (dev-флаг)** | `scenes/test_polygon.tscn`, `scripts/test_polygon.gd`, `scripts/ui/debug_hud.gd`, `scripts/ui/combat_inspector.gd`, `data/target_dummy.json`; WIP-данные `battle_hud.gd:877-880` — убрать/заменить |
| **оставить + исправить** | `scripts/ui/battle_hud.gd` (setup-API FLAT-1; боковые панели vs §5.3; триггер `set_squad_selected`), `scripts/ui/settings_window.gd` (shadows off / fog), `scripts/battle/battle.gd` (height_at / приватные поля), `scripts/camera/free_camera.gd` (коллизия при рельефе), `docs/CAMERA.md` (синхронизация контролов) |
| **оставить (заморожено)** | все FROZEN-DESIGN: `scripts/combat/*` (кроме SUPERSEDED), `scripts/game/selection_controller.gd`, `scripts/map/*` (кроме `grid_data.gd`), `scripts/ui/{selection_box,squad_action_panel,squad_panel,target_line}.gd`, `scripts/units/squad_marker_3d.gd`, `scripts/data/data_loader.gd`, `scripts/world/map_gen.gd`, `scripts/tools/map_generator.gd`, `scenes/tools/map_generator.tscn`, `data/{cover,soldiers,squads,structures}.json`, `docs/TESTS_COVER.md`, `maps/wasteland_dunes/{heightmap.res,terrain_albedo.png,terrain_normal.png}` |
| **оставить** | все ACTIVE (35), включая оба пост-шейдера (`post_process.gdshader` — меню, `post_process_blit.gdshader` — бой), автолоад-пост (скрыт в бою, возвращается в `_exit_tree`), `CINDER_NO_POST`-флаг, `README.md`, `project.godot` |

### Подтверждения по особым правилам

- **A.** Два шейдера поста помечены ACTIVE раздельно: `assets/shaders/post_process.gdshader` (экран, меню/autoload) и `assets/shaders/post_process_blit.gdshader` (блит `WorldViewport.texture`, бой). Третьего шейдера поста в `assets/shaders/` нет (в каталоге только 3 файла: эти два + `sky_dunes.gdshader`).
- **B.** Автолоад-пост (`scenes/ui/post_process.tscn` + `post_process.gd`) — ACTIVE (меню); в бою скрывается `battle.gd:26-29, 102-107` и возвращается `_exit_tree` L94-99 — не DEAD.
- **C.** `CINDER_NO_POST` / `passthrough_amount` — DEV-TOOL (6.7), сохраняется.
- **D.** `terrain.gd` плоский (`height_at()=0`, L93) — осознанное состояние R3, не баг; производные и плоскостные допущения — 6.4 A.
- **R4.** `battle.gd`, `post_process.gd`, `post_process_blit.gdshader`, `scenes/battle/battle.tscn`, `battle_hud.tscn` — ACTIVE; пост-код боя не помечен латентным/мёртвым.
- **Удалений и правок существующих файлов не выполнялось.** В коммит добавлен только `AUDIT.md`.
