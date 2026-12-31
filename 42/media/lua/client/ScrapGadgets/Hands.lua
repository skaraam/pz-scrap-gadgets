-- The little hands of Cassie and Valo. They are folded away, and reach out when the machine picks something up, opens a door or presses a switch.
-- What it does happens when the hand gets there. A machine without hands does it at once.
require "ScrapGadgets/Motion"
local SG = ScrapGadgets

local REACH, GRAB, FOLD = 0.4, 0.12, 0.42 -- seconds: stretching out, closing the hand, and folding back
local STEPS = 8 -- pictures of an arm from folded to stretched out
local HIGH = 2 * STEPS + 1 -- the first pictures reach low, for the ground. These come after them, for shelves, doors and switches.
local INWARD, OUTWARD = 25, 90 -- how far an arm turns to the side of the other one, and away from it, in degrees
local TURN_FROM = 0.6 -- how far it is stretched out before it turns, because a folded arm would hit the body
local NEAR = 0.5 -- tiles: a flying machine comes this close by itself
local PATIENCE = 1.5 -- seconds until it stops turning, coming closer and sinking, and just reaches out

local function soft(t) return t * t * (3 - 2 * t) end

-- Where a shoulder is in the world.
local function shoulder(unit, side)
    local spot, fx, fy = unit.def.hands, SG.wayOf(unit.heading)
    return unit.x - fx * spot.back - fy * spot.side * side, unit.y - fy * spot.back + fx * spot.side * side
end

-- How far a hand has to turn to reach a place, seen from straight ahead, or nil when it can't turn that far. side = -1 is left, 1 is right.
local function turnFor(unit, side, x, y)
    if SG.distance(unit.x, unit.y, x, y) < 0.45 then return 0, true end -- right below it
    local sx, sy = shoulder(unit, side)
    local off = SG.off(unit.heading, SG.headingTo(x - sx, y - sy))
    local most, least = side == 1 and OUTWARD or INWARD, side == 1 and INWARD or OUTWARD
    return SG.clamp(off, -least, most), off <= most and off >= -least
end

function SG.handsBusy(unit) return unit.hands ~= nil and (unit.hands[-1] ~= nil or unit.hands[1] ~= nil) end

-- A hand is on its way, so what it reaches for hasn't happened yet.
function SG.reaching(unit)
    for _, hand in pairs(unit.hands or {}) do if hand.action then return true end end
    return false
end

-- Reaches for a place and then does something, for example takes what lies there. low = it is on the ground.
-- action may return a line to say. Without hands, or when both are busy, it happens right away and the line is returned instead.
function SG.reachFor(unit, x, y, low, action)
    local hands = unit.hands or {}
    unit.hands = hands
    local side
    if unit.def.hands then
        local _, right = turnFor(unit, 1, x, y)
        local first = right and unit.lastHand ~= 1 and 1 or -1
        side = not hands[first] and first or not hands[-first] and -first or nil
    end
    if not side then return action() end
    unit.lastHand = side
    hands[side] = { time = 0, waited = 0, x = x, y = y, low = low, action = action }
    return nil
end

-- Before it reaches out it faces the thing, and a flying machine comes closer and sinks. When you steer, you do the first two. Returns true when it is ready.
local function getReady(unit, side, hand, seconds)
    hand.waited = hand.waited + seconds
    if hand.waited > PATIENCE then return true, false end
    local ready, moved = true, false
    local wanted, far = SG.headingTo(hand.x - unit.x, hand.y - unit.y), SG.distance(unit.x, unit.y, hand.x, hand.y)
    if unit.controlled then -- you do that
    elseif not unit.def.flies then
        local _, fits = turnFor(unit, side, hand.x, hand.y)
        if far >= NEAR and not fits then
            SG.turn(unit, wanted, seconds)
            ready, moved = false, true
        end
    elseif far > NEAR then
        local dx, dy = SG.wayOf(wanted)
        SG.steer(unit, dx, dy, math.min(SG.speedOf(unit), 0.4 + (far - NEAR) * 2.5), seconds)
        ready, moved = false, true
    end
    if hand.low and unit.def.flies and not SG.sink(unit) then ready = false end
    return ready, moved
end

-- Moves the hands on. Returns true when the machine turned or moved for it.
function SG.moveHands(unit, seconds)
    if not SG.handsBusy(unit) then return false end
    if not SG.hasPower(unit) then
        unit.hands, unit.grabbing = nil, nil
        return false
    end
    local moved = false
    for _, side in ipairs({ -1, 1 }) do
        local hand = unit.hands[side]
        if hand then
            local ready = hand.time > 0
            if not ready then
                local turned
                ready, turned = getReady(unit, side, hand, seconds)
                moved = moved or turned
            end
            if ready then
                hand.time = hand.time + seconds
                if hand.low and unit.def.flies and hand.time < REACH + GRAB then SG.sink(unit) end
                if hand.action and hand.time >= REACH then
                    local action = hand.action
                    hand.action = nil
                    local line = action()
                    if line then unit.player:Say(line) end
                end
                if hand.time >= REACH + GRAB + FOLD then unit.hands[side] = nil end
            end
        end
    end
    return moved
end

-- Which picture of an arm to draw, and which way it points from straight ahead.
function SG.armPose(unit, side)
    local hand = unit.hands and unit.hands[side]
    if not hand or hand.time == 0 then return 0, 0 end
    local first, time, out, picture = hand.low and 0 or HIGH, hand.time, 1, nil
    if time < REACH then
        out = soft(time / REACH)
        picture = math.floor(out * STEPS + 0.5)
    elseif time < REACH + GRAB then
        picture = time < REACH + GRAB / 2 and HIGH or 2 * STEPS
    else
        out = 1 - soft(math.min(1, (time - REACH - GRAB) / FOLD))
        picture = math.floor(out * STEPS + 0.5)
        if picture > 0 then picture = picture + STEPS end
    end
    if time <= REACH then hand.turn = turnFor(unit, side, hand.x, hand.y) end
    return picture == 0 and 0 or first + picture, (hand.turn or 0) * math.max(0, (out - TURN_FROM) / (1 - TURN_FROM))
end
