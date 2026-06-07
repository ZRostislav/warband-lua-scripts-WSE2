-- ================================================================
--  ESCORT MODULE  (Napoleonic Wars / Mount & Blade: Warband WSE2)
--
--  Команда: /spawn <N>  — спавнит N ботов (макс. MAX_BOTS),
--  которые выстраиваются в колонну позади игрока и следуют за ним.
--
--  Боты автоматически удаляются при:
--    - смене карты (ti_before_mission_start)
--    - выходе игрока (ti_on_player_exit)
-- ================================================================

-- ================================================================
--  НАСТРОЙКИ  (меняйте под свой мод)
-- ================================================================
local MAX_BOTS        = 20      -- максимум ботов на одного офицера
local MAX_BOTS_SERVER = 200     -- глобальный лимит ботов на весь сервер (0 = без лимита)
local FOLLOW_INTERVAL = 100     -- интервал обновления колонны, мс
local COL_SPACING     = 150     -- spacing between bots in column
local LINE_SPACING    = 85      -- интервал в шеренге (плечо к плечу)
local SPAWN_RADIUS    = 120     -- spawn radius near player
local CHAIN_SIDE_STEP = 300
local BEACON_DIST     = 3000    -- дистанция маяка впереди командира в ignore режиме

-- Трооп и команда — замените константу под ваш мод:
--   game.const.trp_nw_french_fusilier
--   game.const.trp_nw_british_private
local BOT_TROOP = game.const.trp_russian_infantry_ai
local BOT_TEAM  = 0   -- 0 = команда 1 (обычно команда хоста)

-- ================================================================
--  СОСТОЯНИЕ
--  escort_state[player_no] = { bots = { agent_id, ... } }
-- ================================================================
local escort_state = {}
local enemy_test_bots = {}
-- beacon_bot[player_no] = agent_id невидимого бота-маяка для IGNORE_ENEMY режима
local beacon_bots = {}
-- pending_banner[agent_id] = { player_no=N, team=T, div=D }
-- Заполняется в spawn_one ДО call_script, читается в хуке multiplayer_server_on_agent_spawn_common.
local pending_banner = {}
local BOT_MODE_FOLLOW = "follow"
local BOT_MODE_HOLD   = "hold"
local BOT_MODE_CHARGE = "charge"
local BOT_MODE_CHAIN_LEFT  = "chain_left"
local BOT_MODE_CHAIN_RIGHT = "chain_right"
local BOT_MODE_SHOULDER_LEFT  = "shoulder_left"
local BOT_MODE_SHOULDER_RIGHT = "shoulder_right"
-- IGNORE_ENEMY больше не является отдельным режимом (d.mode).
-- Это независимый флаг d.ignore_enemy (true/false), который работает
-- поверх любого текущего построения (follow/chain/shoulder/hold/charge).
local ESCORT_MENU_FLAG = 78
local PLAYER_ACTION_CUSTOM_ORDER_MENU = game.const.player_action_custom_order_menu_interact or 20
local PLAYER_ACTION_KEY_B = game.const.player_action_key_b or 18
local CUSTOM_ORDER_MENU_KEY_1 = game.const.custom_order_menu_key_1 or 1
local CUSTOM_ORDER_MENU_KEY_2 = game.const.custom_order_menu_key_2 or 2
local CUSTOM_ORDER_MENU_KEY_3 = game.const.custom_order_menu_key_3 or 3
local CUSTOM_ORDER_MENU_KEY_4 = game.const.custom_order_menu_key_4 or 4
local CUSTOM_ORDER_MENU_KEY_5 = game.const.custom_order_menu_key_5 or 5
local CUSTOM_ORDER_MENU_KEY_6 = game.const.custom_order_menu_key_6 or 6
local CUSTOM_ORDER_MENU_KEY_7 = game.const.custom_order_menu_key_7 or 7
local CUSTOM_ORDER_MENU_KEY_8 = game.const.custom_order_menu_key_8 or 8
local CUSTOM_ORDER_MENU_KEY_9 = game.const.custom_order_menu_key_9 or 9
local EV_RETURN_MOD_VAR = game.const.multiplayer_event_return_mod_variable
local MOD_VAR_ENABLE_ACTION_B = 51

-- ================================================================
--  Beacon helpers — объявлены первыми, используются везде ниже
-- ================================================================
local function spawn_beacon(player_no, pos, player_team)
    local old = beacon_bots[player_no]
    if old then
        local old_active = false
        pcall(function() old_active = game.agent_is_active(old) end)
        if old_active then game.remove_agent(old) end
    end
    beacon_bots[player_no] = nil

    -- Маяк — враг: ставим в противоположную команду чтобы боты следили за ним взглядом
    local t1 = game.const.multi_team_1 or 0
    local t2 = game.const.multi_team_2 or 1
    local enemy_team = (player_team == t1) and t2 or t1

    -- Спавним маяк ГЛУБОКО под землёй (Z = -10000 cm) чтобы он физически
    -- не был виден ни при каких условиях. Боты всё равно "чувствуют" его
    -- через AI-систему ориентирования (look_target не зависит от визуала).
    local underground_pos = game.pos.new(pos)
    if underground_pos and underground_pos.o then
        underground_pos.o.z = -10000
    end

    game.preg[49] = underground_pos or pos
    game.set_spawn_position(49)
    game.spawn_agent(BOT_TROOP)
    local id = game.reg[0]
    if not id or id < 0 then
        return nil
    end

    -- Вражеская команда — боты автоматически следят за ним взглядом
    if game.agent_set_team  then pcall(game.agent_set_team,  id, enemy_team) end
    if game.agent_set_group then pcall(game.agent_set_group, id, -1) end

    -- Маяк стоит неподвижно, не атакует
    if game.agent_ai_set_aggressiveness         then pcall(game.agent_ai_set_aggressiveness,         id, 0) end
    if game.agent_ai_set_always_attack_in_melee then pcall(game.agent_ai_set_always_attack_in_melee, id, 0) end
    if game.agent_set_speed_limit               then pcall(game.agent_set_speed_limit,               id, 0) end

    -- БЕССМЕРТИЕ: agent_set_invulnerable не существует в NW.
    -- Используем agent_set_no_death_knock_down_only — агент падает но не умирает.
    -- Плюс damage_modifier = 0 — урон не проходит вообще.
    -- Плюс восстановление HP в каждом тике (см. тик маяка ниже).
    if game.agent_set_no_death_knock_down_only then
        pcall(game.agent_set_no_death_knock_down_only, id, 1)
    end
    if game.agent_set_damage_modifier then
        pcall(game.agent_set_damage_modifier, id, 0)
    end
    if game.agent_set_hit_points then
        pcall(game.agent_set_hit_points, id, 32767, 1)  -- 1 = абсолютное значение
    end

    -- НЕВИДИМОСТЬ: agent_set_visibility(0) + снять снаряжение.
    -- agent_set_visibility работает на сервере но клиенты могут видеть агента
    -- до следующей синхронизации. Подземный спавн — основная защита.
    if game.agent_set_visibility then pcall(game.agent_set_visibility, id, 0) end

    -- Снимаем всё снаряжение
    if game.agent_unequip_item then
        for slot = 0, 11 do
            local ok, item = pcall(function() return game.agent_get_item_slot(id, slot) end)
            if ok and item and item >= 0 then
                pcall(game.agent_unequip_item, id, item)
            end
        end
    end

    if game.agent_set_scripted_destination_no_attack then
        pcall(game.agent_set_scripted_destination_no_attack, id, underground_pos or pos, 1)
    else
        pcall(game.agent_set_scripted_destination, id, underground_pos or pos, 1, 0)
    end


    beacon_bots[player_no] = id
    return id
end

local function remove_beacon(player_no)
    local id = beacon_bots[player_no]
    if id then
        local id_active = false
        pcall(function() id_active = game.agent_is_active(id) end)
        if id_active then
            game.remove_agent(id)
        else
        end
    else
    end
    beacon_bots[player_no] = nil
end

-- ================================================================
--  Вспомогательные функции
-- ================================================================

local function send_msg(player_no, text)
    game.sreg[15] = text
    game.multiplayer_send_string_to_player(
        player_no,
        game.const.multiplayer_event_show_server_message,
        15
    )
end

local function player_data(player_no)
    if not escort_state[player_no] then
        escort_state[player_no] = {
            bots             = {},
            mode             = BOT_MODE_FOLLOW,
            -- locked_agent_id: зафиксированный agent_id лидера (обновляется при /spawn
            -- и в тике при воскрешении). Боты всегда следуют именно за этим агентом,
            -- что исключает "прыжок" к чужому агенту при переспавне игрока.
            locked_agent_id  = -1,
            -- spawn_params: сохранённые параметры последнего /spawn для /botreset
            spawn_params     = nil,
        }
    end
    return escort_state[player_no]
end

local function get_player_agent(player_no)
    if game.op and game.op.player_get_agent_id then
        local id = game.op.player_get_agent_id(player_no)
        if id and id >= 0 then return id end
    end
    if game.player_get_agent_id then
        local id = game.player_get_agent_id(0, player_no)
        if id and id >= 0 then return id end
    end
    return -1
end

local troop_name_by_id = nil
local resolved_ai_troop_cache = {}

local function build_troop_name_index()
    if troop_name_by_id then return end
    troop_name_by_id = {}
    -- 1) Try runtime constants first
    for k, v in pairs(game.const) do
        if type(k) == "string" and type(v) == "number" and k:sub(1, 4) == "trp_" then
            troop_name_by_id[v] = k
        end
    end
    -- 2) Fill gaps from module system dump (authoritative for this server)
    local f = io.open("msfiles/ID_troops.py", "r")
    if f then
        for line in f:lines() do
            local name, id = line:match("^(trp_[%w_]+)%s*=%s*(%d+)")
            if name and id then
                local n = tonumber(id)
                if n and not troop_name_by_id[n] then
                    troop_name_by_id[n] = name
                end
            end
        end
        f:close()
    end
end

local function resolve_ai_troop_from_player_troop(player_troop_id)
    if not player_troop_id or player_troop_id < 0 then return BOT_TROOP end
    if resolved_ai_troop_cache[player_troop_id] then
        return resolved_ai_troop_cache[player_troop_id]
    end

    build_troop_name_index()
    local name = troop_name_by_id[player_troop_id]
    if not name then
        resolved_ai_troop_cache[player_troop_id] = BOT_TROOP
        return BOT_TROOP
    end

    if name:sub(-3) == "_ai" and game.const[name] then
        local v = game.const[name]
        resolved_ai_troop_cache[player_troop_id] = v
        return v
    end

    local base = name
    base = base:gsub("_officer$", "")
    base = base:gsub("_nco$", "")
    base = base:gsub("_drum$", "")
    base = base:gsub("_flute$", "")
    base = base:gsub("_horn$", "")
    base = base:gsub("_trumpet$", "")
    base = base:gsub("_colours$", "")

    local direct_candidate = base .. "_ai"
    local direct_id = game.const[direct_candidate]
    if direct_id then
        resolved_ai_troop_cache[player_troop_id] = direct_id
        return direct_id
    end

    -- Fallback by faction + infantry type.
    -- Goal: player can be officer/NCO/musician/etc, bots become ordinary infantry AI.
    local faction_key = nil
    if name:find("^trp_british_") then faction_key = "british"
    elseif name:find("^trp_french_") then faction_key = "french"
    elseif name:find("^trp_prussian_") then faction_key = "prussian"
    elseif name:find("^trp_russian_") then faction_key = "russian"
    elseif name:find("^trp_austrian_") then faction_key = "austrian"
    elseif name:find("^trp_rhine_") then faction_key = "rhine"
    end

    if faction_key then
        local candidates = {}
        if name:find("grenadier") then
            table.insert(candidates, "trp_" .. faction_key .. "_grenadier_ai")
        end
        if name:find("voltigeur") then
            table.insert(candidates, "trp_" .. faction_key .. "_voltigeur_ai")
        end
        if name:find("rifle") or name:find("jaeger") or name:find("jager") then
            table.insert(candidates, "trp_" .. faction_key .. "_infantry_rifle_ai")
            table.insert(candidates, "trp_" .. faction_key .. "_infantry_rifle_ai")
        end
        if name:find("light_infantry") then
            table.insert(candidates, "trp_" .. faction_key .. "_light_infantry_ai")
        end

        table.insert(candidates, "trp_" .. faction_key .. "_infantry_ai")
        table.insert(candidates, "trp_" .. faction_key .. "_infantry2_ai")

        for _, c in ipairs(candidates) do
            local id = game.const[c]
            if id then
                resolved_ai_troop_cache[player_troop_id] = id
                return id
            end
        end
    end

    resolved_ai_troop_cache[player_troop_id] = BOT_TROOP
    return BOT_TROOP
end

-- Позиция N-го бота в колонне (строго позади лидера)
local function column_pos(leader_pos, index)
    local dist = index * COL_SPACING
    game.preg[55] = leader_pos
    game.position_move_y(55, -dist, 0)
    return game.preg[55]
end

-- chain_step: один шаг цепи от base_pos (лидера или предыдущего бота).
-- 1 шаг назад + 1 шаг в сторону — чистая 45° диагональ.
-- Использует preg[56] как рабочий регистр (паттерн как в pathing.lua).
local function chain_step(base_pos, side_sign)
    game.preg[56] = base_pos
    game.position_move_y(56, -COL_SPACING, 0)
    game.position_move_x(56, COL_SPACING * side_sign, 0)
    return game.preg[56]
end

-- shoulder_pos: шеренга по плечу (смыкание).
-- Боты встают вплотную друг к другу с интервалом LINE_SPACING.
-- index начинается с 1: бот №1 стоит вплотную к офицеру, №2 за ним и т.д.
-- Использует preg[57] как рабочий регистр (паттерн как в pathing.lua).
local function shoulder_pos(leader_pos, index, side_sign)
    game.preg[57] = leader_pos
    game.position_move_x(57, LINE_SPACING * index * side_sign, 0)
    return game.preg[57]
end

-- ================================================================
--  Вспомогательная функция: читает team/group/div агента в строку
-- ================================================================
-- look_target: точка в направлении взгляда командира на dist юнитов вперёд.
-- Используется как цель agent_set_look_target_position для ботов.
-- Регистр preg[60] — рабочий, не пересекается с остальными (49-59).
local function look_target_pos(leader_pos, dist)
    game.preg[60] = leader_pos
    game.position_move_y(60, dist, 0)
    return game.preg[60]
end

local function agent_state_str(id)
    if not id or id < 0 then return "id=NIL" end
    local is_act = false
    pcall(function() is_act = game.agent_is_active(id) end)
    if not is_act then return string.format("id=%d INACTIVE", id) end
    local t  = game.agent_get_team      and tostring(game.agent_get_team(0, id))      or "?"
    local g  = game.agent_get_group     and tostring(game.agent_get_group(0, id))     or "?"
    local d  = game.agent_get_division  and tostring(game.agent_get_division(0, id))  or "?"
    return string.format("id=%d  team=%s  group=%s  div=%s", id, t, g, d)
end

-- Спавн одного бота на позиции; возвращает agent_id или nil
-- bot_group: значение agent_get_group лидера (НЕ player_no!) — это реальная группа в NW.
-- Передай nil для ботов-врагов.
local function spawn_one(pos, team_no, division_no, bot_group, bot_troop_id)

    -- Какие скрипты доступны

    game.preg[49] = pos
    local id = -1

    -- Шаг 1: multiplayer_server_spawn_bot(team, troop, group)
    -- ВАЖНО: регистрируем pending_banner ДО call_script, потому что хук
    -- multiplayer_server_on_agent_spawn_common срабатывает ВНУТРИ call_script синхронно.
    local spawn_script = game.script.multiplayer_server_spawn_bot
    if bot_group and bot_group >= 0 then
        pending_banner["__next"] = { group = bot_group, team = team_no, div = division_no or -1 }
    end
    if spawn_script then
        game.set_spawn_position(49)
        local grp = (bot_group and bot_group >= 0) and bot_group or team_no
        game.call_script(spawn_script, team_no, bot_troop_id, grp)
        id = game.reg[0]
        -- Хук мог уже сработать и очистить __next; если нет — переносим на реальный id
        if id and id >= 0 and pending_banner["__next"] then
            pending_banner[id] = pending_banner["__next"]
            pending_banner["__next"] = nil
        end
    end

    -- Шаг 2: fallback spawn_agent
    if not id or id < 0 then
        if game.set_spawn_position and game.spawn_agent then
            game.set_spawn_position(49)
            game.spawn_agent(bot_troop_id)
            id = game.reg[0]
        end
    end

    -- Шаг 3: fallback cf_spawn_agent / cf_create_agent
    if not id or id < 0 then
        local script_id = game.script.cf_spawn_agent or game.script.cf_create_agent
        if script_id then
            game.call_script(script_id, team_no, bot_troop_id, 0)
            id = game.reg[0]
        end
    end

    if not id or id < 0 then
        return nil
    end


    -- Назначаем team
    if game.agent_set_team then
        local ok, err = pcall(game.agent_set_team, id, team_no)
    else
    end

    -- Назначаем division
    if division_no and division_no >= 0 and game.agent_set_division then
        local ok, err = pcall(game.agent_set_division, id, division_no)
    end

    -- Назначаем group (ПОСЛЕ team — иначе team сбросит group).
    -- КРИТИЧНО: если owner нет (бот-враг), ставим group=-1.
    -- group=0 совпадает с player_no=0 → движок показывает баннер игрока 0.
    -- agent_troop_get_banner_mesh: agent_get_group → player_is_active? → player_get_banner_id
    if bot_group and bot_group >= 0 and game.agent_set_group then
        local ok, err = pcall(game.agent_set_group, id, bot_group)
    elseif game.agent_set_group then
        -- нет владельца → group=-1 (не совпадает ни с каким player_no)
        local ok, err = pcall(game.agent_set_group, id, -1)
    end


    -- Помечаем агента слотом чтобы ti_on_agent_spawn мог назначить баннер.
    -- Слот 99: player_no владельца (для баннера). ti_on_agent_spawn читает этот слот.
    if bot_group and bot_group >= 0 and game.agent_set_slot then
        -- bot_group это player_no (см. cmd_spawn: leader_group = player_no когда agent_group совпадает)
        -- Сохраняем player_no+1 чтобы отличить "не помечено" (0) от player_no=0
        pcall(game.agent_set_slot, id, 99, bot_group + 1)
    end

    -- Отложенный повтор через 150 мс — движок может затереть group при инициализации.
    -- Для врагов (owner=nil) тоже повторяем set_group(-1).
    if not (bot_group and bot_group >= 0) and game.agent_set_group then
        local cid, cteam = id, team_no
        timeoutAdd(200, function()
            if game.agent_is_active(cid) then
                if game.agent_set_team then pcall(game.agent_set_team, cid, cteam) end
                pcall(game.agent_set_group, cid, -1)
            end
        end)
    end
    if bot_group and bot_group >= 0 and game.agent_set_group then
        local cid, cpno, cdiv = id, bot_group, division_no
        timeoutAdd(150, function()
            if not game.agent_is_active(cid) then
                return
            end
            -- НЕ вызываем agent_set_team — он сбрасывает group
            if cdiv and cdiv >= 0 and game.agent_set_division then pcall(game.agent_set_division, cid, cdiv) end
            pcall(game.agent_set_group, cid, cpno)
        end)
        -- Ещё раз через 500 мс для надёжности
        timeoutAdd(500, function()
            if not game.agent_is_active(cid) then return end
            local cur_g = game.agent_get_group and game.agent_get_group(0, cid)
            if cur_g ~= cpno then
                -- НЕ вызываем agent_set_team — он сбрасывает group
                if cdiv and cdiv >= 0 and game.agent_set_division then pcall(game.agent_set_division, cid, cdiv) end
                pcall(game.agent_set_group, cid, cpno)
            else
            end
        end)
    end

    return id
end

-- Удалить одного бота
local function remove_agent(id)
    if not id then return end
    local ok_active = false
    pcall(function() ok_active = game.agent_is_active(id) end)
    if ok_active then
        pcall(function() game.remove_agent(id) end)
    end
end

-- Удалить всех ботов игрока и очистить запись
local function dismiss_all(player_no)
    local d = escort_state[player_no]
    if not d then return end
    for _, id in ipairs(d.bots) do remove_agent(id) end
    d.bots = {}
end

-- Подсчитать общее количество активных ботов на сервере
local function total_server_bots()
    local total = 0
    for _, d in pairs(escort_state) do
        total = total + #d.bots
    end
    return total
end

local function set_mode(player_no, mode)
    local d = player_data(player_no)
    d.mode = mode
end

local function enemy_team_for(player_team)
    local t1 = game.const.multi_team_1 or 0
    local t2 = game.const.multi_team_2 or 1
    if player_team == t1 then return t2 end
    if player_team == t2 then return t1 end
    return t2
end

local function setup_enemy_dummy(id, pos)
    if not id or id < 0 then return end
    if game.agent_set_group then
        pcall(game.agent_set_group, id, -1)
    end
    if game.agent_ai_set_always_attack_in_melee then
        pcall(game.agent_ai_set_always_attack_in_melee, id, 0)
    end
    if game.agent_ai_set_aggressiveness then
        pcall(game.agent_ai_set_aggressiveness, id, 0)
    end
    if game.agent_set_speed_limit then
        pcall(game.agent_set_speed_limit, id, 0)
    end
    if game.agent_set_scripted_destination_no_attack then
        pcall(game.agent_set_scripted_destination_no_attack, id, pos, 1)
    else
        pcall(game.agent_set_scripted_destination, id, pos, 1, 0)
    end
    enemy_test_bots[id] = game.pos.new(pos)
end

-- ================================================================
--  /spawn <N>
-- ================================================================
local function cmd_spawn(player_no, parts)
    -- Разбор аргумента
    local n = tonumber(parts[2])
    if not n or n < 1 then
        send_msg(player_no,
            string.format("[ESCORT] Использование: /spawn <кол-во>  (макс. %d)", MAX_BOTS))
        return
    end
    n = math.min(math.floor(n), MAX_BOTS)

    -- Агент игрока (WSE2)
    local leader_id = get_player_agent(player_no)

    if not leader_id or leader_id < 0
       or not game.agent_is_active(leader_id)
       or not game.agent_is_alive(leader_id) then
        send_msg(player_no, "[ESCORT] Вы должны быть живы и на поле боя.")
        return
    end

    local d       = player_data(player_no)
    local current = #d.bots
    local slots   = MAX_BOTS - current

    if slots <= 0 then
        send_msg(player_no,
            string.format("[ESCORT] Лимит достигнут (%d/%d ботов).", current, MAX_BOTS))
        return
    end

    -- Глобальный серверный лимит
    if MAX_BOTS_SERVER > 0 then
        local srv_total = total_server_bots()
        local srv_free  = MAX_BOTS_SERVER - srv_total
        if srv_free <= 0 then
            send_msg(player_no,
                string.format("[ESCORT] Серверный лимит ботов исчерпан (%d/%d).", srv_total, MAX_BOTS_SERVER))
            return
        end
        slots = math.min(slots, srv_free)
    end

    n = math.min(n, slots)

    -- Позиция лидера
    game.agent_get_position(51, leader_id)
    local base_pos = game.preg[51]
    local leader_troop = -1
    if game.op and game.op.player_get_troop_id then
        leader_troop = game.op.player_get_troop_id(player_no) or -1
    elseif game.player_get_troop_id then
        leader_troop = game.player_get_troop_id(0, player_no) or -1
    end
    if (not leader_troop or leader_troop < 0) and game.agent_get_troop_id then
        leader_troop = game.agent_get_troop_id(0, leader_id) or -1
    end
    local bot_troop_id = resolve_ai_troop_from_player_troop(leader_troop)
    if troop_name_by_id then
    end
    local leader_team = BOT_TEAM
    if game.agent_get_team then
        leader_team = game.agent_get_team(0, leader_id) or BOT_TEAM
    elseif game.op and game.op.player_get_team_no then
        leader_team = game.op.player_get_team_no(player_no) or BOT_TEAM
    elseif game.player_get_team_no then
        leader_team = game.player_get_team_no(0, player_no) or BOT_TEAM
    end
    local leader_division = -1
    if game.agent_get_division then
        leader_division = game.agent_get_division(0, leader_id) or -1
    end
    -- КЛЮЧЕВОЙ ФИХ: group ботов = group агента лидера (не player_no!).
    -- NW клиент рисует отряд по agent_get_group(agent), а в логах видно:
    --   pno=2, player_no=2, но agent=15 имеет a_group=10 (≠ player_no).
    -- Поэтому боты с group=2 не попадали в отряд лидера.
    local leader_group = player_no  -- fallback на случай если API недоступен
    if game.agent_get_group then
        local g = game.agent_get_group(0, leader_id)
        if g and g >= 0 then
            leader_group = g
        end
    end

    -- Спавним ботов рядом со случайным разбросом
    local spawned = 0
    for i = 1, n do
        local p = game.pos.new(base_pos)
        local angle = math.random() * 360
        local dist = 40 + math.random() * (SPAWN_RADIUS - 40)
        if game.position_rotate_z and game.position_move_y then
            game.position_rotate_z(p, angle)
            game.position_move_y(p, dist, 0)
        else
            p.o.x = base_pos.o.x + math.random(-SPAWN_RADIUS, SPAWN_RADIUS)
            p.o.y = base_pos.o.y + math.random(-SPAWN_RADIUS, SPAWN_RADIUS)
        end

        local id = spawn_one(p, leader_team, leader_division, leader_group, bot_troop_id)
        if id then
            table.insert(d.bots, id)
            spawned = spawned + 1
        end
    end

    if spawned > 0 then
        -- Запоминаем параметры спавна и фиксируем агента лидера.
        -- /botreset использует spawn_params для переспавна.
        d.locked_agent_id = leader_id
        d.spawn_params = {
            team      = leader_team,
            division  = leader_division,
            group     = leader_group,
            troop     = bot_troop_id,
            count     = #d.bots,   -- текущее ИТОГОВОЕ количество ботов
        }
        send_msg(player_no,
            string.format("[ESCORT] Заспавнено %d бот(ов). Итого: %d/%d. Следуют за вами!",
                spawned, #d.bots, MAX_BOTS))
    else
        send_msg(player_no,
            "[ESCORT] Не удалось заспавнить ботов. Проверьте BOT_TROOP в escort.lua.")
    end
end

local function cmd_spawn_enemy(player_no, parts)
    local n = tonumber(parts[2]) or 1
    n = math.max(1, math.min(math.floor(n), 10))

    local leader_id = get_player_agent(player_no)
    if not leader_id or leader_id < 0
       or not game.agent_is_active(leader_id)
       or not game.agent_is_alive(leader_id) then
        send_msg(player_no, "[ESCORT] You must be alive to use /spawnenemy.")
        return
    end

    game.agent_get_position(54, leader_id)
    local p0 = game.preg[54]

    local player_team = BOT_TEAM
    if game.op and game.op.player_get_team_no then
        player_team = game.op.player_get_team_no(player_no) or BOT_TEAM
    elseif game.player_get_team_no then
        player_team = game.player_get_team_no(0, player_no) or BOT_TEAM
    end
    local enemy_team = enemy_team_for(player_team)

    local spawned = 0
    for i = 1, n do
        game.preg[59] = p0
        if game.position_rotate_z and game.position_move_y then
            game.position_rotate_z(59, (360 / n) * i)
            game.position_move_y(59, 50, 0)
        end
        local sp = game.preg[59]
        local id = spawn_one(sp, enemy_team, -1, nil, BOT_TROOP)
        if id and id >= 0 then
            setup_enemy_dummy(id, sp)
            spawned = spawned + 1
        end
    end

    send_msg(player_no, string.format("[ESCORT] Spawned enemy dummy bot(s): %d", spawned))
end

local function enable_b_key(player_no)
    game.execOperation("multiplayer_send_2_int_to_player",
        player_no,
        EV_RETURN_MOD_VAR,
        MOD_VAR_ENABLE_ACTION_B,
        1)
end

local function show_bot_menu(player_no)
    if not game.player_is_active(player_no) then return end
    game.str_store_string(61, "@Escort Orders^1 - Follow^2 - Hold^3 - Charge^4 - Left Chain^5 - Right Chain^6 - In Line^7 - Left Shoulder^8 - Right Shoulder^9 - Ignore Enemy")
    game.call_script(
        game.script.multiplayer_agent_create_custom_order_menu,
        player_no,
        ESCORT_MENU_FLAG,
        9
    )
end

function escort_on_network_message(player_no, action_type, arg4, arg5)
    if action_type == PLAYER_ACTION_KEY_B then
        show_bot_menu(player_no)
        return true
    end

    if action_type == PLAYER_ACTION_CUSTOM_ORDER_MENU then
        local custom_server_flag = arg4
        local key_pressed = arg5
        if custom_server_flag ~= ESCORT_MENU_FLAG then return end

        if key_pressed == CUSTOM_ORDER_MENU_KEY_1 then
            set_mode(player_no, BOT_MODE_FOLLOW)
            send_msg(player_no, "[ESCORT] Bot mode: FOLLOW")
            return true
        end
        if key_pressed == CUSTOM_ORDER_MENU_KEY_2 then
            set_mode(player_no, BOT_MODE_HOLD)
            local d = player_data(player_no)
            for _, id in ipairs(d.bots) do
                if game.agent_is_active(id) and game.agent_is_alive(id) then
                    game.agent_get_position(53, id)
                    game.agent_set_scripted_destination(id, game.preg[53], 1, 0)
                end
            end
            send_msg(player_no, "[ESCORT] Bot mode: HOLD")
            return true
        end
        if key_pressed == CUSTOM_ORDER_MENU_KEY_3 then
            set_mode(player_no, BOT_MODE_CHARGE)
            send_msg(player_no, "[ESCORT] Bot mode: CHARGE")
            return true
        end
        if key_pressed == CUSTOM_ORDER_MENU_KEY_4 then
            set_mode(player_no, BOT_MODE_CHAIN_LEFT)
            send_msg(player_no, "[ESCORT] Formation: LEFT CHAIN")
            return true
        end
        if key_pressed == CUSTOM_ORDER_MENU_KEY_5 then
            set_mode(player_no, BOT_MODE_CHAIN_RIGHT)
            send_msg(player_no, "[ESCORT] Formation: RIGHT CHAIN")
            return true
        end
        if key_pressed == CUSTOM_ORDER_MENU_KEY_6 then
            set_mode(player_no, BOT_MODE_FOLLOW)
            send_msg(player_no, "[ESCORT] Formation: IN LINE")
            return true
        end
        if key_pressed == CUSTOM_ORDER_MENU_KEY_7 then
            set_mode(player_no, BOT_MODE_SHOULDER_LEFT)
            send_msg(player_no, "[ESCORT] Formation: LEFT SHOULDER")
            return true
        end
        if key_pressed == CUSTOM_ORDER_MENU_KEY_8 then
            set_mode(player_no, BOT_MODE_SHOULDER_RIGHT)
            send_msg(player_no, "[ESCORT] Formation: RIGHT SHOULDER")
            return true
        end
        if key_pressed == CUSTOM_ORDER_MENU_KEY_9 then
            local d = player_data(player_no)
            if d.ignore_enemy then
                -- Снять режим: удаляем маяк, возвращаем агрессивность
                remove_beacon(player_no)
                d.ignore_enemy = false
                for _, id in ipairs(d.bots) do
                    if game.agent_is_active(id) and game.agent_is_alive(id) then
                        if game.agent_ai_set_aggressiveness then
                            pcall(game.agent_ai_set_aggressiveness, id, 100)
                        end
                        if game.agent_clear_scripted_mode then
                            game.agent_clear_scripted_mode(id)
                        end
                        if game.agent_force_rethink then
                            game.agent_force_rethink(id)
                        end
                    end
                end
                send_msg(player_no, "[ESCORT] Ignore enemy: OFF")
            else
                -- Включить флаг — d.mode НЕ меняем, построение продолжается
                d.ignore_enemy = true
                -- Спавним маяк впереди командира
                local leader_id_ig = get_player_agent(player_no)
                if leader_id_ig and leader_id_ig >= 0
                   and game.agent_is_active(leader_id_ig) and game.agent_is_alive(leader_id_ig) then
                    game.agent_get_position(51, leader_id_ig)
                    local beacon_pos = look_target_pos(game.preg[51], BEACON_DIST)
                    local ig_team = game.agent_get_team and game.agent_get_team(0, leader_id_ig) or BOT_TEAM
                    spawn_beacon(player_no, beacon_pos, ig_team)
                end
                send_msg(player_no, "[ESCORT] Ignore enemy: ON — боты игнорируют врагов")
            end
            return true
        end
    end
end

function escort_init()
    for p in game.playersIt(true) do
        enable_b_key(p)
    end

    event_mgr.subscribe("ti_server_player_joined", function()
        local player_no = game.op.store_trigger_param_1 and game.op.store_trigger_param_1() or game.reg[1]
        if game.player_is_active(player_no) then
            enable_b_key(player_no)
        end
    end)

    -- Хук ti_on_agent_spawn: назначаем баннер нашим ботам.
    --
    -- КЛЮЧЕВОЕ: cur_agent_set_banner_tableau_material работает ТОЛЬКО внутри ti_on_agent_spawn.
    -- Проблема: в этот момент group бота = 141 (движок ещё не знает о нашем agent_set_group).
    -- Решение: читаем pending_banner["__next"] (установлен ДО call_script в spawn_one),
    --   сами ставим group прямо здесь, потом вызываем troop_agent_set_banner.
    event_mgr.subscribe("ti_on_agent_spawn", function()
        local aid = -1
        if game.op and game.op.store_trigger_param_1 then
            local ok, v = pcall(game.op.store_trigger_param_1)
            if ok then aid = v or -1 end
        end
        if aid < 0 then aid = game.reg[0] or -1 end
        local aid_active = false
        if aid >= 0 then pcall(function() aid_active = game.agent_is_active(aid) end) end
        if aid < 0 or not aid_active then return end

        -- Читаем pending_banner["__next"] — установлен в spawn_one ДО call_script
        local pb = pending_banner["__next"]
        if not pb then return end  -- не наш бот, не трогаем
        pending_banner["__next"] = nil  -- потребляем

        local player_no = pb.group
        if not game.player_is_active(player_no) then
            return
        end

        -- Устанавливаем team/group/div СЕЙЧАС, синхронно, ДО вызова скрипта баннера.
        -- Без этого agent_get_group = 141 → player_is_active(141) = false → фракционный баннер.
        if game.agent_set_team      then pcall(game.agent_set_team,      aid, pb.team)   end
        if game.agent_set_group     then pcall(game.agent_set_group,     aid, player_no) end
        if pb.div >= 0 and game.agent_set_division then
            pcall(game.agent_set_division, aid, pb.div)
        end

        local troop_id = game.agent_get_troop_id and game.agent_get_troop_id(0, aid) or 0
        local tableau  = game.const.tableau_game_troop_label_banner or 0
        local banner_script = game.script and game.script.troop_agent_set_banner
        if banner_script then
            local ok, err = pcall(game.call_script, banner_script, tableau, aid, troop_id)
        else
        end
    end)
    -- Вызывается движком сразу после спавна агента, cur_agent актуален.
    -- Здесь agent_set_group гарантированно персистит ДО того как движок рисует баннер.
    if game.script and game.script.multiplayer_server_on_agent_spawn_common then
        game.hookScript(game.script.multiplayer_server_on_agent_spawn_common, function(...)
            local id = game.reg[0]   -- cur_agent в WSE2 лежит в reg[0] для этого скрипта
            -- Пробуем оба варианта получения cur_agent
            if not id or id < 0 then
                if game.op and game.op.get_reg then
                    id = game.op.get_reg(0)
                end
            end
            local pb = id and pending_banner[id]
            if pb then
                pending_banner[id] = nil
                local ok1 = game.agent_set_team and pcall(game.agent_set_team, id, pb.team)
                local ok2 = pb.div >= 0 and game.agent_set_division and pcall(game.agent_set_division, id, pb.div)
                local ok3 = game.agent_set_group and pcall(game.agent_set_group, id, pb.group)
            end
        end)
        print("[ESCORT] Hook: multiplayer_server_on_agent_spawn_common — OK")
    else
        print("[ESCORT] WARN: multiplayer_server_on_agent_spawn_common not found — banner via hook disabled")
    end
end

-- ================================================================
--  Публичный обработчик команд (вызывается из main.lua)
--  Возвращает true если команда была обработана.
-- ================================================================
function escort_handle_cmd(player_no, parts)
    local cmd = parts[1] and string.lower(parts[1]) or ""

    if cmd == "botlist" then
        -- Список всех офицеров с ботами на сервере
        local srv_total = total_server_bots()
        send_msg(player_no, string.format("[ESCORT] Офицеры на сервере (всего ботов: %d/%s):",
            srv_total, MAX_BOTS_SERVER > 0 and tostring(MAX_BOTS_SERVER) or "∞"))
        local found = false
        for pno, d in pairs(escort_state) do
            if #d.bots > 0 and game.player_is_active(pno) then
                found = true
                local pname = ""
                if game.player_get_name then
                    pcall(function() pname = game.player_get_name(pno) or "" end)
                end
                local mode_str = d.mode or "follow"
                if d.ignore_enemy then mode_str = mode_str .. "+ignore" end
                send_msg(player_no, string.format("  [%d] %s — %d бот(ов), режим: %s",
                    pno, pname, #d.bots, mode_str))
            end
        end
        if not found then
            send_msg(player_no, "  (нет активных офицеров)")
        end
        return true
    end

    if cmd == "dismiss" then
        local d = player_data(player_no)
        if #d.bots == 0 then
            send_msg(player_no, "[ESCORT] У вас нет ботов.")
            return true
        end
        local count = #d.bots
        remove_beacon(player_no)
        d.ignore_enemy = false
        dismiss_all(player_no)
        d.spawn_params = nil
        d.locked_agent_id = -1
        send_msg(player_no, string.format("[ESCORT] Распущено %d бот(ов).", count))
        return true
    end

    if cmd == "spawn" then
        cmd_spawn(player_no, parts)
        return true
    end
    if cmd == "spawnenemy" then
        cmd_spawn_enemy(player_no, parts)
        return true
    end
    if cmd == "bot" then
        local sub = parts[2] and string.lower(parts[2]) or ""
        if sub == "follow" then
            set_mode(player_no, BOT_MODE_FOLLOW)
            send_msg(player_no, "[ESCORT] Bot mode: FOLLOW")
            return true
        end
        if sub == "hold" then
            set_mode(player_no, BOT_MODE_HOLD)
            local d = player_data(player_no)
            for _, id in ipairs(d.bots) do
                if game.agent_is_active(id) and game.agent_is_alive(id) then
                    game.agent_get_position(53, id)
                    game.agent_set_scripted_destination(id, game.preg[53], 1, 0)
                    if game.agent_force_rethink then
                        game.agent_force_rethink(id)
                    end
                end
            end
            send_msg(player_no, "[ESCORT] Bot mode: HOLD")
            return true
        end
        if sub == "charge" then
            set_mode(player_no, BOT_MODE_CHARGE)
            send_msg(player_no, "[ESCORT] Bot mode: CHARGE")
            return true
        end
        send_msg(player_no, "[ESCORT] Usage: /bot follow | /bot hold | /bot charge")
        return true
    end
    if cmd == "botpanel" then
        show_bot_menu(player_no)
        return true
    end

    if cmd == "fullreset" or cmd == "full_reset" or cmd == "reset" or cmd == "r" then
        full_reset("chat command /" .. cmd, true)
        send_msg(player_no, string.format("[ESCORT] /%s: полный сброс выполнен.", cmd))
        return true
    end

    -- ================================================================
    --  /botreset  — жёсткий сброс: удаляет всех ботов/маяков и
    --  переспавнивает то же количество заново. Лечит зависший AI.
    --  Также обновляет зафиксированного лидера на текущего агента.
    -- ================================================================
    if cmd == "botreset" then
        local d = player_data(player_no)

        local prev_count = #d.bots
        local sp = d.spawn_params
        if not sp or prev_count == 0 then
            send_msg(player_no, "[ESCORT] /botreset: ботов нет, нечего сбрасывать.")
            return true
        end

        -- Сохраняем параметры спавна локально, т.к. full_reset очистит состояние
        local sp_copy = {
            team = sp.team,
            division = sp.division,
            group = sp.group,
            troop = sp.troop,
            count = prev_count,
        }

        -- Выполняем полный сброс (удаляет агентов и очищает escort_state)
        full_reset("chat command /botreset", false)

        -- Восстанавливаем запись для данного игрока и пробуем переспавнить
        local leader_id = get_player_agent(player_no)
        if not leader_id or leader_id < 0
           or not game.agent_is_active(leader_id)
           or not game.agent_is_alive(leader_id) then
            send_msg(player_no, "[ESCORT] /botreset: вы должны быть живы и на поле боя.")
            return true
        end

        -- Обновляем group/division/team по текущему агенту (могли измениться)
        if game.agent_get_group then
            local g = game.agent_get_group(0, leader_id)
            if g and g >= 0 then sp_copy.group = g end
        end
        if game.agent_get_division then
            sp_copy.division = game.agent_get_division(0, leader_id) or -1
        end
        if game.agent_get_team then
            sp_copy.team = game.agent_get_team(0, leader_id) or sp_copy.team
        end

        local d_new = player_data(player_no)
        d_new.locked_agent_id = leader_id
        d_new.mode = d.mode or BOT_MODE_FOLLOW

        -- Переспавниваем
        game.agent_get_position(51, leader_id)
        local base_pos = game.preg[51]
        local to_spawn = math.min(sp_copy.count or prev_count, MAX_BOTS)
        for i = 1, to_spawn do
            local p = game.pos.new(base_pos)
            local angle = math.random() * 360
            local dist  = 40 + math.random() * (SPAWN_RADIUS - 40)
            if game.position_rotate_z and game.position_move_y then
                game.position_rotate_z(p, angle)
                game.position_move_y(p, dist, 0)
            else
                p.o.x = base_pos.o.x + math.random(-SPAWN_RADIUS, SPAWN_RADIUS)
                p.o.y = base_pos.o.y + math.random(-SPAWN_RADIUS, SPAWN_RADIUS)
            end
            local id = spawn_one(p, sp_copy.team, sp_copy.division, sp_copy.group, sp_copy.troop)
            if id then table.insert(d_new.bots, id) end
        end

        sp_copy.count = #d_new.bots
        d_new.spawn_params = sp_copy
        send_msg(player_no, string.format("[ESCORT] /botreset: переспавнено %d бот(ов). AI сброшен!", #d_new.bots))
        return true
    end

    -- ================================================================
    --  /botdebug  — диагностика: показывает team/group/division/troop
    --  для лидера и каждого его бота.
    --  Вывод идёт и в чат игроку, и в серверный лог (print).
    -- ================================================================
    if cmd == "botdebug" then
        local function dbg(msg)
            send_msg(player_no, msg)
        end

        -- --- Лидер ---
        local leader_id = get_player_agent(player_no)
        dbg("=== BOTDEBUG player_no=" .. tostring(player_no) .. " ===")

        if not leader_id or leader_id < 0 then
            dbg("leader agent: NOT FOUND")
        else
            local lt, lg, ld = "?", "?", "?"
            if game.agent_get_team       then lt = tostring(game.agent_get_team(0, leader_id))       end
            if game.agent_get_group      then lg = tostring(game.agent_get_group(0, leader_id))      end
            if game.agent_get_division   then ld = tostring(game.agent_get_division(0, leader_id))   end
            dbg(string.format("LEADER agent=%d  team=%s  group=%s  div=%s", leader_id, lt, lg, ld))

            -- player_get_team_no (разные API)
            local pt = "?"
            if game.op and game.op.player_get_team_no then
                pt = tostring(game.op.player_get_team_no(player_no))
            elseif game.player_get_team_no then
                pt = tostring(game.player_get_team_no(0, player_no))
            end
            dbg("player_get_team_no = " .. pt)

            -- banner
            local banner = "?"
            if game.player_get_banner_id then
                banner = tostring(game.player_get_banner_id(0, player_no))
            elseif game.op and game.op.player_get_banner_id then
                banner = tostring(game.op.player_get_banner_id(player_no))
            end
            dbg("player_get_banner_id = " .. banner)
        end

        -- --- Боты ---
        local d = escort_state[player_no]
        local leader_id_dbg = get_player_agent(player_no)
        local leader_group_dbg = player_no
        if leader_id_dbg and leader_id_dbg >= 0 and game.agent_get_group then
            local g = game.agent_get_group(0, leader_id_dbg)
            if g and g >= 0 then leader_group_dbg = g end
        end
        if not d or #d.bots == 0 then
            dbg("bots: NONE")
        else
            dbg("bots count = " .. #d.bots)
            for i, id in ipairs(d.bots) do
                if not game.agent_is_active(id) then
                    dbg(string.format("  bot[%d] agent=%d  INACTIVE", i, id))
                else
                    local bt, bg, bd, btr = "?", "?", "?", "?"
                    if game.agent_get_team       then bt  = tostring(game.agent_get_team(0, id))       end
                    if game.agent_get_group      then bg  = tostring(game.agent_get_group(0, id))      end
                    if game.agent_get_division   then bd  = tostring(game.agent_get_division(0, id))   end
                    if game.agent_get_troop_id   then btr = tostring(game.agent_get_troop_id(0, id))   end
                    local alive = game.agent_is_alive(id) and "alive" or "DEAD"
                    dbg(string.format("  bot[%d] agent=%d  %s  team=%s  group=%s  div=%s  troop=%s",
                        i, id, alive, bt, bg, bd, btr))

                    -- Если group != leader_group — боты не будут в отряде лидера
                    local bg_num = tonumber(bg)
                    if bg_num ~= leader_group_dbg then
                        dbg(string.format("  >>> WARNING: group(%s) != leader_group(%d) — UI не покажет бота вашим!", bg, leader_group_dbg))
                    end
                end
            end
        end

        -- --- Проверка скриптов спавна ---
        dbg("--- spawn scripts ---")
        dbg("multiplayer_server_spawn_bot: " .. tostring(game.script.multiplayer_server_spawn_bot))
        dbg("cf_spawn_agent:              " .. tostring(game.script.cf_spawn_agent))
        dbg("cf_create_agent:             " .. tostring(game.script.cf_create_agent))
        dbg("spawn_agent (op):            " .. tostring(game.spawn_agent ~= nil))
        dbg("agent_set_group available:   " .. tostring(game.agent_set_group ~= nil))
        dbg("agent_set_team available:    " .. tostring(game.agent_set_team ~= nil))

        -- --- Проверка баннера ---
        -- agent_troop_get_banner_mesh использует:
        --   1. g_multiplayer_allow_player_banners — должен быть 1
        --   2. player_banner + arms_meshes_begin — не должен совпадать с фракционным баннером
        dbg("--- banner diagnostics ---")
        local allow_banners = game.global and game.global.g_multiplayer_allow_player_banners
        if allow_banners == nil then
            pcall(function()
                game.assign(0, game.const.g_multiplayer_allow_player_banners or -999)
                allow_banners = game.reg[0]
            end)
        end
        dbg("g_multiplayer_allow_player_banners: " .. tostring(allow_banners))
        local arms_begin = game.const.arms_meshes_begin
        dbg("arms_meshes_begin: " .. tostring(arms_begin))
        local banner_id = -1
        if game.player_get_banner_id then
            banner_id = game.player_get_banner_id(0, player_no) or -1
        end
        dbg(string.format("player_banner_id=%d  =>  mesh_index=%s",
            banner_id,
            arms_begin and tostring(arms_begin + banner_id) or "unknown"))
        -- Проверяем agent_get_player_id для ботов (fallback в banner script)
        if d and #d.bots > 0 then
            local bid = d.bots[1]
            if game.agent_is_active(bid) then
                local apid = "?"
                if game.agent_get_player_id then
                    local ok, v = pcall(game.agent_get_player_id, 0, bid)
                    apid = ok and tostring(v) or ("err:"..tostring(v))
                end
                dbg(string.format("bot[1] agent_get_player_id=%s  (want %d)", apid, player_no))
            end
        end
        dbg("=== END BOTDEBUG ===")
        return true
    end

    return false
end

-- ================================================================
--  ОБНОВЛЕНИЕ КОЛОННЫ
--  Подписываемся на timer_0; обновляем позиции раз в FOLLOW_INTERVAL мс.
-- ================================================================
local last_tick     = 0
local last_dbg_tick = 0   -- периодический лог состояния ботов (раз в 5 сек)

event_mgr.subscribe("timer_0", function()
    local now = game.store_mission_timer_a_msec(0)
    if (now - last_tick) < FOLLOW_INTERVAL then return end
    last_tick = now

    local do_dbg_log = (now - last_dbg_tick) >= 5000
    if do_dbg_log then last_dbg_tick = now end

    for player_no, d in pairs(escort_state) do
        if #d.bots == 0 then goto continue end
        if not game.player_is_active(player_no) then goto continue end

        -- Получить агента лидера (WSE2)
        -- Используем locked_agent_id если он жив и активен.
        -- Иначе берём текущего агента (игрок воскрес) и обновляем фиксацию.
        local leader_id = d.locked_agent_id
        local need_relock = false
        if not leader_id or leader_id < 0
           or not game.agent_is_active(leader_id)
           or not game.agent_is_alive(leader_id) then
            -- locked агент недоступен — пробуем текущего
            local cur = get_player_agent(player_no)
            if cur and cur >= 0
               and game.agent_is_active(cur)
               and game.agent_is_alive(cur) then
                if cur ~= leader_id then
                    -- Игрок воскрес — обновляем фиксацию
                    need_relock = true
                    leader_id = cur
                end
            end
        end
        if need_relock then
            d.locked_agent_id = leader_id
            -- Обновляем group/division в spawn_params (они могут смениться после воскрешения)
            if d.spawn_params then
                if game.agent_get_group then
                    local g = game.agent_get_group(0, leader_id)
                    if g and g >= 0 then d.spawn_params.group = g end
                end
                if game.agent_get_division then
                    d.spawn_params.division = game.agent_get_division(0, leader_id) or -1
                end
                if game.agent_get_team then
                    d.spawn_params.team = game.agent_get_team(0, leader_id) or BOT_TEAM
                end
            end
        end

        if do_dbg_log then
            local lg = game.agent_get_group and game.agent_get_group(0, leader_id)
            for i, bid in ipairs(d.bots) do
                local g = game.agent_get_group and game.agent_get_group(0, bid)
                local s = agent_state_str(bid)
                local warn = (g ~= lg) and "  <<< group MISMATCH!" or ""
            end
        end

        if not leader_id or leader_id < 0
           or not game.agent_is_active(leader_id)
           or not game.agent_is_alive(leader_id) then
            goto continue
        end

        local leader_team = BOT_TEAM
        if game.agent_get_team then
            leader_team = game.agent_get_team(0, leader_id) or BOT_TEAM
        elseif game.op and game.op.player_get_team_no then
            leader_team = game.op.player_get_team_no(player_no) or BOT_TEAM
        elseif game.player_get_team_no then
            leader_team = game.player_get_team_no(0, player_no) or BOT_TEAM
        end
        local leader_division = -1
        if game.agent_get_division then
            leader_division = game.agent_get_division(0, leader_id) or -1
        end
        -- Читаем реальную group агента лидера — именно её нужно ставить ботам.
        local leader_group = player_no  -- fallback
        if game.agent_get_group then
            local g = game.agent_get_group(0, leader_id)
            if g and g >= 0 then leader_group = g end
        end

        -- Позиция лидера
        game.agent_get_position(51, leader_id)
        local lpos = game.preg[51]

        -- Убираем мёртвых / неактивных ботов
        local alive = {}
        for _, id in ipairs(d.bots) do
            if game.agent_is_active(id) and game.agent_is_alive(id) then
                table.insert(alive, id)
            end
        end
        d.bots = alive
        for _, id in ipairs(d.bots) do
            -- НЕ вызываем agent_set_team в тике — он сбрасывает group.
            if leader_division >= 0 and game.agent_set_division then pcall(game.agent_set_division, id, leader_division) end
            if game.agent_set_group then
                local before_g = game.agent_get_group and game.agent_get_group(0, id)
                pcall(game.agent_set_group, id, leader_group)
                local after_g  = game.agent_get_group and game.agent_get_group(0, id)
                if do_dbg_log then
                    local warn = (after_g ~= leader_group) and "  <<< STILL WRONG!" or ""
                end
            end
        end

        for id, hold_pos in pairs(enemy_test_bots) do
            if game.agent_is_active(id) and game.agent_is_alive(id) then
                if game.agent_set_speed_limit then
                    pcall(game.agent_set_speed_limit, id, 0)
                end
                if game.agent_ai_set_always_attack_in_melee then
                    pcall(game.agent_ai_set_always_attack_in_melee, id, 0)
                end
                if game.agent_ai_set_aggressiveness then
                    pcall(game.agent_ai_set_aggressiveness, id, 0)
                end
                if game.agent_set_scripted_destination_no_attack then
                    pcall(game.agent_set_scripted_destination_no_attack, id, hold_pos, 1)
                else
                    pcall(game.agent_set_scripted_destination, id, hold_pos, 1, 0)
                end
            else
                enemy_test_bots[id] = nil
            end
        end

        -- ----------------------------------------------------------------
        --  IGNORE_ENEMY: независимый флаг поверх текущего построения.
        --  Маяк телепортируется по взгляду командира каждый тик.
        --  Агрессивность подавляется, но d.mode продолжает работать ниже.
        -- ----------------------------------------------------------------
        if d.ignore_enemy then
            local beacon_pos = look_target_pos(lpos, BEACON_DIST)
            local beacon_id  = beacon_bots[player_no]

            -- Подземная позиция маяка — X/Y из beacon_pos, Z глубоко под землёй
            local underground_pos = game.pos.new(beacon_pos)
            if underground_pos and underground_pos.o then
                underground_pos.o.z = -10000
            end

            if beacon_id and game.agent_is_active(beacon_id) then
                -- Телепортируем маяк под землю на новую X/Y позицию
                if game.agent_set_position then
                    pcall(game.agent_set_position, beacon_id, underground_pos or beacon_pos)
                end
                if game.agent_set_scripted_destination_no_attack then
                    pcall(game.agent_set_scripted_destination_no_attack, beacon_id, underground_pos or beacon_pos, 1)
                end
                if game.agent_set_speed_limit then
                    pcall(game.agent_set_speed_limit, beacon_id, 0)
                end

                -- БЕССМЕРТИЕ: восстанавливаем HP каждый тик до максимума.
                -- no_death_knock_down_only сбрасывается движком при нокдауне,
                -- поэтому переприменяем его тоже каждый тик.
                if game.agent_set_hit_points then
                    pcall(game.agent_set_hit_points, beacon_id, 32767, 1)
                end
                if game.agent_set_no_death_knock_down_only then
                    pcall(game.agent_set_no_death_knock_down_only, beacon_id, 1)
                end
                if game.agent_set_damage_modifier then
                    pcall(game.agent_set_damage_modifier, beacon_id, 0)
                end

                -- НЕВИДИМОСТЬ: переприменяем каждый тик (движок может сбросить)
                if game.agent_set_visibility then
                    pcall(game.agent_set_visibility, beacon_id, 0)
                end
            else
                local ig_team = game.agent_get_team and game.agent_get_team(0, leader_id) or BOT_TEAM
                spawn_beacon(player_no, beacon_pos, ig_team)
            end

            -- Подавляем агрессию — движок сам смотрит на ближайшего врага (маяк).
            -- НЕ вызываем force_rethink — он сбрасывает AI-состояние.
            for _, id in ipairs(d.bots) do
                if game.agent_is_active(id) and game.agent_is_alive(id) then
                    if game.agent_ai_set_aggressiveness then
                        pcall(game.agent_ai_set_aggressiveness, id, 0)
                    end
                    if game.agent_ai_set_always_attack_in_melee then
                        pcall(game.agent_ai_set_always_attack_in_melee, id, 0)
                    end
                end
            end
            -- НЕ делаем goto continue — логика построения (d.mode) выполняется ниже как обычно
        end

        local mode = d.mode or BOT_MODE_FOLLOW

        if mode == BOT_MODE_CHARGE then
            for _, id in ipairs(d.bots) do
                if game.agent_clear_scripted_mode then
                    game.agent_clear_scripted_mode(id)
                end
                if game.agent_force_rethink then
                    game.agent_force_rethink(id)
                end
            end
            goto continue
        end
        if mode == BOT_MODE_HOLD then
            goto continue
        end
        if mode == BOT_MODE_CHAIN_LEFT or mode == BOT_MODE_CHAIN_RIGHT then
            local side_sign = (mode == BOT_MODE_CHAIN_LEFT) and -1 or 1
            -- Как в колонне: каждый бот идёт на 1 шаг-ступеньку от предыдущего.
            -- Для первого бота — шаг от лидера. Для остальных — шаг от реальной
            -- позиции предыдущего бота (agent_get_position). Это даёт чёткую цепочку.
            local prev_pos = lpos
            for i, id in ipairs(d.bots) do
                local dest = chain_step(prev_pos, side_sign)
                game.agent_set_scripted_destination(id, dest, 1, 0)
                if game.agent_set_look_target_position
                   and game.agent_is_active(id) and game.agent_is_alive(id) then
                    pcall(game.agent_set_look_target_position, id, look_target_pos(lpos, 2000))
                end
                if game.agent_force_rethink then
                    game.agent_force_rethink(id)
                end
                -- Следующий бот отсчитывается от текущей реальной позиции этого бота.
                -- Читаем в отдельный регистр 58, чтобы не затереть preg[56] из chain_step.
                if game.agent_is_active(id) and game.agent_is_alive(id) then
                    game.agent_get_position(58, id)
                    prev_pos = game.preg[58]
                else
                    prev_pos = dest
                end
            end
            goto continue
        end
        if mode == BOT_MODE_SHOULDER_LEFT or mode == BOT_MODE_SHOULDER_RIGHT then
            local side_sign = (mode == BOT_MODE_SHOULDER_LEFT) and -1 or 1
            local look_pt_sh = look_target_pos(lpos, 2000)
            for i, id in ipairs(d.bots) do
                local dest = shoulder_pos(lpos, i, side_sign)
                game.agent_set_scripted_destination(id, dest, 1, 0)
                if game.agent_set_look_target_position
                   and game.agent_is_active(id) and game.agent_is_alive(id) then
                    pcall(game.agent_set_look_target_position, id, look_pt_sh)
                end
                if game.agent_force_rethink then
                    game.agent_force_rethink(id)
                end
            end
            goto continue
        end

        local first_dest = column_pos(lpos, 1)

        -- Точка взгляда: 2000 юнитов вперёд по направлению командира.
        -- Боты поворачиваются к ней через agent_set_look_target_position.
        local look_pt = look_target_pos(lpos, 2000)

        -- Отправляем каждого бота на его место в колонне
        for i, id in ipairs(d.bots) do
            local dest
            if i == 1 then
                dest = first_dest
            else
                local prev_id = d.bots[i - 1]
                if prev_id and game.agent_is_active(prev_id) and game.agent_is_alive(prev_id) then
                    game.agent_get_position(52, prev_id)
                    dest = game.pos.new(game.preg[52])
                else
                    dest = first_dest
                end
            end
            game.agent_set_scripted_destination(id, dest, 1, 0)
            -- Поворачиваем бота в направление взгляда командира.
            -- agent_set_look_target_position работает даже на alarmed агентах.
            if game.agent_set_look_target_position
               and game.agent_is_active(id) and game.agent_is_alive(id) then
                pcall(game.agent_set_look_target_position, id, look_pt)
            end
            if game.agent_force_rethink then
                game.agent_force_rethink(id)
            end
        end

        ::continue::
    end
end)

-- ================================================================
--  СОБЫТИЯ
-- ================================================================

-- Игрок вышел → убрать его ботов
event_mgr.subscribe("ti_on_player_exit", function()
    local player_no = game.op.store_trigger_param_1 and game.op.store_trigger_param_1()
                      or game.reg[1]
    remove_beacon(player_no)
    dismiss_all(player_no)
    escort_state[player_no] = nil
end)

-- ================================================================
--  Полный сброс: удаляет всех ботов, маяки, флаги ignore_enemy.
--  Вызывается при смене карты и при конце раунда.
-- ================================================================
function full_reset(reason, engine_clears)
    reason = reason or "unknown"
    local bot_count  = 0
    local bcn_count  = 0
    local officers   = {}
    for pno, d in pairs(escort_state) do
        bot_count = bot_count + #d.bots
        table.insert(officers, tostring(pno))
    end
    for _ in pairs(beacon_bots) do bcn_count = bcn_count + 1 end

    print(string.format(
        "[ESCORT] === FULL RESET [%s] === officers=%s  bots=%d  beacons=%d",
        reason, #officers > 0 and table.concat(officers, ",") or "none", bot_count, bcn_count))

    -- Убираем агентов только если движок не делает это сам.
    -- При ti_before_mission_start и multiplayer_clear_scene (конец раунда)
    -- движок сам удаляет всех агентов — вызов remove_agent в этот момент
    -- приводит к SCRIPT ERROR: Invalid Agent ID в NW Trigger [64].
    if not engine_clears then
        for player_no in pairs(escort_state) do
            remove_beacon(player_no)
            dismiss_all(player_no)
        end
        for player_no, bid in pairs(beacon_bots) do
            local bid_active = false
            pcall(function() bid_active = game.agent_is_active(bid) end)
            if bid_active then pcall(function() game.remove_agent(bid) end) end
        end
        for id in pairs(enemy_test_bots) do
            local id_active = false
            pcall(function() id_active = game.agent_is_active(id) end)
            if id_active then pcall(function() game.remove_agent(id) end) end
        end
    end

    -- Сброс всех переменных состояния
    enemy_test_bots  = {}
    pending_banner = {}
    last_tick        = 0

    -- Если движок уже очистил сцену (engine_clears == true), то агентов
    -- удалил движок сам и мы НЕ должны полностью выбрасывать `spawn_params` —
    -- это ломает последующий `/botreset`. В таком режиме сохраняем
    -- `escort_state[player].spawn_params`, но очищаем списки агентов и маяки.
    if engine_clears then
        for pno, d in pairs(escort_state) do
            if d then
                d.bots = {}
                d.locked_agent_id = -1
                d.ignore_enemy = false
                -- keep d.spawn_params so /botreset can respawn later
            end
        end
        beacon_bots = {}
    else
        beacon_bots      = {}
        escort_state     = {}
    end

    -- Устанавливаем last_round_ended = 1 чтобы детектор не сработал повторно
    -- если g_round_ended ещё равен 1 в момент следующего тика.
    last_round_ended = 1

    print("[ESCORT] === RESET COMPLETE === escort_state={} beacon_bots={} enemy_test_bots={}")
end

-- ----------------------------------------------------------------
--  Смена карты (start_multiplayer_mission)
--  ti_before_mission_start срабатывает до очистки сцены движком.
-- ----------------------------------------------------------------
event_mgr.subscribe("ti_before_mission_start", function()
    full_reset("ti_before_mission_start / map_change", true)
end)
-- ----------------------------------------------------------------
--  Конец раунда — перехват multiplayer_event_draw_this_round.
--
--  game.script недоступен на этом сервере (WSE2 не открывает нативные
--  скрипты NW через game.script), поэтому hookScript невозможен.
--
--  Вместо этого слушаем сетевое событие multiplayer_event_draw_this_round,
--  которое сервер сам себе шлёт во всех трёх точках победы из
--  module_mission_templates.py (siege fix 4/1, 4/2, 4/7).
--  Событие доходит до нашего хука game_receive_network_message в main.lua,
--  где оно теперь маршрутизируется сюда ДО фильтра EV_SEND_PLAYER_ACTION.
--
--  Логика та же:
--    1. Сбрасываем locked_agent_id немедленно.
--    2. Откладываем full_reset до timer_1 — после multiplayer_clear_scene
--       (иначе remove_agent → SCRIPT ERROR: Invalid Agent ID).
-- ----------------------------------------------------------------
local _escort_round_ended_pending = false

-- Публичная функция — вызывается из main.lua при приёме события.
function escort_on_round_end(winner_team)
    local team_str
    if     winner_team == 0 then team_str = "Team 1 wins"
    elseif winner_team == 1 then team_str = "Team 2 wins"
    else                         team_str = "Draw (time up)"
    end
    print(string.format(
        "[ESCORT] *** РАУНД ЗАВЕРШЁН [%s] — ожидаем очистки сцены для сброса ***",
        team_str))

    -- Сбрасываем locked_agent_id немедленно: агенты ещё живы,
    -- но после переспавна игрок получит чистое состояние.
    for _, d in pairs(escort_state) do
        d.locked_agent_id = -1
    end

    -- Полный сброс отложен до timer_1 (после multiplayer_clear_scene).
    _escort_round_ended_pending = true
end

-- timer_1: ждём пока движок выполнит multiplayer_clear_scene,
-- после чего вызываем full_reset (агенты уже удалены движком — безопасно).
event_mgr.subscribe("timer_1", function()
    if not _escort_round_ended_pending then return end

    -- Проверяем что сцена уже очищена: ни один бот не должен быть активен.
    -- Если хоть один ещё жив — ждём следующего тика.
    for _, d in pairs(escort_state) do
        for _, id in ipairs(d.bots) do
            local still_active = false
            pcall(function() still_active = game.agent_is_active(id) end)
            if still_active then
                return  -- сцена ещё не очищена, подождём
            end
        end
    end

    -- Сцена очищена — выполняем полный сброс.
    _escort_round_ended_pending = false
    print("[ESCORT] *** НОВЫЙ РАУНД — сцена очищена, выполняется сброс состояния ***")
    full_reset("new_round / after_multiplayer_clear_scene", true)
end)

print("[ESCORT] Модуль загружен. Команды: /spawn <N>  /dismiss  /botreset  /fullreset /full_reset /botlist  (макс. " .. MAX_BOTS .. " ботов/офицер, " .. (MAX_BOTS_SERVER > 0 and tostring(MAX_BOTS_SERVER) or "∞") .. " на сервер)")