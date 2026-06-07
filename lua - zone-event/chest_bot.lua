print("[chest_bot] Loading...")

-- ================================================================
--  CHEST BOT — бот-ловушка (Napoleonic Wars)
--
--  При открытии сундука с шансом CHEST_BOT_CHANCE вместо сундука
--  появляется враждебный NPC-солдат в форме NW.
--
--  Изменения v3:
--    • AI fix: agent_ai_set_simple_behavior + agent_add_relation_with_agent
--    • Стрип fix: глобальный флаг chest_bot_ids защищает ботов
--    • Сундук не убирается: функция возвращает true при спавне
--    • Одежда Napoleonic Wars через agent_equip_item
--
-- ================================================================

local FIXED = 100

-- ── Настройки ────────────────────────────────────────────────────
local CHEST_BOT_CHANCE   = 0       -- % шанс (0–100)

-- troop_id для NW. Стандартные ID Napoleonic Wars:
--   Найди нужный trp_mm_* в своём module_troops.py
--   Безопасный вариант для теста — id=6 (trp_farmer)
local CHEST_BOT_TROOP_ID = 6
-- Имя бота = имя трупа. agent_set_name не существует в этом движке.
-- Чтобы дать боту имя — создай отдельный troop в module_troops.py.

-- ── Одежда Napoleonic Wars ────────────────────────────────────────
-- Замени ID на реальные из своего мода (module_items.py / header_items.py)
-- Формат: { body_armor_id, headgear_id, boots_id, gloves_id }
-- nil = не надевать этот слот
local CHEST_BOT_OUTFIT = {
    body    = 235,   -- itm_mm_french_line_uniform  (замени на реальный)
    head    = 574,   -- itm_mm_french_shako          (замени на реальный)
    boots   = 777,   -- оставить как у тропа
    gloves  = nil,
}

-- Оружие (случайное из списка)
local CHEST_BOT_WEAPONS = {
    66,   -- Russian Sabre 1798
    67,   -- Russian Sabre 1809
    84,   -- British Highlander Officer Sword
    52,   -- French Art Officer Sword
    127,  -- French Lance
}

-- Слот агента — флаг «это бот-ловушка» (должен быть свободен в моде)
local SLOT_CHEST_BOT = 99

-- ── Глобальная таблица ботов (видна из eventR для защиты от стрипа) ──
-- eventR проверяет: if chest_bot_ids[i] then skip strip end
chest_bot_ids = {}   -- GLOBAL намеренно

-- ── Внутреннее состояние ─────────────────────────────────────────
local chest_bot_instances = {}  -- { agent_id = true }

-- ── Назначить AI боту (вызывается с задержкой!) ──────────────────
-- Реальные операции движка Warband/NW:
--   agent_ai_set_simple_behavior (op=3314) — задать поведение
--   agent_add_relation_with_agent (op=1803) — сделать врагом (-1)
--   agent_force_rethink (op=1732) — применить новое поведение
-- Константа aisb_attack_nearest_enemy = 6 (стандарт Warband)
local function assign_bot_ai(bot_agent, bx, by)
    if not game.agent_is_active(bot_agent) then
        print("[chest_bot] assign_bot_ai: agent", bot_agent, "not active yet, skip")
        return
    end
    if not game.agent_is_alive(bot_agent) then
        print("[chest_bot] assign_bot_ai: agent", bot_agent, "already dead")
        return
    end

    game.agent_ai_set_aggressiveness(bot_agent, 100)
    game.agent_set_no_death_knock_down_only(bot_agent, 0)

    -- Делаем бота врагом всех живых игроков
    for player_id in game.playersIt(true) do
        if game.player_is_active(player_id) then
            local target = game.op.player_get_agent_id(player_id)
            if target and target >= 0 and game.agent_is_active(target) and game.agent_is_alive(target) then
                game.agent_add_relation_with_agent(bot_agent, target, -1)
            end
        end
    end

    -- agent_ai_set_simple_behavior отсутствует в этом движке — только force_rethink
    game.agent_force_rethink(bot_agent)

    print("[chest_bot] Bot", bot_agent, "AI assigned: attack_nearest_enemy")
end

-- ── Одеть бота в форму NW ─────────────────────────────────────────
local function dress_bot(bot_agent)
    if CHEST_BOT_OUTFIT.body  then game.agent_equip_item(bot_agent, CHEST_BOT_OUTFIT.body)   end
    if CHEST_BOT_OUTFIT.head  then game.agent_equip_item(bot_agent, CHEST_BOT_OUTFIT.head)   end
    if CHEST_BOT_OUTFIT.boots then game.agent_equip_item(bot_agent, CHEST_BOT_OUTFIT.boots)  end
    if CHEST_BOT_OUTFIT.gloves then game.agent_equip_item(bot_agent, CHEST_BOT_OUTFIT.gloves) end
end

-- ================================================================
--  ГЛАВНАЯ ФУНКЦИЯ
--  Вызывается из eventR.lua в триггере SPR_LOOT_BUTTON.
--  agent_id      — агент игрока открывшего сундук
--  prop_instance — экземпляр кнопки лута
--  chest_instance — экземпляр самого сундука (для позиции)
--  Возвращает true если бот заспавнен (сундук надо оставить),
--             false если бот не заспавнен (сундук убрать обычно)
-- ================================================================
function chest_bot_try_spawn(agent_id, prop_instance, chest_instance)
    -- Бросок кубика
    if math.random(100) > CHEST_BOT_CHANCE then return false end

    -- Позиция из chest_instance (точнее чем кнопка)
    local bx, by, bz
    if chest_instance then
        game.prop_instance_get_position(13, chest_instance)
        local cp = game.preg[13]
        bx = cp.o.x
        by = cp.o.y
        bz = cp.o.z
    else
        game.prop_instance_get_position(13, prop_instance)
        local cp = game.preg[13]
        bx = cp.o.x
        by = cp.o.y
        bz = cp.o.z
    end

    -- Устанавливаем точку спавна
    game.init_position(10)
    game.position_set_x(10, bx * FIXED)
    game.position_set_y(10, by * FIXED)
    game.position_set_z(10, bz * FIXED)
    game.position_set_z_to_ground_level(10)
    game.set_spawn_position(10)
    game.copy_position(49, 10)

    -- Выставляем флаг «следующий spawn_agent — это бот-ловушка»
    -- outfit.lua проверит chest_bot_pending ДО того как bot_agent известен
    chest_bot_pending = true   -- GLOBAL: читается в outfit.lua

    -- Спавним агента
    game.spawn_agent(CHEST_BOT_TROOP_ID)
    local bot_agent = game.reg[0]

    chest_bot_pending = false  -- сбрасываем сразу после спавна

    if not bot_agent or bot_agent < 0 then
        print("[chest_bot] spawn_agent failed!")
        return false
    end

    -- Регистрируем бота
    chest_bot_ids[bot_agent]       = true
    chest_bot_instances[bot_agent] = true
    game.agent_set_slot(bot_agent, SLOT_CHEST_BOT, 1)

    -- Имя задать нельзя через Lua (agent_set_name не существует в этом движке).
    -- Имя бота определяется troop_id — задай нужный CHEST_BOT_TROOP_ID.

    -- Одежда NW
    -- dress_bot(bot_agent)

    -- -- Оружие
    -- local weapon_id = CHEST_BOT_WEAPONS[math.random(#CHEST_BOT_WEAPONS)]
    -- game.agent_equip_item(bot_agent, weapon_id)

    -- -- Сообщение игроку
    -- local player_no = game.op.agent_get_player_id(agent_id)
    -- if player_no and player_no >= 0 then
    --     game.sreg[15] = "[ЛОВУШКА] Из сундука выпрыгнул враг!"
    --     game.multiplayer_send_string_to_player(
    --         player_no,
    --         game.const.multiplayer_event_show_server_message,
    --         15)
    -- end

    local weapon_id = CHEST_BOT_WEAPONS[math.random(#CHEST_BOT_WEAPONS)]

    -- ── Одежда, оружие и AI назначаем через 4 тика (≈0.2 с) после спавна ──
    -- Бот должен быть полностью инициализирован; одеваем ПОСЛЕ задержки
    -- чтобы не попасть под strip_agent (тот срабатывает раз в 0.5 с)
    local ticks = 0
    local handle
    handle = event_mgr.subscribe("timer_0.05", function()
        ticks = ticks + 1
        if ticks >= 4 then
            event_mgr.unsubscribe("timer_0.05", handle)

            if not game.agent_is_active(bot_agent) then return end
            if not game.agent_is_alive(bot_agent)   then return end

            -- Сначала снимаем всё что движок надел автоматически
            for _, slot in ipairs({0,1,2,3,4,5,6,7}) do
                local it = game.op.agent_get_item_slot(bot_agent, slot)
                if it and it >= 0 then
                    game.agent_unequip_item(bot_agent, it)
                end
            end

            -- Одеваем форму NW
            dress_bot(bot_agent)

            -- Вооружаем
            game.agent_equip_item(bot_agent, weapon_id)

            -- Назначаем AI
            assign_bot_ai(bot_agent, bx, by)
        end
    end)

    print("[chest_bot] Spawned bot agent=", bot_agent,
          "troop=", CHEST_BOT_TROOP_ID,
          "weapon=", weapon_id,
          "at x=", bx, "y=", by)

    return true  -- сигнал для eventR: сундук оставить
end

-- ── Триггер: очистка мёртвых ботов из таблиц ────────────────────
game.addTrigger("mst_multiplayer_dm", 1, 1, 0, function()
    for bot_agent in pairs(chest_bot_instances) do
        local dead = not game.agent_is_active(bot_agent)
                  or not game.agent_is_alive(bot_agent)
        if dead then
            chest_bot_instances[bot_agent] = nil
            chest_bot_ids[bot_agent]       = nil
            print("[chest_bot] Bot agent=", bot_agent, "removed.")
        end
    end
    return true
end)

-- ── Триггер: обновление враждебности каждые 3 сек ───────────────
-- Добавляем новых игроков во врагов бота (если кто-то заспавнился позже)
game.addTrigger("mst_multiplayer_dm", 3, 3, 0, function()
    for bot_agent in pairs(chest_bot_instances) do
        if not game.agent_is_active(bot_agent) then goto skip end
        if not game.agent_is_alive(bot_agent)   then goto skip end

        for player_id in game.playersIt(true) do
            if game.player_is_active(player_id) then
                local target = game.op.player_get_agent_id(player_id)
                if target and target >= 0
                    and game.agent_is_active(target)
                    and game.agent_is_alive(target) then
                    game.agent_add_relation_with_agent(bot_agent, target, -1)
                end
            end
        end

        game.agent_force_rethink(bot_agent)
        ::skip::
    end
    return true
end)

print("[chest_bot] Ready!  Chance=", CHEST_BOT_CHANCE, "%  Troop=", CHEST_BOT_TROOP_ID)