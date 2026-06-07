print("[boss_all] Loading...")

-- ================================================================
--  boss_all.lua — Объединённый файл босса
--
--  Содержит (в порядке загрузки):
--    1. boss_abilities  — heal / dash / berserk / death_shield
--    2. boss_panel      — меню способностей (кнопка B)
--    3. boss            — /boss, /bossoff, /bosskill, аура, стан
--    4. boss_battle     — режим «Битва с боссом» (/bossstart и т.д.)
--
--  Публичные функции (используются из main.lua):
--    boss_handle_cmd(player_no, parts)
--    boss_battle_handle_cmd(player_no, parts)
--    boss_panel.on_network_message(player_no, action_type, arg4, arg5)
--    boss_get_current_player()   — текущий босс (boss.lua / boss_battle)
--    bb_is_active()
--    bb_get_boss_player()
-- ================================================================


-- ================================================================
-- ================================================================
--  ЧАСТЬ 1: BOSS ABILITIES
-- ================================================================
-- ================================================================

-- ================================================================
--  BOSS ABILITIES — дополнительные супер-способности босса
--
--  Доступны через boss_panel (кнопка B → меню) или команды.
--
--  Способности:
--    1. HEAL         — восстановить 500 HP себе
--    2. DASH         — рывок на 10м вперёд + отбрасывает ближних
--    3. BERSERK      — x3 урон на 15 сек (потом откат x2)
--    4. DEATH SHIELD — 10 сек неуязвимость (HP не падает ниже 1)
--
--  boss_ability_cooldown_left(name) — возвращает секунды до готовности
-- ================================================================

-- ── Кулдауны (секунды) ───────────────────────────────────────────
local BA_CD = {
    heal    = 30,
    dash    = 15,
    berserk = 45,
    shield  = 60,
    stun    = 35,   -- кулдаун стана (для отображения в меню)
}

local ba_cooldowns = {
    heal    = 0,
    dash    = 0,
    berserk = 0,
    shield  = 0,
    stun    = 0,
}

local ba_berserk_active = false
local ba_shield_active  = false
local ba_shield_tick_handle = nil

local function ba_boss_broadcast(msg)
    game.sreg[4] = msg
    for p in game.playersIt(true) do
        game.multiplayer_send_string_to_player(
            p, game.const.multiplayer_event_return_admin_chat, 4)
    end
end

local function boss_info_msg_color(pno, msg, color, troop_const)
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
    send_info_msg(pno, msg)
end

local function boss_broadcast_hp(msg)
    for p in game.playersIt(true) do
        boss_info_msg_color(p, msg, 0xFFFFFF)
    end
end

local function ba_start_cooldown(name)
    ba_cooldowns[name] = BA_CD[name]
end

function boss_ability_cooldown_left(name)
    return ba_cooldowns[name] or 0
end

-- Тик кулдаунов (каждую секунду)
event_mgr.subscribe("timer_1", function()
    for name, ticks in pairs(ba_cooldowns) do
        if ticks > 0 then
            ba_cooldowns[name] = ticks - 1
        end
    end
end)

-- ================================================================
--  1. HEAL — «Дед выпил чай»
-- ================================================================
local HEAL_AMOUNT = 500

function boss_heal(activator_player)
    if ba_cooldowns.heal > 0 then return false, "cooldown" end

    local agent_id = game.op.player_get_agent_id(activator_player)
    if not agent_id or agent_id < 0
        or not game.agent_is_active(agent_id)
        or not game.agent_is_alive(agent_id) then
        return false, "no_agent"
    end

    local hp_before = boss_virtual_hp or BOSS_HP
    boss_virtual_hp = math.min(BOSS_HP, hp_before + HEAL_AMOUNT)
    -- Поднимаем и реальный HP до капа, чтобы не умер в тот же тик.
    game.agent_set_hit_points(agent_id, BOSS_REAL_HP, 1)
    boss_prev_real_hp = BOSS_REAL_HP

    ba_start_cooldown("heal")

    send_info_msg(activator_player, string.format(
        "[BOSS] Дед выпил чай и восстановил %d HP! (было %d -> %d)",
        HEAL_AMOUNT, hp_before, boss_virtual_hp))
    ba_boss_broadcast(string.format(
        "[Дед] Хрясь, горячий чаёк! (Босс восстановил %d HP)", HEAL_AMOUNT))

    print(string.format("[boss_abilities] HEAL player=%d hp %d->%d", activator_player, hp_before, boss_virtual_hp))
    return true
end

-- ================================================================
--  2. DASH — «Дед бежит»
-- ================================================================
local DASH_DIST             = 10.0
local DASH_FIXED            = 100
local DASH_KNOCKBACK_RADIUS = 3.0
local DASH_KNOCKBACK_DAMAGE = 40

function boss_dash(activator_player)
    if ba_cooldowns.dash > 0 then return false, "cooldown" end

    local agent_id = game.op.player_get_agent_id(activator_player)
    if not agent_id or agent_id < 0
        or not game.agent_is_active(agent_id)
        or not game.agent_is_alive(agent_id) then
        return false, "no_agent"
    end

    game.agent_get_position(10, agent_id)
    local pos = game.preg[10]
    local fx = pos.rot.f.x
    local fy = pos.rot.f.y

    -- rot.f уже нормализован движком (длина ~1.0)
    local flen = math.sqrt(fx * fx + fy * fy)
    if flen < 0.001 then flen = 1 end
    fx = fx / flen
    fy = fy / flen

    -- pos.o.x/y — в метрах; position_set_x принимает fixed (метры * 100)
    local old_x = pos.o.x
    local old_y = pos.o.y
    local new_x = old_x + fx * DASH_DIST
    local new_y = old_y + fy * DASH_DIST

    game.init_position(11)
    game.position_set_x(11, new_x * DASH_FIXED)
    game.position_set_y(11, new_y * DASH_FIXED)
    game.position_set_z(11, pos.o.z * DASH_FIXED)
    game.position_set_z_to_ground_level(11)
    game.agent_set_position(agent_id, 11)

    for p in game.playersIt(true) do
        if p == activator_player then goto dash_skip end
        if not game.player_is_active(p) then goto dash_skip end

        local ag = game.op.player_get_agent_id(p)
        if not ag or ag < 0
            or not game.agent_is_active(ag)
            or not game.agent_is_alive(ag) then goto dash_skip end

        game.agent_get_position(12, ag)
        local ap = game.preg[12]
        -- ap.o.x тоже в метрах
        local dx = ap.o.x - new_x
        local dy = ap.o.y - new_y
        if math.sqrt(dx * dx + dy * dy) <= DASH_KNOCKBACK_RADIUS then
            local hp = game.op.store_agent_hit_points(ag, 1) or 100
            local new_hp = hp - DASH_KNOCKBACK_DAMAGE
            if new_hp <= 0 then
                game.call_script(game.script.multiplayer_server_slay_player, p, 0)
            else
                game.agent_set_hit_points(ag, new_hp, 1)
                game.execOperation("agent_set_animation", ag, 440, 0)
            end
            send_info_msg(p, string.format(
                "[BOSS] Дед врезался в вас! -%d HP", DASH_KNOCKBACK_DAMAGE))
        end
        ::dash_skip::
    end

    ba_start_cooldown("dash")

    send_info_msg(activator_player, "[BOSS] Рывок! Дед мчит как в 18-м году!")
    ba_boss_broadcast("[Дед] Куды?! Стоять!! (Рывок босса!)")

    print(string.format("[boss_abilities] DASH player=%d (%.0f,%.0f)->(%.0f,%.0f)",
        activator_player, old_x, old_y, new_x, new_y))
    return true
end

-- ================================================================
--  3. BERSERK — «Дед взбесился»
-- ================================================================
local BERSERK_DURATION    = 15
local BERSERK_DAMAGE_MOD  = 350
local NORMAL_DAMAGE_MOD   = 200

function boss_berserk(activator_player)
    if ba_cooldowns.berserk > 0 then return false, "cooldown" end
    if ba_berserk_active then return false, "active" end

    local agent_id = game.op.player_get_agent_id(activator_player)
    if not agent_id or agent_id < 0
        or not game.agent_is_active(agent_id)
        or not game.agent_is_alive(agent_id) then
        return false, "no_agent"
    end

    ba_berserk_active = true
    game.agent_set_damage_modifier(agent_id, BERSERK_DAMAGE_MOD)
    game.agent_set_speed_modifier(agent_id, 160)

    ba_start_cooldown("berserk")

    ba_boss_broadcast(string.format(
        "[Дед] АААА!! ЗА СУНДУКИ ОТВЕЧАТЬ!! (Берсерк x3.5 урон, %d сек!)", BERSERK_DURATION))
    send_info_msg(activator_player, string.format(
        "[BOSS] Берсерк активирован! x3.5 урон, x1.6 скорость на %d сек.", BERSERK_DURATION))

    timeoutAdd(BERSERK_DURATION * 1000, function()
        ba_berserk_active = false
        local ag = game.op.player_get_agent_id(activator_player)
        if ag and ag >= 0 and game.agent_is_active(ag) then
            game.agent_set_damage_modifier(ag, NORMAL_DAMAGE_MOD)
            game.agent_set_speed_modifier(ag, 130)
        end
        ba_boss_broadcast("[Дед] Уф... отдышусь... (Берсерк закончился)")
        send_info_msg(activator_player, "[BOSS] Берсерк завершён. Урон вернулся к x2.")
        print("[boss_abilities] BERSERK ended")
    end)

    print(string.format("[boss_abilities] BERSERK player=%d duration=%d", activator_player, BERSERK_DURATION))
    return true
end

-- ================================================================
--  4. DEATH SHIELD — «Дед надел кастрюлю»
-- ================================================================
local SHIELD_DURATION = 10

function boss_death_shield(activator_player)
    if ba_cooldowns.shield > 0 then return false, "cooldown" end
    if ba_shield_active then return false, "active" end

    local agent_id = game.op.player_get_agent_id(activator_player)
    if not agent_id or agent_id < 0
        or not game.agent_is_active(agent_id)
        or not game.agent_is_alive(agent_id) then
        return false, "no_agent"
    end

    ba_shield_active = true
    ba_start_cooldown("shield")

    ba_boss_broadcast(string.format(
        "[Дед] Кастрюля надета! (Щит смерти: неуязвим %d сек!)", SHIELD_DURATION))
    send_info_msg(activator_player, string.format(
        "[BOSS] Щит смерти! HP не упадёт ниже 1 на %d сек.", SHIELD_DURATION))

    ba_shield_tick_handle = event_mgr.subscribe("timer_0.1", function()
        if not ba_shield_active then return end
        local ag = game.op.player_get_agent_id(activator_player)
        if not ag or ag < 0 or not game.agent_is_active(ag) then return end
        if not game.agent_is_alive(ag) then
            ba_shield_active = false
            event_mgr.unsubscribe("timer_0.1", ba_shield_tick_handle)
            return
        end
        local hp = game.op.store_agent_hit_points(ag, 1) or 0
        if hp < 1 then
            game.agent_set_hit_points(ag, 1, 1)
        end
    end)

    timeoutAdd(SHIELD_DURATION * 1000, function()
        ba_shield_active = false
        if ba_shield_tick_handle then
            event_mgr.unsubscribe("timer_0.1", ba_shield_tick_handle)
            ba_shield_tick_handle = nil
        end
        ba_boss_broadcast("[Дед] Кастрюля снята... (Щит смерти закончился)")
        send_info_msg(activator_player, "[BOSS] Щит смерти снят.")
        print("[boss_abilities] DEATH SHIELD ended")
    end)

    print(string.format("[boss_abilities] DEATH SHIELD player=%d duration=%d", activator_player, SHIELD_DURATION))
    return true
end

-- ── Сброс всех способностей при смерти/снятии босса ─────────────
function boss_abilities_reset()
    ba_berserk_active = false
    ba_shield_active  = false
    if ba_shield_tick_handle then
        event_mgr.unsubscribe("timer_0.1", ba_shield_tick_handle)
        ba_shield_tick_handle = nil
    end
    for name in pairs(ba_cooldowns) do
        ba_cooldowns[name] = 0
    end
    print("[boss_abilities] All abilities reset.")
end

print("[boss_all] Part 1 (boss_abilities) loaded.")


-- ================================================================
-- ================================================================
--  ЧАСТЬ 2: BOSS PANEL
-- ================================================================
-- ================================================================

-- ================================================================
--  BOSS PANEL — панель способностей босса
--
--  Кнопка B (у босса) → открывается меню с выбором способностей:
--    1. Огненная аура        (aura_start)
--    2. Лечение              (boss_heal)
--    3. Рывок вперёд         (boss_dash)
--    4. Режим берсерка        (boss_berserk)
--    5. Щит смерти            (boss_death_shield)
-- ================================================================

boss_panel = boss_panel or {}

local EV_RETURN_MOD_VAR          = game.const.multiplayer_event_return_mod_variable
local EV_SEND_PLAYER_ACTION      = game.const.multiplayer_event_send_player_action
local PLAYER_ACTION_CUSTOM_MENU  = game.const.player_action_custom_order_menu_interact or 20
local MOD_VAR_ENABLE_B           = 51

local BOSS_MENU_FLAG             = 78

local KEY_AURA          = game.const.custom_order_menu_key_1 or 1
local KEY_HEAL          = game.const.custom_order_menu_key_2 or 2
local KEY_DASH          = game.const.custom_order_menu_key_3 or 3
local KEY_BERSERK       = game.const.custom_order_menu_key_4 or 4
local KEY_DEATH_SHIELD  = game.const.custom_order_menu_key_5 or 5
local KEY_STUN          = game.const.custom_order_menu_key_6 or 6

local function bp_enable_b_key(player_no)
    game.execOperation("multiplayer_send_2_int_to_player",
        player_no, EV_RETURN_MOD_VAR, MOD_VAR_ENABLE_B, 1)
end

function boss_panel.send_menu(player_no)
    if not game.player_is_active(player_no) then return end

    local aura_cd    = boss_ability_cooldown_left("aura")
    local heal_cd    = boss_ability_cooldown_left("heal")
    local dash_cd    = boss_ability_cooldown_left("dash")
    local berserk_cd = boss_ability_cooldown_left("berserk")
    local shield_cd  = boss_ability_cooldown_left("shield")
    local stun_cd    = boss_ability_cooldown_left("stun")

    local function cd_str(cd)
        if cd > 0 then return string.format(" [CD %ds]", cd) else return "" end
    end

    game.str_store_string(61, string.format(
        "== BOSS ABILITIES ==^1. Огненная аура%s^2. Лечение%s^3. Рывок%s^4. Берсерк%s^5. Щит смерти%s^6. Стан%s",
        cd_str(aura_cd), cd_str(heal_cd), cd_str(dash_cd), cd_str(berserk_cd), cd_str(shield_cd), cd_str(stun_cd)
    ))
    game.call_script(
        game.script.multiplayer_agent_create_custom_order_menu,
        player_no, BOSS_MENU_FLAG, 6
    )
    print("[boss_panel] Меню отправлено боссу player=" .. tostring(player_no))
end

function boss_panel.on_network_message(player_no, action_type, arg4, arg5)
    if player_no ~= boss_get_current_player() then return false end

    if action_type == (game.const.player_action_key_b or 18) then
        boss_panel.send_menu(player_no)
        return true
    end

    if action_type == PLAYER_ACTION_CUSTOM_MENU then
        if arg4 ~= BOSS_MENU_FLAG then return false end

        local key = arg5

        if key == KEY_AURA then
            local ok, reason = aura_start()
            if not ok then
                local msg = (reason == "already_active") and "[BOSS] Аура уже активна!" or "[BOSS] Нет активного агента."
                send_info_msg(player_no, msg)
            end
            return true
        end

        if key == KEY_HEAL then
            local ok, reason = boss_heal(player_no)
            if not ok then
                local msg = (reason == "cooldown") and "[BOSS] Лечение на кулдауне!" or "[BOSS] Нет агента."
                send_info_msg(player_no, msg)
            end
            return true
        end

        if key == KEY_DASH then
            local ok, reason = boss_dash(player_no)
            if not ok then
                local msg = (reason == "cooldown") and "[BOSS] Рывок на кулдауне!" or "[BOSS] Нет агента."
                send_info_msg(player_no, msg)
            end
            return true
        end

        if key == KEY_BERSERK then
            local ok, reason = boss_berserk(player_no)
            if not ok then
                local msg = (reason == "cooldown") and "[BOSS] Берсерк на кулдауне!" or "[BOSS] Уже активен!"
                send_info_msg(player_no, msg)
            end
            return true
        end

        if key == KEY_DEATH_SHIELD then
            local ok, reason = boss_death_shield(player_no)
            if not ok then
                local msg = (reason == "cooldown") and "[BOSS] Щит смерти на кулдауне!" or "[BOSS] Уже активен!"
                send_info_msg(player_no, msg)
            end
            return true
        end

        if key == KEY_STUN then
            local ok, reason = boss_stun_activate(player_no)
            if not ok then
                if reason == "cooldown" then
                    send_info_msg(player_no, "[BOSS] Стан ещё на перезарядке!")
                elseif reason == "no_boss" then
                    send_info_msg(player_no, "[BOSS] Нет активного живого босса.")
                end
            end
            return true
        end

        return true
    end

    return false
end

function boss_panel.enable_for(player_no)
    bp_enable_b_key(player_no)
    print("[boss_panel] Кнопка B включена для босса player=" .. tostring(player_no))
end

print("[boss_all] Part 2 (boss_panel) loaded.")


-- ================================================================
-- ================================================================
--  ЧАСТЬ 3: BOSS
-- ================================================================
-- ================================================================

-- forward declaration — функция объявлена в Части 4
-- Вызывается из /boss (Часть 3): снимает блокировки спавна/команд,
-- чтобы игроки могли заспавниться вне полноценного boss_battle раунда.
local bb_start_prep

-- ================================================================
--  boss.lua
--  /boss        — стать боссом (только админ, только для себя)
--  /bossoff     — снять режим босса с себя
--  /bosskill    — принудительно снять босса (любой админ)
-- ================================================================

BOSS_HP             = 2000
BOSS_WEAPON         = 138
BOSS_DAMAGE_MOD     = 200
BOSS_SPEED_MOD      = 180
BOSS_USE_SPEED_MOD  = 180
TEAM_BOSS           = 0   -- команда босса
BOSS_REAL_HP        = 100 -- реальный HP агента (движковый), виртуальный HP отдельно

-- ── Виртуальный HP босса (бессмертие + счётчик урона) ─────────────
boss_virtual_hp     = boss_virtual_hp or 0    -- текущий виртуальный HP
boss_prev_real_hp   = boss_prev_real_hp or 0    -- реальный HP на предыдущем тике (для дельты)
boss_immortal_handle = boss_immortal_handle or nil -- subscription ID тика бессмертия
boss_last_hp_announce = boss_last_hp_announce or -1 -- чтобы не спамить одинаковыми сообщениями HP
boss_spawn_grace_ticks = boss_spawn_grace_ticks or 0 -- защита от ложной смерти сразу после спавна/смены команды
boss_kill_in_progress = boss_kill_in_progress or false
local aura_stop_internal -- forward declaration (используется до фактического объявления)

local BOSS_OUTFIT = {
    { slot = 4, item = 582 },
    { slot = 5, item = 432 },
    { slot = 6, item = 800 },
}

local ITEM_SLOTS = {0,1,2,3,4,5,6,7}
local SYNC_EVENT = game.const.multiplayer_event_return_agent_set_item

current_boss_player  = current_boss_player or nil
current_boss_agent   = current_boss_agent or nil
current_boss_team    = current_boss_team or nil

-- ── Утилиты ──────────────────────────────────────────────────────

local function strip_agent(agent_id)
    for _, slot in ipairs(ITEM_SLOTS) do
        local item_id = game.op.agent_get_item_slot(agent_id, slot)
        if item_id and item_id >= 0 then
            game.agent_unequip_item(agent_id, item_id)
        end
    end
end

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
    sync_all_slots(agent_id)
end

local function get_boss_name(player_no)
    game.str_store_player_username(13, player_no)
    return game.sreg[13] or ("Игрок #" .. player_no)
end

-- ── Флаг ожидания спавна ─────────────────────────────────────────
-- Когда игрок назначается боссом, выставляем флаг.
-- Сам spawn-хендлер увидит флаг и применит экипировку + телепортацию.
local boss_spawn_pending  = false
-- Флаг смены команды: пока он true, смерть агента при смене команды игнорируется
local boss_changing_team  = false

-- Точка спавна босса (entry point 0 команды 0, либо текущая позиция агента)
local BOSS_SPAWN_ENTRY = 0   -- entry point, куда телепортировать босса при спавне

local function boss_apply_stats(agent_id)
    strip_agent(agent_id)
    dress_boss(agent_id)
    game.agent_equip_item(agent_id, BOSS_WEAPON)
    sync_item(agent_id, 0)
    game.agent_set_hit_points(agent_id, BOSS_REAL_HP, 0)  -- max (0..100 в движке)
    game.agent_set_hit_points(agent_id, BOSS_REAL_HP, 1)  -- cur (absolute)
    game.agent_set_no_death_knock_down_only(agent_id, 1)
    game.agent_set_damage_modifier(agent_id, BOSS_DAMAGE_MOD)
    game.agent_set_speed_modifier(agent_id, BOSS_SPEED_MOD)
    game.agent_set_use_speed_modifier(agent_id, BOSS_USE_SPEED_MOD)

    -- Инициализируем виртуальный HP
    boss_virtual_hp   = BOSS_HP
    boss_prev_real_hp = BOSS_REAL_HP
    boss_last_hp_announce = -1
    boss_spawn_grace_ticks = 25 -- 2.5 сек после спавна игнорируем death-ивенты
    boss_kill_in_progress = false

    -- Запускаем тик бессмертия + синхронизации виртуального HP (если не запущен)
    if not boss_immortal_handle then
        boss_immortal_handle = event_mgr.subscribe("timer_0.1", function()
            if not current_boss_agent then return end
            if not game.agent_is_active(current_boss_agent) then return end
            if not game.agent_is_alive(current_boss_agent) then return end
            local real_hp = game.op.store_agent_hit_points(current_boss_agent, 1) or 0
            if real_hp < 1 then
                game.agent_set_hit_points(current_boss_agent, 1, 1)
                real_hp = 1
            end

            if boss_spawn_grace_ticks > 0 then
                boss_spawn_grace_ticks = boss_spawn_grace_ticks - 1
            end

            -- Держим реальный HP босса у потолка, вся "толщина" — в virtual HP.
            if game.agent_is_alive(current_boss_agent) and game.agent_is_active(current_boss_agent) then
                game.agent_set_hit_points(current_boss_agent, BOSS_REAL_HP, 1)
            end
            boss_prev_real_hp = real_hp
        end)
    end
end

-- Реальный входящий урон по боссу переводим в виртуальный HP
event_mgr.subscribe("ti_on_agent_hit", function()
    if boss_kill_in_progress then return end
    local hit_agent = game.op.store_trigger_param_1()
    if hit_agent ~= current_boss_agent then return end
    if not current_boss_player then return end

    local damage = game.op.store_trigger_param_3() or 0
    if damage <= 0 then return end

    -- Щит смерти работает и для виртуального HP: урон не проходит.
    if ba_shield_active then
        if current_boss_agent and game.agent_is_active(current_boss_agent) and game.agent_is_alive(current_boss_agent) then
            game.agent_set_hit_points(current_boss_agent, BOSS_REAL_HP, 1)
            boss_prev_real_hp = BOSS_REAL_HP
        end
        return
    end

    boss_virtual_hp = math.max(0, boss_virtual_hp - damage)

    if boss_virtual_hp ~= boss_last_hp_announce then
        boss_broadcast_hp(string.format("[BOSS] HP: %d / %d  (урон: -%d)",
            boss_virtual_hp, BOSS_HP, damage))
        boss_last_hp_announce = boss_virtual_hp
    end

    if boss_virtual_hp <= 0 then
        print("[boss] Virtual HP reached 0 - killing boss")
        boss_kill_in_progress = true
        if current_boss_agent and game.agent_is_active(current_boss_agent) then
            game.agent_set_no_death_knock_down_only(current_boss_agent, 0)
        end
        if boss_immortal_handle then
            event_mgr.unsubscribe("timer_0.1", boss_immortal_handle)
            boss_immortal_handle = nil
        end
        if aura_stop_internal then aura_stop_internal(false) end
        game.call_script(game.script.multiplayer_server_slay_player, current_boss_player, 0)
        return
    end

    -- Жесткое бессмертие: пока virtual HP > 0, не даем real HP упасть до смерти.
    if current_boss_agent and game.agent_is_active(current_boss_agent) and game.agent_is_alive(current_boss_agent) then
        game.agent_set_hit_points(current_boss_agent, BOSS_REAL_HP, 1)
        boss_prev_real_hp = BOSS_REAL_HP
    end
end)

-- ── Применить / снять босса ───────────────────────────────────────

local function apply_boss(player_id)
    local agent_id = game.op.player_get_agent_id(player_id)

    current_boss_player = player_id
    current_boss_agent  = nil
    boss_spawn_pending  = true

    -- Перевести игрока в команду босса (команда 0)
    -- Флаг защищает от ложного срабатывания is_wounded==0 при смене команды
    boss_changing_team = true
    game.execOperation("player_set_team_no", player_id, TEAM_BOSS)
    boss_changing_team = false

    -- Если агент уже активен — применяем сразу, иначе ждём спавна
    if agent_id and agent_id >= 0
        and game.agent_is_active(agent_id)
        and game.agent_is_alive(agent_id) then

        current_boss_agent = agent_id
        boss_spawn_pending = false
        boss_apply_stats(agent_id)
    end

    if boss_panel and boss_panel.enable_for then
        boss_panel.enable_for(player_id)
    end
    if on_boss_assigned then on_boss_assigned(player_id) end

    print("[boss] Player", player_id, "agent", tostring(agent_id), "is now BOSS")
    return true
end

local function remove_boss(player_id)
    if not player_id then return end
    local agent_id = game.op.player_get_agent_id(player_id)

    if agent_id and agent_id >= 0 and game.agent_is_active(agent_id) then
        game.agent_set_no_death_knock_down_only(agent_id, 0)
        game.agent_set_damage_modifier(agent_id, 100)
        game.agent_set_speed_modifier(agent_id, 100)
        game.agent_set_use_speed_modifier(agent_id, 100)
        strip_agent(agent_id)
        sync_all_slots(agent_id)
    end

    current_boss_player = nil
    current_boss_agent  = nil
    current_boss_team   = nil
    boss_spawn_pending  = false

    -- Сброс виртуального HP и тика бессмертия
    boss_virtual_hp   = 0
    boss_prev_real_hp = 0
    boss_last_hp_announce = -1
    boss_spawn_grace_ticks = 0
    boss_kill_in_progress = false
    if boss_immortal_handle then
        event_mgr.unsubscribe("timer_0.1", boss_immortal_handle)
        boss_immortal_handle = nil
    end

    if boss_abilities_reset then boss_abilities_reset() end
    if on_boss_removed then on_boss_removed(player_id) end

    print("[boss] Boss removed from player", player_id)
end

-- ── Событие: попадание / смерть босса ────────────────────────────

event_mgr.subscribe("ti_on_agent_killed_or_wounded", function()
    local agent_id   = game.op.store_trigger_param_1()
    local is_wounded = game.op.store_trigger_param_3()

    if agent_id ~= current_boss_agent then return end

    if is_wounded == 1 then return end

    if is_wounded == 0 then
        -- Игнорируем принудительную смерть при смене команды
        if boss_changing_team or boss_spawn_pending or boss_spawn_grace_ticks > 0 then return end

        -- Если виртуальный HP еще есть, это ложная смерть: поднимаем босса обратно.
        if boss_virtual_hp > 0 then
            if current_boss_agent and game.agent_is_active(current_boss_agent) then
                game.agent_set_hit_points(current_boss_agent, BOSS_REAL_HP, 1)
                boss_prev_real_hp = BOSS_REAL_HP
                print("[boss] Death blocked (virtual HP > 0).")
            end
            return
        end

        print("[boss] Boss died!")
        -- Останавливаем тик бессмертия
        if boss_immortal_handle then
            event_mgr.unsubscribe("timer_0.1", boss_immortal_handle)
            boss_immortal_handle = nil
        end
        boss_virtual_hp   = 0
        boss_prev_real_hp = 0
        boss_last_hp_announce = -1
        boss_spawn_grace_ticks = 0
        boss_kill_in_progress = false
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

-- ── Событие: респавн босса ────────────────────────────────────────

event_mgr.subscribe("ti_on_agent_spawn", function()
    local agent_id  = game.op.store_trigger_param_1()
    if not game.agent_is_human(agent_id) then return end

    local player_id = game.op.agent_get_player_id(agent_id)
    if player_id ~= current_boss_player then return end

    current_boss_agent = agent_id
    boss_spawn_pending = false

    boss_apply_stats(agent_id)
    boss_prev_real_hp = BOSS_REAL_HP
    boss_spawn_grace_ticks = 25
    boss_kill_in_progress = false

    -- Лог спавна босса отключён (зарезервировано для будущей логики).
end)

-- ================================================================
--  BOSS AURA — огненное кольцо, следующее за боссом
-- ================================================================
local AURA_SPR_FIRE      = 376
local AURA_FIXED         = 100
local AURA_RADIUS        = 6.0
local AURA_PROP_SPACING  = 2.0
local AURA_PROP_SCALE    = 1
local AURA_LAYERS        = 2
local AURA_LAYER_STEP    = 0.5
local AURA_DAMAGE        = 15
local AURA_DURATION      = 10
local AURA_TICK_ID       = "timer_0.1"

local aura_props         = {}
local aura_active        = false
local aura_ticks_left    = 0      -- секунды (float, убывает по 0.1)
local aura_tick_handle   = nil
local aura_damage_accum  = 0      -- накопленное время для урона раз в секунду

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

local function aura_move_prop(inst, x, y, z_offset)
    game.init_position(10)
    game.position_set_x(10, x * AURA_FIXED)
    game.position_set_y(10, y * AURA_FIXED)
    game.position_set_z(10, 0)
    game.position_set_z_to_ground_level(10)
    local base_z = game.preg[10].o.z
    game.position_set_z(10, (base_z + z_offset) * AURA_FIXED)
    game.prop_instance_animate_to_position(inst, game.preg[10], 60)
end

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

local function aura_calc_count()
    local count = math.floor((2 * math.pi * AURA_RADIUS) / AURA_PROP_SPACING)
    if count < 6 then count = 6 end
    return count
end

local function aura_place_ring(cx, cy)
    local count = aura_calc_count()
    local total_needed = count * AURA_LAYERS

    while #aura_props < total_needed do
        table.insert(aura_props, aura_spawn_prop(cx, cy, 0))
    end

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

aura_stop_internal = function(announce)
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

local function aura_tick()
    if not aura_active then return end

    if not current_boss_agent or not game.agent_is_active(current_boss_agent)
        or not game.agent_is_alive(current_boss_agent) then
        aura_stop_internal(false)
        return
    end

    game.agent_get_position(12, current_boss_agent)
    local bp = game.preg[12]
    local cx = bp.o.x
    local cy = bp.o.y

    -- Двигаем кольцо каждый тик (0.1с)
    aura_place_ring(cx, cy)

    -- Урон раз в секунду
    aura_damage_accum = aura_damage_accum + 0.1
    if aura_damage_accum >= 1.0 then
        aura_damage_accum = aura_damage_accum - 1.0
        aura_damage_players(cx, cy)
    end

    aura_ticks_left = aura_ticks_left - 0.1
    if aura_ticks_left <= 0 then
        aura_stop_internal(true)
    end
end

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
    aura_damage_accum = 0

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

-- Остановка ауры при смерти босса
event_mgr.subscribe("ti_on_agent_killed_or_wounded", function()
    local agent_id   = game.op.store_trigger_param_1()
    local is_wounded = game.op.store_trigger_param_3()
    if is_wounded == 0 and agent_id == current_boss_agent and aura_active then
        aura_stop_internal(false)
    end
end)

-- ── Геттер текущего игрока-босса ─────────────────────────────────
function boss_get_current_player()
    return current_boss_player
end

-- ================================================================
--  BOSS STUN — «Упал-отжался»
-- ================================================================
local STUN_RADIUS   = 20.0
local STUN_DURATION = 15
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

local STUN_ANIM_INTERVAL = 2.4

local function run_stun_anim(target_players, duration_sec, on_finish, interval_override)
    local interval = interval_override or STUN_ANIM_INTERVAL
    local anim_handle
    local elapsed = 0
    local next_play = 0

    local function tick()
        elapsed = elapsed + 0.1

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

        if elapsed >= duration_sec then
            event_mgr.unsubscribe("timer_0.1", anim_handle)
            if on_finish then on_finish() end
        end
    end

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
    ba_start_cooldown("stun")   -- отображение в меню

    game.agent_get_position(12, current_boss_agent)
    local bp = game.preg[12]
    local boss_x = bp.o.x / STUN_FIXED
    local boss_y = bp.o.y / STUN_FIXED

    stun_broadcast(string.format(
        "[Дед] упал отжался! (%d секунд стана)", STUN_DURATION))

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

    run_stun_anim(stunned, STUN_DURATION, function()
        stun_active = false
        print("[boss] Stun anim ended")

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
--  Обработчик команд boss.lua
-- ================================================================
function boss_handle_cmd(player_no, parts)
    local cmd = string.lower(parts[1])

    if cmd == "boss" then
        if not game.player_is_admin(player_no) then
            send_info_msg(player_no, "Недостаточно прав.")
            return true
        end
        if current_boss_player ~= nil then
            send_info_msg(player_no, "[BOSS] Босс уже активен! Сначала /bossoff")
            return true
        end

        -- Открываем 5-минутное окно выбора класса
        bb_start_prep()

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

    if cmd == "bosskill" then
        if not game.player_is_admin(player_no) then
            send_info_msg(player_no, "Недостаточно прав.")
            return true
        end
        if current_boss_player == nil then
            send_info_msg(player_no, "[BOSS] Активного босса нет.")
            return true
        end

        if current_boss_agent and current_boss_agent >= 0
            and game.agent_is_active(current_boss_agent)
            and game.agent_is_alive(current_boss_agent) then
            game.call_script(game.script.multiplayer_server_slay_player, current_boss_player, 0)
        end

        aura_stop_internal(false)
        remove_boss(current_boss_player)

        game.sreg[4] = "[BOSS] Босс принудительно убит и режим снят."
        for p in game.playersIt(true) do
            game.multiplayer_send_string_to_player(
                p, game.const.multiplayer_event_return_admin_chat, 4)
        end
        return true
    end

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

    if cmd == "bossstuntest" then
        if not game.player_is_admin(player_no) then
            send_info_msg(player_no, "Недостаточно прав.")
            return true
        end
        local interval = tonumber(parts[2])
        boss_stun_test(player_no, interval)
        return true
    end

    if cmd == "bossheal" then
        if not game.player_is_admin(player_no) then
            send_info_msg(player_no, "Недостаточно прав.")
            return true
        end
        local target = (current_boss_player ~= nil) and current_boss_player or player_no
        local ok, reason = boss_heal(target)
        if not ok then
            send_info_msg(player_no, "[BOSS] Лечение: " .. tostring(reason))
        end
        return true
    end

    if cmd == "bossdash" then
        if not game.player_is_admin(player_no) then
            send_info_msg(player_no, "Недостаточно прав.")
            return true
        end
        local target = (current_boss_player ~= nil) and current_boss_player or player_no
        local ok, reason = boss_dash(target)
        if not ok then
            send_info_msg(player_no, "[BOSS] Рывок: " .. tostring(reason))
        end
        return true
    end

    if cmd == "bossberserk" then
        if not game.player_is_admin(player_no) then
            send_info_msg(player_no, "Недостаточно прав.")
            return true
        end
        local target = (current_boss_player ~= nil) and current_boss_player or player_no
        local ok, reason = boss_berserk(target)
        if not ok then
            send_info_msg(player_no, "[BOSS] Берсерк: " .. tostring(reason))
        end
        return true
    end

    if cmd == "bossshield" then
        if not game.player_is_admin(player_no) then
            send_info_msg(player_no, "Недостаточно прав.")
            return true
        end
        local target = (current_boss_player ~= nil) and current_boss_player or player_no
        local ok, reason = boss_death_shield(target)
        if not ok then
            send_info_msg(player_no, "[BOSS] Щит: " .. tostring(reason))
        end
        return true
    end

    if cmd == "bosssolo" then
        if not game.player_is_admin(player_no) then
            send_info_msg(player_no, "Недостаточно прав.")
            return true
        end

        if current_boss_player ~= nil and current_boss_player ~= player_no then
            remove_boss(current_boss_player)
        end

        if current_boss_player ~= player_no then
            local ok, reason = apply_boss(player_no)
            if not ok then
                send_info_msg(player_no, "[BOSSSOLO] Не удалось: " .. tostring(reason))
                return true
            end
        end

        if boss_abilities_reset then boss_abilities_reset() end

        if boss_panel and boss_panel.send_menu then
            boss_panel.send_menu(player_no)
        end

        send_info_msg(player_no, "[BOSSSOLO] Режим тестирования активен! Кулдауны сброшены. Кнопка B = панель способностей.")
        print(string.format("[boss] BOSSSOLO activated for player=%d", player_no))
        return true
    end

    return false
end

print("[boss_all] Part 3 (boss) loaded.")



-- ================================================================
-- ================================================================
--  ЧАСТЬ 4: BOSS BATTLE
-- ================================================================
-- ================================================================

-- ================================================================
--  boss_battle — Режим «Битва с Боссом» (TDM)
--
--  Команда 0 = Босс, Команда 1 = Охотники
--
--  Жизненный цикл:
--    [Старт карты]
--      → Команда 0 получает BIG_RESPAWN (никто не может там заспавниться)
--      → Все игроки идут в команду 1
--
--    /bossstart  (только админ)
--      → Все активные → команда 1
--      → Рандомный игрок → команда 0  (он становится БОССОМ)
--      → Боссу сразу: большой HP, экипировка, оружие, модификаторы
--      → Команде 0: на BOSS_SPAWN_WINDOW сек убираем BIG_RESPAWN
--        (чтобы босс заспавнился), потом возвращаем BIG_RESPAWN
--
--    Во время раунда:
--      → Новые игроки → принудительно команда 1 (наблюдают/выбирают класс)
--      → Босс умер → «Охотники победили!», раунд завершён
--
--    /bossbattlestop   — остановить раунд вручную
--    /bossbattlereset  — полный сброс (все → команда 1, нормальный респавн)
-- ================================================================

local TEAM_BOSS    = 0
local TEAM_PLAYERS = 1

-- ── Параметры босса ───────────────────────────────────────────────
local BB_BOSS_HP         = 5000
local BB_BOSS_DAMAGE_MOD = 200
local BB_BOSS_SPEED_MOD  = 130
local BB_BOSS_USE_SPEED_MOD = 180
local BB_BOSS_WEAPON     = 138

local BB_BOSS_OUTFIT = {
    [4] = 582,
    [5] = 432,
    [6] = 800,
}

local BB_ITEM_SLOTS = { 0, 1, 2, 3, 4, 5, 6, 7 }
local BB_SYNC_EVENT = game.const.multiplayer_event_return_agent_set_item

-- ── Параметры времени ─────────────────────────────────────────────
-- Задержка выпуска босса после /go — управляется из main.lua через bb_set_boss_release_delay().
local bb_boss_release_delay = 60

function bb_set_boss_release_delay(secs)
    bb_boss_release_delay = secs
end

-- ── Состояние ─────────────────────────────────────────────────────
local bb_active        = false
local bb_boss_player   = nil
local bb_boss_agent    = nil
-- bb_prep_phase: /start выполнен, все сидят в коробках, ждут /go
local bb_prep_phase    = false
-- bb_round_started: /go выполнен, охотники выпущены, идёт бой
local bb_round_started = false
local bb_solo_mode     = false

-- ── Утилиты ──────────────────────────────────────────────────────

local function bb_broadcast(msg)
    game.sreg[4] = msg
    for p in game.playersIt(true) do
        game.multiplayer_send_string_to_player(
            p, game.const.multiplayer_event_return_admin_chat, 4)
    end
end

local function bb_strip(agent_id)
    for _, slot in ipairs(BB_ITEM_SLOTS) do
        local item = game.op.agent_get_item_slot(agent_id, slot)
        if item and item >= 0 then
            game.agent_unequip_item(agent_id, item)
        end
    end
end

local function bb_sync_all(agent_id)
    for _, slot in ipairs(BB_ITEM_SLOTS) do
        local item = game.op.agent_get_item_slot(agent_id, slot)
        if item and item >= 0 then
            for p in game.playersIt(true) do
                game.execOperation("multiplayer_send_3_int_to_player",
                    p, BB_SYNC_EVENT, agent_id, item, slot)
            end
        end
    end
end

local function bb_apply_boss_stats(agent_id)
    bb_strip(agent_id)
    for slot, item_id in pairs(BB_BOSS_OUTFIT) do
        game.agent_equip_item(agent_id, item_id)
    end
    game.agent_equip_item(agent_id, BB_BOSS_WEAPON)
    bb_sync_all(agent_id)

    game.agent_set_hit_points(agent_id, BB_BOSS_HP, 0)
    game.agent_set_hit_points(agent_id, BB_BOSS_HP, 1)
    game.agent_set_damage_modifier(agent_id, BB_BOSS_DAMAGE_MOD)
    game.agent_set_speed_modifier(agent_id, BB_BOSS_SPEED_MOD)
    game.agent_set_use_speed_modifier(agent_id, BB_BOSS_USE_SPEED_MOD)

    print(string.format("[boss_battle] Boss stats applied: agent=%d hp=%d", agent_id, BB_BOSS_HP))
end

-- ── Старт / стоп раунда ──────────────────────────────────────────

-- ── bb_start_prep: вызывается из /boss (Часть 3) ─────────────────
-- Снимает блокировки спавна и командной защиты без запуска полного
-- boss_battle раунда. Позволяет игрокам заспавниться и выбрать команду.
bb_start_prep = function()
    if bb_active then return end   -- уже идёт полноценный раунд — не трогаем
    bb_solo_mode = true            -- отключить блокировки входа/спавна/команд
    print("[boss_battle] bb_start_prep: solo_mode enabled for /boss command")
end

-- ── Старт раунда (/start) ────────────────────────────────────────

local function bb_start_round()
    if bb_active then return false, "already_active" end

    -- Собираем ВСЕХ активных игроков (включая спектаторов)
    local players = {}
    for p in game.playersIt(true) do
        if game.player_is_active(p) then
            table.insert(players, p)
        end
    end

    if #players < 2 then return false, "not_enough_players" end

    -- Рандомно выбираем босса
    local boss_player = players[math.random(1, #players)]

    bb_boss_player  = boss_player
    bb_boss_agent   = nil
    bb_active       = true
    bb_prep_phase   = true    -- фаза подготовки: все в коробках, ждут /go
    bb_round_started = false  -- бой ещё не начат

    -- Всех охотников → команда 1
    for _, p in ipairs(players) do
        if p ~= boss_player then
            game.execOperation("player_set_team_no", p, TEAM_PLAYERS)
        end
    end

    -- Босса назначаем через apply_boss — она инициализирует current_boss_player,
    -- виртуальный HP, тик бессмертия, экипировку и кнопку B.
    apply_boss(boss_player)
    -- apply_boss уже вызывает on_boss_assigned и boss_panel.enable_for внутри,
    -- поэтому дублировать их не нужно.

    game.str_store_player_username(13, boss_player)
    local boss_name = game.sreg[13] or ("Игрок #" .. boss_player)
    bb_broadcast(string.format(
        "[BOSS BATTLE] Раунд начат! Босс: %s. Все в коробках — ждите команду /go!", boss_name))

    print(string.format("[boss_battle] Prep phase started. Boss = player %d (%s)",
        boss_player, tostring(boss_name)))
    return true
end

-- ── Публичная функция: вызывается из main.lua при /go ─────────────
-- Телепортирует охотников на go_x/go_y, через delay_sec — босса туда же.
function bb_release_players(go_x, go_y, boss_delay_sec)
    if not bb_active or not bb_prep_phase then return false end

    bb_prep_phase    = false
    bb_round_started = true

    -- Телепортируем охотников (команда 1) на стартовую позицию
    for p in game.playersIt(true) do
        if game.player_is_active(p) and p ~= bb_boss_player then
            local ag = game.op.player_get_agent_id(p)
            if ag and ag >= 0 and game.agent_is_active(ag) and game.agent_is_alive(ag) then
                game.init_position(31)
                game.position_set_x(31, go_x * 100)
                game.position_set_y(31, go_y * 100)
                game.position_set_z(31, 0)
                game.position_set_z_to_ground_level(31)
                game.agent_set_position(ag, 31)
            end
        end
    end

    bb_broadcast(string.format(
        "[BOSS BATTLE] Охотники выпущены! Босс выйдет через %d секунд...", boss_delay_sec))

    -- Через boss_delay_sec телепортируем босса
    timeoutAdd(boss_delay_sec * 1000, function()
        if not bb_active then return end
        if not bb_boss_player then return end
        local ag = game.op.player_get_agent_id(bb_boss_player)
        if not ag or ag < 0 or not game.agent_is_active(ag) or not game.agent_is_alive(ag) then return end
        game.init_position(31)
        game.position_set_x(31, go_x * 100)
        game.position_set_y(31, go_y * 100)
        game.position_set_z(31, 0)
        game.position_set_z_to_ground_level(31)
        game.agent_set_position(ag, 31)
        bb_broadcast("[BOSS BATTLE] Босс выпущен! Битва началась!")
        print("[boss_battle] Boss released to play field.")
    end)

    print(string.format("[boss_battle] Players released. Boss release in %ds.", boss_delay_sec))
    return true
end

local function bb_stop_round(reason)
    if not bb_active then return end

    bb_active        = false
    bb_round_started = false
    bb_prep_phase    = false

    -- Сбрасываем стату агента босса
    if bb_boss_agent and game.agent_is_active(bb_boss_agent) then
        game.agent_set_damage_modifier(bb_boss_agent, 100)
        game.agent_set_speed_modifier(bb_boss_agent, 100)
        game.agent_set_use_speed_modifier(bb_boss_agent, 100)
    end

    if on_boss_removed then on_boss_removed(bb_boss_player) end

    bb_boss_player = nil
    bb_boss_agent  = nil

    -- Всех живых → спектаторы (ждут следующего /bossstart)
    for p in game.playersIt(true) do
        if game.player_is_active(p) then
            local agent_id = game.op.player_get_agent_id(p)
            if agent_id and agent_id >= 0 and game.agent_is_active(agent_id) then
                game.call_script(game.script.multiplayer_server_slay_player, p, 0)
            end
            game.call_script(game.script.multiplayer_server_spec_player, p)
        end
    end

    bb_broadcast(reason or "[BOSS BATTLE] Раунд завершён.")
    print("[boss_battle] Round stopped: " .. tostring(reason))
end

local function bb_reset()
    bb_active        = false
    bb_round_started = false
    bb_prep_phase    = false

    -- Уведомляем main.lua что босс снят
    if on_boss_removed then on_boss_removed(bb_boss_player) end

    bb_boss_player   = nil
    bb_boss_agent    = nil

    -- Сбрасываем current_boss_player (из части 3)
    if current_boss_player ~= nil then
        if on_boss_removed then on_boss_removed(current_boss_player) end
        current_boss_player = nil
    end
    current_boss_agent = nil

    -- Сбрасываем все способности/бафы босса
    if boss_abilities_reset then boss_abilities_reset() end

    -- Всех → спектаторы (ждут /bossstart)
    for p in game.playersIt(true) do
        if game.player_is_active(p) then
            local agent_id = game.op.player_get_agent_id(p)
            if agent_id and agent_id >= 0 and game.agent_is_active(agent_id) then
                -- Сбрасываем модификаторы агента
                game.agent_set_damage_modifier(agent_id, 100)
                game.agent_set_speed_modifier(agent_id, 100)
                game.agent_set_use_speed_modifier(agent_id, 100)
                game.call_script(game.script.multiplayer_server_slay_player, p, 0)
            end
            game.call_script(game.script.multiplayer_server_spec_player, p)
        end
    end

    -- Сбрасываем классы охотников (вызывается из main.lua через classes.reset_all)
    if classes and classes.reset_all then classes.reset_all() end

    bb_broadcast("[BOSS BATTLE] Режим сброшен. Ждите /bossstart.")
    print("[boss_battle] Reset complete.")
end

-- ── Инициализация при старте миссии ──────────────────────────────
-- Все игроки сразу в спектаторах — спавн заблокирован до /bossstart.

event_mgr.subscribe("ti_before_mission_start", function()
    bb_active        = false
    bb_prep_phase    = false
    bb_round_started = false
    bb_boss_player   = nil
    bb_boss_agent    = nil
    print("[boss_battle] Mission start: waiting for /start")
end)

-- ── Новый игрок → принудительно в спектаторы если раунд не идёт ──

event_mgr.subscribe("ti_server_player_joined", function()
    local player_no = game.op.store_trigger_param_1()
    if not game.player_is_active(player_no) then return end
    if bb_solo_mode then return end
    if not bb_active then
        game.call_script(game.script.multiplayer_server_spec_player, player_no)
        game.sreg[15] = "Раунд ещё не начался. Ожидайте /start."
        game.multiplayer_send_string_to_player(
            player_no, game.const.multiplayer_event_show_server_message, 15)
    end
end)

-- ── Спавн агента ─────────────────────────────────────────────────
-- Если раунд не начат — убиваем и кидаем в спектаторы (как в eventR.lua).
-- Если босс — применяем стату.

event_mgr.subscribe("ti_on_agent_spawn", function()
    local agent_id = game.op.store_trigger_param_1()
    if not game.agent_is_human(agent_id)  then return end
    if game.agent_is_non_player(agent_id) then return end

    local player_id = game.op.agent_get_player_id(agent_id)
    if not player_id or player_id < 0 then return end

    -- Блокируем спавн если раунд вообще не начат
    if (not bb_solo_mode) and (not bb_active) then
        game.call_script(game.script.multiplayer_server_slay_player, player_id, 0)
        game.call_script(game.script.multiplayer_server_spec_player, player_id)
        game.sreg[15] = "Раунд ещё не начался. Ожидайте /start."
        game.multiplayer_send_string_to_player(
            player_id, game.const.multiplayer_event_show_server_message, 15)
        return
    end

    -- В фазе подготовки (bb_prep_phase) и в бою (bb_round_started) спавн разрешён.
    -- Игрок спавнится там, куда его ставит движок (entry point команды) — это и есть коробка.

    -- Если это босс — применяем стату. Телепорта нет: движок сам ставит на entry point команды 0.
    if bb_active and player_id == bb_boss_player then
        bb_boss_agent = agent_id
        bb_apply_boss_stats(agent_id)
        print(string.format("[boss_battle] Boss spawned: agent=%d player=%d", agent_id, player_id))
        return
    end

    -- Охотник без класса — напоминание (только не боссу)
    if player_id ~= bb_boss_player
        and not (boss_get_current_player and player_id == boss_get_current_player())
        and classes and classes.get and not classes.get(player_id) then
        game.sreg[15] = "Выберите класс (кнопка B)."
        game.multiplayer_send_string_to_player(
            player_id, game.const.multiplayer_event_show_server_message, 15)
    end
end)

-- Защита команд:
-- 1) обычные игроки не могут быть в команде босса
-- 2) босс не может уйти в команду игроков
-- В solo-режиме защита отключена.
event_mgr.subscribe("timer_1", function()
    if bb_solo_mode then return end

    -- Раунд не активен — никто не должен быть в игровой команде.
    -- Принудительно возвращаем всех не-спектаторов обратно в спектаторы.
    if not bb_active then
        for p in game.playersIt(true) do
            if game.player_is_active(p) then
                local team = game.op.player_get_team_no(p)
                if team ~= game.const.multi_team_spectator then
                    local ag = game.op.player_get_agent_id(p)
                    if ag and ag >= 0 and game.agent_is_active(ag) then
                        game.call_script(game.script.multiplayer_server_slay_player, p, 0)
                    end
                    game.execOperation("player_set_team_no", p, game.const.multi_team_spectator)
                    game.call_script(game.script.multiplayer_server_spec_player, p)
                    send_info_msg(p, "Раунд ещё не начался. Ожидайте /start.")
                end
            end
        end
        return
    end

    if bb_active and bb_boss_player ~= nil then
        for p in game.playersIt(true) do
            if game.player_is_active(p) then
                local team = game.op.player_get_team_no(p)
                if p == bb_boss_player then
                    if team ~= TEAM_BOSS then
                        -- Босс пытается уйти в чужую команду → обратно в TEAM_BOSS
                        game.execOperation("player_set_team_no", p, TEAM_BOSS)
                        send_info_msg(p, "[BOSS BATTLE] Босс не может покинуть свою команду.")
                    end
                else
                    if team == TEAM_BOSS then
                        -- Охотник пытается зайти в команду босса → в спектаторы
                        local ag = game.op.player_get_agent_id(p)
                        if ag and ag >= 0 and game.agent_is_active(ag) then
                            game.call_script(game.script.multiplayer_server_slay_player, p, 0)
                        end
                        game.execOperation("player_set_team_no", p, game.const.multi_team_spectator)
                        game.call_script(game.script.multiplayer_server_spec_player, p)
                        send_info_msg(p, "[BOSS BATTLE] Команда босса закрыта. Вы переведены в зрители.")
                    end
                end
            end
        end
    end

    if current_boss_player ~= nil then
        for p in game.playersIt(true) do
            if game.player_is_active(p) then
                local team = game.op.player_get_team_no(p)
                if p == current_boss_player then
                    if team ~= TEAM_BOSS then
                        game.execOperation("player_set_team_no", p, TEAM_BOSS)
                        send_info_msg(p, "[BOSS] Босс не может покинуть свою команду.")
                    end
                else
                    if team == TEAM_BOSS then
                        -- Охотник пытается зайти в команду босса → в спектаторы
                        local ag = game.op.player_get_agent_id(p)
                        if ag and ag >= 0 and game.agent_is_active(ag) then
                            game.call_script(game.script.multiplayer_server_slay_player, p, 0)
                        end
                        game.execOperation("player_set_team_no", p, game.const.multi_team_spectator)
                        game.call_script(game.script.multiplayer_server_spec_player, p)
                        send_info_msg(p, "[BOSS] Команда босса закрыта. Вы переведены в зрители.")
                    end
                end
            end
        end
    end
end)

-- ── Смерть агента: если умер босс — раунд завершается ────────────

event_mgr.subscribe("ti_on_agent_killed_or_wounded", function()
    local agent_id   = game.op.store_trigger_param_1()
    local is_wounded = game.op.store_trigger_param_3()

    if not bb_active then return end
    if agent_id ~= bb_boss_agent then return end

    if is_wounded == 1 then
        -- Показываем HP в чат
        local hp_cur = game.op.store_agent_hit_points(agent_id, 1) or 0
        local hp_max = game.op.store_agent_hit_points(agent_id, 0) or BB_BOSS_HP
        boss_broadcast_hp(string.format("[BOSS] HP: %d / %d", hp_cur, hp_max))
        return
    end

    -- is_wounded == 0 → босс умер
    print("[boss_battle] Boss died! Hunters win.")
    bb_stop_round("[BOSS BATTLE] Босс повержен! Охотники победили!")
end)

-- ── Обработчик команд ────────────────────────────────────────────

function boss_battle_handle_cmd(player_no, parts)
    local cmd = string.lower(parts[1])

    if cmd == "bossstart" or cmd == "start" then
        if not game.player_is_admin(player_no) then
            send_info_msg(player_no, "Недостаточно прав.")
            return true
        end
        local ok, reason = bb_start_round()
        if not ok then
            if reason == "already_active" then
                send_info_msg(player_no, "[BOSS BATTLE] Раунд уже идёт. Сначала /bossbattlestop")
            elseif reason == "not_enough_players" then
                send_info_msg(player_no, "[BOSS BATTLE] Нужно минимум 2 активных игрока.")
            end
        end
        return true
    end

    if cmd == "bossbattlestop" then
        if not game.player_is_admin(player_no) then
            send_info_msg(player_no, "Недостаточно прав.")
            return true
        end
        if not bb_active then
            send_info_msg(player_no, "[BOSS BATTLE] Раунд не активен.")
            return true
        end
        bb_stop_round("[BOSS BATTLE] Раунд остановлен администратором.")
        return true
    end

    if cmd == "bossbattlereset" or cmd == "r" then
        if not game.player_is_admin(player_no) then
            send_info_msg(player_no, "Недостаточно прав.")
            return true
        end
        bb_reset()
        return true
    end

    if cmd == "solo" then
        if not game.player_is_admin(player_no) then
            send_info_msg(player_no, "Недостаточно прав.")
            return true
        end
        bb_solo_mode = not bb_solo_mode
        if bb_solo_mode then
            bb_broadcast("[BOSS BATTLE] SOLO MODE: блокировки входа/спавна и ограничение команд отключены.")
        else
            bb_broadcast("[BOSS BATTLE] SOLO MODE: выключен. Блокировки и защита команд снова активны.")
        end
        return true
    end

    -- /solo1 — запустить тест: вы Босс (solo-режим, один игрок)
    -- /solo2 — запустить тест: вы Охотник (solo-режим, один игрок)
    if cmd == "solo1" or cmd == "solo2" then
        if not game.player_is_admin(player_no) then
            send_info_msg(player_no, "Недостаточно прав.")
            return true
        end
        if bb_active then
            send_info_msg(player_no, "[SOLO] Сначала сбрось текущий раунд: /r")
            return true
        end

        local want_boss = (cmd == "solo1")

        -- Включаем solo-режим: без блокировок и командных ограничений
        bb_solo_mode     = true
        bb_active        = true
        bb_prep_phase    = false
        bb_round_started = true

        if want_boss then
            -- Используем apply_boss из Части 3 — она инициализирует current_boss_player,
            -- current_boss_agent, виртуальный HP, тик бессмертия, экипировку и кнопку B.
            bb_boss_player = player_no
            bb_boss_agent  = nil
            apply_boss(player_no)
            send_info_msg(player_no, "[SOLO1] Вы — БОСС. Способности доступны (кнопка B). Раунд начат!")
            print(string.format("[boss_battle] SOLO1: player=%d is BOSS", player_no))
        else
            -- Охотник: просто переводим в TEAM_PLAYERS и разблокируем способности
            bb_boss_player = nil
            bb_boss_agent  = nil
            game.execOperation("player_set_team_no", player_no, TEAM_PLAYERS)
            if classes and classes.set_abilities_locked then
                classes.set_abilities_locked(false)
            end
            send_info_msg(player_no, "[SOLO2] Вы — ОХОТНИК. Выберите класс (кнопка B). Раунд начат!")
            print(string.format("[boss_battle] SOLO2: player=%d is HUNTER", player_no))
        end

        bb_broadcast(string.format("[BOSS BATTLE] СОЛО-ТЕСТ запущен (%s).",
            want_boss and "вы — Босс" or "вы — Охотник"))
        return true
    end

    return false
end

-- ── Публичные геттеры ─────────────────────────────────────────────

function bb_is_active()
    return bb_active
end

function bb_get_boss_player()
    return bb_boss_player
end

print("[boss_all] Part 4 (boss_battle) loaded.")
print("[boss_all] All parts loaded successfully!")