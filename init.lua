-- ============================================================
--  The Trampolin Block  (trampolin_block)
--  Minetest / Luanti mod
--
--  Every entity (player, mob, object) that lands on this block
--  is launched back upward with realistic air-pressure physics:
--    - The bounce height equals the drop height (energy conservation),
--      dampened by an air-resistance coefficient so it gradually
--      decreases over repeated bounces.
--    - A minimum bounce velocity keeps small hops lively.
--    - TNT and other objects are also launched.
-- ============================================================

local MOD_NAME      = minetest.get_current_modname()
local BOUNCE_FACTOR = 0.82   -- energy kept per bounce (air resistance ~18%)
local MIN_BOUNCE    = 6.0    -- minimum upward velocity (m/s) — keeps small hops snappy
local MAX_BOUNCE    = 60.0   -- safety cap so objects don't vanish into the void
local CHECK_RADIUS  = 1.2    -- half-size of the detection box around the block top face

-- Mob escape kick: random horizontal speed added on every bounce
-- so mobs gradually walk/slide off the trampolin instead of pogo-ing forever
local MOB_ESCAPE_SPEED = 4.0   -- m/s  (horizontal)

-- TNT fuse delay after bounce (seconds before mid-air explosion)
local TNT_FUSE_AFTER_BOUNCE = 0.8

-- Known TNT entity name patterns (covers MTG tnt mod and MineClone2)
local TNT_ENTITY_NAMES = {
    ["tnt:tnt"]             = true,
    ["tnt:tnt_burning"]     = true,
    ["mcl_tnt:tnt"]         = true,
    ["mcl_tnt:tnt_primed"]  = true,
}

-- ----------------------------------------------------------------
-- Helper: clamp a value between lo and hi
-- ----------------------------------------------------------------
local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

-- ----------------------------------------------------------------
-- Helper: is this node a trampolin block?
-- ----------------------------------------------------------------
local function is_trampolin(pos)
    local node = minetest.get_node(pos)
    return node and node.name == "trampolin_block:trampolin"
end

-- ----------------------------------------------------------------
-- Bounce physics:
--   incoming_vy = downward speed the object had when it hit
--   Returns the upward speed to apply.
-- ----------------------------------------------------------------
local function compute_bounce_vel(incoming_vy)
    -- incoming_vy is negative (falling), so we take its magnitude
    local fall_speed = math.abs(incoming_vy)
    local bounce_up  = fall_speed * BOUNCE_FACTOR
    bounce_up = clamp(bounce_up, MIN_BOUNCE, MAX_BOUNCE)
    return bounce_up
end

-- ----------------------------------------------------------------
-- Detect whether an ObjectRef is a mob (has a Lua entity with
-- the 'is_mob' / 'type' == "mob" convention used by mobs_redo /
-- mobs_mc / creatura etc.).
-- ----------------------------------------------------------------
local function is_mob_entity(obj)
    if obj:is_player() then return false end
    local le = obj:get_luaentity()
    if not le then return false end
    -- mobs_redo / mobs_mc sets le.is_mob = true
    if le.is_mob then return true end
    -- creatura / some mods use le.type = "mob"
    if le.type == "mob" then return true end
    -- Fallback: check for common mob-specific fields
    if le.hp ~= nil and le.name ~= nil and not TNT_ENTITY_NAMES[le.name] then
        return true
    end
    return false
end

-- ----------------------------------------------------------------
-- Detect whether an ObjectRef is a TNT entity.
-- Checks the known-names table first, then falls back to a broad
-- name-contains-"tnt" match so mod variants are caught too.
-- ----------------------------------------------------------------
local function is_tnt_entity(obj)
    if obj:is_player() then return false end
    local le = obj:get_luaentity()
    if not le or not le.name then return false end
    if TNT_ENTITY_NAMES[le.name] then return true end
    -- Broad fallback: any entity whose name contains "tnt"
    return le.name:lower():find("tnt") ~= nil
end

-- ----------------------------------------------------------------
-- Trigger a TNT entity to explode mid-air.
--
-- Strategy: manipulate the entity's internal fuse timer so the
-- TNT's own on_step fires the explosion ~0.5 s later while the
-- entity is still in flight.  This avoids any ObjectRef-validity
-- issues that arise when using minetest.after on a dying entity.
--
-- Supported mods:
--   MTG tnt      : le.timer  counts UP   to 4 s  -> set to 3.5
--   MineClone2   : le.fuse_time counts DOWN       -> set to 0.5
--   Fallback     : minetest.after + pcall-safe tnt.boom()
-- ----------------------------------------------------------------
local function trigger_tnt_fuse(obj)
    local le = obj:get_luaentity()
    if not le then return end

    -- MTG tnt mod: timer counts up; entity explodes when timer >= 4
    if le.timer ~= nil then
        le.timer = math.max(le.timer, 3.5)
        return  -- TNT's own on_step will handle the explosion
    end

    -- MineClone2: fuse_time counts down; set it close to zero
    if le.fuse_time ~= nil then
        le.fuse_time = math.min(le.fuse_time, 0.5)
        return  -- Same: entity's on_step handles it
    end

    -- ---- Fallback for unknown TNT mods ----
    -- We snapshot the position now, then use pcall everywhere so a
    -- stale ObjectRef can never crash the server.
    local snap_pos = obj:get_pos()
    minetest.after(TNT_FUSE_AFTER_BOUNCE, function()
        -- Safely get current position; fall back to snapshot
        local boom_pos = snap_pos
        pcall(function()
            local p = obj:get_pos()
            if p then boom_pos = p end
        end)

        -- Remove entity if it is still alive
        pcall(function() obj:remove() end)

        if tnt and tnt.boom then
            tnt.boom(boom_pos, {
                radius        = 3,
                damage_radius = 5,
                ignore_protection = false,
                ignore_on_blast   = false,
            })
        else
            -- Last-resort visual flash (no explosion damage)
            minetest.add_particlespawner({
                amount = 30, time = 0.3,
                minpos = {x=boom_pos.x-1, y=boom_pos.y-1, z=boom_pos.z-1},
                maxpos = {x=boom_pos.x+1, y=boom_pos.y+1, z=boom_pos.z+1},
                minvel = {x=-5,y=-5,z=-5}, maxvel = {x=5,y=8,z=5},
                minacc = {x=0,y=-9.81,z=0}, maxacc = {x=0,y=-9.81,z=0},
                minexptime = 0.4, maxexptime = 0.9,
                minsize = 2, maxsize = 5,
                texture = "tnt_boom.png",
            })
            minetest.log("action",
                "[trampolin_block] TNT mid-air flash (tnt.boom unavailable) at " ..
                minetest.pos_to_string(boom_pos))
        end
    end)
end

-- ----------------------------------------------------------------
-- Apply bounce to a generic ObjectRef (player or luaentity).
-- obj_type: "player", "mob", "tnt", or "object"
-- ----------------------------------------------------------------
local function do_bounce(obj, incoming_vy, obj_type)
    local vel      = obj:get_velocity()
    local bounce_v = compute_bounce_vel(incoming_vy)

    -- Mob escape: add random horizontal kick so mobs drift off the pad
    local kick_x, kick_z = 0, 0
    if obj_type == "mob" then
        local angle = math.random() * math.pi * 2
        kick_x = math.cos(angle) * MOB_ESCAPE_SPEED
        kick_z = math.sin(angle) * MOB_ESCAPE_SPEED
    end

    -- Preserve horizontal velocity (add kick for mobs)
    obj:set_velocity({
        x = vel.x + kick_x,
        y = bounce_v,
        z = vel.z + kick_z,
    })

    -- Visual/audio feedback
    local pos = obj:get_pos()
    minetest.sound_play("trampolin_bounce", {
        pos  = pos,
        gain = clamp(bounce_v / MAX_BOUNCE, 0.3, 1.0),
        max_hear_distance = 32,
    }, true)

    -- TNT: accelerate internal fuse so it explodes mid-air
    if obj_type == "tnt" then
        trigger_tnt_fuse(obj)
    end
end

-- ----------------------------------------------------------------
-- Per-step global ABM callback replacement:
-- We use a globalstep to scan entities near trampolin blocks.
-- This is more efficient than per-block ABM for moving objects.
-- ----------------------------------------------------------------
local TICK_INTERVAL = 0.05   -- seconds between checks (~20 fps)
local tick_acc      = 0

-- Track which objects just bounced to avoid double-triggering
local recently_bounced = {}  -- [obj_id] = time_until_allowed

minetest.register_globalstep(function(dtime)
    tick_acc = tick_acc + dtime
    if tick_acc < TICK_INTERVAL then return end
    tick_acc = 0

    local now = minetest.get_gametime()

    -- Expire cooldowns
    for id, expiry in pairs(recently_bounced) do
        if now >= expiry then
            recently_bounced[id] = nil
        end
    end

    -- Check all active objects
    for _, obj in ipairs(minetest.get_objects_inside_radius(
            {x = 0, y = 0, z = 0}, 1000000)) do  -- get all objects

        -- Skip objects on cooldown
        local id = tostring(obj)
        if recently_bounced[id] then goto continue end

        local pos = obj:get_pos()
        if not pos then goto continue end

        local vel = obj:get_velocity()
        if not vel then goto continue end

        -- Only process objects that are moving downward (falling)
        if vel.y >= -0.1 then goto continue end

        -- Check if the node just below the object's feet is a trampolin
        -- (objects land approximately at their base, so check pos.y - 0.5)
        local feet_y    = pos.y - 0.5
        local check_pos = {
            x = math.floor(pos.x + 0.5),
            y = math.floor(feet_y + 0.5),
            z = math.floor(pos.z + 0.5),
        }

        if is_trampolin(check_pos) then
            -- Ensure the object is actually sitting on top of the block
            local block_top = check_pos.y + 0.5
            if pos.y - 0.5 <= block_top + 0.2 then
                -- Classify the object so bounce logic can specialise
                local obj_type
                if obj:is_player() then
                    obj_type = "player"
                elseif is_tnt_entity(obj) then
                    obj_type = "tnt"
                elseif is_mob_entity(obj) then
                    obj_type = "mob"
                else
                    obj_type = "object"
                end

                do_bounce(obj, vel.y, obj_type)

                -- TNT gets removed by schedule_tnt_boom; don't re-check it
                -- Mobs get a longer cooldown so the kick has time to move them off
                local cooldown = (obj_type == "mob") and 0.6 or 0.4
                recently_bounced[id] = now + cooldown
            end
        end

        ::continue::
    end
end)

-- ----------------------------------------------------------------
-- Node definition
-- ----------------------------------------------------------------
minetest.register_node("trampolin_block:trampolin", {
    description    = "Trampolin Block",
    drawtype       = "normal",

    -- Top face: the blue jumping mat; sides: steel frame; bottom: same as side
    tiles = {
        "trampolin_block_top.png",   -- top
        "trampolin_block_side.png",  -- bottom (same steel look)
        "trampolin_block_side.png",  -- side (all four sides)
    },

    groups = {
        cracky  = 2,
        bouncy  = 100,
        oddly_breakable_by_hand = 1,
    },

    sounds = (minetest.get_modpath("default") and default ~= nil)
             and default.node_sound_metal_defaults() or {},

    -- Give a slight elastic feel by making the collision box slightly thinner
    -- so physics kicks in cleanly on the top surface
    collision_box = {
        type  = "fixed",
        fixed = {-0.5, -0.5, -0.5,  0.5, 0.48, 0.5},
    },
    selection_box = {
        type  = "fixed",
        fixed = {-0.5, -0.5, -0.5,  0.5, 0.5, 0.5},
    },

    -- Emit a subtle spring particle when walked on
    on_walk_over = function(pos, node, player)
        minetest.add_particlespawner({
            amount    = 6,
            time      = 0.1,
            minpos    = {x = pos.x - 0.4, y = pos.y + 0.5, z = pos.z - 0.4},
            maxpos    = {x = pos.x + 0.4, y = pos.y + 0.6, z = pos.z + 0.4},
            minvel    = {x = -1,  y = 2,  z = -1},
            maxvel    = {x =  1,  y = 5,  z =  1},
            minacc    = {x = 0,  y = -9.81, z = 0},
            maxacc    = {x = 0,  y = -9.81, z = 0},
            minexptime = 0.3,
            maxexptime = 0.6,
            minsize   = 0.5,
            maxsize   = 1.5,
            texture   = "trampolin_block_top.png",
            glow      = 4,
        })
    end,
})

-- ----------------------------------------------------------------
-- Craft recipe: 3 steel ingots on top, 2 wool in middle, 3 steel
-- at bottom — or use rubber/slime if available
-- ----------------------------------------------------------------
if minetest.get_modpath("default") then
    minetest.register_craft({
        output  = "trampolin_block:trampolin",
        recipe  = {
            {"default:steel_ingot", "default:steel_ingot", "default:steel_ingot"},
            {"default:wool",        "default:wool",         "default:wool"},
            {"default:steel_ingot", "default:steel_ingot",  "default:steel_ingot"},
        },
    })
end

-- Also support crafting with MTG slimeball / rubber if present
if minetest.get_modpath("mobs") or minetest.get_modpath("mobs_mc") then
    -- fallback craft with any registered rubber/slime item
    local rubber = (minetest.registered_items["mobs:slimeball"] and "mobs:slimeball")
                or (minetest.registered_items["mobs_mc:slimeball"] and "mobs_mc:slimeball")
                or nil
    if rubber then
        minetest.register_craft({
            output  = "trampolin_block:trampolin",
            recipe  = {
                {"default:steel_ingot", "default:steel_ingot", "default:steel_ingot"},
                {rubber,                rubber,                 rubber},
                {"default:steel_ingot", "default:steel_ingot",  "default:steel_ingot"},
            },
        })
    end
end

-- ----------------------------------------------------------------
-- Chat command for creative/testing — place a trampolin beneath you
-- ----------------------------------------------------------------
minetest.register_chatcommand("trampolin", {
    description = "Place a Trampolin Block beneath your feet",
    privs       = {interact = true},
    func        = function(name)
        local player = minetest.get_player_by_name(name)
        if not player then return false, "Player not found." end
        local pos    = player:get_pos()
        local below  = {
            x = math.floor(pos.x + 0.5),
            y = math.floor(pos.y) - 1,
            z = math.floor(pos.z + 0.5),
        }
        minetest.set_node(below, {name = "trampolin_block:trampolin"})
        return true, "Trampolin Block placed beneath you! 🕐"
    end,
})

minetest.log("action", "[" .. MOD_NAME .. "] Trampolin Block loaded — bounce physics active.")
