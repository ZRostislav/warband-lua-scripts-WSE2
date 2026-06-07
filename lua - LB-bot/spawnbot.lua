-- ================================================================
--  spawnbot.lua
--  Command: /bot <scale>
--  Spawns a bot at the player's position with a custom face scale.
--
--  scale = morph_key 4 value (0-7):
--    0 = minimum height
--    3 = slightly below average
--    4 = default / standard
--    5 = slightly above average
--    7 = maximum height
--
--  Usage:
--    /bot       — spawn with default scale (4)
--    /bot 7     — spawn with max scale
--    /bot 0     — spawn with min scale
-- ================================================================

print("[spawnbot] Loading...")

-- ================================================================
--  CONFIG — change these to fit your mod
-- ================================================================
local BOT_TROOP       = game.const.trp_french_infantry  -- troop to spawn
local DEFAULT_SCALE   = 4                                -- default morph_key 4 value (0-7)
local MAX_BOTS        = 5                                -- max bots per player

-- ================================================================
--  Internal state: track spawned bots per player
--  bot_owners[agent_id] = player_no
-- ================================================================
local bot_owners = {}

-- ================================================================
--  Helper: count how many bots a player currently has alive
-- ================================================================
local function count_player_bots(player_no)
    local count = 0
    for agent_id, owner in pairs(bot_owners) do
        if owner == player_no then
            if game.agent_is_active(agent_id) then
                count = count + 1
            else
                bot_owners[agent_id] = nil  -- clean up dead bots
            end
        end
    end
    return count
end

-- ================================================================
--  Helper: send a server message to a player
-- ================================================================
local function msg(player_no, text)
    game.sreg[15] = text
    game.multiplayer_send_string_to_player(
        player_no,
        game.const.multiplayer_event_show_server_message,
        15
    )
end

-- ================================================================
--  Core: spawn bot at player position with given scale
-- ================================================================
local function spawn_bot(player_no, scale)

    -- Clamp scale to valid range
    scale = math.max(0, math.min(7, scale))

    -- Get player's agent
    local agent_id = game.op.player_get_agent_id(player_no)
    if not agent_id or not game.agent_is_active(agent_id) then
        msg(player_no, "[spawnbot] You must be alive to spawn a bot.")
        return false
    end

    -- Check bot limit
    if count_player_bots(player_no) >= MAX_BOTS then
        msg(player_no, string.format("[spawnbot] Bot limit reached (%d/%d).", MAX_BOTS, MAX_BOTS))
        return false
    end

    -- Get player's team and position
    local team_no   = game.op.agent_get_team(agent_id)
    local pos       = game.op.agent_get_position(agent_id)

    -- Read current face keys of the troop
    local face_str  = game.op.str_store_troop_face_keys(BOT_TROOP)

    -- Set morph_key 4 (height) to desired scale
    game.op.face_keys_set_morph_key(face_str, 4, scale)

    -- Apply modified face keys back to troop temporarily
    game.op.troop_set_face_keys(BOT_TROOP, face_str)

    -- Spawn the bot
    local bot_agent = game.add_agent(BOT_TROOP, team_no, pos)

    -- Track ownership
    if bot_agent and game.agent_is_active(bot_agent) then
        bot_owners[bot_agent] = player_no
        msg(player_no, string.format(
            "[spawnbot] Bot spawned! scale=%d (0=min, 7=max)", scale))
        print(string.format("[spawnbot] player=%d spawned bot agent=%d scale=%d",
            player_no, bot_agent, scale))
        return true
    else
        msg(player_no, "[spawnbot] Failed to spawn bot.")
        return false
    end
end

-- ================================================================
--  Chat command handler: /bot [scale]
--  Register in your game.OnChatMessageReceived or via event_mgr
-- ================================================================
function spawnbot_handle_cmd(player_no, parts)
    if not parts or #parts == 0 then return false end
    if string.lower(parts[1]) ~= "bot" then return false end

    if not game.player_is_active(player_no) then return true end

    -- Parse optional scale argument
    local scale = DEFAULT_SCALE
    if parts[2] then
        local val = tonumber(parts[2])
        if val then
            scale = val
        else
            msg(player_no, "[spawnbot] Usage: /bot [0-7]  (0=min height, 7=max height)")
            return true
        end
    end

    spawn_bot(player_no, scale)
    return true
end

-- ================================================================
--  Clean up bot_owners when agents die
-- ================================================================
event_mgr.subscribe("ti_on_agent_killed_or_wounded", function()
    local dead_agent = game.op.store_trigger_param_1()
    if bot_owners[dead_agent] then
        print(string.format("[spawnbot] bot agent=%d died, removing from tracking", dead_agent))
        bot_owners[dead_agent] = nil
    end
end)

-- ================================================================
--  Clean up on round start
-- ================================================================
event_mgr.subscribe("ti_before_mission_start", function()
    bot_owners = {}
    print("[spawnbot] Round reset — bot table cleared.")
end)

print("[spawnbot] Ready! Use /bot [0-7] in chat to spawn a bot.")
