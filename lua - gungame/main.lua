lanes = require "lanes".configure()
require "util"
require "event_mgr"
require "timeout"
require "gungame"

local outfit     = require "outfit"
local skin_panel = require "skin_panel"
skin_panel.init(outfit)

-- ================================================================
--  Утилиты
-- ================================================================
function send_info_msg(player_no, msg)
    game.sreg[15] = msg
    game.multiplayer_send_string_to_player(
        player_no,
        game.const.multiplayer_event_show_server_message,
        15
    )
end

-- ================================================================
--  Единый перехват game_receive_network_message
-- ================================================================
local EV_SEND_PLAYER_ACTION = game.const.multiplayer_event_send_player_action

game.hookScript(game.script.game_receive_network_message,
    function(player_no, event_type, action_type, arg4, arg5)
        if event_type ~= EV_SEND_PLAYER_ACTION then return end
        if not game.player_is_active(player_no) then return end

        -- skin_panel: кнопка B и меню скинов
        if skin_panel.on_network_message(player_no, action_type, arg4, arg5) then
            return
        end
    end
)

-- ================================================================
--  Чат-команды
-- ================================================================
function game.OnChatMessageReceived(player_no, is_team_chat, msg)
    if not game.player_is_active(player_no) then return end
    if not starts_with(msg, "/") then return end

    local parts = extractTable(msg:sub(2))
    if #parts == 0 then return end

    local cmd = string.lower(parts[1])

    -- /gg — gun game
    if cmd == "gg" then
        return gg_handle_cmd(player_no, parts)
    end

    -- /panel — открыть панель скинов
    if cmd == "panel" then
        skin_panel.send_menu(player_no)
        return true
    end

    -- /skin — сменить одежду вручную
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
end

print("[main] Loaded.")