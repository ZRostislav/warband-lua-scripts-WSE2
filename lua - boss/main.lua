-- ================================================================
--  main.lua
--
--  Фактические команды чата:
--
--  Доступно всем:
--    /classinfo              (classes.lua)
--      Показать текущий класс охотника и его кулдауны.
--
--  Только админ:
--  ── Старт / управление раундом ──────────────────────────────────
--    /go                     (main.lua)
--      Разблокировать способности всех (босс + классы).
--      Немедленно телепортировать команду 1 (охотников) на X=155 Y=176.
--      Через 60 секунд телепортировать команду 0 (босса) туда же.
--
--    /start                  (boss_all.lua → boss_battle_handle_cmd)
--    /bossstart              alias
--      Запуск раунда Boss Battle.
--
--    /bossbattlestop         (boss_all.lua → boss_battle_handle_cmd)
--      Остановить текущий раунд Boss Battle вручную.
--
--    /r                      (boss_all.lua → boss_battle_handle_cmd)
--    /bossbattlereset        alias
--      Полный сброс Boss Battle, все → спектаторы.
--      Также сбрасывает блокировку /go (способности снова заблокированы).
--
--    /solo                   (boss_all.lua → boss_battle_handle_cmd)
--      Переключить solo-режим: снять блокировки входа/спавна/командных ограничений.
--
--  ── Управление боссом ───────────────────────────────────────────
--    /boss                   (boss_all.lua → boss_handle_cmd)
--      Назначить себя боссом (вне Boss Battle).
--
--    /bossoff                (boss_all.lua → boss_handle_cmd)
--      Снять с себя роль босса.
--
--    /bosskill               (boss_all.lua → boss_handle_cmd)
--      Принудительно убить / снять текущего босса.
--
--    /bossaura               (boss_all.lua → boss_handle_cmd)
--      Включить ауру босса.
--
--    /bossauraoff            (boss_all.lua → boss_handle_cmd)
--      Выключить ауру босса.
--
--    /bossheal               (boss_all.lua → boss_handle_cmd)
--      Принудительно активировать способность: лечение.
--
--    /boshdash               (boss_all.lua → boss_handle_cmd)
--      Принудительно активировать способность: рывок.
--
--    /bossberserk            (boss_all.lua → boss_handle_cmd)
--      Принудительно активировать способность: берсерк.
--
--    /bossshield             (boss_all.lua → boss_handle_cmd)
--      Принудительно активировать способность: щит смерти.
--
--    /bossstuntest           (boss_all.lua → boss_handle_cmd)
--      Тест стана (анимации/интервала).
--
--    /bosssolo               (boss_all.lua → boss_handle_cmd)
--      Соло-режим теста способностей босса.
--
--  ── Скины / классы ──────────────────────────────────────────────
--    /refreshskins           (main.lua → outfit.refresh_all)
--      Переодеть всех охотников в базовый скин (без учёта класса).
--
--    /refreshclasses         (classes.lua → classes.handle_cmd)
--      Переодеть всех охотников по их классу.
--
--  ── Кнопка B (сетевые события, не команды чата) ─────────────────
--    Босс:    открывает меню boss_panel  (boss_all.lua)
--    Охотник: открывает меню классов    (classes.lua)
--    Заблокировано пока не выполнен /go.
-- ================================================================

lanes = require "lanes".configure()
require "util"
require "event_mgr"
require "timeout"
require "boss_all"     -- boss_abilities + boss_panel + boss + boss_battle
require "classes"      -- система классов охотников (troop → class → ability)

local outfit = require "outfit"

-- ================================================================
--  Утилиты
-- ================================================================

function send_info_msg(player_no, msg)
    game.sreg[15] = msg
    game.multiplayer_send_string_to_player(
        player_no,
        game.const.multiplayer_event_show_server_message,
        15)
end

local function broadcast(msg)
    game.sreg[4] = msg
    for p in game.playersIt(true) do
        game.multiplayer_send_string_to_player(
            p, game.const.multiplayer_event_return_admin_chat, 4)
    end
end

-- ================================================================
--  /go — выпуск игроков из коробок
--  Охотники → сразу на стартовую точку.
--  Босс → через GO_BOSS_DELAY секунд туда же.
-- ================================================================

-- Координаты стартовой зоны (в метрах, конвертируются внутри bb_release_players)
local GO_X = 155
local GO_Y = 176
local GO_BOSS_DELAY = 57  -- секунд до выпуска босса (было 60, уменьшено на 3)

-- Способности заблокированы до /go (кнопка B принимается, но не передаётся обработчикам)
local go_abilities_locked = true

-- ================================================================
--  Кнопка B — босс и охотники
--  MOD_VAR_ENABLE_ACTION_B (51) включает кнопку B у конкретного игрока.
--  Босс получает её через on_boss_assigned.
--  Охотники получают её при спавне через classes.enable_b_key().
-- ================================================================

local PLAYER_ACTION_KEY_B     = 18
local MOD_VAR_ENABLE_ACTION_B = 51
local EV_SEND_PLAYER_ACTION   = game.const.multiplayer_event_send_player_action
local EV_RETURN_MOD_VAR       = game.const.multiplayer_event_return_mod_variable
local PLAYER_ACTION_KEY_G     = game.const.player_action_key_g or 23

local function enable_b_key(player_no)
    game.execOperation("multiplayer_send_2_int_to_player",
        player_no, EV_RETURN_MOD_VAR, MOD_VAR_ENABLE_ACTION_B, 1)
end

local function disable_b_key(player_no)
    game.execOperation("multiplayer_send_2_int_to_player",
        player_no, EV_RETURN_MOD_VAR, MOD_VAR_ENABLE_ACTION_B, 0)
end

-- Вызывается из boss_all при назначении босса
function on_boss_assigned(player_no)
    enable_b_key(player_no)
end

-- Вызывается из boss_all при снятии босса
function on_boss_removed(player_no)
    if player_no then disable_b_key(player_no) end
end

-- Вызывается из classes при спавне охотника
function on_hunter_spawned(player_no)
    enable_b_key(player_no)
end

-- Вызывается из classes при выходе/смерти охотника
function on_hunter_removed(player_no)
    if player_no then disable_b_key(player_no) end
end

-- ================================================================
--  Единый перехват сетевых сообщений
-- ================================================================

game.hookScript(game.script.game_receive_network_message,
    function(player_no, event_type, action_type, arg4, arg5)
        if event_type ~= EV_SEND_PLAYER_ACTION then return end
        if not game.player_is_active(player_no) then return end

        local is_boss = (player_no == boss_get_current_player())
                     or (bb_get_boss_player and player_no == bb_get_boss_player())

        -- ── Кнопка B → boss_panel (босс) или class_panel (охотник) ──
        if action_type == PLAYER_ACTION_KEY_B then
            -- В prep-фазе (до /go) меню открывать можно — охотники выбирают класс,
            -- босс видит панель. Способности внутри сами проверят go_abilities_locked.
            if is_boss then
                boss_panel.on_network_message(player_no, action_type, arg4, arg5)
            else
                classes.on_network_message(player_no, action_type, arg4, arg5)
            end
            return
        end

        -- ── Выбор пункта из кастомного меню ──────────────────────
        -- arg4 = флаг меню: 78 = boss_panel, 79 = class_panel
        if action_type == (game.const.player_action_custom_order_menu_interact or 20) then
            if is_boss then
                -- Боссу способности заблокированы до /go
                if go_abilities_locked then
                    send_info_msg(player_no, "[!] Способности заблокированы. Ожидайте /go.")
                    return
                end
                boss_panel.on_network_message(player_no, action_type, arg4, arg5)
            else
                -- Охотникам меню класса работает всегда (выбор класса до /go разрешён)
                classes.on_network_message(player_no, action_type, arg4, arg5)
            end
            return
        end
    end
)

-- ================================================================
--  Обработчик команд чата
-- ================================================================

function game.OnChatMessageReceived(player_no, is_team_chat, msg)
    if not game.player_is_active(player_no) then return end
    if not starts_with(msg, "/") then return end

    local parts = extractTable(msg:sub(2))
    if #parts == 0 then return end

    local cmd = string.lower(parts[1])

    -- /classinfo доступен всем (не только админам)
    if cmd == "classinfo" then
        classes.handle_cmd(player_no, parts)
        return true
    end

    -- Все остальные команды только для администраторов
    if not game.player_is_admin(player_no) then
        send_info_msg(player_no, "Недостаточно прав.")
        return true
    end

    -- /go — выпустить всех из коробок, разблокировать способности
    if cmd == "go" then
        if not bb_is_active or not bb_is_active() then
            send_info_msg(player_no, "[GO] Раунд не начат. Сначала выполни /start.")
            return true
        end
        if not go_abilities_locked then
            send_info_msg(player_no, "[GO] Уже выполнено.")
            return true
        end
        go_abilities_locked = false
        if classes and classes.set_abilities_locked then
            classes.set_abilities_locked(false)
        end

        local ok = bb_release_players(GO_X, GO_Y, GO_BOSS_DELAY)
        if not ok then
            send_info_msg(player_no, "[GO] Не удалось: раунд не в фазе подготовки.")
            go_abilities_locked = true
            return true
        end

        broadcast(string.format("[GO] Охотники выпущены! Способности разблокированы. Босс через %d сек.", GO_BOSS_DELAY))
        return true
    end

    -- При /r, /bossbattlereset, /bossbattlestop — снова блокируем способности и сбрасываем всё
    if cmd == "r" or cmd == "bossbattlereset" or cmd == "bossbattlestop" then
        go_abilities_locked = true
        if classes and classes.set_abilities_locked then
            classes.set_abilities_locked(true)
        end
        -- Сбрасываем способности босса
        if boss_abilities_reset then boss_abilities_reset() end
        -- Сбрасываем классы всех игроков
        if classes and classes.reset_all then
            classes.reset_all()
        end
    end

    -- /boss* — сначала boss_battle (bossstart/stop/reset), потом boss
    if starts_with(cmd, "boss") then
        if boss_battle_handle_cmd(player_no, parts) then return true end
        if boss_handle_cmd(player_no, parts) then return true end
        return true
    end

    -- Короткие команды раунда босса
    if cmd == "start" or cmd == "r" or cmd == "solo" or cmd == "solo1" or cmd == "solo2" then
        -- /start: принудительно блокируем способности (фаза подготовки, ждём /go)
        if cmd == "start" then
            go_abilities_locked = true
            if classes and classes.set_abilities_locked then
                classes.set_abilities_locked(true)
            end
        end
        -- solo1/solo2: сразу разблокируем способности (нет фазы /go)
        if cmd == "solo1" or cmd == "solo2" then
            go_abilities_locked = false
            if classes and classes.set_abilities_locked then
                classes.set_abilities_locked(false)
            end
        end
        if boss_battle_handle_cmd(player_no, parts) then return true end
        return true
    end

    if classes.handle_cmd(player_no, parts) then return true end

    if cmd == "refreshskins" then
        outfit.refresh_all()
        send_info_msg(player_no, "[OUTFIT] Скины охотников обновлены.")
        return true
    end
end

print("[main] Loaded.")