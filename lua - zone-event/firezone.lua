print("[firezone] Loading...")

-- ================================================================
--  FIREZONE — кольцо огня, сжимающееся к центру карты
--
--  Команды (только для админов):
--    /fire       — запустить зону
--    /firestop   — остановить и убрать огонь
-- ================================================================

local SPR_FIRE_BIG = 376  -- spr_fire_big
local FIXED        = 100

-- ── Параметры зоны ───────────────────────────────────────────────
local FIRE_RADIUS_START = 85.0
local FIRE_RADIUS_MIN   = 5.0
local FIRE_SHRINK_STEP  = 3.0
local FIRE_TICK         = 5      -- секунд между тиками
local FIRE_DAMAGE       = 10     -- HP урона за тик
local FIRE_PROP_SPACING = 2.5    -- метров между центрами пропов по кольцу
local FIRE_PROP_SCALE   = 1    -- масштаб spr_fire_big
local FIRE_WALL_LAYERS  = 3     -- количество пропов вверх (стенка)
local FIRE_WALL_STEP    = 0.5    -- метров между слоями по Z

local CENTER_X = 194.0
local CENTER_Y = 156.0

-- ── Состояние ────────────────────────────────────────────────────
local fire_active        = false
local fire_radius        = FIRE_RADIUS_START
local fire_props         = {}   -- все заспавненные пропы (все слои)
local fire_timer_handle  = nil
local fire_min_announced = false  -- уже объявили о минимуме?

-- ── Вспомогательные ──────────────────────────────────────────────
local function fire_broadcast(msg)
    game.sreg[4] = msg
    for p in game.playersIt(true) do
        game.multiplayer_send_string_to_player(p, game.const.multiplayer_event_return_admin_chat, 4)
    end
end

local function fire_send(player_no, msg)
    game.sreg[15] = msg
    game.multiplayer_send_string_to_player(
        player_no,
        game.const.multiplayer_event_show_server_message,
        15
    )
end

-- ================================================================
--  Сколько пропов нужно для кольца радиуса R (один слой)
-- ================================================================
local function calc_fire_count(radius)
    local count = math.floor((2 * math.pi * radius) / FIRE_PROP_SPACING)
    if count < 6 then count = 6 end
    return count
end

-- ================================================================
--  Спавн одного spr_fire_big на заданной позиции + высота
-- ================================================================
local function spawn_fire_prop(x, y, z_offset)
    game.init_position(10)
    game.position_set_x(10, x * FIXED)
    game.position_set_y(10, y * FIXED)
    game.position_set_z(10, 0)
    game.position_set_z_to_ground_level(10)
    -- поднимаем слой выше
    local base_z = game.preg[10].o.z
    game.position_set_z(10, (base_z + z_offset) * FIXED)
    game.set_spawn_position(10)
    game.copy_position(49, 10)

    game.call_script(game.script.find_or_create_scene_prop_instance,
        SPR_FIRE_BIG, 1, 0, 1,
        FIRE_PROP_SCALE * FIXED,
        FIRE_PROP_SCALE * FIXED,
        FIRE_PROP_SCALE * FIXED)

    return game.reg[0]
end

-- ================================================================
--  Переместить проп (с учётом высоты слоя)
-- ================================================================
local function move_fire_prop(inst, x, y, z_offset)
    game.init_position(10)
    game.position_set_x(10, x * FIXED)
    game.position_set_y(10, y * FIXED)
    game.position_set_z(10, 0)
    game.position_set_z_to_ground_level(10)
    local base_z = game.preg[10].o.z
    game.position_set_z(10, (base_z + z_offset) * FIXED)

    game.prop_instance_animate_to_position(inst, game.preg[10], FIRE_TICK * 80)
end

-- ================================================================
--  Убрать все огни за карту и сбросить таблицу
-- ================================================================
local function remove_all_fires()
    for _, inst in ipairs(fire_props) do
        game.call_script(game.script.clean_up_prop_instance_with_childs, inst)
    end
    fire_props = {}
end

-- ================================================================
--  Обновить кольцо (все слои вверх)
--  fire_props хранит пропы по схеме:
--    индекс = (layer - 1) * count_per_layer + i
--  Если количество точек уменьшается — лишние убираем за карту.
-- ================================================================
local function place_fire_ring(radius)
    local count = calc_fire_count(radius)
    local total_needed = count * FIRE_WALL_LAYERS

    -- убрать лишние пропы если кольцо стало меньше
    while #fire_props > total_needed do
        local inst = table.remove(fire_props)
        game.call_script(game.script.clean_up_prop_instance_with_childs, inst)
    end

    -- расставить / доспавнить пропы
    for layer = 1, FIRE_WALL_LAYERS do
        local z_offset = (layer - 1) * FIRE_WALL_STEP
        for i = 1, count do
            local angle = (2 * math.pi / count) * (i - 1)
            local x = CENTER_X + radius * math.cos(angle)
            local y = CENTER_Y + radius * math.sin(angle)

            local idx = (layer - 1) * count + i

            if fire_props[idx] then
                move_fire_prop(fire_props[idx], x, y, z_offset)
            else
                fire_props[idx] = spawn_fire_prop(x, y, z_offset)
            end
        end
    end
end

-- ================================================================
--  Урон игрокам вне кольца
-- ================================================================
local function damage_players_outside()
    for player_id in game.playersIt(true) do
        if not game.player_is_active(player_id) then goto continue end

        local agent_id = game.op.player_get_agent_id(player_id)
        if not agent_id or agent_id < 0 then goto continue end
        if not game.agent_is_active(agent_id) then goto continue end
        if not game.agent_is_alive(agent_id) then goto continue end

        game.agent_get_position(11, agent_id)
        local p = game.preg[11]

        local dx = p.o.x - CENTER_X
        local dy = p.o.y - CENTER_Y
        local dist = math.sqrt(dx * dx + dy * dy)

        if dist > fire_radius then
            local hp = game.op.store_agent_hit_points(agent_id, 1)
            local new_hp = hp - FIRE_DAMAGE

            if new_hp <= 0 then
                game.call_script(game.script.multiplayer_server_slay_player, player_id, 0)
            else
                game.agent_set_hit_points(agent_id, new_hp, 1)
            end

            fire_send(player_id, string.format("[ОГОНЬ] Вы в огне!"))
        end

        ::continue::
    end
end

-- ================================================================
--  Один тик
-- ================================================================
local function fire_tick()
    if not fire_active then return end

    damage_players_outside()

    -- сужаем только если ещё не достигли минимума
    if fire_radius > FIRE_RADIUS_MIN then
        fire_radius = fire_radius - FIRE_SHRINK_STEP
        if fire_radius < FIRE_RADIUS_MIN then
            fire_radius = FIRE_RADIUS_MIN
        end

        place_fire_ring(fire_radius)

        -- объявляем о минимуме только один раз
        if fire_radius <= FIRE_RADIUS_MIN and not fire_min_announced then
            fire_min_announced = true
            fire_broadcast("[ОГОНЬ] Зона достигла минимума! Оставайтесь в центре!")
        end
    end
    -- когда на минимуме — просто наносим урон, без лишних сообщений
end

-- ================================================================
--  Запустить
-- ================================================================
function firezone_start()
    if fire_active then return false, "already_active" end

    fire_active        = true
    fire_radius        = FIRE_RADIUS_START
    fire_props         = {}
    fire_min_announced = false

    place_fire_ring(fire_radius)

    local timer_id = string.format("timer_%d", FIRE_TICK)
    fire_timer_handle = event_mgr.subscribe(timer_id, fire_tick)

    -- одно сообщение при старте
    fire_broadcast(string.format(
        "[ОГОНЬ] Огненная зона активирована! Радиус: %.0f м. Держитесь в центре!",
        fire_radius
    ))
    print(string.format("[firezone] Started radius=%.1f props=%d scale=%d layers=%d",
        fire_radius, #fire_props, FIRE_PROP_SCALE, FIRE_WALL_LAYERS))
    return true
end

-- ================================================================
--  Остановить
-- ================================================================
function firezone_stop()
    if not fire_active then return false end

    fire_active = false

    if fire_timer_handle then
        local timer_id = string.format("timer_%d", FIRE_TICK)
        event_mgr.unsubscribe(timer_id, fire_timer_handle)
        fire_timer_handle = nil
    end

    remove_all_fires()

    fire_broadcast("[ОГОНЬ] Огненная зона деактивирована.")
    print("[firezone] Stopped")
    return true
end

-- ================================================================
--  Команды
-- ================================================================
function firezone_cmd_fire(player_no)
    if not game.player_is_admin(player_no) then
        fire_send(player_no, "Недостаточно прав.")
        return true
    end
    local ok, reason = firezone_start()
    if not ok and reason == "already_active" then
        fire_send(player_no, "[ОГОНЬ] Зона уже активна. /firestop для остановки.")
    end
    return true
end

function firezone_cmd_firestop(player_no)
    if not game.player_is_admin(player_no) then
        fire_send(player_no, "Недостаточно прав.")
        return true
    end
    local ok = firezone_stop()
    if not ok then
        fire_send(player_no, "[ОГОНЬ] Зона не активна.")
    end
    return true
end

print("[firezone] Ready!")