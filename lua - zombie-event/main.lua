-- ================================================================
--  main.lua  (Zombie режим)
--  Команды чата:
--    /start  (только админ) — запустить раунд: выбрать зомби
--    /r      (только админ) — сбросить раунд, все → спектаторы

-- 737, 409 -- orugea - 101
-- ================================================================

require "util"
require "event_mgr"
require "timeout"
require "zombie"
require "classes"

-- ================================================================
--  Утилита: отправить сообщение конкретному игроку
-- ================================================================

function send_info_msg(player_no, msg)
    game.sreg[15] = msg
    game.multiplayer_send_string_to_player(
        player_no,
        game.const.multiplayer_event_show_server_message,
        15)
end

-- ================================================================
--  Кнопка B — включение/отключение у клиента
-- ================================================================

local MOD_VAR_ENABLE_ACTION_B = 51
local EV_RETURN_MOD_VAR = game.const.multiplayer_event_return_mod_variable

local function enable_b_key(player_no)
    game.execOperation("multiplayer_send_2_int_to_player",
        player_no, EV_RETURN_MOD_VAR, MOD_VAR_ENABLE_ACTION_B, 1)
end

local function disable_b_key(player_no)
    game.execOperation("multiplayer_send_2_int_to_player",
        player_no, EV_RETURN_MOD_VAR, MOD_VAR_ENABLE_ACTION_B, 0)
end

-- Вызывается из classes.lua при спавне игрока
function on_hunter_spawned(player_no)
    enable_b_key(player_no)
end

-- Вызывается из classes.lua при выходе игрока
function on_hunter_removed(player_no)
    if player_no then disable_b_key(player_no) end
end

-- ================================================================
--  Подключаем classes к сетевым сообщениям (меню классов, клавиша B)
-- ================================================================

event_mgr.subscribe("script_game_receive_network_message", function(player_no, event_type, arg3, arg4, arg5)
    if not game.player_is_active(player_no) then return end
    classes.on_network_message(player_no, arg3, arg4, arg5)
end)

-- ================================================================
--  Обработчик команд чата
-- ================================================================

function game.OnChatMessageReceived(player_no, is_team_chat, msg)
    if not game.player_is_active(player_no) then return end
    if not starts_with(msg, "/") then return end

    local parts = extractTable(msg:sub(2))
    if #parts == 0 then return end

    if zombie_handle_cmd(player_no, parts) then return end
    classes.handle_cmd(player_no, parts)
end

event_mgr.subscribe("ti_on_agent_spawn", function()
    local ag = game.op.store_trigger_param_1()
    if not game.agent_is_human(ag) then return end
    if game.agent_is_non_player(ag) then return end
    local p = game.op.agent_get_player_id(ag)
    print(string.format("[main] agent spawn: agent=%d player=%d", ag, p))
    enable_b_key(p)  -- включаем B напрямую, не через detect_and_apply
end)

print("[main] Zombie mode loaded.")