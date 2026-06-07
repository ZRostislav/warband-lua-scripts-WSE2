-- ================================================================
--  GUN GAME
--
--  Механика:
--    - Каждый игрок проходит цепочку оружий (WEAPON_CHAIN).
--    - За убийство игрок получает следующее оружие + полные патроны.
--    - Последний уровень -- нож. Кто первым убивает ножом -- победа.
--    - При смерти уровень НЕ сбрасывается.
--
--  Команды (только для админов):
--    /gg start  -- хилит всех, сбрасывает уровни, запускает раунд
--    /gg stop   -- остановить раунд
--    /gg reset  -- сбросить уровни всех без остановки/старта
--    /gg level <player_no> <lvl>  -- вручную поставить уровень
--    /gg status -- текущее состояние
-- ================================================================

-- ================================================================
--  ЦЕПОЧКА ОРУЖИЙ
--  Формат: { weapon_id, ammo_item_id_или_nil, "Название" }
--  Последний элемент ДОЛЖЕН быть ножом / клинком.
-- ================================================================
local WEAPON_CHAIN = {
    -- === Мушкеты / штуцеры / карабины ===
    { 28,  117, "Baker Rifle"              },   --  1
    { 26,  117, "Russian Rifle 1805"       },   --  2
    { 46,  117, "Austrian Musket"          },   --  3
    { 23,  117, "British Carbine"          },   --  4
    -- === Блундербассы ===
    { 31, 117,  "Heavy Blunderbuss"        },   --  5
    { 30, 117,  "Blunderbuss"              },   --  6
    -- === Топоры ===
    {228,  nil, "Sapper Axe"              },   --  7
    { 75,  nil, "Peasant Axe"             },   --  8
    -- === Сабли ===
    { 86,  nil, "British Light Cav Sabre" },   --  9
    { 67,  nil, "Russian Sabre 1809"      },   -- 10
    { 62,  nil, "Line Cav Sabre"          },   -- 11
    -- === ФИНАЛ ===
    { 82,  nil, "Peasant Knife (ФИНАЛ)"   },   -- 12
}

local TOTAL_LEVELS = #WEAPON_CHAIN

-- Слоты player_slot (не пересекаются с другими файлами)
local SLOT_GG_LEVEL  = 90
local SLOT_GG_ACTIVE = 91

-- ================================================================
--  Состояние
-- ================================================================
local gg_running = false

-- ================================================================
--  Утилиты
-- ================================================================
local function send_msg(player_no, msg)
    game.sreg[15] = msg
    game.multiplayer_send_string_to_player(
        player_no,
        game.const.multiplayer_event_show_server_message,
        15
    )
end

local function broadcast(msg)
    game.sreg[4] = msg
    for p in game.playersIt(true) do
        game.multiplayer_send_string_to_player(
            p, game.const.multiplayer_event_return_admin_chat, 4
        )
    end
end

local function get_player_name(player_no)
    game.str_store_player_username(14, player_no)
    return game.sreg[14]
end

-- ================================================================
--  clear_ground_items
-- ================================================================
local MAX_ITEM_ID = 250

local function clear_ground_items()
    game.init_position(57)
    game.position_set_x(57, 99999 * 100)
    game.position_set_y(57, 99999 * 100)
    game.position_set_z(57, 0)

    local total = 0
    for item_id = 0, MAX_ITEM_ID do
        local count = game.op.scene_spawned_item_get_num_instances(item_id)
        if count and count > 0 then
            for i = count - 1, 0, -1 do
                local inst = game.op.scene_spawned_item_get_instance(item_id, i)
                if inst and inst >= 0 then
                    game.prop_instance_enable_physics(inst, 0)
                    game.prop_instance_set_position(inst, 57)
                    total = total + 1
                end
            end
        end
    end
    print(string.format("[GG] clear_ground_items: removed %d items", total))
    return total
end

-- ================================================================
--  Выдать оружие уровня + полные патроны
-- ================================================================
local function strip_weapons(agent_id)
    for slot = 0, 3 do
        local item = game.op.agent_get_item_slot(agent_id, slot)
        if item and item >= 0 then
            game.agent_unequip_item(agent_id, item)
        end
    end
end

local function give_level_weapon(agent_id, level)
    if not game.agent_is_active(agent_id) then return end
    if not game.agent_is_alive(agent_id)  then return end

    local entry = WEAPON_CHAIN[level]
    if not entry then return end

    strip_weapons(agent_id)
    game.agent_equip_item(agent_id, entry[1])
    if entry[2] then
        game.agent_equip_item(agent_id, entry[2])
    end
    game.agent_refill_ammo(agent_id)

    local ev = game.const.multiplayer_event_return_agent_set_item
    for p in game.playersIt(true) do
        for slot = 0, 3 do
            local item = game.op.agent_get_item_slot(agent_id, slot)
            if item and item >= 0 then
                game.execOperation("multiplayer_send_3_int_to_player",
                    p, ev, agent_id, item, slot)
            end
        end
    end

    print(string.format("[GG] agent=%d level=%d weapon=%d (%s)",
        agent_id, level, entry[1], entry[3]))
end

-- ================================================================
--  Сбросить уровни всех на 1
-- ================================================================
local function gg_reset_all()
    for p in game.playersIt(true) do
        if game.player_is_active(p) then
            game.player_set_slot(p, SLOT_GG_LEVEL,  1)
            game.player_set_slot(p, SLOT_GG_ACTIVE, 1)
        end
    end
end

-- ================================================================
--  Старт раунда (без reset_map)
-- ================================================================
local function cmd_gg_start(player_no)
    clear_ground_items()
    gg_reset_all()
    gg_running = true

    for p in game.playersIt(true) do
        if game.player_is_active(p) then
            local ag = game.op.player_get_agent_id(p)
            if ag and ag >= 0 and game.agent_is_active(ag) and game.agent_is_alive(ag) then
                game.agent_set_hit_points(ag, 100, 1)
                give_level_weapon(ag, 1)
            end
        end
    end

    broadcast("[GUN GAME] Раунд начался! Убивай — получай новое оружие. Финал: нож!")
end

local function cmd_gg_stop()
    gg_running = false
    broadcast("[GUN GAME] Раунд остановлен.")
end

local function cmd_gg_reset()
    gg_reset_all()
    broadcast("[GUN GAME] Уровни сброшены.")
end

-- ================================================================
--  Победа — авто-рестарт через 10 сек без reset_map
-- ================================================================
local function gg_victory(winner_player)
    local name = get_player_name(winner_player)
    broadcast(string.format("[GUN GAME] *** ПОБЕДИТЕЛЬ: %s ***", name))
    broadcast(string.format("[GUN GAME] %s прошёл все %d уровней и убил ножом! Новый раунд через 10 сек.", name, TOTAL_LEVELS))
    gg_running = false

    timeoutAdd(10000, function()
        broadcast("[GUN GAME] Новый раунд!")
        cmd_gg_start(nil)
    end)
end

-- ================================================================
--  Обработчик команды /gg (вызывается из main.lua)
-- ================================================================
function gg_handle_cmd(player_no, parts)
    if not game.player_is_admin(player_no) then
        send_msg(player_no, "[GG] Недостаточно прав.")
        return true
    end

    local sub = parts[2] and string.lower(parts[2]) or ""

    if sub == "start" then
        cmd_gg_start(player_no)
        return true
    end

    if sub == "stop" then
        cmd_gg_stop()
        return true
    end

    if sub == "reset" then
        cmd_gg_reset()
        return true
    end

    if sub == "level" then
        local target = tonumber(parts[3])
        local lvl    = tonumber(parts[4])
        if not target or not lvl then
            send_msg(player_no, "Использование: /gg level <player_no> <1-" .. TOTAL_LEVELS .. ">")
            return true
        end
        lvl = math.max(1, math.min(TOTAL_LEVELS, math.floor(lvl)))
        if not game.player_is_active(target) then
            send_msg(player_no, "[GG] Игрок не найден.")
            return true
        end
        game.player_set_slot(target, SLOT_GG_LEVEL, lvl)
        local ag = game.op.player_get_agent_id(target)
        if ag and ag >= 0 and game.agent_is_active(ag) and game.agent_is_alive(ag) then
            give_level_weapon(ag, lvl)
        end
        local tname = get_player_name(target)
        send_msg(player_no, string.format("[GG] %s -> уровень %d (%s)", tname, lvl, WEAPON_CHAIN[lvl][3]))
        send_msg(target,    string.format("[GG] Твой уровень изменён на %d. Оружие: %s", lvl, WEAPON_CHAIN[lvl][3]))
        return true
    end

    if sub == "status" then
        send_msg(player_no, string.format("[GG] Статус: %s | Уровней: %d",
            gg_running and "ЗАПУЩЕН" or "остановлен",
            TOTAL_LEVELS))
        return true
    end

    send_msg(player_no, "Команды: /gg start | stop | reset | level <no> <lvl> | status")
    return true
end

-- ================================================================
--  ti_on_agent_spawn — выдать оружие при респавне
-- ================================================================
event_mgr.subscribe("ti_on_agent_spawn", function()
    local agent_id = game.op.store_trigger_param_1()
    if not game.agent_is_human(agent_id)    then return end
    if game.agent_is_non_player(agent_id)   then return end

    local player_no = game.op.agent_get_player_id(agent_id)
    if not player_no or player_no < 0       then return end
    if not game.player_is_active(player_no) then return end
    if not gg_running                        then return end

    local level = game.op.player_get_slot(player_no, SLOT_GG_LEVEL)
    if not level or level < 1 then
        level = 1
        game.player_set_slot(player_no, SLOT_GG_LEVEL,  1)
        game.player_set_slot(player_no, SLOT_GG_ACTIVE, 1)
    end

    give_level_weapon(agent_id, level)

    send_msg(player_no, string.format(
        "[GUN GAME] Уровень %d/%d | %s | Убей врага -> следующий уровень!",
        level, TOTAL_LEVELS, WEAPON_CHAIN[level][3]))
end)

-- ================================================================
--  ti_on_agent_killed_or_wounded
-- ================================================================
event_mgr.subscribe("ti_on_agent_killed_or_wounded", function()
    local victim_id  = game.op.store_trigger_param_1()
    local killer_id  = game.op.store_trigger_param_2()
    local is_wounded = game.op.store_trigger_param_3()

    if is_wounded ~= 0 then return end

    timeoutAdd(500, function()
        clear_ground_items()
    end)

    if not gg_running then return end
    if not killer_id or killer_id < 0      then return end
    if not game.agent_is_active(killer_id) then return end
    if not game.agent_is_human(killer_id)  then return end
    if game.agent_is_non_player(killer_id) then return end
    if killer_id == victim_id              then return end

    local killer_player = game.op.agent_get_player_id(killer_id)
    if not killer_player or killer_player < 0   then return end
    if not game.player_is_active(killer_player) then return end

    local level = game.op.player_get_slot(killer_player, SLOT_GG_LEVEL)
    if not level or level < 1 then level = 1 end

    if level >= TOTAL_LEVELS then
        gg_victory(killer_player)
        return
    end

    local new_level = level + 1
    game.player_set_slot(killer_player, SLOT_GG_LEVEL, new_level)
    give_level_weapon(killer_id, new_level)

    local entry       = WEAPON_CHAIN[new_level]
    local killer_name = get_player_name(killer_player)

    send_msg(killer_player, string.format(
        "[GUN GAME] Уровень %d/%d! Новое оружие: %s%s",
        new_level, TOTAL_LEVELS, entry[3],
        new_level == TOTAL_LEVELS and " <- ФИНАЛ! Убей ножом!" or ""))

    broadcast(string.format("[GUN GAME] %s -> уровень %d/%d",
        killer_name, new_level, TOTAL_LEVELS))

    print(string.format("[GG] player=%d level=%d->%d weapon=%d",
        killer_player, level, new_level, entry[1]))
end)

-- ================================================================
--  Периодический уборщик — каждые 10 сек во время раунда
-- ================================================================
event_mgr.subscribe("timer_10", function()
    if not gg_running then return end
    local removed = clear_ground_items()
    if removed > 0 then
        print(string.format("[GG] periodic cleanup: %d items removed", removed))
    end
end)

-- ================================================================
--  ti_server_player_joined — новый игрок во время раунда
-- ================================================================
event_mgr.subscribe("ti_server_player_joined", function()
    if not gg_running then return end
    local player_no = game.op.store_trigger_param_1()
    if not game.player_is_active(player_no) then return end

    local level = game.op.player_get_slot(player_no, SLOT_GG_LEVEL)
    if not level or level < 1 then
        game.player_set_slot(player_no, SLOT_GG_LEVEL,  1)
        game.player_set_slot(player_no, SLOT_GG_ACTIVE, 1)
        level = 1
    end

    send_msg(player_no, string.format(
        "[GUN GAME] Раунд идёт! Твой уровень: %d/%d. Убивай — получай новое оружие!",
        level, TOTAL_LEVELS))
end)

print("[GG] Gun Game loaded. /gg start to begin.")