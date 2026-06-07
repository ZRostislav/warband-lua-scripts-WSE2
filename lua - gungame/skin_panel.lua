print("[skin_panel] Loading...")

skin_panel = skin_panel or {}

local PLAYER_ACTION_CUSTOM_ORDER_MENU = game.const.player_action_custom_order_menu_interact or 20
local CUSTOM_ORDER_MENU_KEY_1         = game.const.custom_order_menu_key_1                  or 1

local EV_RETURN_MOD_VAR     = game.const.multiplayer_event_return_mod_variable
local MOD_VAR_ENABLE_ACTION_B = 51   -- mod_variable_enable_custom_action_b

local SKIN_MENU_SERVER_FLAG = 77

local outfit_ref = nil

-- ================================================================
--  Активировать кнопку B у игрока
-- ================================================================
local function enable_b_key(player_no)
    game.execOperation("multiplayer_send_2_int_to_player",
        player_no,
        EV_RETURN_MOD_VAR,
        MOD_VAR_ENABLE_ACTION_B,
        1)
end

-- ================================================================
--  Отправить меню игроку (публичный метод)
-- ================================================================
function skin_panel.send_menu(player_no)
    if not game.player_is_active(player_no) then return end

    game.str_store_string(61, "Меню МакДака^1 - Рандомный скин")
    game.call_script(
        game.script.multiplayer_agent_create_custom_order_menu,
        player_no,
        SKIN_MENU_SERVER_FLAG,
        1
    )
    print("[skin_panel] Меню отправлено игроку " .. tostring(player_no))
end

-- ================================================================
--  Обработчик нажатия B и выбора в меню.
--  Вызывается из единого hookScript в main.lua!
-- ================================================================
function skin_panel.on_network_message(player_no, action_type, arg4, arg5)
    -- B нажата → открыть меню скинов
    if action_type == (game.const.player_action_key_b or 18) then
        skin_panel.send_menu(player_no)
        return true
    end

    -- Игрок нажал кнопку в меню
    if action_type == PLAYER_ACTION_CUSTOM_ORDER_MENU then
        local custom_server_flag = arg4
        local key_pressed        = arg5

        if custom_server_flag ~= SKIN_MENU_SERVER_FLAG then return end

        if key_pressed == CUSTOM_ORDER_MENU_KEY_1 then
            if outfit_ref then
                local ok, err = outfit_ref.apply_to_player(player_no)
                if ok then
                    print("[skin_panel] Скин применён, player=" .. tostring(player_no))
                else
                    print("[skin_panel] Ошибка: " .. tostring(err))
                end
            end
        end
        return true
    end
end

-- ================================================================
--  Публичный инициализатор
-- ================================================================
function skin_panel.init(outfit_module)
    outfit_ref = outfit_module

    if not game.script.multiplayer_agent_create_custom_order_menu then
        print("[skin_panel] ОШИБКА: script_multiplayer_agent_create_custom_order_menu не найден!")
    end

    -- Включить B всем уже подключённым (на случай перезагрузки мода)
    for p in game.playersIt(true) do
        enable_b_key(p)
    end

    -- Включить B новым игрокам при входе
    event_mgr.subscribe("ti_server_player_joined", function()
        local player_no = game.op.store_trigger_param_1()
        if game.player_is_active(player_no) then
            enable_b_key(player_no)
        end
    end)

    print("[skin_panel] Готов! Нажмите B для открытия меню скинов.")
end

print("[skin_panel] Модуль загружен")
return skin_panel