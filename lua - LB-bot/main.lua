-- ================================================================
--  MAIN — Escort Mode
--  Napoleonic Wars / Mount & Blade Warband (WSE2)
-- ================================================================

lanes = require "lanes".configure()
require "util"
require "event_mgr"
require "timeout"
require "escort"
require "chat"
require "block_tab"

if escort_init then
    escort_init()
end


-- ================================================================
--  Единственный хук на game_receive_network_message.
--  Все модули, которым нужна обработка сетевых сообщений,
--  регистрируют свою функцию здесь, а не создают отдельный hookScript.
-- ================================================================
-- Диагностика: проверяем значение константы на старте.
-- Если nil — событие называется иначе в этой сборке NW.
do
    local ev = game.const.multiplayer_event_draw_this_round
    print(string.format("[main] multiplayer_event_draw_this_round = %s",
        ev ~= nil and tostring(ev) or "NIL — константа не найдена!"))
    if game.script and game.script.game_receive_network_message then
        print("[main] game_receive_network_message hook: WILL install")
    else
        print("[main] WARN: game_receive_network_message not accessible via game.script!")
    end
end

if game.script and game.script.game_receive_network_message then
    local EV_SEND_PLAYER_ACTION = game.const.multiplayer_event_send_player_action
    local EV_DRAW_THIS_ROUND    = game.const.multiplayer_event_draw_this_round

    game.hookScript(game.script.game_receive_network_message,
        function(player_no, event_type, action_type, arg4, arg5)

            -- Конец раунда: сервер шлёт это событие себе (player_no=0) из
            -- module_mission_templates.py. Маршрутизируем в escort-модуль.
            if event_type == EV_DRAW_THIS_ROUND then
                if escort_on_round_end then
                    escort_on_round_end(action_type)  -- action_type = winner_team
                end
                return  -- не поглощаем: пусть оригинальный скрипт тоже отработает
            end

            if event_type ~= EV_SEND_PLAYER_ACTION then return end
            if not game.player_is_active(player_no) then return end

            -- 1. Блокировка TAB (должна идти первой, до escort-обработки)
            if block_tab_check(player_no, event_type, action_type) then
                return true   -- событие поглощено, оригинальный скрипт не выполняется
            end

            -- 2. Обработчик escort-модуля
            if escort_on_network_message and
               escort_on_network_message(player_no, action_type, arg4, arg5) then
                return true
            end

        end)
end

-- ================================================================
--  Чат-команды
-- ================================================================
function game.OnChatMessageReceived(player_no, is_team_chat, msg)
    if not game.player_is_active(player_no) then return end
    if not starts_with(msg, "/") then return end

    local parts = extractTable(msg:sub(2))
    if #parts == 0 then return end

    -- Делегируем escort-модулю
    if escort_handle_cmd(player_no, parts) then
        return true
    end

    -- /help
    local cmd = string.lower(parts[1])
    if cmd == "help" then
        send_info_msg(player_no, "=== Escort Mode — мультиофицерский режим ===")
        send_info_msg(player_no, "/spawn <N>     — призвать N ботов (макс. 20 на игрока)")
        send_info_msg(player_no, "/dismiss       — распустить всех своих ботов")
        send_info_msg(player_no, "/botreset      — сбросить и переспавнить ботов")
        send_info_msg(player_no, "/fullreset     — полный сброс escort-модуля")
        send_info_msg(player_no, "/full_reset    — полный сброс escort-модуля (альяс)")
        send_info_msg(player_no, "/botlist       — список всех офицеров с ботами")
        send_info_msg(player_no, "/bot follow|hold|charge — режим ботов")
        send_info_msg(player_no, "B (в игре)     — меню построений (колонна/шеренга/цепь/ignore)")
        return true
    end
end

-- ================================================================
--  send_info_msg (fallback если util.lua не экспортирует)
-- ================================================================
if not send_info_msg then
    function send_info_msg(player_no, msg)
        game.sreg[15] = msg
        game.multiplayer_send_string_to_player(
            player_no,
            game.const.multiplayer_event_show_server_message,
            15
        )
    end
end

print("[main] Escort Mode loaded. /spawn <N> to summon bots.")