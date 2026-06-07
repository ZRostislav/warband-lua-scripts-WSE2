print("[eventR] Loading...")

SLOT_PLAYER_ELIMINATED = 80

local FIXED           = 100
local CENTER_X        = 194.0
local CENTER_Y        = 156.0
local SPR_LOOT_BUTTON = 1606
local SPR_CHEST       = 150

-- Радиусы зон
local RADIUS_1          = 10.0
local RADIUS_2          = 30.0
local RADIUS_3          = 50.0
local RADIUS_RAND_MIN   = 60.0
local RADIUS_RAND_MAX   = 100.0
local RADIUS_CHAOS_MIN  = 10.0
local RADIUS_CHAOS_MAX  = 100.0

-- Количество сундуков
local COUNT_1         = 12
local COUNT_2         = 16
local COUNT_3         = 20
local COUNT_RAND      = 100
local COUNT_CHAOS     = 150

-- Таблицы лута
-- loot_center: пары {weapon_id, ammo_id} или {weapon_id, nil} если патроны не нужны
local loot_center = {
    {110, nil},   -- Banhammer
    {227, nil},   -- Grenade
    {30, 117},   
    {32, 117},  
    {31,  117},   -- Blunderbuss + Bullets
}

-- Зона 1 (ближайшая) — лучшие мушкеты + штуцеры + пики
local loot_zone1  = {
    28, 38, 42, 44, 46, 48, 50,  -- Baker Rifle, Charleville, Brown Bess, Musket 1808, Austrian, Potsdam, Prussian 1806
    26, 19, 20, 23,              -- Russian Rifle 1805, Russian Cav Stutzer, Gusarskiy Karabin, British Carbine
    127, 128, 129, 130,          -- French Lance, Prussian Lance, Austrian Lance, Saxon Lance
    131, 132,                    -- Russian Cossack Pike, Russian Lancer Pike
}

-- Зона 2 — средние мушкеты + кав. пистолеты + офицерские сабли + ополченческое оружие
local loot_zone2  = {
    7, 10, 13, 16,               -- Mousqueton FR, Mousqueton Light, Dragoon Musket FR, Dragoon Musket RU
    1, 5, 6,                     -- French Cav Pistol, Russian Pistol, British Pistol
    52, 53, 54, 55, 56, 57,      -- French Art Officer Sword, Carabineer Sword, Briquet Garde, Light Cav Sabre Garde, Heavy Cav Sabre Garde, Inf Officer Sabre Garde
    66, 67, 68, 69, 73, 79,      -- Russian Sabre 1798, 1809, Sword 1810, Guard Sword 1799, Officer Sword, Guard Officer Sword
    84, 85, 90,                  -- British Highlander Officer Sword, Heavy Cav Sword, Officer Sword
    133, 134, 142, 145,          -- Russian Opolcheniye Pike, Kosa, Peasant Pike, Rogatina
    228, 229,                    -- Sapper Axe, Sapper Axe Rus
}

-- Зона 3 — пистолеты + рядовые сабли + крестьянское оружие получше
local loot_zone3  = {
    2, 3, 4,                     -- French Officer Pistol, Pistol 1766, Pistol 1777
    58, 59, 60, 61, 62, 63, 64, 65,  -- French Heavy Cav Off Sabre, Inf Off Sabre, Light Cav Off Sabre, Light Inf Off Sabre, Line Cav Sabre, Briquet, Light Cav Sabre, Sappeur Sword
    70, 71, 78, 80,              -- Russian Briquet 1807, Jaeger Bayonet, Kindjal, Sappeur Dagger
    86, 87, 91, 93,              -- British Light Cav Sabre, Baker Bayonet, Austrian Briquet, Austrian Jaeger Bayonet
    99, 100, 101,                -- Training Officer Sword, Heavy Sword, Light Sabre
    75, 98, 144,                 -- Russian Peasant Axe, Axe Landwehr, 2-handed Axe
    135, 136, 137, 139,          -- Russian Peasant Fork, Pitchfork, Sap/Kol, Kosa 2
}

-- Rand (далеко) — только крестьянское/ближний бой, ноль огнестрела
local loot_rand   = {
    82, 83, 76,                  -- Peasant Knife, Serp, Broken Bottle
    140, 141, 143,               -- Club, Birch Club, Kuvalda
    138,                         -- Birch Trunk
}

-- Chaos — полностью рандомная зона, всё что угодно (радиус 10-100)
local loot_chaos  = {
    -- Мушкеты
    38, 40, 42, 44, 46, 48, 50, 7, 10, 13, 16, 163,
    -- Штуцеры / карабины
    28, 26, 19, 20, 23,
    -- Пистолеты
    1, 2, 3, 4, 5, 6,
    -- Сабли / мечи / шпаги
    52, 53, 54, 55, 56, 57, 58, 59, 60, 61, 62, 63, 64, 65,
    66, 67, 68, 69, 70, 71, 73, 78, 79, 80,
    84, 85, 86, 87, 90, 91, 93, 99, 100, 101,
    -- Топоры и крестьянское
    75, 76, 82, 83, 98, 138, 140, 141, 143, 144,
    -- Пики и древковое
    127, 128, 129, 130, 131, 132, 133, 134, 135, 136, 137, 139, 142, 145,
    -- Сапёрное
    228, 229,
    -- Гранаты
    227, 233,
    -- Инструменты
    216, 226, 224, 231, 230,
}

local all_props    = {}
local btn_to_chest = {}
local btn_to_loot  = {}

-- ================================================================
--  TRAP CHEST — взрывчатка-ловушка
--  С шансом TRAP_CHANCE при открытии сундука срабатывает ловушка:
--  игрок получает предупреждение, а через TRAP_DELAY секунд —
--  смертельный урон всем в радиусе TRAP_RADIUS.
-- ================================================================
local TRAP_CHANCE      = 10    -- % шанс ловушки (0–100)
local TRAP_DELAY_MIN   = 2     -- минимум секунд до взрыва
local TRAP_DELAY_MAX   = 3     -- максимум секунд до взрыва
local TRAP_RADIUS      = 6.0   -- радиус взрыва в метрах
local TRAP_DAMAGE      = 9999  -- урон (гарантированная смерть)

-- Таблица активных ловушек
local active_traps = {}

-- ── Параметры ловушки центрального сундука ────────────────────────
local TRAP_CENTER_CHANCE      = 10
local TRAP_CENTER_CRATE_SCALE = 30.0
local TRAP_CENTER_RADIUS      = 10.0

-- Набор chest_instance центрального сундука (для определения в триггере)
local center_chests = {}

-- ── Константы визуала ─────────────────────────────────────────────
local SPR_CRATE_EXPLOSIVE = 1306          -- spr_crate_explosive
local PSYS_EXPLOSION_FLASH     = 74   -- psys_explosion_flash
local PSYS_EXPLOSION_SMOKE     = 75   -- psys_explosion_smoke
local PSYS_EXPLOSION_PARTICLES = 77   -- psys_explosion_particles

local SND_EXPLOSION = game.const.snd_explosion
local SND_FUSE = game.const.snd_cannon_fuse

-- ── Спавн визуального пропа взрывчатки ───────────────────────────
-- Спавним spr_crate_explosive на позиции сундука и сразу активируем
local TRAP_CRATE_SCALE = 5.0  

local function trap_spawn_crate(x, y, z, scale)
    scale = scale or TRAP_CRATE_SCALE
    game.init_position(10)
    game.position_set_x(10, x * FIXED)
    game.position_set_y(10, y * FIXED)
    game.position_set_z(10, z * FIXED)
    game.set_spawn_position(10)
    game.copy_position(49, 10)

    game.call_script(game.script.find_or_create_scene_prop_instance,
        SPR_CRATE_EXPLOSIVE, 1, 0, 1,
        scale * FIXED, scale * FIXED, scale * FIXED)

    local inst = game.reg[0]
    game.scene_prop_set_slot(inst, game.const.scene_prop_slot_in_use, 1)
    return inst
end

-- ── Убрать проп взрывчатки за карту ─────────────────────────────
local function trap_remove_crate(inst)
    game.init_position(56)
    game.position_set_x(56, 99999 * FIXED)
    game.position_set_y(56, 99999 * FIXED)
    game.position_set_z(56, 0)
    game.prop_instance_enable_physics(inst, 0)
    game.prop_instance_set_position(inst, 56)
    game.scene_prop_set_slot(inst, game.const.scene_prop_slot_in_use, 0)
end
-- ── Визуальный тик дыма (обратный отсчёт) ───────────────────────
local function trap_fuse_tick(x, y, z, secs_left)
    local PSYS_FUSE_TICK = 71
    game.init_position(56)
    game.position_set_x(56, x * FIXED)
    game.position_set_y(56, y * FIXED)
    game.position_set_z(56, z * FIXED)
    game.particle_system_burst(PSYS_FUSE_TICK, 56, 30)
    -- Звук шипения (pos56 уже установлен)
    game.call_script(game.script.multiplayer_server_play_sound_at_position, SND_FUSE)
end

-- ── Взрыв: частицы + урон + уборка пропа ─────────────────────────
local function trap_explode(trap)
    local ex, ey, ez = trap.x, trap.y, trap.z
    local radius = trap.radius or TRAP_RADIUS

    -- Убрать визуальный проп
    if trap.crate_inst then
        trap_remove_crate(trap.crate_inst)
    end

    -- Частицы взрыва (pos56)
    game.init_position(56)
    game.position_set_x(56, ex * FIXED)
    game.position_set_y(56, ey * FIXED)
    game.position_set_z(56, ez * FIXED)
    game.particle_system_burst(PSYS_EXPLOSION_FLASH,     56, 1)
    game.particle_system_burst(PSYS_EXPLOSION_SMOKE,     56, 80)
    game.particle_system_burst(PSYS_EXPLOSION_PARTICLES, 56, 60)

    -- Звук взрыва (pos56 уже установлен)
    game.call_script(game.script.multiplayer_server_play_sound_at_position, SND_EXPLOSION)

    -- Урон всем игрокам в радиусе TRAP_RADIUS
    for player_id in game.playersIt(true) do
        if not game.player_is_active(player_id) then goto continue end
        local agent_id = game.op.player_get_agent_id(player_id)
        if not agent_id or agent_id < 0 then goto continue end
        if not game.agent_is_active(agent_id) then goto continue end
        if not game.agent_is_alive(agent_id) then goto continue end

        game.agent_get_position(57, agent_id)
        local p = game.preg[57]
        local dx = p.o.x - ex
        local dy = p.o.y - ey
        local dist = math.sqrt(dx * dx + dy * dy)

        if dist <= radius then
            print("[TRAP] Killing player", player_id, "dist=", dist, "radius=", radius)
            game.call_script(game.script.multiplayer_server_slay_player, player_id, 0)
        end
        ::continue::
    end
end

-- ── Запустить ловушку ────────────────────────────────────────────
local function trap_arm(player_no, chest_x, chest_y, chest_z, crate_scale, radius)
    crate_scale = crate_scale or TRAP_CRATE_SCALE
    radius      = radius      or TRAP_RADIUS
    local delay = math.random(TRAP_DELAY_MIN, TRAP_DELAY_MAX)

    local crate_inst = trap_spawn_crate(chest_x, chest_y, chest_z, crate_scale)

    local trap = { x = chest_x, y = chest_y, z = chest_z, crate_inst = crate_inst, radius = radius }

    -- Подписываемся на тик каждую секунду для обратного отсчёта
    local ticks_left   = delay
    local tick_handle

    tick_handle = event_mgr.subscribe("timer_1", function()
        ticks_left = ticks_left - 1

        if ticks_left > 0 then
            -- Визуальный дым + сообщение
            trap_fuse_tick(chest_x, chest_y, chest_z, ticks_left)
        else
            -- Время вышло — взрываем
            event_mgr.unsubscribe("timer_1", tick_handle)
            trap_explode(trap)
            for i = #active_traps, 1, -1 do
                if active_traps[i] == trap then
                    table.remove(active_traps, i)
                    break
                end
            end
        end
    end)

    trap.tick_handle = tick_handle
    table.insert(active_traps, trap)
end

local spawned_agents = {}
local ITEM_SLOTS = {0,1,2,3,4,5,6,7}
local is_resetting = false

local function strip_agent(agent_id)
    for _, slot in ipairs(ITEM_SLOTS) do
        local item_id = game.op.agent_get_item_slot(agent_id, slot)
        if item_id and item_id >= 0 then
            game.agent_unequip_item(agent_id, item_id)
        end
    end
end

-- Спавн одного сундука
local function spawn_chest(x, y, z_chest, z_btn, rot_deg, loot_table, scale, btn_scale)
    game.init_position(0)
    game.position_set_x(0, x * FIXED)
    game.position_set_y(0, y * FIXED)
    game.position_set_z(0, z_chest * FIXED)
    game.position_set_z_to_ground_level(0)
    game.position_rotate_z(0, rot_deg)
    game.set_spawn_position(0)
    game.copy_position(49, 0)

    local chest_inst
    if scale then
        game.call_script(game.script.find_or_create_scene_prop_instance,
            SPR_CHEST, 1, 0, 1,
            scale * FIXED, scale * FIXED, scale * FIXED)
        chest_inst = game.reg[0]
    else
        game.spawn_scene_prop(SPR_CHEST)
        chest_inst = game.reg[0]
    end

    game.init_position(0)
    game.position_set_x(0, x * FIXED)
    game.position_set_y(0, y * FIXED)
    game.position_set_z(0, z_btn)
    game.position_rotate_z(0, rot_deg)
    game.set_spawn_position(0)
    game.copy_position(49, 0)

    local btn_inst
    local effective_btn_scale = btn_scale or scale
    if effective_btn_scale then
        game.call_script(game.script.find_or_create_scene_prop_instance,
            SPR_LOOT_BUTTON, 1, 0, 1,
            effective_btn_scale * FIXED, effective_btn_scale * FIXED, effective_btn_scale * FIXED)
        btn_inst = game.reg[0]
    else
        game.spawn_scene_prop(SPR_LOOT_BUTTON)
        btn_inst = game.reg[0]
    end

    btn_to_chest[btn_inst] = chest_inst
    btn_to_loot[btn_inst]  = loot_table
    table.insert(all_props, chest_inst)
    table.insert(all_props, btn_inst)

    return chest_inst, btn_inst
end

local function spawn_circle(cx, cy, radius, count, loot_table)
    for i = 1, count do
        local angle   = (2 * math.pi / count) * (i - 1)
        local x       = cx + radius * math.cos(angle)
        local y       = cy + radius * math.sin(angle)
        local rot_deg = math.deg(angle) + 90
        local chest, btn = spawn_chest(x, y, 0.5, 120, rot_deg, loot_table)
        print("[Spawn Circle] chest=", chest, "btn=", btn, "x=", x, "y=", y)
    end
end

local function spawn_random(cx, cy, r_min, r_max, count, loot_table)
    for i = 1, count do
        local angle   = math.random() * 2 * math.pi
        local dist    = r_min + math.random() * (r_max - r_min)
        local x       = cx + dist * math.cos(angle)
        local y       = cy + dist * math.sin(angle)
        local rot_deg = math.deg(angle) + 90
        local chest, btn = spawn_chest(x, y, 0.5, 120, rot_deg, loot_table)
        print("[Spawn Random] chest=", chest, "btn=", btn, "x=", x, "y=", y)
    end
end

local function spawn_button(x, y, z, rot_deg, loot_table, chest_inst, scale)
    game.init_position(0)
    game.position_set_x(0, x * FIXED)
    game.position_set_y(0, y * FIXED)
    game.position_set_z(0, z)
    game.position_rotate_z(0, rot_deg)
    game.set_spawn_position(0)
    game.copy_position(49, 0)

    local btn_inst
    if scale then
        game.call_script(game.script.find_or_create_scene_prop_instance,
            SPR_LOOT_BUTTON, 1, 0, 1,
            scale * FIXED, scale * FIXED, scale * FIXED)
        btn_inst = game.reg[0]
    else
        game.spawn_scene_prop(SPR_LOOT_BUTTON)
        btn_inst = game.reg[0]
    end

    btn_to_chest[btn_inst] = chest_inst
    btn_to_loot[btn_inst]  = loot_table
    table.insert(all_props, btn_inst)
    return btn_inst
end

local function spawn_center(cx, cy, loot_table)
    local scale      = 40
    local btn_z      = 120 * 2
    local btn_offset = 2.0
    local chest, _   = spawn_chest(cx, cy, 0.5, btn_z, 0, loot_table, scale, nil)
    center_chests[chest] = true   -- помечаем как центральный
    print("[Spawn Center] chest=", chest)
    local btn1 = spawn_button(cx, cy + btn_offset, btn_z, 0, loot_table, chest, 1)
    local btn2 = spawn_button(cx, cy - btn_offset, btn_z, 0, loot_table, chest, 1)
    print("[Spawn Center] btn1=", btn1, "btn2=", btn2)
end

-- ================================================================
--  Триггер стрипа агентов
--  ЗАБЛОКИРОВАН в режиме event_mode
-- ================================================================
game.addTrigger("mst_multiplayer_dm", 0.5, 0, 0, function()
    if event_mode then return true end   -- <-- блокировка

    local max = game.op.get_max_players()
    for i = 0, max - 1 do
        if game.agent_is_active(i) and game.agent_is_alive(i)
            and not game.agent_is_non_player(i)
            and not (chest_bot_ids and chest_bot_ids[i]) then
            if not spawned_agents[i] then
                spawned_agents[i] = true
                strip_agent(i)
            end
        else
            spawned_agents[i] = nil
        end
    end
    return true
end)

-- ================================================================
--  Триггер кнопки лута
--  ЗАБЛОКИРОВАН в режиме event_mode
-- ================================================================
game.addScenePropTrigger(SPR_LOOT_BUTTON, -44, function()
    if event_mode then return true end   -- <-- блокировка

    local agent_id, _      = game.store_trigger_param_1(0)
    local prop_instance, _ = game.store_trigger_param_2(0)

    local chest_instance = btn_to_chest[prop_instance]
    if not chest_instance then
        print("[Loot] Already looted!")
        return true
    end

    local loot_table = btn_to_loot[prop_instance]
    btn_to_chest[prop_instance] = nil
    btn_to_loot[prop_instance]  = nil

    math.randomseed(os.time() + agent_id + prop_instance)
    local entry = loot_table[math.random(#loot_table)]

    -- ── Бот-ловушка: может сохранить сундук на месте ──────────────
    local bot_spawned = chest_bot_try_spawn(agent_id, prop_instance, chest_instance)

    if type(entry) == "table" then
        -- Пара {weapon_id, ammo_id} — выдаём оружие и патроны
        game.agent_equip_item(agent_id, entry[1])
        if entry[2] then
            game.agent_equip_item(agent_id, entry[2])
        end
        print("[Loot] Agent", agent_id, "got weapon", entry[1], "ammo", entry[2])
    else
        -- Обычный одиночный предмет
        game.agent_equip_item(agent_id, entry)
        print("[Loot] Agent", agent_id, "got item", entry)
    end

    -- ── Бросок на ловушку ─────────────────────────────────────────
    local is_center  = center_chests[chest_instance]
    local chance     = is_center and TRAP_CENTER_CHANCE      or TRAP_CHANCE
    local crt_scale  = is_center and TRAP_CENTER_CRATE_SCALE or TRAP_CRATE_SCALE
    local crt_radius = is_center and TRAP_CENTER_RADIUS      or TRAP_RADIUS

    if math.random(100) <= chance then
        game.prop_instance_get_position(13, chest_instance)
        local cp = game.preg[13]
        local player_no = game.op.agent_get_player_id(agent_id)
        trap_arm(player_no, cp.o.x, cp.o.y, cp.o.z, crt_scale, crt_radius)
        print("[Loot] TRAP triggered for agent", agent_id, "center=", is_center)
    end
    -- ─────────────────────────────────────────────────────────────
    -- Убираем кнопку всегда; сундук убираем только если бот НЕ появился
    game.call_script(game.script.clean_up_prop_instance_with_childs, prop_instance)
    game.call_script(game.script.clean_up_prop_instance_with_childs, chest_instance)

    print("[Loot] Done!")
    return true
end)

-- ================================================================
--  Триггер спавна сундуков
--  ЗАБЛОКИРОВАН в режиме event_mode
-- ================================================================
local chests_spawned = false

game.addTrigger("mst_multiplayer_dm", 5, 5, 0, function()
    if event_mode then return true end   -- <-- блокировка
    if chests_spawned then return true end
    chests_spawned = true
    math.randomseed(os.time())
    btn_to_chest = {}
    btn_to_loot  = {}

    spawn_center(CENTER_X, CENTER_Y, loot_center)
    spawn_circle(CENTER_X, CENTER_Y, RADIUS_1, COUNT_1, loot_zone1)
    spawn_circle(CENTER_X, CENTER_Y, RADIUS_2, COUNT_2, loot_zone2)
    spawn_circle(CENTER_X, CENTER_Y, RADIUS_3, COUNT_3, loot_zone3)
    spawn_random(CENTER_X, CENTER_Y, RADIUS_RAND_MIN, RADIUS_RAND_MAX, COUNT_RAND, loot_rand)
    spawn_random(CENTER_X, CENTER_Y, RADIUS_CHAOS_MIN, RADIUS_CHAOS_MAX, COUNT_CHAOS, loot_chaos)

    print("[Chest] All chests spawned!")
    return true
end)

-- ================================================================

function reset_chests()
    is_resetting = true

    game.init_position(1)
    game.position_set_x(1, 99999 * FIXED)
    game.position_set_y(1, 99999 * FIXED)
    game.position_set_z(1, 0)

    for _, inst in ipairs(all_props) do
        game.prop_instance_enable_physics(inst, 0)
        game.prop_instance_set_position(inst, 1)
        game.scene_prop_set_slot(inst, game.const.scene_prop_slot_in_use, 0)
    end

    all_props      = {}
    btn_to_chest   = {}
    btn_to_loot    = {}
    center_chests  = {}
    chests_spawned = false

    for player_id in game.playersIt(true) do
        game.player_set_slot(player_id, SLOT_PLAYER_ELIMINATED, 0)
        game.player_set_slot(player_id, 22, 0)
    end

    for player_id in game.playersIt(true) do
        local team = game.op.player_get_team_no(player_id)
        if team == game.const.multi_team_spectator then
            game.sreg[15] = "ПЕРЕЗАПУСК! Ждите старта. Вы возвращены в игру — выберите юнита."
            game.multiplayer_send_string_to_player(player_id, game.const.multiplayer_event_show_server_message, 15)
            game.player_set_team_no(player_id, 0)
        else
            game.sreg[15] = "ПЕРЕЗАПУСК! Ждите старта."
            game.multiplayer_send_string_to_player(player_id, game.const.multiplayer_event_show_server_message, 15)
        end
    end

    for player_id in game.playersIt(true) do
        local agent_id = game.op.player_get_agent_id(player_id)
        if agent_id and agent_id >= 0 and game.agent_is_active(agent_id) then
            strip_agent(agent_id)
            game.call_script(game.script.multiplayer_server_slay_player, player_id, 0)
        end
    end

    -- freeze_all_players()
    is_resetting = false
end

function freeze_agent(agent_id)
    local player_id = game.op.agent_get_player_id(agent_id)
    if player_id and player_id >= 0 then
        game.call_script(game.script.multiplayer_server_freeze_player, player_id, 1)
    end
end

function unfreeze_agent(agent_id)
    local player_id = game.op.agent_get_player_id(agent_id)
    if player_id and player_id >= 0 then
        game.call_script(game.script.multiplayer_server_freeze_player, player_id, 0)
    end
end

function freeze_all_players()
    for player_id in game.playersIt(true) do
        game.call_script(game.script.multiplayer_server_freeze_player, player_id, 1)
    end
end

function unfreeze_all_players()
    for player_id in game.playersIt(true) do
        game.call_script(game.script.multiplayer_server_freeze_player, player_id, 0)
    end
end

-- ================================================================
--  Спавн агента
--  В event_mode: не замораживаем (игрок свободен для /skin),
--                НО выбывших по-прежнему блокируем
-- ================================================================
event_mgr.subscribe("ti_on_agent_spawn", function()
    local agent_id = game.op.store_trigger_param_1()
    if not game.agent_is_human(agent_id) then return end

    local player_id = game.op.agent_get_player_id(agent_id)
    if player_id and player_id >= 0 then
        local eliminated = game.op.player_get_slot(player_id, SLOT_PLAYER_ELIMINATED)
        if eliminated == 1 then
            game.call_script(game.script.multiplayer_server_slay_player, player_id, 0)
            game.call_script(game.script.multiplayer_server_spec_player, player_id)
            game.sreg[15] = "Вы выбыли и не можете участвовать до следующего раунда."
            game.multiplayer_send_string_to_player(player_id, game.const.multiplayer_event_show_server_message, 15)
            return
        end
    end

    if event_mode then
        -- В режиме события игроки НЕ замораживаются — они свободно ходят и меняют скин
        return
    end

    -- Обычный режим — замораживаем до /start
    freeze_agent(agent_id)
end)

-- ================================================================
--  Смерть агента
--  В event_mode: не переводим в спектаторы и не помечаем выбывшим
-- ================================================================
event_mgr.subscribe("ti_on_agent_killed_or_wounded", function()
    if is_resetting then return end
    if event_mode then return end   -- <-- блокировка

    local agent_id   = game.op.store_trigger_param_1()
    local is_wounded = game.op.store_trigger_param_3()
    if is_wounded == 0 then
        local player_id = game.op.agent_get_player_id(agent_id)
        if player_id and player_id >= 0 and game.player_is_active(player_id) then
            -- Защита: не трогаем босса во время принудительного респавна для масштаба
            if boss_scale_respawn_player and player_id == boss_scale_respawn_player then
                return
            end
            game.player_set_slot(player_id, SLOT_PLAYER_ELIMINATED, 1)
            game.call_script(game.script.multiplayer_server_spec_player, player_id)
            game.sreg[15] = "Вы выбыли из игры! Вы переведены в наблюдатели."
            game.multiplayer_send_string_to_player(player_id, game.const.multiplayer_event_show_server_message, 15)
        end
    end
end)

-- ================================================================
--  Вход игрока на сервер
--  В event_mode: не блокируем выбывших (режим другой)
-- ================================================================
event_mgr.subscribe("ti_server_player_joined", function()
    local player_id = game.op.store_trigger_param_1()
    if not game.player_is_active(player_id) then return end
    if event_mode then return end   -- <-- блокировка

    local eliminated = game.op.player_get_slot(player_id, SLOT_PLAYER_ELIMINATED)
    if eliminated == 1 then
        game.call_script(game.script.multiplayer_server_spec_player, player_id)
        game.sreg[15] = "Вы выбыли и не можете участвовать до следующего раунда."
        game.multiplayer_send_string_to_player(player_id, game.const.multiplayer_event_show_server_message, 15)
    end
end)

print("[eventR] Ready!")
return true