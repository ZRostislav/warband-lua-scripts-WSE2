print("[zombie] Loading...")

-- ================================================================
--  zombie.lua — Режим «Зомби»
-- ================================================================

local TEAM_HUMAN  = 0 -- team 1 in UI
local TEAM_ZOMBIE = 1 -- team 2 in UI

local zm_active = false
local zm_role = {}
local zm_team_fixing = false
local zm_round_setup = false

-- ================================================================
--  Утилиты
-- ================================================================

local function zm_broadcast(msg)
    game.sreg[4] = msg
    for p in game.playersIt(true) do
        game.multiplayer_send_string_to_player(
            p, game.const.multiplayer_event_return_admin_chat, 4)
    end
end

local function zm_player_name(p)
    game.str_store_player_username(13, p)
    return game.sreg[13] or ("Player#" .. tostring(p))
end

local function zm_get_team(p)
    return game.op.player_get_team_no(p)
end

local function zm_set_team(p, team)
    zm_team_fixing = true
    game.execOperation("player_set_team_no", p, team)
    zm_team_fixing = false

    -- При переводе в команду людей — принудительно ставим класс 1 (trp_austrian_infantry)
    if team == TEAM_HUMAN then
        if classes and classes.force_class then
            classes.force_class(p, 1)
        end
    end
end

local function zm_reset_player_class(p)
    if classes and classes.reset_player then
        classes.reset_player(p)
    end
end

local function zm_is_spectator(p)
    return zm_get_team(p) == game.const.multi_team_spectator
end

local function zm_role_team(role)
    if role == "zombie" then return TEAM_ZOMBIE end
    if role == "human" then return TEAM_HUMAN end
    return nil
end

local function zm_assign_late_player(p)
    if zm_role[p] then return zm_role[p] end
    zm_role[p] = "zombie"
    zm_reset_player_class(p)
    zm_set_team(p, TEAM_ZOMBIE)
    send_info_msg(p, "[ZOMBIE] Раунд уже идет. Новые игроки заходят только за ЗОМБИ!")
    return "zombie"
end

local function zm_enforce_player_team(p, notify)
    if not zm_active then return false end
    if not game.player_is_active(p) then return false end

    local team = zm_get_team(p)
    if team == game.const.multi_team_spectator then return false end

    local role = zm_role[p]
    if not role then
        role = zm_assign_late_player(p)
    end

    local wanted = zm_role_team(role)
    if wanted and team ~= wanted then
        zm_set_team(p, wanted)
        if notify then
            if role == "zombie" then
                send_info_msg(p, "[ZOMBIE] Зомби не может перейти за людей.")
            else
                send_info_msg(p, "[ZOMBIE] Люди становятся зомби только после смерти.")
            end
        end
        return true
    end
    return false
end

-- ================================================================
--  Запуск раунда
-- ================================================================

local function zm_zombie_count(total)
    if total >= 6 then return 2 end
    return 1
end

local function zm_start_round(admin_no)
    if zm_active then
        send_info_msg(admin_no, "[ZOMBIE] Раунд уже идёт. Сначала /r.")
        return
    end

    -- FIX: Собираем ВСЕХ активных игроков (не спектаторов), независимо от команды
    local humans = {}
    for p in game.playersIt(true) do
        if game.player_is_active(p) and not zm_is_spectator(p) then
            table.insert(humans, p)
        end
    end

    local total = #humans
    if total < 2 then
        send_info_msg(admin_no, "[ZOMBIE] Нужно минимум 2 игрока (не спектатора).")
        return
    end

    zm_active = true
    zm_role   = {}
    zm_round_setup = true

    -- Запоминаем роли, команды НЕ трогаем — люди остаются там где стояли
    for _, p in ipairs(humans) do
        zm_role[p] = "human"
        zm_set_team(p, TEAM_HUMAN)
    end

    -- Fisher-Yates перемешка
    for i = total, 2, -1 do
        local j = math.random(1, i)
        humans[i], humans[j] = humans[j], humans[i]
    end

    local need = zm_zombie_count(total)
    local zombie_names = {}

    local ZOMBIE_CLASSES = { 3, 4, 5 }

    for i = 1, need do
        local p = humans[i]
        zm_role[p] = "zombie"
        if classes and classes.force_class then
            local zclass = ZOMBIE_CLASSES[math.random(1, #ZOMBIE_CLASSES)]
            classes.force_class(p, zclass)
        end
        zm_set_team(p, TEAM_ZOMBIE)
        table.insert(zombie_names, zm_player_name(p))
        send_info_msg(p, "[ZOMBIE] Ты — ЗОМБИ! Кусай всех людей.")
    end

    for i = need + 1, total do
        send_info_msg(humans[i], "[ZOMBIE] Ты — ЧЕЛОВЕК. Выживи!")
    end

    zm_broadcast(string.format(
        "[ZOMBIE] Раунд начался! Зомби (%d): %s. Люди — не дайте себя укусить!",
        need, table.concat(zombie_names, ", ")))

    zm_round_setup = false
    print(string.format("[zombie] Round started. total=%d zombies=%d", total, need))
end

-- ================================================================
--  Сброс раунда
-- ================================================================

local function zm_reset(admin_no)
    zm_active = false
    zm_role   = {}
    zm_round_setup = false

    -- Полный сброс классов для всех игроков
    if classes and classes.reset_all then
        classes.reset_all()
    end

    -- Убиваем всех живых игроков чтобы игровой troop сбросился через переспавн
    zm_team_fixing = true
    for p in game.playersIt(true) do
        if game.player_is_active(p) then
            local ag = game.op.player_get_agent_id(p)
            if ag and ag >= 0 and game.agent_is_active(ag) then
                game.call_script(game.script.multiplayer_server_slay_player, p, 0)
            end
        end
    end
    zm_team_fixing = false

    zm_broadcast("[ZOMBIE] Раунд сброшен.")
    print("[zombie] Round reset.")
end

-- ================================================================
--  Перехват смены команды
-- ================================================================

local EV_SET_TEAM = game.const.multiplayer_event_set_team

if EV_SET_TEAM then
    game.hookScript(game.script.game_receive_network_message,
        function(player_no, event_type, team_no, arg4, arg5)
            if event_type ~= EV_SET_TEAM then return end
            if not game.player_is_active(player_no) then return end
            if zm_team_fixing then return end

            if zm_active then
                if team_no == game.const.multi_team_spectator then return end

                local role = zm_role[player_no]
                if not role and team_no ~= game.const.multi_team_spectator then
                    role = "zombie"
                    zm_role[player_no] = role
                end

                local wanted = zm_role_team(role)
                if wanted and team_no ~= wanted then
                    zm_set_team(player_no, wanted)
                    if role == "zombie" then
                        send_info_msg(player_no, "[ZOMBIE] Ты уже зомби — нельзя перейти к людям.")
                    else
                        send_info_msg(player_no, "[ZOMBIE] Нельзя стать зомби вручную. Только после смерти.")
                    end
                    return true
                end
                return
            end

            if zm_is_spectator(player_no) then return end

            if team_no == TEAM_ZOMBIE then
                send_info_msg(player_no, "[ZOMBIE] Нельзя войти в команду зомби вручную.")
                return true
            end

            if zm_active and team_no == TEAM_HUMAN then
                local role = zm_role[player_no]
                if role == nil then
                    zm_role[player_no] = "zombie"
                    zm_set_team(player_no, TEAM_ZOMBIE)
                    send_info_msg(player_no, "[ZOMBIE] Раунд идёт. Ты — ЗОМБИ!")
                    return true
                end
                if role == "zombie" then
                    send_info_msg(player_no, "[ZOMBIE] Ты уже зомби — нельзя перейти к людям.")
                    return true
                end
            end
        end
    )
else
    print("[zombie] WARNING: multiplayer_event_set_team not found, using tick fallback.")

    event_mgr.subscribe("timer_1", function()
        if not zm_active then return end
        for p in game.playersIt(true) do
            if game.player_is_active(p) and not zm_is_spectator(p) then
                local team = zm_get_team(p)
                local role = zm_role[p]

                if role == nil and team ~= game.const.multi_team_spectator then
                    zm_assign_late_player(p)

                elseif role == "zombie" and team == TEAM_HUMAN then
                    zm_set_team(p, TEAM_ZOMBIE)
                    send_info_msg(p, "[ZOMBIE] Нельзя переходить к людям.")

                elseif role == "human" and team == TEAM_ZOMBIE then
                    zm_set_team(p, TEAM_HUMAN)
                    send_info_msg(p, "[ZOMBIE] Нельзя входить в команду зомби.")
                end
            end
        end
    end)
end

-- Тик вне раунда: никто не должен быть в TEAM_ZOMBIE
event_mgr.subscribe("timer_1", function()
    if zm_active then return end
    for p in game.playersIt(true) do
        if game.player_is_active(p)
           and not zm_is_spectator(p)
           and zm_get_team(p) == TEAM_ZOMBIE then
            zm_set_team(p, TEAM_HUMAN)
            send_info_msg(p, "[ZOMBIE] Нельзя войти в команду зомби.")
        end
    end
end)

-- ================================================================
--  Публичный обработчик команд
-- ================================================================

event_mgr.subscribe("timer_1", function()
    if not zm_active then return end
    for p in game.playersIt(true) do
        zm_enforce_player_team(p, true)
    end
end)

event_mgr.subscribe("ti_on_agent_killed_or_wounded", function()
    if not zm_active then return end
    if zm_round_setup or zm_team_fixing then return end

    local agent_id   = game.op.store_trigger_param_1()
    local is_wounded = game.op.store_trigger_param_3()
    if is_wounded == 1 then return end
    if not agent_id or agent_id < 0 then return end
    if not game.agent_is_human(agent_id) then return end
    if game.agent_is_non_player(agent_id) then return end

    local player_no = game.op.agent_get_player_id(agent_id)
    if not player_no or player_no < 0 then return end
    if not game.player_is_active(player_no) then return end
    if zm_role[player_no] ~= "human" then return end

    zm_role[player_no] = "zombie"
    -- Принудительно задаём зомби-класс для следующего спавна.
    -- Важно: НЕ используем reset_player (он обнуляет player_class),
    -- иначе при респавне detect_class прочитает старый troop движка
    -- и вернёт класс человека вместо зомби.
    if classes and classes.force_class then
        local zombie_classes = { 3, 4, 5 }
        local zclass = zombie_classes[math.random(1, #zombie_classes)]
        classes.force_class(player_no, zclass)
    end
    zm_set_team(player_no, TEAM_ZOMBIE)
    -- Убиваем текущего агента чтобы движок дал respawn уже в команде зомби.
    -- ti_on_agent_spawn в classes.lua подхватит новый агент и применит зомби-класс автоматически.
    local dead_ag = game.op.player_get_agent_id(player_no)
    if dead_ag and dead_ag >= 0 and game.agent_is_active(dead_ag) then
        game.call_script(game.script.multiplayer_server_slay_player, player_no, 0)
    end
    send_info_msg(player_no, "[ZOMBIE] Ты умер и стал ЗОМБИ!")
    zm_broadcast(string.format("[ZOMBIE] %s теперь зомби!", zm_player_name(player_no)))
    print(string.format("[zombie] Human died and became zombie: player=%d", player_no))
end)

function zombie_handle_cmd(player_no, parts)
    if not game.player_is_admin(player_no) then
        send_info_msg(player_no, "Недостаточно прав.")
        return true
    end

    local cmd = string.lower(parts[1])

    if cmd == "start" then
        zm_start_round(player_no)
        return true
    end

    if cmd == "r" then
        zm_reset(player_no)
        return true
    end

    return false
end

function zm_is_active()
    return zm_active
end

print("[zombie] Loaded.")