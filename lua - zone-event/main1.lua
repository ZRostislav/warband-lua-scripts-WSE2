lanes = require "lanes".configure()
require "util"
require "event_mgr"
local outfit = require "outfit"
require "eventR"
require "firezone"
require "boss"
require "chest_bot"

-- ================================================================
--  Переопределяем send_info_msg
-- ================================================================
function send_info_msg(player_no, msg)
    game.sreg[15] = msg
    game.multiplayer_send_string_to_player(
        player_no,
        game.const.multiplayer_event_show_server_message,
        15
    )
end

local dead_players = {}

-- ================================================================
--  Режим Event (ГЛОБАЛЬНАЯ переменная — видна в eventR.lua!)
-- ================================================================
event_mode = true   -- намеренно global (без local)

local function broadcast(msg)
    game.sreg[4] = msg
    for p in game.playersIt(true) do
        game.multiplayer_send_string_to_player(p, game.const.multiplayer_event_return_admin_chat, 4)
    end
end

-- ================================================================

function game.OnChatMessageReceived(player_no, is_team_chat, msg)
    if not game.player_is_active(player_no) then return end
    if not starts_with(msg, "/") then return end

    local parts = extractTable(msg:sub(2))
    if #parts == 0 then return end

    local cmd = string.lower(parts[1])

    -- ── /event — только для админов, работает всегда ─────────────────────────
    if cmd == "event" then
        if not game.player_is_admin(player_no) then
            send_info_msg(player_no, "Недостаточно прав.")
            return true
        end

        event_mode = not event_mode

        if event_mode then
            reset_chests()
            freeze_all_players()
            broadcast("[EVENT] Режим события выключен. Используйте /skin для смены одежды.")
        else
            unfreeze_all_players()
            broadcast("[EVENT]  Режим события включён! Используйте /skin для смены одежды.")
        end
        return true
    end

    -- ── /fire — запустить огненную зону ──────────────────────────────────────
    if cmd == "fire" then
        return firezone_cmd_fire(player_no)
    end

    -- ── /firestop — остановить огненную зону ─────────────────────────────────
    if cmd == "firestop" then
        return firezone_cmd_firestop(player_no)
    end

    -- ── /skin — доступна всегда ───────────────────────────────────────────────
    if cmd == "skin" then
        local ok, reason = outfit.apply_to_player(player_no)
        if ok then
            send_info_msg(player_no, "Одежда изменена.")
        elseif reason == "spectator" then
            send_info_msg(player_no, "Сначала выйдите из режима наблюдателя.")
        elseif reason == "no_agent" then
            send_info_msg(player_no, "Команда доступна только живому персонажу.")
        else
            send_info_msg(player_no, "Не удалось сменить одежду.")
        end
        return true
    end

    -- ── /wtest — тест оружия (доступна всегда для админов) ───────────────────
    if cmd == "wtest" then
        return weapon_test_handle(player_no, parts)
    end

    -- ── /anim <id> — тест анимации на себе (только для админов) ─────────────
    if cmd == "anim" then
        if not game.player_is_admin(player_no) then
            send_info_msg(player_no, "Недостаточно прав.")
            return true
        end
        local anim_id = tonumber(parts[2])
        if not anim_id then
            send_info_msg(player_no, "Использование: /anim <id>  Примеры падений: 428 429 430 431 432 433")
            return true
        end
        local agent_id = game.op.player_get_agent_id(player_no)
        if not agent_id or agent_id < 0 or not game.agent_is_active(agent_id) then
            send_info_msg(player_no, "[ANIM] Нет активного агента.")
            return true
        end
        -- channel 0 = нижняя часть тела (whole), 1 = верхняя часть тела
        game.execOperation("agent_set_animation", agent_id, math.floor(anim_id), 0)
        send_info_msg(player_no, string.format("[ANIM] id=%d на agent=%d", math.floor(anim_id), agent_id))
        print(string.format("[anim_test] player=%d agent=%d anim_id=%d", player_no, agent_id, math.floor(anim_id)))
        return true
    end

    -- ── /animall <id> — тест анимации на всех игроках (только для админов) ──
    if cmd == "animall" then
        if not game.player_is_admin(player_no) then
            send_info_msg(player_no, "Недостаточно прав.")
            return true
        end
        local anim_id = tonumber(parts[2])
        if not anim_id then
            send_info_msg(player_no, "Использование: /animall <id>")
            return true
        end
        local count = 0
        for p in game.playersIt(true) do
            if game.player_is_active(p) then
                local ag = game.op.player_get_agent_id(p)
                if ag and ag >= 0 and game.agent_is_active(ag) and game.agent_is_alive(ag) then
                    game.execOperation("agent_set_animation", ag, math.floor(anim_id), 0)
                    count = count + 1
                end
            end
        end
        send_info_msg(player_no, string.format("[ANIM] id=%d → %d игроков", math.floor(anim_id), count))
        return true
    end

    -- ── В режиме Event все остальные команды заблокированы ───────────────────
    if event_mode then
        send_info_msg(player_no, "[EVENT] Команда недоступна.")
        return true
    end

    if boss_handle_cmd(player_no, parts) then return true end

    -- ── Обычные команды (только вне event_mode) ───────────────────────────────

    if cmd == "test" then
        if not game.player_is_admin(player_no) then return true end
        send_info_msg(player_no, "Тестовая команда работает!")
        return true
    end

    if cmd == "msg1" then
        if not game.player_is_admin(player_no) then return true end
        broadcast("Всем Привет! Рад что вы решили посетить мой Ивент! Надеюсь вам понравится :)")
        return true
    end

    if cmd == "msg2" then
        if not game.player_is_admin(player_no) then return true end
        broadcast("Попрошу все уважать друг друга. Давай обойдемся без негатива, это Фан-Ивент")
        return true
    end

    if cmd == "msg3" then
        if not game.player_is_admin(player_no) then return true end
        broadcast("Правила простые: 1) Запрещенно тимерство 2) Запрещенно читерство")
        return true
    end

    if cmd == "msg4" then
        if not game.player_is_admin(player_no) then return true end
        broadcast("Будет 10 раундов + 1 Раунд Сюрприз! Так что дождитесь, всем удачной игры! Запускаю карту через 5 секунд!")
        return true
    end

    if cmd == "resetloot" then
        if not game.player_is_admin(player_no) then return true end
        reset_chests()
        broadcast("[LOOT] Сундуки сброшены, появятся через 5 секунд.")
        return true
    end

    if cmd == "start" then
        if not game.player_is_admin(player_no) then return true end
        unfreeze_all_players()
        broadcast("Игра началась!")
        return true
    end

    if cmd == "restart" then
        if not game.player_is_admin(player_no) then return true end
        dead_players = {}
        firezone_stop()
        reset_chests()
        broadcast("Перезапуск игры! Сундуки сброшены, появятся через 5 секунд.")
        return true
    end
end

-- ================================================================
--  Клавиши V и B — абилки босса
--
--  V → Стан "Упал-отжался" (boss_stun_activate из boss.lua)
--  B → Огненная аура вокруг босса (aura_start из boss.lua)
--
--  Клиент отправляет:
--    V: multiplayer_event_send_player_action + player_action_key_v (=17)
--    B: multiplayer_event_send_player_action + player_action_key_b (=18)
--
--  Для активации клиент должен получить:
--    multiplayer_send_2_int_to_player(p, multiplayer_event_return_mod_variable,
--        mod_variable_enable_custom_action_v=50, 1)   -- для V
--    multiplayer_send_2_int_to_player(p, multiplayer_event_return_mod_variable,
--        mod_variable_enable_custom_action_b=51, 1)   -- для B
-- ================================================================

local PLAYER_ACTION_KEY_V                  = 17   -- player_action_key_v
local PLAYER_ACTION_KEY_B                  = 18   -- player_action_key_b
local MOD_VAR_ENABLE_ACTION_V              = 50   -- mod_variable_enable_custom_action_v
local MOD_VAR_ENABLE_ACTION_B              = 51   -- mod_variable_enable_custom_action_b
local MULTIPLAYER_EVENT_SEND_PLAYER_ACTION = game.const.multiplayer_event_send_player_action
local MULTIPLAYER_EVENT_RETURN_MOD_VAR     = game.const.multiplayer_event_return_mod_variable

-- ── Включить клавиши B и N у конкретного игрока ──────────────────
local function enable_boss_keys_for_player(player_no)
    game.execOperation("multiplayer_send_2_int_to_player",
        player_no,
        MULTIPLAYER_EVENT_RETURN_MOD_VAR,
        MOD_VAR_ENABLE_ACTION_V,
        1)
    game.execOperation("multiplayer_send_2_int_to_player",
        player_no,
        MULTIPLAYER_EVENT_RETURN_MOD_VAR,
        MOD_VAR_ENABLE_ACTION_B,
        1)
end

-- ── Включить клавиши B и N у всех онлайн-игроков ─────────────────
local function enable_boss_keys_for_all()
    for p in game.playersIt(true) do
        enable_boss_keys_for_player(p)
    end
end

-- ── При входе нового игрока — включаем ему обе клавиши ───────────
event_mgr.subscribe("ti_server_player_joined", function()
    local player_no = game.op.store_trigger_param_1()
    if not game.player_is_active(player_no) then return end
    enable_boss_keys_for_player(player_no)
end)

-- ── Перехват серверного скрипта game_receive_network_message ──────
-- hookScript вызывается ДО оригинального скрипта.
-- Параметры: param1=player_no, param2=event_type, param3=action_type
game.hookScript(game.script.game_receive_network_message, function(player_no, event_type, action_type)
    if event_type ~= MULTIPLAYER_EVENT_SEND_PLAYER_ACTION then return end
    if not game.player_is_active(player_no) then return end

    -- ── V → Стан "Упал-отжался" ───────────────────────────────────
    if action_type == PLAYER_ACTION_KEY_V then
        if player_no ~= boss_get_current_player() and not game.player_is_admin(player_no) then
            send_info_msg(player_no, "[BOSS] Только босс может использовать стан.")
            return
        end
        local ok, reason = boss_stun_activate(player_no)
        if not ok then
            if reason == "cooldown" then
                send_info_msg(player_no, "[ДЕД] Способность ещё на перезарядке!")
            elseif reason == "no_boss" then
                send_info_msg(player_no, "[ДЕД] Нет активного живого босса.")
            end
        end
        return
    end

    -- ── B → Огненная аура ─────────────────────────────────────────
    if action_type == PLAYER_ACTION_KEY_B then
        if player_no ~= boss_get_current_player() and not game.player_is_admin(player_no) then
            send_info_msg(player_no, "[BOSS] Только босс может активировать ауру.")
            return
        end
        local ok, reason = aura_start()
        if not ok then
            if reason == "already_active" then
                send_info_msg(player_no, "[BOSS AURA] Аура уже активна.")
            elseif reason == "no_boss" then
                send_info_msg(player_no, "[BOSS AURA] Нет активного живого босса.")
            end
        end
        return
    end
end)

-- ── Активируем клавиши B и N для всех уже подключённых игроков ───
-- (на случай если мод перезагрузился во время игры)
enable_boss_keys_for_all()
print("[main] Boss keys B/N handler registered.")