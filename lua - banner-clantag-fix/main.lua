-- ================================================================
--  MAIN
--  Napoleonic Wars / Mount & Blade Warband (WSE2)
-- ================================================================

require "util"
require "event_mgr"
require "timeout"
require "md_banner"

-- ================================================================
--  send_info_msg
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

print("[main] loaded.")