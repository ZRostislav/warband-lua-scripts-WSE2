print("[outfit] Loading...")

local outfit = {}

-- ================================================================
--  ДИАПАЗОНЫ ID по слотам (из iditems.lua)
--  Слот 4 = голова  : 555–765
--  Слот 5 = тело    : 234–554
--  Слот 6 = ноги    : 766–862
--  Слот 7 = перчатки: 863–871
-- ================================================================
local SLOT_RANGES = {
    [4] = { min = 555, max = 765 },
    [5] = { min = 234, max = 554 },
    [6] = { min = 766, max = 862 },
    [7] = { min = 863, max = 871 },
}

local SLOTS = { 4, 5, 6, 7 }

-- ================================================================
--  Защита от рекурсии
-- ================================================================
local busy = {}

-- ================================================================
--  Внутренние функции
-- ================================================================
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

local event_id = game.const.multiplayer_event_return_agent_set_item

local function sync_slots(agent_id)
    for _, slot in ipairs(SLOTS) do
        local item = game.op.agent_get_item_slot(agent_id, slot)
        if item and item >= 0 then
            for p in game.playersIt(true) do
                game.execOperation("multiplayer_send_3_int_to_player", p, event_id, agent_id, item, slot)
            end
        end
    end
end

-- ================================================================
--  Сгенерировать случайный набор: каждый слот — рандомный ID
--  из своего диапазона
-- ================================================================
local function random_outfit()
    local set = {}
    for slot, range in pairs(SLOT_RANGES) do
        set[slot] = math.random(range.min, range.max)
    end
    return set
end

-- ================================================================
--  Применить случайный набор агенту
-- ================================================================
local function apply(agent_id)
    if not game.agent_is_active(agent_id)  then return false end
    if not game.agent_is_human(agent_id)   then return false end
    if game.agent_is_non_player(agent_id)  then return false end

    local player_no = game.op.agent_get_player_id(agent_id)
    if game.player_is_active(player_no) then
        if game.op.player_get_team_no(player_no) == game.const.multi_team_spectator then
            return false, "spectator"
        end
    end

    if busy[agent_id] then return false end
    busy[agent_id] = true

    local chosen = random_outfit()
    strip(agent_id)
    dress(agent_id, chosen)
    sync_slots(agent_id)

    print(string.format("[outfit] agent=%d head=%d body=%d legs=%d gloves=%d",
        agent_id, chosen[4], chosen[5], chosen[6], chosen[7]))

    busy[agent_id] = nil
    return true
end

-- ================================================================
--  Публичный метод для /skin
-- ================================================================
function outfit.apply_to_player(player_no)
    if not game.player_is_active(player_no) then
        return false, "inactive"
    end

    if game.op.player_get_team_no(player_no) == game.const.multi_team_spectator then
        return false, "spectator"
    end

    local agent_id = game.op.player_get_agent_id(player_no)
    if not agent_id or not game.agent_is_active(agent_id) then
        return false, "no_agent"
    end

    return apply(agent_id)
end

-- ================================================================
--  Автоматически при спавне
-- ================================================================
event_mgr.subscribe("ti_on_agent_spawn", function()
    local agent_id = game.op.store_trigger_param_1()
    -- Пропускаем NPC-ботов (chest_bot и подобные)
    if chest_bot_pending then return end
    if chest_bot_ids and chest_bot_ids[agent_id] then return end
    apply(agent_id)
end)

print("[outfit] Ready!")
return outfit