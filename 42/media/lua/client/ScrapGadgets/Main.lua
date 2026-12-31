-- Runs all machines of a player, once per frame.
require "ScrapGadgets/Control"
require "ScrapGadgets/Eyes"
require "ScrapGadgets/Damage"
require "ScrapGadgets/Draw"
require "ScrapGadgets/Hands"
local SG = ScrapGadgets

local LONGEST = 1 -- seconds per update, for slow moments and fast forward
local WRECK_REACH, WRECK_PER_ZOMBIE, WRECK_SECONDS = 1.2, 0.7, 0.5 -- condition percent per second and zombie
local SETTLED_SECONDS, KICK_BACK = 0.3, 0.5 -- standing still this long counts as stopped; how fast a barrel comes back after a shot
local LEFT_OVER = { "Base.ScrapMetal", "Base.ScrapMetal", "Base.ElectronicsScrap", "Base.ElectronicsScrap", "ScrapGadgets.RadioLink" }

-- Zombies wreck ground machines they stand at. They can't reach flying ones.
local function wear(player, unit, seconds)
    unit.wearFor = (unit.wearFor or 0) + seconds
    if unit.wearFor < WRECK_SECONDS then return end
    local time = unit.wearFor
    unit.wearFor = 0
    if unit.lift > 0.2 then return end
    local count = 0
    SG.eachZombie(unit.x, unit.y, unit.z, WRECK_REACH, function() count = count + 1 end)
    local damage = math.min(count, 5) * WRECK_PER_ZOMBIE * time * SG.setting("ZombieDamage") / 100
    if damage <= 0 then return end
    if not SG.infinite(unit, "condition") then unit.data.condition = unit.data.condition - damage end
    local now = getTimestampMs()
    if now >= (unit.clangAt or 0) then
        unit.clangAt = now + 1500
        SG.tile(unit.x, unit.y, unit.z):playSound("ZombieThumpMetal")
        SG.burst(player, unit, 4)
        SG.log("DEBUG", "machine_hit", { "id", unit.id, "zombies", count, "condition", math.floor(unit.data.condition) })
    end
    if unit.data.condition > 0 then return end
    if unit.controlled then SG.stopControl(player, "machine_destroyed") end
    SG.say(player, unit, "IsWrecked")
    if SG.payloadOf(unit) then SG.detonate(player, unit, "zombies") else SG.destroy(player, unit, "zombies", LEFT_OVER) end
end

local function run(player, unit, index, seconds, now)
    local busy
    unit.rolling = false
    if unit.controlled then busy = SG.drive(player, seconds) else busy = SG.think(player, unit, index, seconds) end
    if SG.units[unit.id] ~= unit then return end -- it blew up
    local handy = SG.moveHands(unit, seconds) -- it turned or moved to reach something
    if not unit.rolling and not handy then SG.coast(unit, seconds) end
    local pushed = SG.spread(player, unit, seconds)
    SG.closeBehind(player, unit)
    SG.power(unit, seconds, busy, now)
    SG.camera(player, unit)
    SG.animate(unit, seconds)
    if unit.def.ride then
        SG.lean(unit, seconds)
        local session = unit.controlled and SG.session(player)
        if session and session.riding then SG.pose(player, unit, seconds) end
    end
    SG.showDamage(player, unit, seconds)
    unit.kick = math.max(0, (unit.kick or 0) - KICK_BACK * seconds)
    unit.stillFor = (pushed or SG.speedNow(unit) > 0) and 0 or (unit.stillFor or 0) + seconds
    SG.show(unit, unit.stillFor >= SETTLED_SECONDS)
    wear(player, unit, seconds)
end

local function onUpdate(player)
    if player:isDead() then
        SG.stopControl(player, "died")
        SG.letGo(player)
        return
    end
    local memory, session = SG.memory(player), SG.session(player)
    if (memory.home or memory.riding) and not session then SG.stopControl(player, "game_loaded") end
    SG.clearBodies(player)
    if not SG.any(memory.machines) then
        if session then SG.stopControl(player, "machine_gone") end
        return
    end
    if session and SG.units[session.unit.id] ~= session.unit then
        SG.stopControl(player, "machine_gone")
        player:Say(SG.text("MachineGone"))
    end
    SG.leaveTrail(player)
    if player:getPlayerNum() == 0 then SG.moveBits(math.min(getGameTime():getTimeDelta(), LONGEST)) end
    local seconds, now = math.min(getGameTime():getTimeDelta(), LONGEST), getGameTime():getWorldAgeHours()
    SG.eachUnit(player, function(unit, index)
        local ok, err = pcall(run, player, unit, index, seconds, now)
        if ok then return end
        SG.log("ERROR", "machine_failed", { "id", unit.id, "kind", unit.kind, "mode", unit.data.mode, "error", '"' .. tostring(err) .. '"' })
        if unit.controlled then pcall(SG.stopControl, player, "error") end
        unit.data.mode, unit.data.goal, unit.job, unit.way = "Stay", nil, nil, nil -- never the same error again and again
    end)
end

-- An error here must never leave the player stuck without a body.
local function safeUpdate(player)
    local ok, err = pcall(onUpdate, player)
    if ok then return end
    SG.log("ERROR", "update_failed", { "error", '"' .. tostring(err) .. '"' })
    if SG.isControlling(player) or SG.session(player) then
        pcall(SG.stopControl, player, "error")
        SG.memory(player).home = nil
    end
end

Events.OnPlayerUpdate.Add(safeUpdate)
Events.OnPlayerDeath.Add(safeUpdate)
