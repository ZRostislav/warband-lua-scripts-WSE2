-- ================================================================
--  block_tab.lua
--  Серверная сторона блокировки TAB.
--
--  ВАЖНО: Скорборд TAB открывается КЛИЕНТОМ напрямую через движок,
--  не через game_receive_network_message. Серверный Lua не может
--  перехватить это событие.
--
--  Реальная блокировка реализована в module_triggers.py:
--    multiplayer_client_block_tab_scoreboard
--  Тот триггер закрывает prsnt_multiplayer_scoreboard каждый фрейм
--  через (presentation_set_duration, 0).
--
--  Этот файл оставлен для совместимости с main.lua (block_tab_check).
-- ================================================================

print("[block_tab] loaded — TAB blocking is handled client-side via module_triggers.py")

-- Заглушка: всегда возвращает false.
-- TAB не посылает network message, серверу перехватывать нечего.
function block_tab_check(player_no, event_type, action_type)
    return false
end

return true