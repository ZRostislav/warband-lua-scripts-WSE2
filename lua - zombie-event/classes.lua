print("[classes] Loading...")


classes = classes or {}


local TEAM_BOSS    = 0
local BOSS_CENTER_X = 194.0

-- Проверка: является ли игрок боссом.
-- Используем команду (надёжнее всего) + перекрёстную проверку с boss_all.
local function is_boss_player(player_no)
    if not game.player_is_active(player_no) then return false end
    if boss_get_current_player and player_no == boss_get_current_player() then return true end
    if bb_get_boss_player        and player_no == bb_get_boss_player()        then return true end
    -- TEAM_BOSS=0 совпадает с TEAM_HUMAN, поэтому проверку по команде
    -- делаем ТОЛЬКО когда активен Boss Battle. Иначе все люди (team 0)
    -- ложно определялись бы как боссы и не получали класс при спавне.
    if bb_is_active and bb_is_active() then
        local team = game.op.player_get_team_no(player_no)
        if team == TEAM_BOSS then return true end
    end
    return false
end
local BOSS_CENTER_Y = 156.0

local ALL_SLOTS   = {0, 1, 2, 3, 4, 5, 6, 7}
local SLOT_HEAD   = 4
local SLOT_BODY   = 5
local SLOT_LEGS   = 6
local SLOT_GLOVES = 7
local SYNC_EVENT  = game.const.multiplayer_event_return_agent_set_item

local PLAYER_ACTION_KEY_B       = 18
local PLAYER_ACTION_CUSTOM_MENU = game.const.player_action_custom_order_menu_interact or 20
local CLASS_MENU_FLAG           = 79   -- boss_panel = 78
local BUILD_MENU_FLAG           = 80   -- меню строений для людей

local KEY_1 = game.const.custom_order_menu_key_1 or 1

local MEDIC_FLAG_PROP_ID  = 433   -- spr_headquarters_flag_red (флаг лечения)
local MEDIC_DYE_PROP_ID   = 340   -- spr_dye_blue (круг лечения)
local TURRET_PROP_ID      = 1463  -- legacy, больше не используется (turret-bot)
local TURRET_BOX_PROP_ID  = 1138   -- spr_box_a_dynamic -- str_gabion_construct = 851
local TURRET_FENCE_PROP_ID = 148  -- spr_crude_fence_small_b

local MEDIC_FIXED         = 100   -- fixed-point масштаб позиции
local MEDIC_RING_RADIUS   = 5.0   -- радиус круга лечения (м)
local MEDIC_RING_SPACING  = 2.0   -- расстояние между объектами круга
local MEDIC_PROP_SCALE    = 10    -- размер объектов лечения

local TURRET_INSTANCES     = { 0, 1, 2, 3 }
local TURRET_BOT_TROOP     = game.const.trp_russian_infantry_ai or game.const.trp_rhine_sapper
local TURRET_BOT_ITEMS = {
    head   = 605, -- пусто
    body   = 337, -- мундир
    legs   = 837, -- пусто
    gloves = 865, -- перчатки
    weapon = 30,  -- мушкет
    ammo   = 117, -- патроны
}

local TURRET_BOX_SCALE = 15 * MEDIC_FIXED  -- размер коробки турели в fixed-point

local HIDDEN_X = 99900 * 100
local HIDDEN_Y = 99900 * 100


-- ================================================================
--  Классы для зомби-режима
--  Команды людей: TEAM_HUMAN (0, команда 1 в UI)
--    1 = Человек (trp_austrian_infantry)
--    2 = Человек (trp_austrian_infantry2)  — тот же набор
--  Команда зомби: TEAM_ZOMBIE (1, команда 2 в UI)
--    3 = Зомби обычный   (trp_rhine_infantry_bavaria)
--    4 = Зомби быстрый   (trp_rhine_infantry_wurttemberg)
--    5 = Зомби толстый   (trp_rhine_infantry_saxony)
--    6 = Зомби рандомный (trp_rhine_infantry_wurttemberg2) -> получает 3/4/5
-- ================================================================

-- Варианты одежды для людей: рандомно выбираем при спавне
local HUMAN_OUTFIT_VARIANTS = {
    { [SLOT_HEAD] = 699, [SLOT_BODY] = 500, [SLOT_LEGS] = 847 },
    { [SLOT_HEAD] = 699, [SLOT_BODY] = 328, [SLOT_LEGS] = 847 },
    { [SLOT_HEAD] = 596, [SLOT_BODY] = 500, [SLOT_LEGS] = 847 },
    { [SLOT_HEAD] = 596, [SLOT_BODY] = 328, [SLOT_LEGS] = 847 },
}

local CLASS_DEFS = {

    -- ── ЛЮДИ ──────────────────────────────────────────────────────
    [1] = {
        id = 1, name = "Человек",
        description = "Выживи. Перезарядка очень быстрая.",
        team = 0,  -- TEAM_HUMAN
        speed_passive = 100,
        reload_speed  = 300,  -- очень быстрая перезарядка
        outfit_variants = HUMAN_OUTFIT_VARIANTS,
        weapons = {
            46,   -- itm_austrian_musket
            117,  -- ammo
        },
        abilities = {},
    },

    [2] = {
        id = 2, name = "Человек",
        description = "Выживи. Перезарядка очень быстрая.",
        team = 0,  -- TEAM_HUMAN
        speed_passive = 100,
        reload_speed  = 300,
        outfit_variants = HUMAN_OUTFIT_VARIANTS,
        weapons = {
            46,
            117,
        },
        abilities = {},
    },

    -- ── ЗОМБИ ─────────────────────────────────────────────────────
    [3] = {
        id = 3, name = "Зомби",
        description = "Обычный зомби.",
        team = 1,  -- TEAM_ZOMBIE
        speed_passive = 100,
        hp_modifier  = 100,  -- базовое здоровье
        outfit = {
            [SLOT_HEAD] = 744,
            [SLOT_BODY] = 467,
            [SLOT_LEGS] = 855,
        },
        weapons = { 82 },
        abilities = {},
    },

    [4] = {
        id = 4, name = "Быстрый зомби",
        description = "Быстрый, но здоровья меньше.",
        team = 1,
        speed_passive = 145,
        hp_modifier  = 60,
        outfit = {
            [SLOT_HEAD] = 580,
            [SLOT_BODY] = 525,
            [SLOT_LEGS] = 855,
        },
        weapons = { 82 },
        abilities = {},
    },

    [5] = {
        id = 5, name = "Толстый зомби",
        description = "Много здоровья, но медленный. [B] — переключить замедление.",
        team = 1,
        speed_passive = 65,
        speed_slow    = 35,
        hp_modifier  = 200,
        outfit = {
            [SLOT_HEAD] = 662,
            [SLOT_BODY] = 430,
            [SLOT_LEGS] = 855,
        },
        weapons = { 82 },
        abilities = {},
    },
}



-- ================================================================
--  Виртуальный HP для зомби (система из boss_all.lua)
--
--  Каждый зомби-класс имеет свой пул HP:
--    Обычный зомби  (3): 300 HP
--    Быстрый зомби  (4): 180 HP
--    Толстый зомби  (5): 600 HP
--
--  Зомби «бессмертен» в движке (реальный HP держится у потолка).
--  Виртуальный HP убывает при попаданиях.
--  При попадании — приватное сообщение только стрелявшему и зомби.
-- ================================================================

local ZOMBIE_VIRTUAL_HP = {
    [3] = 180,   -- Зомби обычный
    [4] = 80,   -- Зомби быстрый
    [5] = 300,   -- Зомби толстый
}

local ZOMBIE_REAL_HP = 100  -- движковый HP зомби (держим у потолка)

local info_msg
local info_msg_color

-- Состояние: [agent_id] -> { virtual_hp, max_hp, player_no, immortal_handle, grace, kill_flag }
local zombie_hp_state = {}

-- Обратный индекс: player_no -> agent_id (актуальный агент зомби)
local zombie_agent_of = {}

local function zh_is_zombie_agent(agent_id)
    return zombie_hp_state[agent_id] ~= nil
end

-- Найти player_no атакующего агента (param_2 в ti_on_agent_hit)
local function zh_find_attacker_player(attacker_agent)
    if not attacker_agent or attacker_agent < 0 then return nil end
    for p in game.playersIt(true) do
        if game.player_is_active(p) then
            local ag = game.op.player_get_agent_id(p)
            if ag == attacker_agent then return p end
        end
    end
    return nil
end

-- Остановить тик бессмертия зомби
local function zh_stop_immortal(agent_id)
    local st = zombie_hp_state[agent_id]
    if not st then return end
    if st.immortal_handle then
        event_mgr.unsubscribe("timer_0.1", st.immortal_handle)
        st.immortal_handle = nil
    end
end

-- Удалить всё состояние для агента
local function zh_clear_agent(agent_id)
    local st = zombie_hp_state[agent_id]
    if st then
        zh_stop_immortal(agent_id)
        zombie_agent_of[st.player_no] = nil
    end
    zombie_hp_state[agent_id] = nil
end

-- Инициализировать virtual HP для нового агента-зомби
local function zh_init(player_no, agent_id, class_id)
    local max_hp = ZOMBIE_VIRTUAL_HP[class_id]
    if not max_hp then return end  -- не зомби-класс

    -- Сбросить предыдущее состояние этого игрока (если был старый агент)
    local old_agent = zombie_agent_of[player_no]
    if old_agent and old_agent ~= agent_id then
        zh_clear_agent(old_agent)
    end

    -- Инициализируем HP
    zombie_hp_state[agent_id] = {
        virtual_hp     = max_hp,
        max_hp         = max_hp,
        player_no      = player_no,
        immortal_handle = nil,
        grace          = 20,   -- 2 сек грейс после спавна
        kill_flag      = false,
    }
    zombie_agent_of[player_no] = agent_id

    -- Выставляем реальный HP в движке
    game.agent_set_hit_points(agent_id, ZOMBIE_REAL_HP, 0)
    game.agent_set_hit_points(agent_id, ZOMBIE_REAL_HP, 1)
    game.agent_set_no_death_knock_down_only(agent_id, 1)

    -- Тик бессмертия: держим реальный HP у потолка
    local st = zombie_hp_state[agent_id]
    st.immortal_handle = event_mgr.subscribe("timer_0.1", function()
        if not zombie_hp_state[agent_id] then return end
        if not game.agent_is_active(agent_id) then return end
        if not game.agent_is_alive(agent_id) then return end

        if st.grace > 0 then st.grace = st.grace - 1 end

        -- Держим реальный HP у потолка
        local real = game.op.store_agent_hit_points(agent_id, 1) or 0
        if real < 1 then
            game.agent_set_hit_points(agent_id, 1, 1)
        end
        game.agent_set_hit_points(agent_id, ZOMBIE_REAL_HP, 1)
    end)

    print(string.format("[classes] zombie virtual HP init: player=%d agent=%d class=%d hp=%d",
        player_no, agent_id, class_id, max_hp))
end

-- Обработчик попадания по зомби
event_mgr.subscribe("ti_on_agent_hit", function()
    local hit_agent      = game.op.store_trigger_param_1()
    local attacker_agent = game.op.store_trigger_param_2()
    local damage         = game.op.store_trigger_param_3() or 0

    local st = zombie_hp_state[hit_agent]
    if not st then return end            -- не наш зомби
    if st.kill_flag then return end      -- уже убиваем
    if damage <= 0 then return end
    if st.grace > 0 then return end      -- грейс после спавна

    -- Уменьшаем виртуальный HP
    st.virtual_hp = math.max(0, st.virtual_hp - damage)

    -- Сообщаем только стрелявшему (если нашли) и самому зомби
    local zombie_pno    = st.player_no
    local attacker_pno  = zh_find_attacker_player(attacker_agent)

    local msg_attacker = string.format("[ЗОМБИ] Попал! Урон: -%d | HP зомби: %d / %d",
        damage, st.virtual_hp, st.max_hp)
    local msg_zombie   = string.format("[ЗОМБИ] Тебя ударили! -%d HP | Осталось: %d / %d",
        damage, st.virtual_hp, st.max_hp)

    if attacker_pno and attacker_pno ~= zombie_pno then
        info_msg_color(attacker_pno, msg_attacker, 0xFFCC00)
    end
    info_msg_color(zombie_pno, msg_zombie, 0xFF4444)

    -- Держим реальный HP, пока виртуальный > 0
    if st.virtual_hp > 0 then
        if game.agent_is_active(hit_agent) and game.agent_is_alive(hit_agent) then
            game.agent_set_hit_points(hit_agent, ZOMBIE_REAL_HP, 1)
        end
        return
    end

    -- virtual_hp достиг нуля — убиваем зомби
    print(string.format("[classes] zombie virtual HP 0, killing player=%d agent=%d",
        zombie_pno, hit_agent))
    st.kill_flag = true

    -- Снимаем бессмертие
    zh_stop_immortal(hit_agent)
    if game.agent_is_active(hit_agent) then
        game.agent_set_no_death_knock_down_only(hit_agent, 0)
    end

    -- Убиваем агента
    game.call_script(game.script.multiplayer_server_slay_player, zombie_pno, 0)

    -- Чистим state после смерти
    zombie_hp_state[hit_agent] = nil
    zombie_agent_of[zombie_pno] = nil
end)

-- При смерти/уходе агента — подчищаем state (на случай нестандартной смерти)
event_mgr.subscribe("ti_on_agent_killed_or_wounded", function()
    local agent_id   = game.op.store_trigger_param_1()
    local is_wounded = game.op.store_trigger_param_3()
    if is_wounded == 1 then return end   -- ранение, не смерть

    local st = zombie_hp_state[agent_id]
    if not st then return end

    if st.virtual_hp > 0 and not st.kill_flag then
        -- Ложная смерть (movement/knockback): возвращаем HP
        if game.agent_is_active(agent_id) then
            game.agent_set_hit_points(agent_id, ZOMBIE_REAL_HP, 1)
        end
        return
    end

    zh_clear_agent(agent_id)
end)

local troop_id_to_class = nil

-- Рандомный зомби: при спавне получает один из трёх зомби-классов случайно
local RANDOM_ZOMBIE_CLASSES = { 3, 4, 5 }

local function build_troop_id_table()
    if troop_id_to_class then return end
    troop_id_to_class = {}
    local mapping = {
        -- Люди
        { name = "trp_austrian_infantry",        class_id = 1 },
        { name = "trp_austrian_infantry2",       class_id = 2 },
        -- Зомби фиксированные
        { name = "trp_rhine_infantry_bavaria",      class_id = 3 },
        { name = "trp_rhine_infantry_wurttemberg",  class_id = 4 },
        { name = "trp_rhine_infantry_saxony",       class_id = 5 },
        -- Рандомный зомби — class_id = 0, обрабатывается отдельно
        { name = "trp_rhine_infantry_wurttemberg2", class_id = 0 },
    }
    for _, entry in ipairs(mapping) do
        local id = game.const[entry.name]
        if id then
            troop_id_to_class[id] = entry.class_id
            print(string.format("[classes] troop_id_to_class: %s=%d -> class %d",
                entry.name, id, entry.class_id))
        else
            print("[classes] WARNING: game.const['" .. entry.name .. "'] is nil!")
        end
    end
end

local function detect_class(player_no)
    build_troop_id_table()
    local ag = game.op.player_get_agent_id(player_no)
    local troop_id = -1
    if ag and ag >= 0 and game.agent_is_active(ag) then
        troop_id = game.op.agent_get_troop_id(ag) or -1
    end
    if troop_id < 0 then
        troop_id = game.op.player_get_troop_id(player_no) or -1
    end
    if troop_id >= 0 then
        local cid = troop_id_to_class[troop_id]
        if cid ~= nil then
            -- class_id = 0 означает рандомный зомби — выбираем случайный из 3/4/5
            if cid == 0 then
                cid = RANDOM_ZOMBIE_CLASSES[math.random(1, #RANDOM_ZOMBIE_CLASSES)]
            end
            return cid
        end
    end

    -- Фоллбэк: troop не распознан — определяем класс по команде игрока
    local team = game.op.player_get_team_no(player_no)
    if team == 0 then  -- TEAM_HUMAN
        print(string.format("[classes] player=%d -> troop not mapped, fallback to Human (class 1)", player_no))
        return 1
    elseif team == 1 then  -- TEAM_ZOMBIE
        local cid = RANDOM_ZOMBIE_CLASSES[math.random(1, #RANDOM_ZOMBIE_CLASSES)]
        print(string.format("[classes] player=%d -> troop not mapped, fallback to random zombie class %d", player_no, cid))
        return cid
    end
    return nil
end


info_msg = function(pno, msg)
    game.sreg[15] = msg
    game.multiplayer_send_string_to_player(
        pno, game.const.multiplayer_event_show_server_message, 15)
end

info_msg_color = function(pno, msg, color, troop_const)
    local ok = game.execOperation
        and game.const
        and game.const.multiplayer_event_return_mod_variable
        and game.const.mod_variable_custom_string_troop_id
        and game.const.multiplayer_event_return_custom_string
        and game.const.multiplayer_event_show_multiplayer_message
        and game.const.multiplayer_message_type_message_custom_color

    local trp = troop_const or (game.const and game.const.trp_custom_string_1)

    if ok and trp then
        local sent = pcall(function()
            game.execOperation(
                "multiplayer_send_3_int_to_player",
                pno,
                game.const.multiplayer_event_return_mod_variable,
                game.const.mod_variable_custom_string_troop_id,
                trp,
                0
            )
        end)
        if sent then
            game.sreg[15] = msg
            local sent2 = pcall(function()
                game.multiplayer_send_string_to_player(
                    pno,
                    game.const.multiplayer_event_return_custom_string,
                    15
                )
            end)
            if sent2 then
                pcall(function()
                    game.execOperation(
                        "multiplayer_send_3_int_to_player",
                        pno,
                        game.const.multiplayer_event_show_multiplayer_message,
                        game.const.multiplayer_message_type_message_custom_color,
                        trp,
                        color
                    )
                end)
                return
            end
        end
    end
    info_msg(pno, msg)
end

local function broadcast(msg)
    game.sreg[4] = msg
    for p in game.playersIt(true) do
        game.multiplayer_send_string_to_player(
            p, game.const.multiplayer_event_return_admin_chat, 4)
    end
end

local player_class = {}

local zombie_slow_active = {}   -- [player_no] = true/false

-- Рандомные наборы оружия для зомби { weapon_id, [ammo_id] }
local ZOMBIE_WEAPON_SETS = {
    { 136 },
    { 135 },
    { 140 },
    { 214 },
    { 214 },
    { 141 },
    { 139 },
    { 134 },
    { 137 },
    { 99 },
    { 100 },
    { 101 },
    { 142 },
    { 133 },
    { 163 },
    { 83 },
    { 138 },
    { 143 },
    { 144 },
    { 75 },
    { 145 },
    { 65 },
    { 57 },
    { 228 },
    { 229 },
    { 229 },
    { 46, 117 },
}


local CLASS_COLORS = {
    [1] = 0x4FC3F7,   -- Человек (австриец 1) — голубой
    [2] = 0x4FC3F7,   -- Человек (австриец 2) — голубой
    [3] = 0xAA2200,   -- Зомби обычный — тёмно-красный
    [4] = 0xFF4400,   -- Зомби быстрый — оранжево-красный
    [5] = 0x660066,   -- Зомби толстый — фиолетовый
}

local function cmsg(pno, msg)
    local cid = player_class[pno]
    local color = cid and CLASS_COLORS[cid] or 0xFFFFFF
    info_msg_color(pno, msg, color)
end

local ANIM_CHEER       = 442  -- Гренадер: боевой клич
local ANIM_RUN_FORWARD = 26   -- Разведчик: рывок
local ANIM_KNEELING    = 509  -- Медик: установка флага
local ANIM_CANNON_LOAD = 504  -- Инженер: установка турели

local function play_anim(agent_id, anim_id, channel)
    if not agent_id or not game.agent_is_active(agent_id) then return end
    pcall(function()
        game.execOperation("agent_set_animation", agent_id, anim_id, channel or 1)
    end)
end

local function agent_valid(id)
    if not id or id < 0             then return false end
    if not game.agent_is_active(id) then return false end
    if not game.agent_is_human(id)  then return false end
    if game.agent_is_non_player(id) then return false end
    return true
end

local function strip(agent_id)
    for _, slot in ipairs(ALL_SLOTS) do
        local item = game.op.agent_get_item_slot(agent_id, slot)
        if item and item >= 0 then game.agent_unequip_item(agent_id, item) end
    end
end

local function sync_all(agent_id)
    for _, slot in ipairs(ALL_SLOTS) do
        local item = game.op.agent_get_item_slot(agent_id, slot)
        if item and item >= 0 then
            for p in game.playersIt(true) do
                game.execOperation("multiplayer_send_3_int_to_player",
                    p, SYNC_EVENT, agent_id, item, slot)
            end
        end
    end
end

local function dist2d(pos1, pos2)
    local dx = pos1.o.x - pos2.o.x
    local dy = pos1.o.y - pos2.o.y
    return math.sqrt(dx*dx + dy*dy)
end


local prop_pools = {
    turret = { free = {}, used = {} },   -- TURRET_INSTANCES
}

local function props_init()
    prop_pools.turret.free = {}
    prop_pools.turret.used = {}
    for _, inst in ipairs(TURRET_INSTANCES) do
        table.insert(prop_pools.turret.free, inst)
    end
end
props_init()

local function prop_acquire(pool_name)
    local pool = prop_pools[pool_name]
    if #pool.free == 0 then return nil end
    local inst = table.remove(pool.free, 1)
    pool.used[inst] = true
    return inst
end

local function prop_release(pool_name, inst)
    if not inst then return end
    local pool = prop_pools[pool_name]
    pool.used[inst] = nil
    game.init_position(55)
    game.position_set_x(55, HIDDEN_X)
    game.position_set_y(55, HIDDEN_Y)
    game.position_set_z(55, -20000)  -- прячем под картой
    game.prop_instance_set_position(inst, 55)
    table.insert(pool.free, inst)
end

local function prop_move_to_pos(inst, pos_reg)
    game.prop_instance_set_position(inst, pos_reg)
end


local cooldowns    = {}
local active_fx    = {}
local med_flags    = {}   -- [pno] = { flag_inst, ring_props, tick_id }
local turrets      = {}   -- [pno] = { bot_agent, tick_id, pos, box_inst }
local pending_engineer_respawn = {} -- [pno] = true, ожидаем авто-респавн инженера

local function cd_get(pno, key)
    return (cooldowns[pno] and cooldowns[pno][key]) or 0
end
local function cd_start(pno, key, secs)
    if not cooldowns[pno] then cooldowns[pno] = {} end
    cooldowns[pno][key] = secs
end
local function cd_reset(pno) cooldowns[pno] = nil end

event_mgr.subscribe("timer_1", function()
    for pno, keys in pairs(cooldowns) do
        for k, v in pairs(keys) do
            if v > 0 then cooldowns[pno][k] = v - 1 end
        end
    end
end)

local function fx_set(pno, k)
    if not active_fx[pno] then active_fx[pno] = {} end
    active_fx[pno][k] = true
end
local function fx_clear(pno, k)
    if active_fx[pno] then active_fx[pno][k] = nil end
end
local function fx_has(pno, k)
    return active_fx[pno] and active_fx[pno][k] == true
end


local function apply_class_to_agent(agent_id, class_id)
    local def = CLASS_DEFS[class_id]
    if not def then return false end

    strip(agent_id)

    -- Оружие
    if ZOMBIE_VIRTUAL_HP[class_id] then
        -- Зомби: рандомный набор оружия
        local set = ZOMBIE_WEAPON_SETS[math.random(1, #ZOMBIE_WEAPON_SETS)]
        for _, item in ipairs(set) do
            game.agent_equip_item(agent_id, item)
        end
    else
        -- Люди: фиксированный набор
        for _, item in ipairs(def.weapons) do
            if item and item >= 0 then game.agent_equip_item(agent_id, item) end
        end
    end

    -- Одежда: если есть варианты — берём рандомный, иначе фиксированный
    local outfit = def.outfit
    if def.outfit_variants then
        outfit = def.outfit_variants[math.random(1, #def.outfit_variants)]
    end
    for slot, item in pairs(outfit) do
        if item and item >= 0 then
            game.agent_equip_item(agent_id, item)
        end
    end

    -- Синхронизация оружия клиентам
    for _, slot in ipairs({0, 1, 2, 3}) do
        local item = game.op.agent_get_item_slot(agent_id, slot)
        if item and item >= 0 then
            for p in game.playersIt(true) do
                game.execOperation("multiplayer_send_3_int_to_player",
                    p, SYNC_EVENT, agent_id, item, slot)
            end
        end
    end

    -- Синхронизация одежды клиентам
    for slot, item in pairs(outfit) do
        if item and item >= 0 then
            for p in game.playersIt(true) do
                game.execOperation("multiplayer_send_3_int_to_player",
                    p, SYNC_EVENT, agent_id, item, slot)
            end
        end
    end

    -- Скорость
    game.agent_set_speed_modifier(agent_id, def.speed_passive)

    -- Скорость перезарядки (для людей — очень быстрая)
    if def.reload_speed then
        game.agent_set_reload_speed_modifier(agent_id, def.reload_speed)
    end

    -- Здоровье (для зомби: толстый +200%, быстрый -40%)
    -- Для зомби-классов (3/4/5) реальный HP будет перезаписан zh_init ниже.
    if def.hp_modifier and not ZOMBIE_VIRTUAL_HP[class_id] then
        pcall(function()
            local max_hp = game.op.agent_get_max_hit_points(agent_id) or 100
            local new_hp = math.floor(max_hp * def.hp_modifier / 100)
            if new_hp < 1 then new_hp = 1 end
            game.agent_set_hit_points(agent_id, new_hp, 1)
        end)
    end

    print(string.format("[classes] agent=%d -> class %d (%s) applied",
        agent_id, class_id, def.name))

    sync_all(agent_id)
    return true
end

local function reapply_class_to_same_agent_later(player_no, agent_id, class_id)
    if not timeoutAdd then return end
    timeoutAdd(250, function()
        if not game.player_is_active(player_no) then return end
        if player_class[player_no] ~= class_id then return end

        local current_agent = game.op.player_get_agent_id(player_no)
        if current_agent ~= agent_id then return end
        if not agent_valid(agent_id) then return end
        if not game.agent_is_alive(agent_id) then return end

        apply_class_to_agent(agent_id, class_id)
    end)
end

local function detect_and_apply(player_no, agent_id)
    -- Если класс принудительно задан через force_class (напр. zombie.lua при смерти),
    -- используем его напрямую — не перезаписываем detect_class по troop.
    -- ИСКЛЮЧЕНИЕ: если текущий класс — зомби (3/4/5), даём игроку сменить зомби-класс
    -- через выбор другого полка. detect_class проверяет troop нового агента и,
    -- если он тоже зомби-класс, возвращает его — тогда перезаписываем player_class.
    local forced = player_class[player_no]
    local class_id
    if forced and ZOMBIE_VIRTUAL_HP[forced] then
        local troop_class = detect_class(player_no)
        if troop_class and ZOMBIE_VIRTUAL_HP[troop_class] then
            class_id = troop_class
        else
            class_id = forced
        end
    else
        class_id = forced or detect_class(player_no)
    end
    if not class_id then
        print(string.format("[classes] player=%d -> class not detected", player_no))
        return false
    end
    local prev = player_class[player_no]
    player_class[player_no] = class_id

    if prev ~= class_id then
        cd_reset(player_no)
        if active_fx[player_no] then active_fx[player_no] = {} end
    end

    apply_class_to_agent(agent_id, class_id)
    reapply_class_to_same_agent_later(player_no, agent_id, class_id)

    -- Виртуальный HP для зомби: инициализируем после применения класса
    if ZOMBIE_VIRTUAL_HP[class_id] then
        zh_init(player_no, agent_id, class_id)
    end

    local def = CLASS_DEFS[class_id]
    local color = CLASS_COLORS[class_id] or 0xFFFFFF
    local spawn_msg = string.format("[%s] %s", def.name, def.description)
    info_msg_color(player_no, spawn_msg, color)
    return true
end


-- ================================================================
--  Система строений для людей (клавиша B → меню → спавн пропа)
-- ================================================================

-- Список доступных строений: { name, prop_id, cooldown, offset_forward (м) }
-- prop_id — ID scene prop в игре. Поменяй под свои нужды.
local BUILD_ITEMS = {
    { name = "Габион",           prop_id = 1138, cooldown = 60, forward = 2.5 },
    { name = "Рогатина",         prop_id = 1134, cooldown = 60, forward = 2.5, extra_rotation = 90 },
    { name = "Колья",            prop_id = 1135, cooldown = 60, forward = 2.5, extra_rotation = 90 },
    { name = "Мешки с песком",   prop_id = 1136, cooldown = 60, forward = 2.5 },
    { name = "Деревянный забор", prop_id = 1139, cooldown = 60, forward = 2.5, extra_rotation = 180 },
}

-- Максимум одновременных строений у одного игрока (защита от засорения карты)
local BUILD_MAX_PROPS = 5

-- Кулдаун строений: [player_no] = seconds_left (единый на игрока)
local build_cd = {}

-- Спавн экземпляров строений игрока: [player_no] = { prop_inst, ... }
local build_props = {}

local BUILD_FIXED = 100  -- fixed-point масштаб (как MEDIC_FIXED)
local BUILD_SCALE = 12   -- масштаб пропа

local function build_cd_get(pno)
    return build_cd[pno] or 0
end

local function build_cd_start(pno, secs)
    build_cd[pno] = secs
end

local function build_cd_reset(pno)
    build_cd[pno] = nil
end

-- Тик: уменьшаем кулдаун строений каждую секунду
event_mgr.subscribe("timer_1", function()
    for pno, v in pairs(build_cd) do
        if v > 0 then
            build_cd[pno] = v - 1
        end
    end
end)

-- Убрать проп строения за карту
local function build_remove_prop(inst)
    if not inst or inst < 0 then return end
    pcall(function()
        game.init_position(45)
        game.position_set_x(45, 99999 * BUILD_FIXED)
        game.position_set_y(45, 99999 * BUILD_FIXED)
        game.position_set_z(45, 0)
        game.prop_instance_animate_to_position(inst, game.preg[45], 1)
        game.scene_prop_set_slot(inst, game.const.scene_prop_slot_in_use, 0)
    end)
end

-- Убрать все пропы игрока
local function build_remove_all(pno)
    if not build_props[pno] then return end
    for _, inst in ipairs(build_props[pno]) do
        build_remove_prop(inst)
    end
    build_props[pno] = nil
end

-- Спавн пропа на позиции агента (его высота)
local function build_spawn_prop(agent_id, prop_id, extra_rotation)
    if not agent_id or agent_id < 0 or not game.agent_is_active(agent_id) then return nil end

    game.agent_get_position(45, agent_id)
    local ax = game.preg[45].o.x
    local ay = game.preg[45].o.y
    local az = game.preg[45].o.z
    local angle_deg = game.op.position_get_rotation_around_z(45) or 0
    local angle_rad = -angle_deg * math.pi / 180.0

    local forward = 2
    local px = ax + math.sin(angle_rad) * forward
    local py = ay + math.cos(angle_rad) * forward

    game.init_position(46)
    game.position_set_x(46, px * BUILD_FIXED)
    game.position_set_y(46, py * BUILD_FIXED)
    game.position_set_z(46, az * BUILD_FIXED)

    game.execOperation("position_copy_rotation", 46, 45)

    -- Дополнительный поворот для конкретных объектов
    if extra_rotation and extra_rotation ~= 0 then
        game.execOperation("position_rotate_z", 46, extra_rotation)
    end

    game.set_spawn_position(46)
    game.copy_position(49, 46)

    game.call_script(game.script.find_or_create_scene_prop_instance,
        prop_id, 1, 0, 1,
        BUILD_SCALE * BUILD_FIXED,
        BUILD_SCALE * BUILD_FIXED,
        BUILD_SCALE * BUILD_FIXED)

    local inst = game.reg[0]
    if inst and inst >= 0 then
        print(string.format("[classes] build_spawn_prop: prop=%d inst=%d at (%.2f,%.2f) angle=%.1f+%d",
            prop_id, inst, px, py, angle_deg, extra_rotation or 0))
    end
    return inst
end

-- Открыть меню строений
local function send_build_menu(player_no)
    if not game.player_is_active(player_no) then return end
    local cid = player_class[player_no]
    -- Только для людей (класс 1 или 2, команда 0)
    if not cid or (cid ~= 1 and cid ~= 2) then return end

    local ag = game.op.player_get_agent_id(player_no)
    if not agent_valid(ag) or not game.agent_is_alive(ag) then
        cmsg(player_no, "[Строения] Нельзя открыть меню, пока мёртв.")
        return
    end

    -- Формируем строки пунктов меню
    local cd = build_cd_get(player_no)
    local cd_s = cd > 0 and string.format(" [КД %dс]", cd) or " [Готово]"
    local lines = "== Строения =="
    for i, item in ipairs(BUILD_ITEMS) do
        lines = lines .. string.format("^%d. %s%s", i, item.name, cd_s)
    end
    game.str_store_string(61, lines)
    game.call_script(
        game.script.multiplayer_agent_create_custom_order_menu,
        player_no, BUILD_MENU_FLAG, #BUILD_ITEMS)
end

-- Использовать строение (выбор из меню)
local function use_build(player_no, item_idx)
    local item = BUILD_ITEMS[item_idx]
    if not item then return false, "unknown" end

    local cd = build_cd_get(player_no)
    if cd > 0 then return false, "cooldown" end

    local ag = game.op.player_get_agent_id(player_no)
    if not agent_valid(ag)         then return false, "no_agent" end
    if not game.agent_is_alive(ag) then return false, "dead" end

    -- Лимит строений на игрока
    local cur_props = build_props[player_no] and #build_props[player_no] or 0
    if cur_props >= BUILD_MAX_PROPS then
        local oldest = table.remove(build_props[player_no], 1)
        build_remove_prop(oldest)
    end

    local inst = build_spawn_prop(ag, item.prop_id, item.extra_rotation)
    if not inst or inst < 0 then
        cmsg(player_no, "[Строения] Не удалось установить объект.")
        return false, "spawn_fail"
    end

    if not build_props[player_no] then build_props[player_no] = {} end
    table.insert(build_props[player_no], inst)

    build_cd_start(player_no, item.cooldown)
    cmsg(player_no, string.format("[Строения] %s установлен. КД: %dс.", item.name, item.cooldown))
    print(string.format("[classes] build: player=%d spawned prop=%d item=%s inst=%d",
        player_no, item.prop_id, item.name, inst))
    return true
end

local function send_class_menu(player_no)
    if not game.player_is_active(player_no) then return end
    if is_boss_player(player_no) then return end  -- босс использует boss_panel
    local cid = player_class[player_no]
    if not cid then
        cid = detect_class(player_no)  -- ← добавить
        if cid then player_class[player_no] = cid end
    end
    if not cid then
        cmsg(player_no, "[Класс] Класс не определен.")
        return
    end
    local def = CLASS_DEFS[cid]
    if #def.abilities == 0 then
        cmsg(player_no, string.format("[%s] %s", def.name, def.description))
        return
    end
    local lines = string.format("== %s ==", def.name)
    for i, ab in ipairs(def.abilities) do
        local cd = cd_get(player_no, ab.key)
        local cd_s = cd > 0 and string.format(" [КД %dс]", cd) or ""
        lines = lines .. string.format("^%d. %s%s", i, ab.name, cd_s)
    end
    game.str_store_string(61, lines)
    game.call_script(
        game.script.multiplayer_agent_create_custom_order_menu,
        player_no, CLASS_MENU_FLAG, #def.abilities)
end



local function ability_battle_cry(pno)
    local ab = CLASS_DEFS[1].abilities[1]
    if cd_get(pno, ab.key) > 0 then return false, "cooldown" end
    local ag = game.op.player_get_agent_id(pno)
    if not agent_valid(ag)         then return false, "no_agent" end
    if not game.agent_is_alive(ag) then return false, "dead" end

    game.agent_get_position(20, ag)
    local cry_x = game.op.position_get_x(20) / 100.0
    local cry_y = game.op.position_get_y(20) / 100.0
    game.agent_set_reload_speed_modifier(ag, ab.reload_speed)
    fx_set(pno, "battle_cry")

    local affected = 0
    local affected_players = {}   -- список игроков под эффектом
    for p2 in game.playersIt(true) do
        if p2 ~= pno and game.player_is_active(p2) then
            local t2 = game.op.player_get_team_no(p2)
            if t2 ~= TEAM_BOSS and t2 ~= game.const.multi_team_spectator then
                local ag2 = game.op.player_get_agent_id(p2)
                if ag2 and ag2 >= 0
                    and game.agent_is_active(ag2)
                    and game.agent_is_alive(ag2) then
                    game.agent_get_position(21, ag2)
                    local ax2 = game.op.position_get_x(21) / 100.0
                    local ay2 = game.op.position_get_y(21) / 100.0
                    local ddx = ax2 - cry_x
                    local ddy = ay2 - cry_y
                    if math.sqrt(ddx*ddx + ddy*ddy) <= ab.radius then
                        game.agent_set_reload_speed_modifier(ag2, ab.reload_speed)
                        cmsg(p2, string.format("[Боевой клич] Перезарядка ускорена на %dс.", ab.duration))
                        table.insert(affected_players, p2)
                        affected = affected + 1
                    end
                end
            end
        end
    end

    cd_start(pno, ab.key, ab.cooldown)

    timeoutAdd(ab.duration * 1000, function()
        fx_clear(pno, "battle_cry")
        local a = game.op.player_get_agent_id(pno)
        if a and a >= 0 and game.agent_is_active(a) then
            game.agent_set_reload_speed_modifier(a, 100)
            cmsg(pno, "[Боевой клич] Эффект завершен.")
        end
        for _, p2 in ipairs(affected_players) do
            local a2 = game.op.player_get_agent_id(p2)
            if a2 and a2 >= 0 and game.agent_is_active(a2) then
                game.agent_set_reload_speed_modifier(a2, 100)
            end
        end
    end)

    play_anim(ag, ANIM_CHEER, 1)
    cmsg(pno, string.format(
        "[Боевой клич] Активирован: +%d%% к скорости перезарядки в радиусе %.1fm на %dс. Затронуто: %d.",
        ab.reload_speed - 100, ab.radius, ab.duration, affected))
    return true
end


local function ability_sprint(pno)
    local ab = CLASS_DEFS[2].abilities[1]
    if cd_get(pno, ab.key) > 0       then return false, "cooldown" end
    if fx_has(pno, "sprint")         then return false, "already_active" end
    local ag = game.op.player_get_agent_id(pno)
    if not agent_valid(ag)           then return false, "no_agent" end
    if not game.agent_is_alive(ag)   then return false, "dead" end

    game.agent_set_speed_modifier(ag, ab.speed_sprint)
    fx_set(pno, "sprint")
    cd_start(pno, ab.key, ab.cooldown)
    play_anim(ag, ANIM_RUN_FORWARD, 0)
    cmsg(pno, string.format(
        "[Рывок] Активирован на %dс. КД: %dс.",
        ab.duration, ab.cooldown))

    timeoutAdd(ab.duration * 1000, function()
        if not fx_has(pno, "sprint") then return end
        fx_clear(pno, "sprint")
        local a = game.op.player_get_agent_id(pno)
        if a and a >= 0 and game.agent_is_active(a) then
            game.agent_set_speed_modifier(a, CLASS_DEFS[2].speed_passive)
            cmsg(pno, "[Рывок] Эффект завершен.")
        end
    end)
    return true
end


local function ability_speed_boost(pno)
    local ab = CLASS_DEFS[2].abilities[2]
    if cd_get(pno, ab.key) > 0     then return false, "cooldown" end
    local ag = game.op.player_get_agent_id(pno)
    if not agent_valid(ag)         then return false, "no_agent" end
    if not game.agent_is_alive(ag) then return false, "dead" end

    game.agent_get_position(35, ag)
    local fx = game.op.position_get_x(35) / 100.0
    local fy = game.op.position_get_y(35) / 100.0

    cd_start(pno, ab.key, ab.cooldown)

    local boosted = {}
    for p2 in game.playersIt(true) do
        if game.player_is_active(p2) then
            local t2 = game.op.player_get_team_no(p2)
            if t2 ~= TEAM_BOSS and t2 ~= game.const.multi_team_spectator then
                local ag2 = game.op.player_get_agent_id(p2)
                if ag2 and ag2 >= 0
                    and game.agent_is_active(ag2)
                    and game.agent_is_alive(ag2) then
                    game.agent_get_position(36, ag2)
                    local ax = game.op.position_get_x(36) / 100.0
                    local ay = game.op.position_get_y(36) / 100.0
                    local dx = ax - fx
                    local dy = ay - fy
                    if math.sqrt(dx*dx + dy*dy) <= ab.radius then
                        game.agent_set_speed_modifier(ag2, ab.speed)
                        table.insert(boosted, p2)
                        cmsg(p2, string.format("[Баф скорости] Скорость повышена на %dс!", ab.duration))
                    end
                end
            end
        end
    end

    cmsg(pno, string.format(
        "[Баф скорости] Усилено игроков: %d (+%d%%) на %dс в радиусе %dm. КД: %dс.",
        #boosted, ab.speed - 100, ab.duration, ab.radius, ab.cooldown))

    timeoutAdd(ab.duration * 1000, function()
        for _, p2 in ipairs(boosted) do
            local a2 = game.op.player_get_agent_id(p2)
            if a2 and a2 >= 0 and game.agent_is_active(a2) then
                local cid2 = player_class[p2]
                local spd2 = cid2 and CLASS_DEFS[cid2] and CLASS_DEFS[cid2].speed_passive or 100
                game.agent_set_speed_modifier(a2, spd2)
                cmsg(p2, "[Баф скорости] Эффект завершен.")
            end
        end
    end)

    return true
end


local function med_spawn_prop(spr_id, x, y)
    game.init_position(40)
    game.position_set_x(40, x * MEDIC_FIXED)
    game.position_set_y(40, y * MEDIC_FIXED)
    game.position_set_z(40, 0)
    game.position_set_z_to_ground_level(40)
    local base_z = game.preg[40].o.z
    game.position_set_z(40, base_z * MEDIC_FIXED)
    game.set_spawn_position(40)
    game.copy_position(49, 40)

    game.call_script(game.script.find_or_create_scene_prop_instance,
        spr_id, 1, 0, 1,
        MEDIC_PROP_SCALE * MEDIC_FIXED,
        MEDIC_PROP_SCALE * MEDIC_FIXED,
        MEDIC_PROP_SCALE * MEDIC_FIXED)

    return game.reg[0]
end

local function turret_spawn_box_under_agent(agent_id)
    print("[turret] box: agent_id=" .. tostring(agent_id) ..
        " active=" .. tostring(agent_id and agent_id >= 0 and game.agent_is_active(agent_id)))
    if not agent_id or agent_id < 0 or not game.agent_is_active(agent_id) then return nil end
    game.agent_get_position(54, agent_id)
    game.position_set_z_to_ground_level(54)
    local bz = game.preg[54].o.z
    game.position_set_z(54, (bz + 0) * MEDIC_FIXED)  -- поднять коробку на ~0.8м над землёй
    game.set_spawn_position(54)
    game.copy_position(49, 54)
    game.call_script(game.script.find_or_create_scene_prop_instance,
        TURRET_BOX_PROP_ID, 1, 0, 1,
        TURRET_BOX_SCALE, TURRET_BOX_SCALE, TURRET_BOX_SCALE)
    local inst = game.reg[0]
    if inst and inst >= 0 then
        game.prop_instance_set_position(inst, game.preg[54])
    end
    return inst
end

local function turret_spawn_fence(box_inst)
    if not box_inst or box_inst < 0 then return nil end
    game.prop_instance_get_position(53, box_inst)
    -- поднять выше коробки
    local cur_z = game.op.position_get_z(53)
    game.position_set_z(53, cur_z + 150)  -- подбери значение
    game.set_spawn_position(53)
    game.copy_position(49, 53)
    game.call_script(game.script.find_or_create_scene_prop_instance,
        TURRET_FENCE_PROP_ID, 1, 0, 1,
        TURRET_BOX_SCALE - 3, TURRET_BOX_SCALE - 3, TURRET_BOX_SCALE - 3)
    local inst = game.reg[0]
    if inst and inst >= 0 then
        game.prop_instance_set_position(inst, game.preg[53])
    end
    return inst
end

local function med_remove_props(prop_list)
    for _, inst in ipairs(prop_list) do
        pcall(function()
            game.prop_instance_enable_physics(inst, 0)
            game.init_position(40)
            game.position_set_x(40, 99999 * MEDIC_FIXED)
            game.position_set_y(40, 99999 * MEDIC_FIXED)
            game.position_set_z(40, 0)
            game.prop_instance_animate_to_position(inst, game.preg[40], 1)
            game.scene_prop_set_slot(inst, game.const.scene_prop_slot_in_use, 0)
        end)
    end
    for i = #prop_list, 1, -1 do prop_list[i] = nil end
end

local med_prop_pool = {}  -- { flag_inst, ring_props[] }

local function get_or_create_med_props(pno)
    if not med_prop_pool[pno] then
        local flag_inst = med_spawn_prop(MEDIC_FLAG_PROP_ID, 99999, 99999)
        local ring_props = {}
        local count = math.max(4, math.floor(
            (2 * math.pi * MEDIC_RING_RADIUS) / MEDIC_RING_SPACING))
        for i = 1, count do
            table.insert(ring_props, med_spawn_prop(MEDIC_DYE_PROP_ID, 99999, 99999))
        end
        med_prop_pool[pno] = { flag_inst = flag_inst, ring_props = ring_props }
    end
    return med_prop_pool[pno]
end

local function med_place_ring(cx, cy, prop_list)
    local count = math.max(4, math.floor(
        (2 * math.pi * MEDIC_RING_RADIUS) / MEDIC_RING_SPACING))
    while #prop_list < count do
        table.insert(prop_list, med_spawn_prop(MEDIC_DYE_PROP_ID, cx, cy))
    end
    for i = 1, count do
        local angle = (2 * math.pi * (i - 1)) / count
        local px = cx + MEDIC_RING_RADIUS * math.cos(angle)
        local py = cy + MEDIC_RING_RADIUS * math.sin(angle)
        local inst = prop_list[i]
        game.init_position(41)
        game.position_set_x(41, px * MEDIC_FIXED)
        game.position_set_y(41, py * MEDIC_FIXED)
        game.position_set_z(41, 0)
        game.position_set_z_to_ground_level(41)
        local rz = game.preg[41].o.z
        game.position_set_z(41, rz * MEDIC_FIXED)
        pcall(function()
            game.prop_instance_animate_to_position(inst, game.preg[41], 1)
        end)
    end
end

local function destroy_med_flag(pno)
    local entry = med_flags[pno]
    if not entry then return end
    if entry.tick_id then
        event_mgr.unsubscribe("timer_2", entry.tick_id)
        entry.tick_id = nil
    end
    if entry.flag_inst then
        pcall(function()
            game.init_position(40)
            game.position_set_x(40, 99999 * MEDIC_FIXED)
            game.position_set_y(40, 99999 * MEDIC_FIXED)
            game.position_set_z(40, 0)
            game.prop_instance_animate_to_position(entry.flag_inst, game.preg[40], 1)
            game.scene_prop_set_slot(entry.flag_inst, game.const.scene_prop_slot_in_use, 0)
        end)
    end
    if entry.ring_props then
        med_remove_props(entry.ring_props)
    end
    med_flags[pno] = nil
    print(string.format("[classes] med_flag destroyed player=%d", pno))
end

local function place_med_flag(pno)
    local ab = CLASS_DEFS[3].abilities[1]
    if cd_get(pno, ab.key) > 0 then return false, "cooldown" end
    local ag = game.op.player_get_agent_id(pno)
    if not agent_valid(ag)         then return false, "no_agent" end
    if not game.agent_is_alive(ag) then return false, "dead" end

    destroy_med_flag(pno)

    game.agent_get_position(35, ag)
    local fx = game.op.position_get_x(35) / 100.0
    local fy = game.op.position_get_y(35) / 100.0

    local flag_inst = med_spawn_prop(MEDIC_FLAG_PROP_ID, fx, fy)

    local ring_props = {}
    med_place_ring(fx, fy, ring_props)

    cd_start(pno, ab.key, ab.cooldown)

    local ticks_left = math.floor(ab.lifetime / ab.tick_sec)
    local tick_id
    tick_id = event_mgr.subscribe("timer_2", function()
        if ticks_left <= 0 then
            event_mgr.unsubscribe("timer_2", tick_id)
            if med_flags[pno] and med_flags[pno].flag_inst == flag_inst then
                destroy_med_flag(pno)
                cmsg(pno, "[Медфлаг] Эффект лечения завершен.")
            end
            return
        end
        ticks_left = ticks_left - 1

        for p2 in game.playersIt(true) do
            if game.player_is_active(p2) then
                local t2 = game.op.player_get_team_no(p2)
                if t2 ~= TEAM_BOSS and t2 ~= game.const.multi_team_spectator then
                    local ag2 = game.op.player_get_agent_id(p2)
                    if ag2 and ag2 >= 0
                        and game.agent_is_active(ag2)
                        and game.agent_is_alive(ag2) then
                        game.agent_get_position(36, ag2)
                        local ax = game.op.position_get_x(36) / 100.0
                        local ay = game.op.position_get_y(36) / 100.0
                        local dx = ax - fx
                        local dy = ay - fy
                        if math.sqrt(dx*dx + dy*dy) <= ab.radius then
                            local hp_c = game.op.store_agent_hit_points(ag2, 1) or 0
                            local hp_m = game.op.store_agent_hit_points(ag2, 0) or 100
                            local hp_n = math.min(hp_c + ab.heal_hp, hp_m)
                            if hp_n > hp_c then
                                game.agent_set_hit_points(ag2, hp_n, 1)
                            end
                        end
                    end
                end
            end
        end
    end)

    med_flags[pno] = {
        flag_inst  = flag_inst,
        ring_props = ring_props,
        tick_id    = tick_id,
    }

    timeoutAdd(ab.lifetime * 1000, function()
        if med_flags[pno] and med_flags[pno].flag_inst == flag_inst then
            destroy_med_flag(pno)
            cmsg(pno, "[Медфлаг] Эффект лечения завершен.")
        end
    end)

    play_anim(ag, ANIM_KNEELING, 1)
    cmsg(pno, string.format(
        "[Медфлаг] Установлен: +%d HP каждые %dс союзникам в радиусе %dm. Длительность %dс.",
        ab.heal_hp, ab.tick_sec, ab.radius, ab.lifetime))
    return true
end


local function destroy_turret(pno)
    local entry = turrets[pno]
    if not entry then return end
    if entry.tick_id then
        event_mgr.unsubscribe("timer_3", entry.tick_id)
        entry.tick_id = nil
    end

    -- Телепортируем бота-турель за карту ДО удаления
    if entry.bot_agent and entry.bot_agent >= 0 then
        pcall(function()
            if game.agent_is_active(entry.bot_agent) then
                game.init_position(55)
                game.position_set_x(55, HIDDEN_X)
                game.position_set_y(55, HIDDEN_Y)
                game.position_set_z(55, -20000)
                game.agent_set_position(entry.bot_agent, 55)
            end
        end)
    end

    -- Убираем пропсы сразу
    if entry.box_inst and entry.box_inst >= 0 then
        pcall(function()
            game.init_position(55)
            game.position_set_x(55, HIDDEN_X)
            game.position_set_y(55, HIDDEN_Y)
            game.position_set_z(55, -20000)
            game.prop_instance_animate_to_position(entry.box_inst, game.preg[55], 1)
        end)
    end
    if entry.fence_inst and entry.fence_inst >= 0 then
        pcall(function()
            game.init_position(55)
            game.position_set_x(55, HIDDEN_X)
            game.position_set_y(55, HIDDEN_Y)
            game.position_set_z(55, -20000)
            game.prop_instance_animate_to_position(entry.fence_inst, game.preg[55], 1)
        end)
    end

    -- Небольшая задержка, потом убиваем агента
    local bot_to_kill = entry.bot_agent
    turrets[pno] = nil
    print(string.format("[classes] turret-bot teleported, removing agent=%s player=%d",
        tostring(bot_to_kill), pno))

    timeoutAdd(200, function()  -- 200мс задержки достаточно
        pcall(function()
            if bot_to_kill and bot_to_kill >= 0 and game.agent_is_active(bot_to_kill) then
                game.remove_agent(bot_to_kill)
            end
        end)
    end)
end

local function equip_turret_bot(agent_id)
    if not agent_id or agent_id < 0 then return end
    for _, slot in ipairs(ALL_SLOTS) do
        local it = game.op.agent_get_item_slot(agent_id, slot)
        if it and it >= 0 then pcall(game.agent_unequip_item, agent_id, it) end
    end

    local to_equip = {
        TURRET_BOT_ITEMS.weapon, TURRET_BOT_ITEMS.ammo,
        TURRET_BOT_ITEMS.head, TURRET_BOT_ITEMS.body, TURRET_BOT_ITEMS.legs, TURRET_BOT_ITEMS.gloves
    }
    for _, it in ipairs(to_equip) do
        if it and it >= 0 then pcall(game.agent_equip_item, agent_id, it) end
    end
    sync_all(agent_id)
end

local function place_turret(pno)
    local ab = CLASS_DEFS[4].abilities[1]
    if cd_get(pno, ab.key) > 0 then return false, "cooldown" end
    local ag = game.op.player_get_agent_id(pno)
    if not agent_valid(ag)         then return false, "no_agent" end
    if not game.agent_is_alive(ag) then return false, "dead" end

    local wielded = game.op.agent_get_wielded_item(ag, 0) or -1
    if wielded ~= 230 then
        cmsg(pno, "[Турель] Для установки возьми в руки строительный молоток.")
        return false, "need_hammer"
    end

    destroy_turret(pno)

    game.agent_get_position(37, ag)

    local tx = game.op.position_get_x(37) / 100.0
    local ty = game.op.position_get_y(37) / 100.0

    local player_team = game.op.player_get_team_no(pno)
    game.set_spawn_position(37)
    game.spawn_agent(TURRET_BOT_TROOP)
    local turret_bot = game.reg[0]
    if not turret_bot or turret_bot < 0 then
        cmsg(pno, "[Турель] Не удалось создать бота-турель.")
        return false, "spawn_failed"
    end

    pcall(function() game.agent_set_team(turret_bot, player_team) end)
    pcall(function() game.agent_set_group(turret_bot, -1) end)
    pcall(function() game.agent_set_speed_limit(turret_bot, 0) end)
    pcall(function() game.agent_set_speed_modifier(turret_bot, 0) end)
    pcall(function() game.agent_ai_set_always_attack_in_melee(turret_bot, 0) end)
    pcall(function() game.agent_ai_set_aggressiveness(turret_bot, 16) end)
    pcall(function() game.agent_set_no_death_knock_down_only(turret_bot, 1) end)

    equip_turret_bot(turret_bot)

    cd_start(pno, ab.key, ab.cooldown)

    local ticks_left = math.floor(ab.lifetime / ab.tick_sec)
    local tick_id
    tick_id = event_mgr.subscribe("timer_3", function()
        if ticks_left <= 0 then
            event_mgr.unsubscribe("timer_3", tick_id)
            if turrets[pno] and turrets[pno].bot_agent == turret_bot then
                destroy_turret(pno)
                cmsg(pno, "[Турель] Время работы турели истекло.")
            end
            return
        end
        ticks_left = ticks_left - 1

        if game.agent_is_active(turret_bot) then
            -- Держим турель в точке: движения нет, стрелять можно.
            game.init_position(39)
            game.position_set_x(39, tx * 100)
            game.position_set_y(39, ty * 100)
            game.position_set_z(39, 0)
            game.position_set_z_to_ground_level(39)
            pcall(function() game.agent_set_scripted_destination(turret_bot, game.preg[39], 1, 0) end)
            pcall(function() game.agent_set_speed_limit(turret_bot, 0) end)
        end

        local boss_pno = boss_get_current_player and boss_get_current_player()
        if not boss_pno then return end
        if not game.player_is_active(boss_pno) then return end

        local boss_ag = game.op.player_get_agent_id(boss_pno)
        if not boss_ag or boss_ag < 0
            or not game.agent_is_active(boss_ag)
            or not game.agent_is_alive(boss_ag) then return end

        game.agent_get_position(38, boss_ag)
        local bx = game.op.position_get_x(38) / 100.0
        local by = game.op.position_get_y(38) / 100.0
        local dx = bx - tx
        local dy = by - ty
        if math.sqrt(dx*dx + dy*dy) > ab.radius then return end

        if game.agent_is_active(turret_bot) then
            pcall(function() game.agent_set_look_target_agent(turret_bot, boss_ag) end)
            pcall(function() game.agent_ai_set_always_attack_in_melee(turret_bot, 0) end)
            -- Фолбэк-урон, если AI не стреляет стабильно.
            local hp_c = game.op.store_agent_hit_points(boss_ag, 1) or 0
            local hp_n = hp_c - ab.damage
            if hp_n <= 0 then
                game.call_script(game.script.multiplayer_server_slay_player, boss_pno, 0)
            else
                game.agent_set_hit_points(boss_ag, hp_n, 1)
            end
        end
    end)

    local box_inst   = turret_spawn_box_under_agent(turret_bot)
    local fence_inst = turret_spawn_fence(box_inst)
    print(string.format("[turret] box_inst=%s turret_bot=%s active=%s",
        tostring(box_inst),
        tostring(turret_bot),
        tostring(turret_bot and game.agent_is_active(turret_bot))))
    turrets[pno] = { bot_agent = turret_bot, tick_id = tick_id, pos = {x=tx, y=ty}, box_inst = box_inst, fence_inst = fence_inst }

    timeoutAdd(ab.lifetime * 1000, function()
        if turrets[pno] and turrets[pno].bot_agent == turret_bot then
            destroy_turret(pno)
            cmsg(pno, "[Турель] Время работы турели истекло.")
        end
    end)

    play_anim(ag, ANIM_CANNON_LOAD, 1)
    cmsg(pno, string.format(
        "[Турель] Бот-турель установлен: без движения, огонь по боссу. %d урона каждые %dс, радиус %dm, %dс.",
        ab.damage, ab.tick_sec, ab.radius, ab.lifetime))
    return true
end


local function zombie_toggle_slow(player_no)
    local cid = player_class[player_no]
    if cid ~= 5 then return false end  -- только толстый зомби

    local ag = game.op.player_get_agent_id(player_no)
    if not agent_valid(ag) or not game.agent_is_alive(ag) then return false end

    zombie_slow_active[player_no] = not zombie_slow_active[player_no]
    local def = CLASS_DEFS[5]

    if zombie_slow_active[player_no] then
        game.agent_set_speed_modifier(ag, def.speed_slow)
        cmsg(player_no, "[Толстый зомби] Замедление включено.")
    else
        game.agent_set_speed_modifier(ag, def.speed_passive)
        cmsg(player_no, "[Толстый зомби] Скорость восстановлена.")
    end
    return true
end


local function use_ability(pno, slot)
    slot = slot or 1
    if is_boss_player(pno) then return false, "is_boss" end  -- босс не использует классы охотников
    local cid = player_class[pno]
    if not cid then
        cid = detect_class(pno)
        if cid then player_class[pno] = cid end
    end
    if not cid then
        cmsg(pno, "[Класс] Класс не определен. Выбери класс перед использованием.")
        return false, "no_class"
    end
    if cid == 1 and slot == 1 then return ability_battle_cry(pno) end
    if cid == 2 and slot == 1 then return ability_sprint(pno) end
    if cid == 2 and slot == 2 then return ability_speed_boost(pno) end
    if cid == 3 and slot == 1 then return place_med_flag(pno) end
    if cid == 4 and slot == 1 then return place_turret(pno) end
    return false, "unknown"
end


-- Флаг блокировки способностей (выставляется из main.lua через /go)
local abilities_locked = false

function classes.set_abilities_locked(v)
    abilities_locked = v
end

function classes.on_network_message(player_no, action_type, arg4, arg5)
    print(string.format("[classes] net_msg: player=%d action=%s arg4=%s arg5=%s",
        player_no, tostring(action_type), tostring(arg4), tostring(arg5)))
    if action_type == PLAYER_ACTION_KEY_B then
        print(string.format("[classes] B pressed: player=%d class=%s", player_no, tostring(player_class[player_no])))
        -- Если класс ещё не назначен — определяем сейчас
        if not player_class[player_no] then
            local cid = detect_class(player_no)
            if cid then player_class[player_no] = cid end
        end

        local cid = player_class[player_no]
        -- Толстый зомби: B переключает замедление
        if cid == 5 then
            zombie_toggle_slow(player_no)
            return true
        end
        if cid == 1 or cid == 2 then
            send_build_menu(player_no)
        else
            send_class_menu(player_no)
        end
        return true
    end

    -- ── Меню строений (BUILD_MENU_FLAG) ──────────────────────────
    if action_type == PLAYER_ACTION_CUSTOM_MENU then
        if arg4 == BUILD_MENU_FLAG then
            local item_idx = arg5
            if abilities_locked then
                cmsg(player_no, "[!] Строения заблокированы. Ожидайте /go.")
                return true
            end
            local ok, reason = use_build(player_no, item_idx)
            if not ok then
                local item = BUILD_ITEMS[item_idx]
                if item then
                    if reason == "cooldown" then
                        cmsg(player_no, string.format("[Строения] Ещё на кулдауне. Осталось: %dс.",
                            build_cd_get(player_no)))
                    elseif reason == "dead" then
                        cmsg(player_no, "[Строения] Нельзя строить, пока мёртв.")
                    elseif reason == "no_agent" then
                        cmsg(player_no, "[Строения] Агент не найден.")
                    end
                end
            end
            return true
        end
    end

    -- ── Меню классов (CLASS_MENU_FLAG) ───────────────────────────
    if action_type == PLAYER_ACTION_CUSTOM_MENU then
        if arg4 ~= CLASS_MENU_FLAG then return false end

        local slot = arg5
        if abilities_locked then
            cmsg(player_no, "[!] Способности заблокированы. Ожидайте /go.")
            return true
        end

        local ok, reason = use_ability(player_no, slot)
        if not ok then
            local cid = player_class[player_no]
            if cid then
                local ab = CLASS_DEFS[cid].abilities[slot]
                if ab then
                    if reason == "cooldown" then
                        cmsg(player_no, string.format("[Класс] %s еще на перезарядке. Осталось: %dс.",
                            ab.name, cd_get(player_no, ab.key)))
                    elseif reason == "already_active" then
                        cmsg(player_no, "[Класс] Способность уже активна!")
                    elseif reason == "dead" then
                        cmsg(player_no, "[Класс] Нельзя использовать способность, пока ты мертв.")
                    elseif reason == "no_agent" then
                        cmsg(player_no, "[Класс] Агент не найден.")
                    end
                end
            end
        end
        return true
    end

    return false
end


function classes.handle_cmd(player_no, parts)
    local cmd = string.lower(parts[1])

    if cmd == "classinfo" then
        if is_boss_player(player_no) then
            cmsg(player_no, "[Босс] Классы охотников вам недоступны.")
            return true
        end
        local cid = player_class[player_no]
        if not cid then cid = detect_class(player_no) end
        if not cid then
            cmsg(player_no, "[Класс] Класс не определен.")
        else
            local def = CLASS_DEFS[cid]
            local line = string.format("[%s] %s", def.name, def.description)
            for _, ab in ipairs(def.abilities) do
                line = line .. string.format(" | %s КД:%d/%dс",
                    ab.name, cd_get(player_no, ab.key), ab.cooldown)
            end
            cmsg(player_no, line)
        end
        return true
    end

    if cmd == "refreshclasses" then
        if not game.player_is_admin(player_no) then
            info_msg(player_no, "Недостаточно прав.")
            return true
        end
        classes.refresh_all()
        cmsg(player_no, "[Класс] Классы обновлены.")
        return true
    end

    return false
end


function classes.get(player_no)
    return player_class[player_no]
end

function classes.reset_player(player_no)
    destroy_med_flag(player_no)
    destroy_turret(player_no)
    player_class[player_no] = nil
    pending_engineer_respawn[player_no] = nil
    cd_reset(player_no)
    if active_fx[player_no] then active_fx[player_no] = {} end
    -- Сброс виртуального HP зомби
    local ag = zombie_agent_of[player_no]
    if ag then zh_clear_agent(ag) end
    -- Сброс строений
    build_remove_all(player_no)
    build_cd_reset(player_no)
    -- Сброс замедления толстого зомби
    zombie_slow_active[player_no] = nil
end

-- Принудительно задать класс игроку на следующий спавн.
-- Используется zombie.lua при смерти человека: двигатель ещё помнит старый troop,
-- поэтому detect_class вернул бы класс человека. force_class записывает нужный
-- класс напрямую — detect_and_apply увидит его и не будет перечитывать troop.
function classes.force_class(player_no, class_id)
    destroy_med_flag(player_no)
    destroy_turret(player_no)
    cd_reset(player_no)
    if active_fx[player_no] then active_fx[player_no] = {} end
    local ag = zombie_agent_of[player_no]
    if ag then zh_clear_agent(ag) end
    pending_engineer_respawn[player_no] = nil
    -- Сброс строений при смене класса
    build_remove_all(player_no)
    build_cd_reset(player_no)
    player_class[player_no] = class_id
    print(string.format("[classes] force_class: player=%d -> class=%d", player_no, class_id))
end

function classes.reset_all()
    for p in game.playersIt(true) do
        if game.player_is_active(p) then
            classes.reset_player(p)
        end
    end
    print("[classes] All player classes reset.")
end

function classes.refresh_all()
    for p in game.playersIt(true) do
        if game.player_is_active(p) then
            local team = game.op.player_get_team_no(p)
            if team ~= game.const.multi_team_spectator and team ~= TEAM_BOSS then
                local cid = player_class[p]
                if cid then
                    local ag = game.op.player_get_agent_id(p)
                    if ag and ag >= 0 and game.agent_is_active(ag) then
                        apply_class_to_agent(ag, cid)
                    end
                end
            end
        end
    end
end


event_mgr.subscribe("ti_on_agent_spawn", function()
    local agent_id = game.op.store_trigger_param_1()
    if not game.agent_is_human(agent_id)  then return end
    if game.agent_is_non_player(agent_id) then return end
    if chest_bot_pending                  then return end
    if chest_bot_ids and chest_bot_ids[agent_id] then return end
    -- bb_is_active НЕ блокируем — boss_battle разрешает спавн охотников в prep-фазе,
    -- и classes должен применить им класс. Только босса пропускаем.

    local player_no = game.op.agent_get_player_id(agent_id)
    if not game.player_is_active(player_no) then return end

    -- Босса не трогаем — boss_all.lua управляет его спавном
    if is_boss_player(player_no) then return end

    local team = game.op.player_get_team_no(player_no)
    if team == game.const.multi_team_spectator then return end

    if detect_and_apply(player_no, agent_id) then
        if on_hunter_spawned then on_hunter_spawned(player_no) end
    end
end)

event_mgr.subscribe("ti_on_player_exit", function()
    local pno = game.op.store_trigger_param_1()
    classes.reset_player(pno)
    if on_hunter_removed then on_hunter_removed(pno) end
end)

event_mgr.subscribe("ti_before_mission_start", function()
    for pno in pairs(med_flags) do destroy_med_flag(pno) end
    for pno in pairs(turrets)   do destroy_turret(pno) end
    -- Сброс всех виртуальных HP зомби
    for ag_id in pairs(zombie_hp_state) do zh_clear_agent(ag_id) end
    zombie_hp_state = {}
    zombie_agent_of = {}
    player_class = {}
    pending_engineer_respawn = {}
    cooldowns    = {}
    active_fx    = {}
    med_flags    = {}
    turrets      = {}
    -- Сброс строений
    for pno in pairs(build_props) do build_remove_all(pno) end
    build_props  = {}
    build_cd     = {}
    zombie_slow_active = {}
    troop_id_to_class = nil   -- пересоздать кеш соответствия troop->class
    props_init()
end)


print("[classes] Ready!")