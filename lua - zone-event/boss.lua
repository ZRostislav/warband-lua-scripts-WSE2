print("[boss] Loading...")

-- ================================================================
--  boss.lua
--  /boss        — стать боссом (только админ, только для себя)
--  /bossoff     — снять режим босса с себя
--  /bosskill    — принудительно снять босса (любой админ)
--
--  Босс получает:
--    - Одежда ополченца (видна всем через sync)
--    - HP 800
--    - Урон x2 (damage_modifier 200)
--    - Скорость x1.3 (speed_modifier 130)
--    - Оружие: Birch Trunk (id 138)
--    - Имя над головой подсвечено — через sreg + str_store
-- ================================================================

local BOSS_HP             = 2000
local BOSS_WEAPON         = 138   -- Birch Trunk
local BOSS_DAMAGE_MOD     = 200   -- x2 урон (base=100)
local BOSS_SPEED_MOD      = 130   -- x1.3 скорость (base=100)

-- Одежда ополченца по слотам
-- Слот 4=голова, 5=тело, 6=ноги, 7=перчатки
-- Константы слотов из header_items: ek_head=4, ek_body=5, ek_foot=6, ek_gloves=7
local BOSS_OUTFIT = {
    { slot = 4, item = 582 },   -- голова
    { slot = 5, item = 432 },   -- тело (ополченец)
    { slot = 6, item = 800 },   -- ноги
}

local ITEM_SLOTS = {0,1,2,3,4,5,6,7}
local SYNC_EVENT = game.const.multiplayer_event_return_agent_set_item

local current_boss_player  = nil
local current_boss_agent   = nil
local current_boss_team    = nil

-- ================================================================
--  Утилиты
-- ================================================================

local function strip_agent(agent_id)
    for _, slot in ipairs(ITEM_SLOTS) do
        local item_id = game.op.agent_get_item_slot(agent_id, slot)
        if item_id and item_id >= 0 then
            game.agent_unequip_item(agent_id, item_id)
        end
    end
end

-- Синхронизация слота одежды всем клиентам (как в outfit.lua)
local function sync_item(agent_id, slot)
    local item_id = game.op.agent_get_item_slot(agent_id, slot)
    if item_id and item_id >= 0 then
        for p in game.playersIt(true) do
            game.execOperation("multiplayer_send_3_int_to_player",
                p, SYNC_EVENT, agent_id, item_id, slot)
        end
    end
end

local function sync_all_slots(agent_id)
    for _, slot in ipairs(ITEM_SLOTS) do
        sync_item(agent_id, slot)
    end
end

local function dress_boss(agent_id)
    for _, entry in ipairs(BOSS_OUTFIT) do
        game.agent_equip_item(agent_id, entry.item)
    end
    -- Синхронизируем все слоты чтобы одежда была видна всем
    sync_all_slots(agent_id)
end

local function get_boss_name(player_no)
    game.str_store_player_username(13, player_no)
    return game.sreg[13] or ("Игрок #" .. player_no)
end

-- ================================================================
--  Применить / снять босса
-- ================================================================

local function apply_boss(player_id)
    local agent_id = game.op.player_get_agent_id(player_id)
    if not agent_id or agent_id < 0 then
        return false, "no_agent"
    end
    if not game.agent_is_active(agent_id) or not game.agent_is_alive(agent_id) then
        return false, "dead"
    end

    current_boss_team = game.op.agent_get_team(agent_id)

    strip_agent(agent_id)
    dress_boss(agent_id)
    game.agent_equip_item(agent_id, BOSS_WEAPON)
    sync_item(agent_id, 0)  -- синхронизируем слот оружия

    game.agent_set_hit_points(agent_id, BOSS_HP, 1)
    game.agent_set_damage_modifier(agent_id, BOSS_DAMAGE_MOD)
    game.agent_set_speed_modifier(agent_id, BOSS_SPEED_MOD)

    current_boss_player  = player_id
    current_boss_agent   = agent_id

    print("[boss] Player", player_id, "agent", agent_id, "is now BOSS")
    return true
end

local function remove_boss(player_id)
    if not player_id then return end
    local agent_id = game.op.player_get_agent_id(player_id)

    if agent_id and agent_id >= 0 and game.agent_is_active(agent_id) then
        game.agent_set_damage_modifier(agent_id, 100)
        game.agent_set_speed_modifier(agent_id, 100)
        strip_agent(agent_id)
        sync_all_slots(agent_id)
    end

    current_boss_player = nil
    current_boss_agent  = nil
    current_boss_team   = nil

    print("[boss] Boss removed from player", player_id)
end


event_mgr.subscribe("ti_on_agent_killed_or_wounded", function()
    local agent_id   = game.op.store_trigger_param_1()
    local is_wounded = game.op.store_trigger_param_3()

    if agent_id ~= current_boss_agent then return end

    if is_wounded == 1 then
        -- Босс ранен — читаем HP через оба флага для диагностики
        local hp_cur = game.op.store_agent_hit_points(agent_id, 1)
        local hp_max = game.op.store_agent_hit_points(agent_id, 0)
        print(string.format("[boss] HIT — hp_cur=%s  hp_max=%s  BOSS_HP_set=%d",
            tostring(hp_cur), tostring(hp_max), BOSS_HP))
        -- Сообщение в чат всем
        game.sreg[4] = string.format("[BOSS] HP: %s / %s",
            tostring(hp_cur), tostring(hp_max))
        for p in game.playersIt(true) do
            game.multiplayer_send_string_to_player(
                p, game.const.multiplayer_event_return_admin_chat, 4)
        end
    end

    if is_wounded == 0 then
        print("[boss] Boss died!")
        current_boss_player = nil
        current_boss_agent  = nil
        current_boss_team   = nil
        game.sreg[4] = "[BOSS] Босс повержен!"
        for p in game.playersIt(true) do
            game.multiplayer_send_string_to_player(
                p, game.const.multiplayer_event_return_admin_chat, 4)
        end
    end
end)

-- ================================================================
--  Респавн босса — восстанавливаем всё
-- ================================================================
event_mgr.subscribe("ti_on_agent_spawn", function()
    local agent_id  = game.op.store_trigger_param_1()
    if not game.agent_is_human(agent_id) then return end

    local player_id = game.op.agent_get_player_id(agent_id)
    if player_id ~= current_boss_player then return end

    -- Обновляем текущего агента (мог смениться после смерти)
    current_boss_agent = agent_id

    strip_agent(agent_id)
    dress_boss(agent_id)
    game.agent_equip_item(agent_id, BOSS_WEAPON)
    sync_item(agent_id, 0)

    game.agent_set_hit_points(agent_id, BOSS_HP, 1)
    game.agent_set_damage_modifier(agent_id, BOSS_DAMAGE_MOD)
    game.agent_set_speed_modifier(agent_id, BOSS_SPEED_MOD)

    print("[boss] Boss respawned, stats restored. agent=", agent_id)
end)

-- ================================================================
--  BOSS AURA — огненное кольцо, следующее за боссом
--
--  /bossaura    — активировать ауру (только сам босс или любой админ)
--  /bossauraoff — досрочно остановить ауру
--
--  Параметры ауры
-- ================================================================
local AURA_SPR_FIRE      = 376    -- spr_fire_big (тот же, что в firezone)
local AURA_FIXED         = 100    -- множитель координат
local AURA_RADIUS        = 6.0    -- радиус кольца вокруг босса (метры)
local AURA_PROP_SPACING  = 2.0    -- расстояние между пропами по кольцу
local AURA_PROP_SCALE    = 1      -- масштаб spr_fire_big
local AURA_LAYERS        = 2      -- слоёв огня по высоте
local AURA_LAYER_STEP    = 0.5    -- метров между слоями
local AURA_DAMAGE        = 15     -- урон за тик игрокам ВНУТРИ кольца
local AURA_DURATION      = 10     -- секунд работы ауры
local AURA_TICK_ID       = "timer_1"  -- подписка на timer_1 (1 сек)

local aura_props         = {}
local aura_active        = false
local aura_ticks_left    = 0
local aura_tick_handle   = nil

-- ── Спавн одного огненного пропа ─────────────────────────────────
local function aura_spawn_prop(x, y, z_offset)
    game.init_position(10)
    game.position_set_x(10, x * AURA_FIXED)
    game.position_set_y(10, y * AURA_FIXED)
    game.position_set_z(10, 0)
    game.position_set_z_to_ground_level(10)
    local base_z = game.preg[10].o.z
    game.position_set_z(10, (base_z + z_offset) * AURA_FIXED)
    game.set_spawn_position(10)
    game.copy_position(49, 10)

    game.call_script(game.script.find_or_create_scene_prop_instance,
        AURA_SPR_FIRE, 1, 0, 1,
        AURA_PROP_SCALE * AURA_FIXED,
        AURA_PROP_SCALE * AURA_FIXED,
        AURA_PROP_SCALE * AURA_FIXED)

    return game.reg[0]
end

-- ── Переместить проп к новой позиции ─────────────────────────────
local function aura_move_prop(inst, x, y, z_offset)
    game.init_position(10)
    game.position_set_x(10, x * AURA_FIXED)
    game.position_set_y(10, y * AURA_FIXED)
    game.position_set_z(10, 0)
    game.position_set_z_to_ground_level(10)
    local base_z = game.preg[10].o.z
    game.position_set_z(10, (base_z + z_offset) * AURA_FIXED)
    game.prop_instance_animate_to_position(inst, game.preg[10], 60)  -- 60 = ~0.75 сек, плавно
end

-- ── Убрать все ауро-пропы за карту ───────────────────────────────
local function aura_remove_all()
    game.init_position(10)
    game.position_set_x(10, 99999 * AURA_FIXED)
    game.position_set_y(10, 99999 * AURA_FIXED)
    game.position_set_z(10, 0)

    for _, inst in ipairs(aura_props) do
        game.prop_instance_enable_physics(inst, 0)
        game.prop_instance_animate_to_position(inst, game.preg[10], 1)
        game.scene_prop_set_slot(inst, game.const.scene_prop_slot_in_use, 0)
    end
    aura_props = {}
end

-- ── Количество пропов в одном слое кольца ────────────────────────
local function aura_calc_count()
    local count = math.floor((2 * math.pi * AURA_RADIUS) / AURA_PROP_SPACING)
    if count < 6 then count = 6 end
    return count
end

-- ── Обновить/расставить кольцо вокруг позиции (cx, cy) ───────────
local function aura_place_ring(cx, cy)
    local count = aura_calc_count()
    local total_needed = count * AURA_LAYERS

    -- дозаспавнить если пропов не хватает
    while #aura_props < total_needed do
        table.insert(aura_props, aura_spawn_prop(cx, cy, 0))
    end

    -- переместить все пропы на нужные позиции
    for layer = 1, AURA_LAYERS do
        local z_offset = (layer - 1) * AURA_LAYER_STEP
        for i = 1, count do
            local angle = (2 * math.pi / count) * (i - 1)
            local x = cx + AURA_RADIUS * math.cos(angle)
            local y = cy + AURA_RADIUS * math.sin(angle)
            local idx = (layer - 1) * count + i
            if aura_props[idx] then
                aura_move_prop(aura_props[idx], x, y, z_offset)
            end
        end
    end
end

-- ── Нанести урон игрокам ВНУТРИ радиуса ──────────────────────────
local function aura_damage_players(cx, cy)
    for player_id in game.playersIt(true) do
        if player_id == current_boss_player then goto aura_continue end
        if not game.player_is_active(player_id) then goto aura_continue end

        local agent_id = game.op.player_get_agent_id(player_id)
        if not agent_id or agent_id < 0 then goto aura_continue end
        if not game.agent_is_active(agent_id) then goto aura_continue end
        if not game.agent_is_alive(agent_id)  then goto aura_continue end

        game.agent_get_position(11, agent_id)
        local p = game.preg[11]
        local dx = p.o.x - cx
        local dy = p.o.y - cy
        local dist = math.sqrt(dx * dx + dy * dy)

        if dist <= AURA_RADIUS then
            -- store_agent_hit_points(agent, flag=1) возвращает реальные HP (не * FIXED)
            local hp = game.op.store_agent_hit_points(agent_id, 1)
            local new_hp = hp - AURA_DAMAGE
            if new_hp <= 0 then
                game.call_script(game.script.multiplayer_server_slay_player, player_id, 0)
            else
                game.agent_set_hit_points(agent_id, new_hp, 1)
            end

            game.sreg[15] = string.format(
                "Вы в ауре! -%d HP (осталось %d)",
                AURA_DAMAGE, math.max(new_hp, 0))
            game.multiplayer_send_string_to_player(
                player_id, game.const.multiplayer_event_show_server_message, 15)
        end

        ::aura_continue::
    end
end

-- ── Остановить ауру (внутренняя) ──────────────────────────────────
local function aura_stop_internal(announce)
    if not aura_active then return end
    aura_active = false

    if aura_tick_handle then
        event_mgr.unsubscribe(AURA_TICK_ID, aura_tick_handle)
        aura_tick_handle = nil
    end

    aura_remove_all()
    aura_ticks_left = 0

    if announce then
        game.sreg[4] = "Огненная аура босса угасла."
        for p in game.playersIt(true) do
            game.multiplayer_send_string_to_player(p, game.const.multiplayer_event_return_admin_chat, 4)
        end
    end

    print("[boss] Aura stopped")
end

-- ── Тик ауры (каждую секунду) ─────────────────────────────────────
local function aura_tick()
    if not aura_active then return end

    -- Проверяем, что босс ещё жив и существует
    if not current_boss_agent or not game.agent_is_active(current_boss_agent)
        or not game.agent_is_alive(current_boss_agent) then
        aura_stop_internal(false)
        return
    end

    -- Получаем текущую позицию босса
    game.agent_get_position(12, current_boss_agent)
    local bp = game.preg[12]
    local cx = bp.o.x
    local cy = bp.o.y

    -- Двигаем кольцо за боссом
    aura_place_ring(cx, cy)

    -- Наносим урон
    aura_damage_players(cx, cy)

    -- Отсчёт времени
    aura_ticks_left = aura_ticks_left - 1
    if aura_ticks_left <= 0 then
        aura_stop_internal(true)
    end
end

-- ── Запустить ауру ────────────────────────────────────────────────
function aura_start()
    if aura_active then
        return false, "already_active"
    end
    if not current_boss_agent or not game.agent_is_active(current_boss_agent)
        or not game.agent_is_alive(current_boss_agent) then
        return false, "no_boss"
    end

    aura_active     = true
    aura_ticks_left = AURA_DURATION
    aura_props      = {}

    -- Сразу ставим кольцо
    game.agent_get_position(12, current_boss_agent)
    local bp = game.preg[12]
    aura_place_ring(bp.o.x, bp.o.y)

    aura_tick_handle = event_mgr.subscribe(AURA_TICK_ID, aura_tick)

    game.sreg[4] = string.format("Босс активировал огненную ауру! Не подходите (%d сек)!", AURA_DURATION)
    for p in game.playersIt(true) do
        game.multiplayer_send_string_to_player(p, game.const.multiplayer_event_return_admin_chat, 4)
    end

    print(string.format("[boss] Aura started, radius=%.1f, duration=%d ticks", AURA_RADIUS, AURA_DURATION))
    return true
end

-- ── Останавливаем ауру при смерти босса (добавляем в уже имеющийся обработчик через флаг) ──
-- (обработчик ti_on_agent_killed_or_wounded уже есть выше, добавим вызов aura_stop_internal
--  через отдельную подписку, чтобы не дублировать)
event_mgr.subscribe("ti_on_agent_killed_or_wounded", function()
    local agent_id   = game.op.store_trigger_param_1()
    local is_wounded = game.op.store_trigger_param_3()
    if is_wounded == 0 and agent_id == current_boss_agent and aura_active then
        aura_stop_internal(false)
    end
end)

-- ================================================================
--  Геттер текущего игрока-босса (нужен в main.lua для проверки)
-- ================================================================
function boss_get_current_player()
    return current_boss_player
end

-- ================================================================
--  BOSS STUN — способность "Упал-отжался"
--
--  Босс нажимает кнопку V → все игроки в радиусе STUN_RADIUS
--  получают анимацию падения и фриз на STUN_DURATION секунд.
--  Сообщение: "[Дед] упал отжался! (15 секунд стана)"
--
--  Кнопка V = player_action_key_v (17), mod_variable_enable_custom_action_v (50)
-- ================================================================
local STUN_RADIUS   = 20.0   -- радиус оглушения вокруг босса (метры)
local STUN_DURATION = 15     -- секунд фриза
local STUN_FIXED    = 100

local stun_active   = false
local stun_cooldown = false

local function stun_broadcast(msg)
    game.sreg[4] = msg
    for p in game.playersIt(true) do
        game.multiplayer_send_string_to_player(
            p, game.const.multiplayer_event_return_admin_chat, 4)
    end
end

-- Внутренняя функция: запустить цикл анимации 440 на списке игроков на N секунд.
-- interval_sec — пауза между повторами (подбирается под длину анимации).
-- Анимация запускается, ждём interval_sec, потом запускаем снова.
local STUN_ANIM_INTERVAL = 2.4  -- интервал повтора в секундах (подбери под длину анимации 440)

local function run_stun_anim(target_players, duration_sec, on_finish, interval_override)
    local interval = interval_override or STUN_ANIM_INTERVAL
    local anim_handle
    local elapsed = 0          -- сколько прошло секунд
    local next_play = 0        -- когда следующий запуск анимации

    local function tick()
        elapsed = elapsed + 0.1

        -- Пора запустить анимацию?
        if elapsed >= next_play then
            next_play = elapsed + interval
            for _, p in ipairs(target_players) do
                if game.player_is_active(p) then
                    local ag = game.op.player_get_agent_id(p)
                    if ag and ag >= 0 and game.agent_is_active(ag) and game.agent_is_alive(ag) then
                        game.execOperation("agent_set_animation", ag, 440, 0)
                    end
                end
            end
        end

        -- Время стана вышло?
        if elapsed >= duration_sec then
            event_mgr.unsubscribe("timer_0.1", anim_handle)
            if on_finish then on_finish() end
        end
    end

    -- Первый запуск сразу (elapsed=0, next_play=interval)
    next_play = interval
    for _, p in ipairs(target_players) do
        if game.player_is_active(p) then
            local ag = game.op.player_get_agent_id(p)
            if ag and ag >= 0 and game.agent_is_active(ag) and game.agent_is_alive(ag) then
                game.execOperation("agent_set_animation", ag, 440, 0)
            end
        end
    end

    anim_handle = event_mgr.subscribe("timer_0.1", tick)
    return anim_handle
end

function boss_stun_activate(activator_player)
    if stun_cooldown then
        return false, "cooldown"
    end
    if not current_boss_agent or not game.agent_is_active(current_boss_agent)
        or not game.agent_is_alive(current_boss_agent) then
        return false, "no_boss"
    end

    stun_cooldown = true
    stun_active   = true

    -- Позиция босса
    game.agent_get_position(12, current_boss_agent)
    local bp = game.preg[12]
    local boss_x = bp.o.x / STUN_FIXED
    local boss_y = bp.o.y / STUN_FIXED

    -- Оповещение
    stun_broadcast(string.format(
        "[Дед] упал отжался! (%d секунд стана)", STUN_DURATION))

    -- Собираем игроков в радиусе
    local stunned = {}
    for p in game.playersIt(true) do
        if p == current_boss_player then goto stun_skip end
        if not game.player_is_active(p) then goto stun_skip end

        local agent_id = game.op.player_get_agent_id(p)
        if not agent_id or agent_id < 0 then goto stun_skip end
        if not game.agent_is_active(agent_id) then goto stun_skip end
        if not game.agent_is_alive(agent_id) then goto stun_skip end

        game.agent_get_position(13, agent_id)
        local ap = game.preg[13]
        local dx = (ap.o.x / STUN_FIXED) - boss_x
        local dy = (ap.o.y / STUN_FIXED) - boss_y
        if math.sqrt(dx*dx + dy*dy) <= STUN_RADIUS then
            table.insert(stunned, p)
            game.sreg[15] = string.format(
                "[Дед] Вы оглушены на %d сек! Упал-отжался!", STUN_DURATION)
            game.multiplayer_send_string_to_player(
                p, game.const.multiplayer_event_show_server_message, 15)
        end
        ::stun_skip::
    end

    print(string.format("[boss] Stun activated: %d players, radius=%.1f",
        #stunned, STUN_RADIUS))

    -- Запускаем постоянную анимацию 440 на STUN_DURATION секунд, без фриза
    run_stun_anim(stunned, STUN_DURATION, function()
        stun_active = false
        print("[boss] Stun anim ended")

        -- Кулдаун 20 секунд
        local cd_ticks = 20
        local cd_handle
        cd_handle = event_mgr.subscribe("timer_1", function()
            cd_ticks = cd_ticks - 1
            if cd_ticks <= 0 then
                event_mgr.unsubscribe("timer_1", cd_handle)
                stun_cooldown = false
                print("[boss] Stun cooldown ready")
            end
        end)
    end)

    return true
end

-- ================================================================
--  ТЕСТ СТАНА — /bossstuntest [интервал]
--  Станит только того, кто написал команду (без проверки босса)
--  /bossstuntest       — использует STUN_ANIM_INTERVAL (сейчас 2.0 сек)
--  /bossstuntest 1.5   — повтор каждые 1.5 сек
--  /bossstuntest 3     — повтор каждые 3 сек
-- ================================================================
function boss_stun_test(player_no, interval_override)
    local agent_id = game.op.player_get_agent_id(player_no)
    if not agent_id or agent_id < 0 or not game.agent_is_active(agent_id)
        or not game.agent_is_alive(agent_id) then
        send_info_msg(player_no, "[STUN TEST] Агент не найден или мёртв.")
        return
    end

    local interval = interval_override or STUN_ANIM_INTERVAL
    send_info_msg(player_no, string.format(
        "[STUN TEST] Анимация 440, интервал=%.1f сек, длина=%d сек. Подбери интервал командой /bossstuntest <сек>",
        interval, STUN_DURATION))
    print(string.format("[boss] Stun TEST player=%d agent=%d interval=%.1f", player_no, agent_id, interval))

    run_stun_anim({ player_no }, STUN_DURATION, function()
        send_info_msg(player_no, "[STUN TEST] Готово.")
        print("[boss] Stun TEST finished")
    end, interval)
end

-- ================================================================
--  Команды (вызывается из main.lua)
-- ================================================================
function boss_handle_cmd(player_no, parts)
    local cmd = string.lower(parts[1])

    -- /boss
    if cmd == "boss" then
        if not game.player_is_admin(player_no) then
            send_info_msg(player_no, "Недостаточно прав.")
            return true
        end
        if current_boss_player ~= nil then
            send_info_msg(player_no, "[BOSS] Босс уже активен! Сначала /bossoff")
            return true
        end

        local ok, reason = apply_boss(player_no)
        if ok then
            game.str_store_player_username(13, player_no)
            game.sreg[4] = "[Дед] Где мои сундуки?! Ах вы щинки! Я вам сейчас устрою! (Игрок " .. game.sreg[13] .. " стал БОССОМ!)"
            for p in game.playersIt(true) do
                game.multiplayer_send_string_to_player(p, game.const.multiplayer_event_return_admin_chat, 4)
            end
        elseif reason == "no_agent" then
            send_info_msg(player_no, "[BOSS] Выберите юнита перед применением.")
        elseif reason == "dead" then
            send_info_msg(player_no, "[BOSS] Агент мёртв или неактивен.")
        end
        return true
    end

    -- /bossoff
    if cmd == "bossoff" then
        if not game.player_is_admin(player_no) then
            send_info_msg(player_no, "Недостаточно прав.")
            return true
        end
        if current_boss_player ~= player_no then
            send_info_msg(player_no, "[BOSS] Вы не являетесь боссом.")
            return true
        end
        remove_boss(player_no)
        game.sreg[4] = "[BOSS] Режим босса снят."
        for p in game.playersIt(true) do
            game.multiplayer_send_string_to_player(
                p, game.const.multiplayer_event_return_admin_chat, 4)
        end
        return true
    end

    -- /bosskill — убить агента босса и снять режим
    if cmd == "bosskill" then
        if not game.player_is_admin(player_no) then
            send_info_msg(player_no, "Недостаточно прав.")
            return true
        end
        if current_boss_player == nil then
            send_info_msg(player_no, "[BOSS] Активного босса нет.")
            return true
        end

        -- Убиваем агента босса (если живой)
        if current_boss_agent and current_boss_agent >= 0
            and game.agent_is_active(current_boss_agent)
            and game.agent_is_alive(current_boss_agent) then
            game.call_script(game.script.multiplayer_server_slay_player, current_boss_player, 0)
        end

        -- Останавливаем ауру если активна
        aura_stop_internal(false)
        remove_boss(current_boss_player)

        game.sreg[4] = "[BOSS] Босс принудительно убит и режим снят."
        for p in game.playersIt(true) do
            game.multiplayer_send_string_to_player(
                p, game.const.multiplayer_event_return_admin_chat, 4)
        end
        return true
    end

    -- /bossaura — активировать огненную ауру вокруг босса
    if cmd == "bossaura" then
        if not game.player_is_admin(player_no) then
            send_info_msg(player_no, "Недостаточно прав.")
            return true
        end

        local ok, reason = aura_start()
        if not ok then
            if reason == "already_active" then
                send_info_msg(player_no, "[BOSS AURA] Аура уже активна. /bossauraoff для остановки.")
            elseif reason == "no_boss" then
                send_info_msg(player_no, "[BOSS AURA] Нет активного живого босса.")
            end
        end
        return true
    end

    -- /bossauraoff — досрочно остановить ауру
    if cmd == "bossauraoff" then
        if not game.player_is_admin(player_no) then
            send_info_msg(player_no, "Недостаточно прав.")
            return true
        end
        if not aura_active then
            send_info_msg(player_no, "[BOSS AURA] Аура не активна.")
            return true
        end
        aura_stop_internal(true)
        return true
    end

    -- /bossstuntest [интервал] — тест анимации стана только на себе
    if cmd == "bossstuntest" then
        if not game.player_is_admin(player_no) then
            send_info_msg(player_no, "Недостаточно прав.")
            return true
        end
        local interval = tonumber(parts[2])  -- необязательный аргумент
        boss_stun_test(player_no, interval)
        return true
    end

    return false
end

print("[boss] Ready!")