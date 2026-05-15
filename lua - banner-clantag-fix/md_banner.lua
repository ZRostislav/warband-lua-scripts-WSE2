-- ================================================================
--  md_banner.lua
--  При входе игрока с именем вида [MD]/[md]/_MD_/MD_ и т.п.:
--    1. Нормализует ник к виду [MD]<остаток> через opcode 2903
--    2. Выставляет banner_id = MD_BANNER через opcode 2902
--    3. Убирает агента (remove_agent) для применения баннера при респавне
--
--  Зависимости: event_mgr, timeout
--  Требует: msfiles/header_operations.py содержит:
--    player_set_banner_id = 2902
--    player_set_username  = 2903
-- ================================================================

print("[md_banner] loaded")

local MD_BANNER = 55
local MD_PREFIX = "[MD]"

-- ================================================================
--  Паттерны для определения MD-игрока.
--  Каждая запись: { pattern, prefix_len }
--    pattern    — Lua-паттерн по строке в нижнем регистре
--    prefix_len — сколько символов префикса срезать,
--                 чтобы получить «чистый» ник без тега
--  Покрывают: [MD], [md], _MD_, _md_, MD_, md_, _MD, _md
-- ================================================================
local MD_PATTERNS = {
    { "^%[md%]", 4 },   -- [MD]name  → срезаем 4 символа
    { "^_md_",   4 },   -- _MD_name  → срезаем 4 символа
    { "^md_",    3 },   -- MD_name   → срезаем 3 символа
    { "^_md",    3 },   -- _MDname   → срезаем 3 символа
}

-- ================================================================
--  Проверить, является ли имя MD-именем.
--  Возвращает true/false.
-- ================================================================
local function is_md_name(name)
    if not name or name == "" then return false end
    local lower = string.lower(name)
    for _, entry in ipairs(MD_PATTERNS) do
        if string.match(lower, entry[1]) then
            return true
        end
    end
    return false
end

-- ================================================================
--  Нормализовать имя к виду [MD]<ник>.
--  Если имя уже начинается ровно с "[MD]" (правильный регистр) —
--  возвращает nil (менять не нужно).
--  Иначе срезает старый префикс и возвращает "[MD]" + остаток.
-- ================================================================
local function normalize_md_name(name)
    -- Уже корректный вид — ничего не делаем
    if string.sub(name, 1, 4) == MD_PREFIX then
        return nil
    end

    local lower = string.lower(name)
    for _, entry in ipairs(MD_PATTERNS) do
        if string.match(lower, entry[1]) then
            local rest = string.sub(name, entry[2] + 1)  -- ник без старого тега
            return MD_PREFIX .. rest
        end
    end
    return nil  -- не MD-имя (не должно сюда попасть)
end

-- ================================================================
--  Применить нормализацию ника через opcode 2903
--  player_set_username: (player_set_username, <player_no>, <string_no>)
-- ================================================================
local function fix_username(player_no, name)
    local new_name = normalize_md_name(name)
    if not new_name then
        -- Имя уже "[MD]..." — исправлять не нужно
        return
    end

    -- Пишем новое имя в строковый регистр 14 и передаём движку
    game.sreg[14] = new_name
    local ok, err = pcall(function()
        game.execOperation("player_set_username", player_no, 14)
    end)
    if ok then
        print(string.format("[md_banner] pno=%d username '%s' → '%s'",
            player_no, name, new_name))
    else
        print(string.format("[md_banner] pno=%d username fix FAILED: %s", player_no, tostring(err)))
    end
end

-- ================================================================
--  Прочитать имя игрока
-- ================================================================
local function get_player_name(player_no)
    game.str_store_player_username(13, player_no)
    return game.sreg[13] or ""
end

-- ================================================================
--  Получить агента игрока
-- ================================================================
local function get_player_agent(player_no)
    if game.op and game.op.player_get_agent_id then
        local id = game.op.player_get_agent_id(player_no)
        if id and id >= 0 then return id end
    end
    if game.player_get_agent_id then
        local id = game.player_get_agent_id(0, player_no)
        if id and id >= 0 then return id end
    end
    return -1
end

-- ================================================================
--  Выставить баннер и убрать агента игрока
--  player_set_banner_id — WSE2 opcode 2902
--  remove_agent — движок пересоздаст агента с новым баннером при респавне
-- ================================================================
local function set_banner(player_no, banner_id)
    local ok, err = pcall(function()
        game.execOperation("player_set_banner_id", player_no, banner_id)
    end)
    if not ok then
        print(string.format("[md_banner] pno=%d banner SET FAILED: %s", player_no, tostring(err)))
        return
    end

    print(string.format("[md_banner] pno=%d name='%s' banner=%d SET OK",
        player_no, get_player_name(player_no), banner_id))

    -- Убираем агента — при следующем спавне движок применит новый banner_id
    local agent_id = get_player_agent(player_no)
    if agent_id and agent_id >= 0 and game.agent_is_active(agent_id) then
        pcall(game.remove_agent, agent_id)
        print(string.format("[md_banner] pno=%d agent=%d removed for banner respawn", player_no, agent_id))
    else
        print(string.format("[md_banner] pno=%d no active agent to remove (will apply on next spawn)", player_no))
    end
end

-- ================================================================
--  Проверить игрока и выставить баннер если MD-имя
-- ================================================================
local function check_player(player_no)
    if not game.player_is_active(player_no) then return end

    local name = get_player_name(player_no)
    if not name or name == "" then return end

    if is_md_name(name) then
        fix_username(player_no, name)   -- нормализуем ник → [MD]...
        set_banner(player_no, MD_BANNER)
    end
end

-- ================================================================
--  ti_on_agent_spawn: применяем баннер при каждом спавне MD-игрока
--  Это гарантирует что баннер виден даже если remove_agent не сработал
--  или игрок вошёл уже после старта карты.
-- ================================================================
event_mgr.subscribe("ti_on_agent_spawn", function()
    local aid = -1
    if game.op and game.op.store_trigger_param_1 then
        local ok, v = pcall(game.op.store_trigger_param_1)
        if ok then aid = v or -1 end
    end
    if aid < 0 then aid = game.reg[0] or -1 end
    if aid < 0 or not game.agent_is_active(aid) then return end

    -- group агента = player_no в NW
    local grp = game.agent_get_group and game.agent_get_group(0, aid)
    if not grp or grp < 0 or not game.player_is_active(grp) then return end

    game.str_store_player_username(13, grp)
    local name = game.sreg[13] or ""
    if not is_md_name(name) then return end

    local troop_id    = game.agent_get_troop_id and game.agent_get_troop_id(0, aid) or 0
    local tableau     = game.const.tableau_game_troop_label_banner or 0
    local banner_script = game.script and game.script.troop_agent_set_banner
    if banner_script then
        local ok, err = pcall(game.call_script, banner_script, tableau, aid, troop_id)
        print(string.format("[md_banner] ti_on_agent_spawn: aid=%d pno=%d ok=%s err=%s",
            aid, grp, tostring(ok), tostring(err)))
    else
        print("[md_banner] WARN: troop_agent_set_banner not found")
    end
end)

-- ================================================================
--  ti_server_player_joined: игрок зашёл на сервер
-- ================================================================
event_mgr.subscribe("ti_server_player_joined", function()
    local player_no = game.store_trigger_param_1(0)
    if not player_no or player_no < 0 then return end

    -- Задержка 1 сек — имя гарантированно доступно после коннекта
    timeoutAdd(1000, function()
        check_player(player_no)
    end)
end)

-- ================================================================
--  ti_after_mission_start: старт карты
--  Проверяем всех онлайн (на случай перезагрузки скрипта)
-- ================================================================
event_mgr.subscribe("ti_after_mission_start", function()
    timeoutAdd(2000, function()
        for pno = 0, 63 do
            if game.player_is_active(pno) then
                check_player(pno)
            end
        end
    end)
end)

return true