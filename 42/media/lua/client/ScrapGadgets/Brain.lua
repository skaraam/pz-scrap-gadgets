-- What a machine does by itself: Follow, Stay, Auto, Offense, going where it is sent, and coming back when you call.
require "ScrapGadgets/Motion"
require "ScrapGadgets/Power"
require "ScrapGadgets/Weapons"
require "ScrapGadgets/Fetch"
local SG = ScrapGadgets

local NEAR_MIDDLE = 0.15
local ARRIVED, FOLLOW_GAP, GAP_PER_MACHINE, FOLLOW_SLACK = 0.25, 1.3, 0.9, 0.8
local TRAIL_POINTS, TRAIL_STEP = 80, 0.8
local LURE_SECONDS, GIVE_UP_SECONDS = 20, 6
local BRAKE = 2.5 -- how early it slows down before it arrives
local HUNT, LEASH, HUNT_PART = 15, 18, 0.7 -- tiles around you where a turret attacks, how far from you it turns back, and the part of its range that it goes up to
local PREY_MS, REST_MS = 500, 2000 -- how often it looks for the next zombie, and how long it waits when it can't get there
local SCOUT_AHEAD, SCOUT_RADIUS, SCOUT_SIGHT, GROUP, REPORT_MS = 5, 10, 14, 4, 45000

-- A machine talks through you, so you know which one it is.
function SG.say(player, unit, key, a, b) player:Say(SG.text(key, unit.kind, a, b)) end

-- Straight towards a point. stop = how far before it to stop, or nil to drive on. Returns how much of the way it could go, from 0 to 1.
local function head(unit, x, y, seconds, stop, face)
    local dx, dy = x - unit.x, y - unit.y
    local far = math.sqrt(dx * dx + dy * dy)
    if far < 0.01 or seconds <= 0 then return 1 end
    local speed = math.min(SG.speedOf(unit), far / seconds)
    if stop then speed = math.min(speed, 0.4 + math.max(0, far - stop) * BRAKE) end
    return SG.steer(unit, dx / far, dy / far, speed, seconds, face)
end

-- You control it and sent it through an open window or door. Returns true while it is on its way.
function SG.flyThrough(unit, seconds)
    local point = unit.through[1]
    if head(unit, point.x, point.y, seconds, 0, unit.aim) < 0.2 then -- closed in the meantime
        unit.through = nil
        return false
    end
    if SG.distance(unit.x, unit.y, point.x, point.y) <= NEAR_MIDDLE then table.remove(unit.through, 1) end
    if #unit.through == 0 then unit.through = nil end
    return true
end

-- Goes to a place on the same floor. near = how many tiles short of it is enough. With touch, a tile, it goes to where it can reach that tile.
-- Returns "arrived", "moving" or "stuck".
function SG.walk(unit, goal, near, seconds, touch)
    local there = SG.distance(unit.x, unit.y, goal.x, goal.y) <= math.max(near, ARRIVED)
    if touch then there = SG.canTouch(SG.tile(unit.x, unit.y, unit.z), touch) end
    if there then
        unit.way = nil
        return "arrived"
    end
    local now, floor = getTimestampMs(), math.floor(unit.z)
    local moved = unit.wayGoal and SG.distance(unit.wayGoal.x, unit.wayGoal.y, goal.x, goal.y) or math.huge
    if not unit.way or #unit.way == 0 or moved > 1 then
        if now < (unit.searchAt or 0) then
            if not unit.way or #unit.way == 0 then return "stuck" end
        else
            unit.searchAt, unit.wayGoal = now + 400, { x = goal.x, y = goal.y }
            if not touch and SG.clearWay(unit.x, unit.y, floor, goal.x, goal.y, unit) then
                unit.way = { { x = goal.x, y = goal.y } }
            else
                unit.way = SG.findWay(unit.x, unit.y, floor, goal.x, goal.y, unit, math.floor(near), touch)
            end
            if not unit.way then
                unit.searchAt = now + 2000 -- looking again right away would find nothing and cost a lot
                return "stuck"
            end
        end
    end
    local point = unit.way[1]
    if not point then return "arrived" end
    if head(unit, point.x, point.y, seconds, #unit.way == 1 and (touch and 0 or near)) < 0.2 then
        unit.way = nil -- something new is in the way
        return "moving"
    end
    if SG.distance(unit.x, unit.y, point.x, point.y) <= ARRIVED then table.remove(unit.way, 1) end
    return "moving"
end

-- Where you walked, so machines can follow over stairs and around corners.
local trails = {}
function SG.leaveTrail(player)
    local x, y, z = SG.bodyPlace(player)
    local trail = trails[player:getPlayerNum()] or { last = 0 }
    trails[player:getPlayerNum()] = trail
    local newest = trail[#trail]
    if newest and SG.distance(newest.x, newest.y, x, y) > 5 then -- you were moved, for example by a vehicle
        trail = { last = trail.last }
        trails[player:getPlayerNum()] = trail
        newest = nil
    end
    if newest and SG.distance(newest.x, newest.y, x, y) < TRAIL_STEP and math.abs(newest.z - z) < 0.3 then return end
    trail.last = trail.last + 1
    table.insert(trail, { x = x, y = y, z = z, n = trail.last })
    if #trail > TRAIL_POINTS then table.remove(trail, 1) end
end

local function alongTrail(player, unit, seconds)
    local trail = trails[player:getPlayerNum()]
    if not trail or #trail == 0 then return false end
    local point
    if unit.trail then
        for _, p in ipairs(trail) do if p.n == unit.trail then point = p end end
    end
    if not point then
        for i = #trail, 1, -1 do
            local p = trail[i]
            if math.abs(p.z - unit.z) < 0.4 and SG.distance(p.x, p.y, unit.x, unit.y) < 6 and SG.clearWay(unit.x, unit.y, math.floor(unit.z), p.x, p.y, unit) then
                point = p
                break
            end
        end
    end
    if not point then return false end
    unit.trail = point.n
    local got = head(unit, point.x, point.y, seconds)
    if SG.distance(unit.x, unit.y, point.x, point.y) <= ARRIVED then unit.trail = point.n + 1 elseif got < 0.2 then unit.trail = nil end
    return got >= 0.2
end

local function follow(player, unit, index, seconds)
    if unit.def.speed == 0 then return false end
    local x, y, z = SG.bodyPlace(player)
    local gap = FOLLOW_GAP + GAP_PER_MACHINE * math.min(index - 1, 5)
    local sameFloor = math.floor(z) == math.floor(unit.z)
    local far = SG.distance(unit.x, unit.y, x, y)
    if sameFloor and (far <= gap or (not unit.following and far <= gap + FOLLOW_SLACK)) then
        unit.following, unit.way, unit.trail = nil, nil, nil
        return false
    end
    unit.following = true
    if sameFloor and unit.z == math.floor(unit.z) then
        local result = SG.walk(unit, { x = x, y = y }, gap, seconds)
        if result ~= "stuck" then
            unit.trail = nil
            return result == "moving"
        end
    end
    return alongTrail(player, unit, seconds)
end

local COMPASS = { "North", "NorthEast", "East", "SouthEast", "South", "SouthWest", "West", "NorthWest" }
function SG.compass(dx, dy) return SG.text("Direction_" .. COMPASS[math.floor(SG.headingTo(dx, dy) / 45 + 0.5) % 8 + 1]) end

local function report(player, unit)
    local now = getTimestampMs()
    if now < (unit.reportAt or 0) then return end
    unit.reportAt = now + 2000
    local count, sumX, sumY = 0, 0, 0
    SG.eachZombie(unit.x, unit.y, unit.z, SCOUT_SIGHT, function(zombie)
        count, sumX, sumY = count + 1, sumX + zombie:getX(), sumY + zombie:getY()
    end)
    if count < GROUP or (now < (unit.toldAt or 0) and count < 2 * (unit.told or 0)) then return end
    unit.toldAt, unit.told = now + REPORT_MS, count
    local x, y = SG.bodyPlace(player)
    SG.say(player, unit, "Sees", count, SG.compass(sumX / count - x, sumY / count - y))
    SG.log("INFO", "scout_report", { "id", unit.id, "zombies", count, "x", math.floor(sumX / count), "y", math.floor(sumY / count) })
end

-- Circles around a point a little ahead of you and tells you what is there.
local function scout(player, unit, index, seconds)
    report(player, unit)
    local x, y, z = SG.bodyPlace(player)
    if math.floor(z) ~= math.floor(unit.z) or SG.distance(unit.x, unit.y, x, y) > 3 * SCOUT_RADIUS then return follow(player, unit, index, seconds) end
    local trail, aheadX, aheadY = trails[player:getPlayerNum()], 0, 0
    local newest, older = trail and trail[#trail], trail and trail[math.max(1, #trail - 4)]
    if newest and older ~= newest then
        local far = math.max(0.1, SG.distance(older.x, older.y, newest.x, newest.y))
        aheadX, aheadY = (newest.x - older.x) / far * SCOUT_AHEAD, (newest.y - older.y) / far * SCOUT_AHEAD
    end
    if not unit.lap then
        unit.angle = (unit.angle or 0) + 0.8
        local lap = { x = math.floor(x + aheadX + math.cos(unit.angle) * SCOUT_RADIUS) + 0.5, y = math.floor(y + aheadY + math.sin(unit.angle) * SCOUT_RADIUS) + 0.5 }
        local square = SG.tile(lap.x, lap.y, z)
        if not square or not square:TreatAsSolidFloor() or square:isSolid() or square:isSolidTrans() then return false end
        unit.lap, unit.way, unit.searchAt = lap, nil, 0
    end
    if SG.walk(unit, unit.lap, 1, seconds) == "moving" then return true end
    unit.lap = nil
    return false
end

-- The nearest zombie around you that it sees, or nil.
local function preyOf(unit, x, y)
    local found, nearest = nil, math.huge
    SG.eachZombie(x, y, unit.z, HUNT, function(zombie)
        local far = SG.distance(unit.x, unit.y, zombie:getX(), zombie:getY())
        if far < nearest and SG.clearShot(unit, zombie:getX(), zombie:getY(), zombie:getZ()) then found, nearest = zombie, far end
    end)
    return found
end

-- Offense: it shoots every zombie in its range, also those that haven't noticed anyone. One that can move goes to the others around you, and comes back when you leave.
local function attack(player, unit, index, seconds)
    local shooting = SG.guard(player, unit, true)
    if unit.def.speed == 0 then return shooting end
    local x, y, z = SG.bodyPlace(player)
    if math.floor(z) ~= math.floor(unit.z) or SG.distance(unit.x, unit.y, x, y) > LEASH then unit.homeward = true end
    if unit.homeward then
        unit.prey = nil
        if follow(player, unit, index, seconds) or unit.following then return true end
        unit.homeward = nil
    end
    if shooting then
        unit.way, unit.following = nil, nil -- it stands still for a good aim
        return true
    end
    local now = getTimestampMs()
    if now >= (unit.preyAt or 0) then
        unit.preyAt = now + PREY_MS
        local before = unit.prey
        unit.prey = not SG.gunTrouble(unit) and preyOf(unit, x, y) or nil
        if unit.prey and not before then SG.log("DEBUG", "attack", { "id", unit.id, "kind", unit.kind, "x", math.floor(unit.prey:getX()), "y", math.floor(unit.prey:getY()) }) end
    end
    local prey = unit.prey
    if prey and not prey:isDead() then
        unit.wantAim = SG.headingTo(prey:getX() - unit.x, prey:getY() - unit.y)
        if SG.walk(unit, { x = prey:getX(), y = prey:getY() }, SG.rangeOf(unit) * HUNT_PART, seconds) == "moving" then return true end
        unit.prey, unit.preyAt = nil, now + REST_MS
    end
    return follow(player, unit, index, seconds)
end

-- "Call back": it comes to you, over stairs too when you walked there, and then goes on with what it did before.
local function comeBack(player, unit, index, seconds)
    local goal = unit.data.goal
    local x, y, z = SG.bodyPlace(player)
    local busy = follow(player, unit, math.min(index, 3), seconds)
    if not busy and not unit.following then
        unit.data.mode, unit.data.goal, unit.stuckFor = goal.after or "Stay", nil, nil
        SG.log("INFO", "came_back", { "id", unit.id, "kind", unit.kind, "mode", unit.data.mode })
        return false
    end
    unit.stuckFor = busy and 0 or (unit.stuckFor or 0) + seconds
    if unit.stuckFor >= GIVE_UP_SECONDS then
        unit.data.mode, unit.data.goal, unit.stuckFor, unit.following = "Stay", nil, nil, nil
        SG.say(player, unit, "NoWayBack")
        SG.log("INFO", "call_back_failed", { "id", unit.id, "x", math.floor(unit.x), "y", math.floor(unit.y), "z", unit.z, "toX", math.floor(x), "toY", math.floor(y), "toZ", z })
    end
    return busy
end

-- Sent somewhere with the Control Deck. A Pawn makes noise on the way and goes off there. A hauler can load what lies there.
local function errand(player, unit, seconds)
    local goal, result = unit.data.goal, "stuck"
    if math.floor(goal.z) == math.floor(unit.z) then result = SG.walk(unit, goal, 0, seconds) end
    if result == "moving" then
        unit.stuckFor = 0
        return true
    end
    if result == "stuck" then
        unit.stuckFor = (unit.stuckFor or 0) + seconds
        if unit.stuckFor < GIVE_UP_SECONDS then return false end
        SG.say(player, unit, "CantGetThere")
    elseif unit.def.bomb and SG.payloadOf(unit) then
        SG.detonate(player, unit, "arrived")
        return false
    elseif unit.def.bomb then
        unit.lureFor = (unit.lureFor or 0) + seconds
        if unit.lureFor < LURE_SECONDS then return true end
    elseif goal.load then
        if SG.handsBusy(unit) then return true end
        local function done(count, full)
            SG.say(player, unit, full and "IsFull" or count == 0 and "FoundNothing" or count == 1 and "LoadedOne" or "LoadedMany", count)
            unit.data.goal, unit.stuckFor = { back = true, after = goal.after }, nil -- and brings it to you
        end
        if SG.loadGround(player, unit, done) == false then done(0, false) end
        return true
    end
    unit.data.goal, unit.data.mode, unit.stuckFor, unit.lureFor = nil, "Stay", nil, nil
    return false
end

-- Where a turret or camera looks when it has nothing better to do.
local function lookAround(unit, busy)
    if unit.data.mode == "Stay" and not unit.def.head then return unit.heading end
    return unit.heading + (busy and 20 or 60) * math.sin(unit.clock * 0.6)
end

-- One moment of a machine that acts by itself. Returns true when it was busy.
function SG.think(player, unit, index, seconds)
    local data, def, busy = unit.data, unit.def, false
    unit.lure = def.bomb and data.goal ~= nil and not data.goal.back and SG.hasPower(unit) -- it rings where you send it, not on the way back to you
    if not SG.hasPower(unit) then
        SG.hover(unit, false, seconds)
        if not unit.dark and (data.mode ~= "Stay" or data.goal) then
            unit.dark = true
            SG.say(player, unit, "OutOfPower")
            SG.log("INFO", "out_of_power", { "id", unit.id, "kind", unit.kind })
        end
        return false
    end
    unit.dark = nil
    unit.wantAim = nil
    if data.goal then
        if data.goal.back then busy = comeBack(player, unit, index, seconds) else busy = errand(player, unit, seconds) end
        if SG.units[unit.id] ~= unit then return false end
    elseif data.mode == "Follow" then
        busy = follow(player, unit, index, seconds)
    elseif data.mode == "Auto" then
        if def.turret then
            local shooting = SG.guard(player, unit)
            busy = def.speed > 0 and follow(player, unit, index, seconds) or shooting
        elseif def.haul then
            busy = SG.fetch(player, unit, seconds) or follow(player, unit, index, seconds)
        elseif def.scout then
            busy = scout(player, unit, index, seconds)
        end
    elseif data.mode == "Offense" then
        busy = attack(player, unit, index, seconds)
    end
    if def.turret or def.head then SG.turnAim(unit, unit.wantAim or lookAround(unit, busy), seconds) end
    SG.hover(unit, data.mode ~= "Stay" or data.goal ~= nil, seconds)
    return busy
end
