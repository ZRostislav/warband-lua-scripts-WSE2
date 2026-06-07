print("[outfit] Loading...")

-- ================================================================
--  outfit.lua — Управление одеждой игроков
--
--  Логика:
--    - Команда 2 (охотники) → фиксированный скин HUNTER_OUTFIT
--    - Команда 1 (босс)     → скином управляет boss_all.lua, outfit не трогает
--    - Спектаторы           → пропускаются
--
--  Публичные методы:
--    outfit.apply_to_agent(agent_id)  — одеть агента по его команде
--    outfit.refresh_all()             — переодеть всех живых игроков
-- ================================================================

outfit = {}

-- ================================================================
--  Скин охотников (Команда 2 = TEAM_PLAYERS)
--  Слот 4 = голова, 5 = тело, 6 = ноги, 7 = перчатки
-- ================================================================
local HUNTER_OUTFIT = {
    [4] = 600,   -- голова
    [5] = 300,   -- тело
    [6] = 780,   -- ноги
    [7] = 865,   -- перчатки
}

local SLOTS      = { 4, 5, 6, 7 }
local TEAM_BOSS    = 0
local TEAM_PLAYERS = 1

-- ================================================================
--  Внутренние утилиты
-- ================================================================

local busy = {}   -- защита от рекурсии

local function strip(agent_id)
    for _, slot in ipairs(SLOTS) do
        local item = game.op.agent_get_item_slot(agent_id, slot)
        if item and item >= 0 then
            game.agent_unequip_item(agent_id, item)
        end
    end
end

local function dress(agent_id, outfit_set)
    for slot, item in pairs(outfit_set) do
        if item then
            game.agent_equip_item(agent_id, item)
        end
    end
end

local function sync_slots(agent_id)
    local ev = game.const.multiplayer_event_return_agent_set_item
    for _, slot in ipairs(SLOTS) do
        local item = game.op.agent_get_item_slot(agent_id, slot)
        if item and item >= 0 then
            for p in game.playersIt(true) do
                game.execOperation("multiplayer_send_3_int_to_player",
                    p, ev, agent_id, item, slot)
            end
        end
    end
end

local function agent_ok(agent_id)
    if not game.agent_is_active(agent_id)  then return false end
    if not game.agent_is_human(agent_id)   then return false end
    if game.agent_is_non_player(agent_id)  then return false end
    return true
end

-- ================================================================
--  Основная функция одевания
-- ================================================================
local function apply(agent_id)
    if not agent_ok(agent_id) then return false end

    local player_no = game.op.agent_get_player_id(agent_id)
    if not game.player_is_active(player_no) then return false end

    local team = game.op.player_get_team_no(player_no)

    -- Спектаторов не трогаем
    if team == game.const.multi_team_spectator then return false end

    -- Босса не трогаем — его одежду ставит boss_all.lua
    if team == TEAM_BOSS then return false end

    -- Охотников с классом не трогаем — classes.lua одевает их сам
    if classes and classes.get and classes.get(player_no) then return false end

    -- Защита от рекурсии
    if busy[agent_id] then return false end
    busy[agent_id] = true

    -- Охотники (команда 2) — фиксированный скин
    strip(agent_id)
    dress(agent_id, HUNTER_OUTFIT)
    sync_slots(agent_id)

    print(string.format("[outfit] agent=%d team=%d -> hunter skin applied", agent_id, team))

    busy[agent_id] = nil
    return true
end

-- ================================================================
--  Публичные методы
-- ================================================================

function outfit.apply_to_agent(agent_id)
    return apply(agent_id)
end

function outfit.refresh_all()
    for p in game.playersIt(true) do
        if game.player_is_active(p) then
            local agent_id = game.op.player_get_agent_id(p)
            if agent_id and agent_id >= 0 and game.agent_is_active(agent_id) then
                apply(agent_id)
            end
        end
    end
end

-- ================================================================
--  Автоматически при спавне агента
-- ================================================================
event_mgr.subscribe("ti_on_agent_spawn", function()
    local agent_id = game.op.store_trigger_param_1()

    -- Пропускаем NPC-ботов (сундуки и т.п.)
    if chest_bot_pending then return end
    if chest_bot_ids and chest_bot_ids[agent_id] then return end

    -- Если активен boss_battle — он сам управляет скинами при спавне
    if bb_is_active and bb_is_active() then return end

    -- apply() сам проверит: класс? босс? спектатор? — и пропустит если нужно
    apply(agent_id)
end)

print("[outfit] Ready!")
return outfit