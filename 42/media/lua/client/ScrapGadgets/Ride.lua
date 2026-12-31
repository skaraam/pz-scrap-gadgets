-- Riding a Strider. It moves like a scooter: it goes where it points, leans into turns, and picks up speed and brakes over a moment.
-- When battery and gas are empty you kick, and in kick mode you always do. That is quiet, and the wheels charge the battery a little. The body follows with its own poses, see AnimSets/player/idle.
require "ScrapGadgets/Motion"
local SG = ScrapGadgets

local TURN_SLOW, TURN_FAST = 220, 165 -- fastest turning in degrees per second, standing and at top speed
local PICK_UP, BRAKE = 1.6, 2.2 -- how quickly speed changes: times the top speed, per second
local FULL_LEAN, SOFT = 150, 0.15 -- turning this fast at speed is the deepest lean, and how many seconds the lean takes to follow
local STANDS, STANDS_AFTER = 0.25, 0.15 -- slower than this for this long, and you put a foot down

-- One kick goes from 0 to 1: the foot swings forward, pushes from DOWN to UP, comes back on the deck at BACK, and then you glide. The clips are made to the same numbers.
local DOWN, UP, BACK = 0.20, 0.46, 0.78
local STRIDE = 0.5 -- tiles the foot stays behind while it pushes
local SWING, SLOWEST_PUSH, GLIDE_SECONDS = 1.3, 0.9, 0.4 -- parts of a kick per second in the air and on the ground at least, and how long you glide
local PUSH, DRAG = 6.5, 0.6 -- tiles per second that a push adds and that gliding loses, per second
local PUSH_OFF = 45 -- you only push when it points this close to where you want to go, in degrees
local KICK_SPEED, KICK_EFFORT = 0.9, 0.5 -- parts of running: how fast, and how much stamina
local OVER = 0.2 -- faster than that right after a push, so that it is right on average
-- What the game's own animations make of the character's running speed, in tiles per second
local RUN_LEAST, RUN_MORE, WALK = 2.36, 2.87, 2
local EXHAUSTED = 2 -- above this level of being out of breath nobody runs
local CHARGE = 0.005 -- battery percent for each tile you kick. The motor takes about six times as much for a tile
local POWER_BACK = 5 -- battery percent before the motor takes over again, so that a solar roof doesn't switch it on and off
local STEP = 0.02 -- seconds

local clamp = SG.clamp

local function towards(value, wanted, change) return value + clamp(wanted - value, -change, change) end

-- How fast this character runs right now, with skill, load, injuries and clothes, or nil when out of breath.
function SG.runningPace(player)
    if player:getMoodles():getMoodleLevel(MoodleType.ENDURANCE) > EXHAUSTED then return nil end
    player:updateMovementRates() -- the game doesn't while it thinks that you stand still
    return RUN_LEAST + RUN_MORE * clamp(player:getVariableFloat("RunSpeed", 0.65), 0, 1)
end

-- What running costs the game's characters in this moment.
local function runningEffort(player)
    local each = player:hasTrait(CharacterTrait.ATHLETIC) and 0.8 or player:hasTrait(CharacterTrait.OVERWEIGHT) and 2.9 or 1.4
    local load = ({ [0] = 1, 1.5, 1.9, 2.3 })[player:getMoodles():getMoodleLevel(MoodleType.HEAVY_LOAD)] or 2.8
    return ZomboidGlobals.RunningEnduranceReduce * each * 2.3 * player:getPacingMod() * player:getHyperthermiaMod() * 0.5
        * (player:hasTrait(CharacterTrait.ASTHMATIC) and 1 or 0.7) * load * getGameTime():getMultiplier()
end

-- Half the stamina of running. The game thinks that you stand still and gives some back, so that goes first.
-- It warms you up and trains fitness, half as much as running. When you are out of breath, slow pushes cost nothing, but you don't recover either.
local function tire(player, unit, seconds)
    local stats = player:getStats()
    local left = math.min(stats:get(CharacterStat.ENDURANCE), unit.breath or 1)
    if unit.kickPace then left = math.max(0, left - runningEffort(player) * KICK_EFFORT) end
    stats:set(CharacterStat.ENDURANCE, left)
    unit.breath = left
    player:setMetabolicTarget(Metabolics.Walking5kmh)
    unit.trainFor = (unit.trainFor or 0) + seconds
    if unit.trainFor < 1 then return end
    unit.trainFor = 0
    if unit.kickPace and ZombRand(40) == 0 then addXp(player, Perks.Fitness, 1) end
end

-- Kick mode: you kick although there is power. It stays on until you switch it off, also in a saved game. Returns what to say, or nil.
function SG.setKickMode(unit, on)
    unit.data.kickMode, unit.empty = on or nil, nil
    SG.log("INFO", "kick_mode", { "id", unit.id, "on", on, "battery", math.floor(unit.data.battery) })
    return SG.text(on and "KickModeOn" or "KickModeOff")
end

-- Whether you kick now. Without kick mode that begins when the last power is gone, and ends when there is enough again.
local function kicksNow(player, unit)
    local data = unit.data
    local empty = data.gas <= 0 and (data.battery <= 0 or (unit.empty == true and data.battery < POWER_BACK))
    if not data.kickMode and empty ~= (unit.empty or false) then
        player:Say(SG.text(empty and "KickNow" or "PowerBack"))
        SG.log("INFO", "kick_power", { "id", unit.id, "on", empty, "battery", math.floor(data.battery), "gas", string.format("%.2f", data.gas) })
    end
    unit.empty = empty
    local kicks = empty or data.kickMode == true
    if kicks ~= unit.kicks then unit.kicks, unit.kickAt = kicks, 0 end
    return kicks
end

-- One moment of kicking. Returns the new speed.
local function kick(player, unit, pushing, pace, seconds)
    local at = unit.kickAt or 0
    if pushing and getTimestampMs() >= (unit.paceAt or 0) then
        unit.paceAt, unit.kickPace = getTimestampMs() + 1000, SG.runningPace(player)
    end
    local top = (unit.kickPace or WALK) * KICK_SPEED * SG.speedOf(unit) / unit.def.speed + OVER -- a damaged one rolls badly
    if pushing then tire(player, unit, seconds) else unit.breath = nil end
    while seconds > 0 do
        local step = math.min(seconds, STEP)
        seconds = seconds - step
        local onGround = at >= DOWN and at < UP
        if onGround and pushing then pace = math.max(pace, math.min(top, pace + PUSH * step)) else pace = math.max(0, pace - DRAG * step) end
        if at > 0 or pushing then
            local before = at
            at = at + step * (onGround and math.max(SLOWEST_PUSH, pace * (UP - DOWN) / STRIDE) or at >= BACK and (1 - BACK) / GLIDE_SECONDS or SWING)
            if before < DOWN and at >= DOWN then player:DoFootstepSound("sneak_walk") end -- also what zombies hear: less than the motor
            if at >= 1 then at = pushing and at - 1 or 0 end
        end
    end
    unit.kickAt = at
    return pace
end

-- One moment on a Strider. dx, dy = where the keys or the stick point, or 0, 0, and push = how far the stick is pushed. Returns true while the motor works.
function SG.ride(player, unit, dx, dy, seconds, push)
    local def, pace, off = unit.def, unit.pace or 0, 0
    local keys = dx ~= 0 or dy ~= 0
    if keys then
        local wanted = SG.headingTo(dx, dy)
        local most = TURN_SLOW + (TURN_FAST - TURN_SLOW) * math.min(pace / def.speed, 1)
        unit.heading, unit.spin = SG.ease(unit.heading, unit.spin, wanted, most, seconds)
        off = math.abs(SG.off(unit.heading, wanted))
    else
        SG.turn(unit, unit.heading, seconds)
    end
    local kicks = kicksNow(player, unit)
    local along = keys and off < 90 and math.cos(math.rad(off)) or 0 -- it slows down for a sharp turn
    if kicks then
        pace = kick(player, unit, keys and off < PUSH_OFF, pace, seconds)
        if along < 0.5 then pace = towards(pace, 0, def.speed * BRAKE * seconds) end
    else
        local wanted = SG.speedOf(unit) * along * (push or 1)
        pace = towards(pace, wanted, def.speed * (wanted > pace and PICK_UP or BRAKE) * seconds)
    end
    local fx, fy = SG.wayOf(unit.heading)
    unit.rolling = true
    local far, moved = pace * seconds, 0
    if far >= 0.0005 then
        moved = SG.move(unit, fx * far, fy * far)
        unit.rolled = unit.rolled + moved
        if kicks then unit.data.battery = math.min(100, unit.data.battery + CHARGE * moved) end
        if moved < far * 0.5 then pace = pace * 0.5 end -- against a wall
    elseif not keys then
        pace = 0
    end
    unit.pace, unit.vx, unit.vy = pace, fx * pace, fy * pace
    return keys and not kicks
end

-- How far it leans, from -1 for left to 1 for right, and how hard it speeds up or brakes, from 1 to -1. Also when it drives by itself.
function SG.lean(unit, seconds)
    local pace = SG.speedNow(unit)
    local follow = math.min(1, seconds / SOFT)
    local turning = clamp(unit.spin / FULL_LEAN, -1, 1) * math.min(1, pace / unit.def.speed * 1.5)
    local pushing = seconds > 0 and clamp((pace - (unit.paceWas or pace)) / seconds / (unit.def.speed * PICK_UP), -1, 1) or 0
    unit.paceWas = pace
    unit.lean = (unit.lean or 0) + (turning - (unit.lean or 0)) * follow
    unit.push = (unit.push or 0) + (pushing - (unit.push or 0)) * follow
end

-- The rider's body: one foot on the ground, kicking, or both feet on the deck.
function SG.pose(player, unit, seconds)
    unit.standsFor = SG.speedNow(unit) < STANDS and (unit.standsFor or 0) + seconds or 0
    local at = unit.kicks and unit.kickAt or 0
    local pose = at > 0 and at < BACK and "Kick" or unit.standsFor > STANDS_AFTER and "Stand" or "Ride"
    player:setVariable("ScrapGadgetsPose", pose)
    player:setVariable("ScrapGadgetsKickTime", at)
    player:setVariable("ScrapGadgetsLean", unit.lean or 0)
    player:setVariable("ScrapGadgetsPush", unit.push or 0)
end

function SG.mount(player, unit)
    player:setBlockMovement(true)
    player:setHideWeaponModel(true) -- both hands are on the bar
    unit.pace, unit.kickAt, unit.breath, unit.standsFor = SG.speedNow(unit), 0, nil, 0
    SG.pose(player, unit, STANDS_AFTER * 2)
    player:setVariable("ScrapGadgetsRide", true)
end

function SG.dismount(player, unit)
    player:setBlockMovement(false)
    player:setHideWeaponModel(false)
    player:setVariable("ScrapGadgetsRide", false)
    player:setVariable("ScrapGadgetsPose", "")
    if unit then unit.kicks, unit.empty, unit.kickAt = nil, nil, 0 end
end
