-- How machines move: they speed up, slow down and turn smoothly, hover, and keep out of each other's way.
require "ScrapGadgets/Path"
require "ScrapGadgets/Power"
local SG = ScrapGadgets

local TURN, AIM_TURN = 220, 300 -- fastest turning in degrees per second: the machine, and its turret or camera
local SOFT = 7 -- how early turning slows down before it is done
local GROUND_GRIP, AIR_GRIP = 5, 2.2 -- how quickly speed changes: times the top speed, per second
local FACING = 65 -- a ground machine turns first when it is off by more than this
local HOVER, TALL, LOW, LIFT_PER_SECOND = 0.5, 0.92, 0.205, 0.7 -- heights in floors. LOW is how far its hands reach down, and still too high for zombies.
local SINK_MS = 300
local PUSH, PUSH_SPEED = 0.9, 1.4

local function clamp(value, low, high) return math.max(low, math.min(high, value)) end
SG.clamp = clamp

-- How far off an angle is, from -180 to 180.
function SG.off(angle, wanted) return SG.fullTurn(wanted - angle + 180) - 180 end

-- Turns an angle toward another: starts softly, ends softly, never goes past it. Returns the new angle and turning speed.
function SG.ease(angle, spin, wanted, most, seconds)
    local off = SG.off(angle, wanted)
    local change = most * 6 * seconds
    spin = spin + clamp(clamp(off * SOFT, -most, most) - spin, -change, change)
    local step = spin * seconds
    if math.abs(off) < 0.05 or (step * off > 0 and math.abs(step) >= math.abs(off)) then return SG.fullTurn(wanted), 0 end
    return SG.fullTurn(angle + step), spin
end

function SG.turn(unit, wanted, seconds) unit.heading, unit.spin = SG.ease(unit.heading, unit.spin, wanted, TURN, seconds) end
function SG.turnAim(unit, wanted, seconds) unit.aim, unit.aimSpin = SG.ease(unit.aim, unit.aimSpin, wanted, AIM_TURN, seconds) end

function SG.speedOf(unit) return unit.def.speed * (unit.data.condition < 30 and 0.6 or 1) end
function SG.speedNow(unit) return math.sqrt(unit.vx * unit.vx + unit.vy * unit.vy) end

-- Brings the machine's speed closer to (vx, vy) and moves it. Returns how much of the way it could go, from 0 to 1. Waiting at a door counts as 1.
local function roll(unit, vx, vy, seconds)
    local dx, dy = vx - unit.vx, vy - unit.vy
    local off, most = math.sqrt(dx * dx + dy * dy), unit.def.speed * (unit.def.flies and AIR_GRIP or GROUND_GRIP) * seconds
    if off > most then dx, dy = dx / off * most, dy / off * most end
    unit.vx, unit.vy, unit.rolling = unit.vx + dx, unit.vy + dy, true
    local far = SG.speedNow(unit) * seconds
    if far < 0.0005 then
        unit.vx, unit.vy = 0, 0
        return 1
    end
    local moved, waiting = SG.move(unit, unit.vx * seconds, unit.vy * seconds)
    unit.rolled = unit.rolled + moved
    if moved < far * 0.5 then unit.vx, unit.vy = unit.vx * 0.5, unit.vy * 0.5 end
    return waiting and 1 or moved / far
end

-- Drives in a direction (dx, dy has length 1). face = where a flying machine looks, otherwise it looks where it goes.
function SG.steer(unit, dx, dy, speed, seconds, face)
    local wanted = SG.headingTo(dx, dy)
    SG.turn(unit, unit.def.flies and face or wanted, seconds)
    if not unit.def.flies then
        local off = math.abs(SG.off(unit.heading, wanted))
        speed = off > FACING and 0 or speed * math.cos(math.rad(off))
    end
    return roll(unit, dx * speed, dy * speed, seconds)
end

-- Nothing drives it right now: it rolls or glides to a stop.
function SG.coast(unit, seconds)
    if unit.vx ~= 0 or unit.vy ~= 0 then roll(unit, 0, 0, seconds) end
    if unit.spin ~= 0 then SG.turn(unit, unit.heading, seconds) end
end

local function onSomething(unit) -- water, furniture or a car: nowhere to land
    local square = SG.tile(unit.x, unit.y, unit.z)
    return square ~= nil and (square:isWaterSquare() or square:isSolidTrans() or square:isVehicleIntersecting())
end

-- Goes down until its hands reach the ground, for as long as this is called. Returns true when it is there, or can't get lower.
function SG.sink(unit)
    if onSomething(unit) then return true end
    unit.sinkUntil = getTimestampMs() + SINK_MS
    return unit.lift < LOW + 0.03
end

-- Flying machines go up when they are in use, and higher over a tall fence.
function SG.hover(unit, up, seconds)
    if not unit.def.flies then return end
    if SG.hasPower(unit) and onSomething(unit) then up = true end
    local now = getTimestampMs()
    local wanted = up and (now < (unit.climbUntil or 0) and TALL or now < (unit.sinkUntil or 0) and LOW or HOVER) or 0
    local off = wanted - unit.lift
    local step = clamp(off * 4, -LIFT_PER_SECOND, LIFT_PER_SECOND) * seconds
    if math.abs(off) < 0.004 or math.abs(step) >= math.abs(off) then unit.lift = wanted else unit.lift = unit.lift + step end
end

-- Two things on the same floor and at about the same height need room beside each other.
local function pushFrom(unit, x, y, room)
    local dx, dy = unit.x - x, unit.y - y
    local far = math.sqrt(dx * dx + dy * dy)
    if far >= room then return 0, 0 end
    if far < 0.01 then return SG.wayOf(unit.clock * 6) end -- exactly the same place: any way out is good
    local push = (room - far) / room
    return dx / far * push, dy / far * push
end

local function parked(unit) return unit.data.mode == "Stay" and not unit.data.goal and not unit.controlled end

-- Keeps machines apart, and lets one that is in your way step aside. A standing turret doesn't move, the others move around it.
-- A machine that stays holds its place when others pass by. Only one that you steer can push it.
function SG.spread(player, unit, seconds)
    if unit.def.speed == 0 or unit.controlled then return false end
    local sumX, sumY = 0, 0
    for _, other in pairs(SG.units) do
        local yields = not parked(unit) or parked(other) or other.controlled
        if other ~= unit and yields and math.floor(other.z) == math.floor(unit.z) and math.abs(other.lift - unit.lift) < 0.3 then
            local dx, dy = pushFrom(unit, other.x, other.y, (unit.def.size + other.def.size) * PUSH)
            sumX, sumY = sumX + dx, sumY + dy
        end
    end
    if unit.data.mode ~= "Stay" and unit.lift < 0.3 then
        local x, y, z = SG.bodyPlace(player)
        if math.floor(z) == math.floor(unit.z) then
            local dx, dy = pushFrom(unit, x, y, unit.def.size + 0.25)
            sumX, sumY = sumX + dx, sumY + dy
        end
    end
    local far = math.sqrt(sumX * sumX + sumY * sumY)
    if far < 0.02 then return false end
    local step = math.min(far * 4, 1) * PUSH_SPEED * seconds
    return SG.move(unit, sumX / far * step, sumY / far * step) > 0
end

-- A gun that flies is knocked back by its own shot: it jumps back with its nose up, then leans forward to get back to its place, and settles.
-- That takes battery and time. strength = 1 for a normal pistol round. Returns how much longer it has to wait for the next shot, in milliseconds.
function SG.recoil(unit, strength)
    local def = unit.def.recoil
    if not def then return 0 end
    strength = math.min(strength, 2)
    SG.useBattery(unit, def.battery * strength)
    local jolt = unit.jolt or { back = 0, backSpeed = 0, tip = 0, tipSpeed = 0 }
    jolt.way, jolt.backSpeed, jolt.tipSpeed = unit.aim, jolt.backSpeed + def.push * strength, jolt.tipSpeed + def.tip * strength
    unit.jolt = jolt
    return def.wait
end

local SWING, BACK_BRAKE, TIP_BRAKE = 8, 7.2, 4.8 -- how fast it swings around its place, and how soon that calms down
local function steady(unit, seconds)
    local jolt = unit.jolt
    if not jolt then return end
    while seconds > 0 do
        local step = math.min(seconds, 0.02)
        seconds = seconds - step
        jolt.backSpeed = jolt.backSpeed - (SWING * SWING * jolt.back + BACK_BRAKE * jolt.backSpeed) * step
        jolt.tipSpeed = jolt.tipSpeed - (SWING * SWING * jolt.tip + TIP_BRAKE * jolt.tipSpeed) * step
        jolt.back, jolt.tip = jolt.back + jolt.backSpeed * step, jolt.tip + jolt.tipSpeed * step
    end
    if math.abs(jolt.back) + math.abs(jolt.backSpeed) < 0.01 and math.abs(jolt.tip) + math.abs(jolt.tipSpeed) < 0.5 then unit.jolt = nil end
end

-- What only the eye sees: turning wheels and rotors, a jolt from a shot, and time for hovering.
function SG.animate(unit, seconds)
    unit.clock = unit.clock + seconds
    if not unit.def.flies then return end
    steady(unit, seconds)
    local wanted = (unit.lift > 0.02 or unit.controlled) and 1 or 0
    unit.rotorSpeed = unit.rotorSpeed + clamp(wanted - unit.rotorSpeed, -0.6 * seconds, 1.5 * seconds)
    unit.rotor = (unit.rotor + 1500 * unit.rotorSpeed * seconds) % 360
end
