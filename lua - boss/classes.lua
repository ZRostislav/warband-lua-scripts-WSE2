print("[classes] Loading...")


classes = classes or {}


local TEAM_BOSS    = 0
local BOSS_CENTER_X = 194.0

-- Проверка: является ли игрок боссом.
-- Используем команду (надёжнее всего) + перекрёстную проверку с boss_all.
local function is_boss_player(player_no)
    if not game.player_is_active(player_no) then return false end
    local team = game.op.player_get_team_no(player_no)
    if team == TEAM_BOSS then return true end
    if boss_get_current_player and player_no == boss_get_current_player() then return true end
    if bb_get_boss_player        and player_no == bb_get_boss_player()        then return true end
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


local CLASS_DEFS = {

    [1] = {
        id = 1, name = "Гренадер",
        description = "Крепкий боец. Боевой клич ускоряет перезарядку союзников.",
        speed_passive = 100,
        outfit = {
            [SLOT_HEAD]   = 567,  -- itm_bavarian_helmet_other_ranks
            [SLOT_BODY]   = 452,  -- itm_bavarian_inf_ranker
            [SLOT_LEGS]   = 809,  -- itm_bavarian_infantry_pants
            [SLOT_GLOVES] = nil,  -- itm_officer_gloves
        },
        weapons = {
            46,    -- itm_austrian_musket
            117,   -- ammo
        },
        abilities = {
            { key="battle_cry", name="Боевой клич", cooldown=45,
              radius=10.0, duration=10,
              reload_speed=175 },  -- +75% скорость перезарядки
        },
    },

    [2] = {
        id = 2, name = "Разведчик",
        description = "Мобильный класс для рейдов. Пассивно +30% к скорости.",
        speed_passive = 130,
        outfit = {
            [SLOT_HEAD]   = 628,  -- itm_wurttemberg_helmet_other_ranks
            [SLOT_BODY]   = 389,  -- itm_wurttemberg_inf_ranker
            [SLOT_LEGS]   = 844,  -- itm_wurttemberg_pants_all_ranks
            [SLOT_GLOVES] = 867,  -- itm_officer_gloves
        },
        weapons = {
            82,   -- itm_russian_peasant_knife
        },
        abilities = {
            { key="sprint", name="Рывок", cooldown=35,
              speed_sprint=250, duration=5 },
            { key="speed_boost", name="Баф скорости", cooldown=55,
              radius=8.0, duration=8, speed=145 },
        },
    },

    [3] = {
        id = 3, name = "Медик",
        description = "Поддержка команды. Ставит флаг, который лечит союзников.",
        speed_passive = 100,
        outfit = {
            [SLOT_HEAD]   = 627,  -- itm_saxon_inf_shako_ranker
            [SLOT_BODY]   = 292,  -- itm_saxon_inf_ranker
            [SLOT_LEGS]   = 812,  -- itm_rus_infantry_pants1
            [SLOT_GLOVES] = 812,  -- itm_officer_gloves
        },
        weapons = {
            26,   -- itm_sniper_rifle
            117,
            89,
        },
        abilities = {
            { key="med_flag", name="Медфлаг", cooldown=45,
              lifetime=20, tick_sec=2, heal_hp=40, radius=7.0 },
        },
    },

    [4] = {
        id = 4, name = "Инженер",
        description = "Класс контроля зоны. Строит турель и удерживает позиции.",
        speed_passive = 100,
        outfit = {
            [SLOT_HEAD]   = 641,  -- itm_wurttemberg2_helmet_other_ranks
            [SLOT_BODY]   = 539,  -- itm_wurttemberg2_inf_ranker
            [SLOT_LEGS]   = 853,  -- itm_wurttemberg_pants_all_ranks
            [SLOT_GLOVES] = 869,  -- itm_officer_gloves
        },
        weapons = {
            228,  -- itm_sapper_axe
            230,  -- itm_construction_hammer
            6,    -- itm_british_pistol
            118,  -- itm_pistol_ammo
        },
        abilities = {
            { key="turret", name="Турель", cooldown=65,
              lifetime=30, tick_sec=3, damage=80, radius=15.0 },
        },
    },
}



local troop_id_to_class = nil

local function build_troop_id_table()
    if troop_id_to_class then return end
    troop_id_to_class = {}
    local mapping = {
        { name = "trp_rhine_infantry_bavaria",      class_id = 1 },
        { name = "trp_rhine_infantry_wurttemberg",  class_id = 2 },
        { name = "trp_rhine_infantry_saxony",       class_id = 3 },
        { name = "trp_rhine_infantry_wurttemberg2", class_id = 4 },
        { name = "trp_rhine_sapper",                class_id = 4 },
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
    if troop_id < 0 then return nil end
    return troop_id_to_class[troop_id]
end


local function info_msg(pno, msg)
    game.sreg[15] = msg
    game.multiplayer_send_string_to_player(
        pno, game.const.multiplayer_event_show_server_message, 15)
end

local function info_msg_color(pno, msg, color, troop_const)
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


local CLASS_COLORS = {
    [1] = 0x00BFFF,   -- Гренадер
    [2] = 0x90EE90,   -- Разведчик
    [3] = 0xF40000,   -- Медик
    [4] = 0xFFD700,   -- Инженер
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

    for _, item in ipairs(def.weapons) do
        if item and item >= 0 then game.agent_equip_item(agent_id, item) end
    end

    for slot, item in pairs(def.outfit) do
        if item and item >= 0 then
            game.agent_equip_item(agent_id, item)
        end
    end

    for _, slot in ipairs({0, 1, 2, 3}) do
        local item = game.op.agent_get_item_slot(agent_id, slot)
        if item and item >= 0 then
            for p in game.playersIt(true) do
                game.execOperation("multiplayer_send_3_int_to_player",
                    p, SYNC_EVENT, agent_id, item, slot)
            end
        end
    end

    for slot, item in pairs(def.outfit) do
        if item and item >= 0 then
            for p in game.playersIt(true) do
                game.execOperation("multiplayer_send_3_int_to_player",
                    p, SYNC_EVENT, agent_id, item, slot)
            end
        end
    end

    game.agent_set_speed_modifier(agent_id, def.speed_passive)
    print(string.format("[classes] agent=%d -> class %d (%s) outfit forced to clients",
        agent_id, class_id, def.name))
    return true
end

local function detect_and_apply(player_no, agent_id)
    local class_id, troop_name = detect_class(player_no)
    if not class_id then
        print(string.format("[classes] player=%d troop=%s -> class not detected",
            player_no, tostring(troop_name)))
        return false
    end
    local prev = player_class[player_no]
    player_class[player_no] = class_id

    if class_id == 4 and game.const and game.const.trp_rhine_sapper then
        local sapper_troop = game.const.trp_rhine_sapper
        local cur_troop = game.op.agent_get_troop_id(agent_id) or -1
        if cur_troop ~= sapper_troop then
            game.execOperation("player_set_troop_id", player_no, sapper_troop)
            if not pending_engineer_respawn[player_no] then
                pending_engineer_respawn[player_no] = true
                cmsg(player_no, "[Класс] Выбран инженер (sapper). Респавн...")
                game.call_script(game.script.multiplayer_server_slay_player, player_no, 0)
            end
            return false
        end
        pending_engineer_respawn[player_no] = nil
    end

    if prev ~= class_id then
        cd_reset(player_no)
        if active_fx[player_no] then active_fx[player_no] = {} end
    end

    apply_class_to_agent(agent_id, class_id)

    local def = CLASS_DEFS[class_id]
    local spawn_msg = string.format("[Класс] %s: %s | Нажми B для способностей", def.name, def.description)
    info_msg_color(player_no, spawn_msg, CLASS_COLORS[class_id] or 0xFFFFFF)
    return true
end


local function send_class_menu(player_no)
    if not game.player_is_active(player_no) then return end
    if is_boss_player(player_no) then return end  -- босс использует boss_panel
    local cid = player_class[player_no]
    if not cid then
        cmsg(player_no, "[Класс] Класс не определен. Выбери класс перед использованием.")
        return
    end
    local def = CLASS_DEFS[cid]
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
local abilities_locked = true

function classes.set_abilities_locked(v)
    abilities_locked = v
end

function classes.on_network_message(player_no, action_type, arg4, arg5)
    if action_type == PLAYER_ACTION_KEY_B then
        send_class_menu(player_no)
        return true
    end

    if action_type == PLAYER_ACTION_CUSTOM_MENU then
        if arg4 ~= CLASS_MENU_FLAG then return false end

        -- Выбор класса (slot=0 или вспомогательное значение) работает всегда.
        -- Использование способностей (slot >= 1) заблокировано до /go.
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
    player_class = {}
    pending_engineer_respawn = {}
    cooldowns    = {}
    active_fx    = {}
    med_flags    = {}
    turrets      = {}
    troop_id_to_class = nil   -- пересоздать кеш соответствия troop->class
    props_init()
end)


print("[classes] Ready!")