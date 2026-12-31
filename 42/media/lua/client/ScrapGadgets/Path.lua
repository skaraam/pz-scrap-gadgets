-- Where a machine can go, how it gets there, and the doors it opens on the way.
require "ScrapGadgets/World"
local SG = ScrapGadgets

local MAX_TILES = 700 -- looked at per search
local STEP = 0.35 -- longest single move, so nothing jumps over a wall
local CLEAR_LIFT, CLIMB_MS = 0.85, 1500 -- how high a flying machine must be to get over a tall fence
local HANDY_DOOR_MS = 1200 -- with hands it takes a moment until the door moves
local DOOR_MS, BAD_DOOR_MS, DOOR_BEHIND, DOOR_FREE = 400, 30000, 1.6, 1.3

local OPEN = "open" -- an open window or door that a flying machine can go through
local THROUGH_LOW, THROUGH_HIGH = 0.4, 0.62 -- how high it flies through one
local THROUGH_REACH, MIDDLE = 6, 0.25

local function isDoor(what) return what ~= nil and what ~= "tall" end

-- A closed door or gate between two neighbor tiles that this machine can open, or nil.
local function doorFor(from, to, unit)
    local door = from:getDoorTo(to)
    if not door or door:IsOpen() or door:isBarricaded() then return nil end
    if unit.badDoors and getTimestampMs() < (unit.badDoors[door] or 0) then return nil end
    if (door:isLocked() or door:isLockedByKey()) and not unit.player:getInventory():haveThisKeyId(door:getKeyId()) then return nil end
    return door
end

-- Presses the door once: open or close. A door that doesn't move, for example because a car stands there, is left alone for a while.
function SG.useDoor(unit, door)
    local before = door:IsOpen()
    door:ToggleDoor(unit.player)
    local worked = door:IsOpen() ~= before
    if not worked then
        unit.badDoors = unit.badDoors or {}
        unit.badDoors[door] = getTimestampMs() + BAD_DOOR_MS
    end
    SG.log("DEBUG", "door", { "id", unit.id, "open", door:IsOpen(), "worked", worked })
    return worked
end

local function openOnTheWay(unit, door, from, to)
    if getTimestampMs() < (unit.doorAt or 0) then return end
    unit.doorAt = getTimestampMs() + (unit.def.hands and HANDY_DOOR_MS or DOOR_MS)
    SG.reachFor(unit, (from:getX() + to:getX() + 1) / 2, (from:getY() + to:getY() + 1) / 2, false, function()
        if door:IsOpen() then return end -- somebody else was faster
        if SG.useDoor(unit, door) then unit.openedDoor = { door = door, x = from:getX() + 0.5, y = from:getY() + 0.5, z = from:getZ() } end
    end)
end

-- It closes a door that it opened by itself, once nobody stands in it.
function SG.closeBehind(player, unit)
    local open = unit.openedDoor
    if not open then return end
    if SG.distance(unit.x, unit.y, open.x, open.y) < DOOR_BEHIND + unit.def.size then return end
    local x, y, z = SG.bodyPlace(player)
    if math.floor(z) == open.z and SG.distance(x, y, open.x, open.y) < DOOR_FREE then return end
    for _, other in pairs(SG.units) do
        if other ~= unit and SG.distance(other.x, other.y, open.x, open.y) < DOOR_FREE then return end
    end
    unit.openedDoor = nil
    if open.door:getSquare() and open.door:IsOpen() then SG.useDoor(unit, open.door) end
end

-- The window or door between two neighbor tiles, for a machine that flies: "open", or what keeps it out, or nil when there is none. Then also "Window" or "Door".
local function opening(from, to)
    local door = from:getDoorTo(to)
    if door then return door:isBarricaded() and "Barricaded" or door:IsOpen() and OPEN or "IsClosed", "Door" end
    local edge = from:getHoppableTo(to) -- a low fence, or the frame of a window, also when the glass is shut
    if not edge or edge:isHoppable() then return nil end
    local window = from:getWindowTo(to)
    if window and not window:IsOpen() and not window:isDestroyed() then return "IsClosed", "Window" end
    local frame = window or instanceof(edge, "BarricadeAble") and edge or nil
    if frame and frame:isBarricaded() then return "Barricaded", "Window" end
    local curtain = frame and frame:HasCurtains()
    return curtain and not curtain:IsOpen() and "CurtainsClosed" or OPEN, "Window"
end

-- Flying: over low fences, over everything that stands between two tiles without a roof, such as tall fences, gates and garden walls,
-- and through open windows and doors.
local function flyOver(from, to)
    local outside = from:isOutside() and to:isOutside()
    if not outside then
        local state = opening(from, to)
        if state then return state == OPEN, state == OPEN and OPEN or nil end
    end
    if not from:isBlockedTo(to) then return true end
    local edge = from:getHoppableTo(to)
    if edge and edge:isHoppable() then return true end
    if outside then return true, "tall" end
    return false
end

-- From one tile to one of its four neighbors on the same floor. Also returns "tall" or the door that has to be opened first.
local function canCross(from, to, unit)
    if not from or not to or not to:TreatAsSolidFloor() then return false end
    if to:isSolid() or to:getTree() then return false end
    if unit.def.flies then return flyOver(from, to) end -- also over furniture, cars and water
    if to:isSolidTrans() or to:isVehicleIntersecting() or to:isWaterSquare() then return false end
    if from:isBlockedTo(to) then
        local door = doorFor(from, to, unit)
        return door ~= nil, door
    end
    if from:isHoppableTo(to) and not from:getDoorTo(to) then return false end -- an open window: nothing that rolls climbs through it
    return not from:testPathFindAdjacent(nil, to:getX() - from:getX(), to:getY() - from:getY(), 0)
end

function SG.canPass(from, to, unit)
    if not from or not to then return false end
    local x, y, z = from:getX(), from:getY(), from:getZ()
    if x == to:getX() or y == to:getY() then return canCross(from, to, unit) end
    -- diagonal: both corners must be free, and not through a door
    local a, b, tall = SG.tile(to:getX(), y, z), SG.tile(x, to:getY(), z), nil
    for _, pair in ipairs({ { from, a }, { a, to }, { from, b }, { b, to } }) do
        local ok, what = canCross(pair[1], pair[2], unit)
        if not ok or isDoor(what) then return false end
        tall = tall or what
    end
    return true, tall
end

-- True when a machine on this tile can reach something on that tile: it is the same tile, or next to it without a wall or closed door in between.
function SG.canTouch(here, there)
    if not here or not there or here:getZ() ~= there:getZ() then return false end
    if math.abs(here:getX() - there:getX()) > 1 or math.abs(here:getY() - there:getY()) > 1 then return false end
    return here == there or here:canReachTo(there)
end

-- The height after moving from (x, y, z) to (nx, ny). nil when something is in the way, and "wait" when it is only a matter of time.
local function landing(unit, nx, ny)
    local x, y, z = unit.x, unit.y, unit.z
    local floor = math.floor(z + 0.001)
    local from, to = SG.tile(x, y, floor), SG.tile(nx, ny, floor)
    if not from then return nil end
    if from ~= to and from:HasStairs() and z - floor > 0.55 then -- off the top of the stairs
        local up = SG.tile(nx, ny, floor + 1)
        if up and up:isSolidFloor() then return floor + 1 end
    end
    if to and from ~= to then
        local ok, what = SG.canPass(from, to, unit)
        if ok and what == "tall" then
            unit.climbUntil = getTimestampMs() + CLIMB_MS
            if unit.lift < CLEAR_LIFT then return nil, "wait" end
        elseif ok and what == OPEN then
            if unit.controlled and not unit.through then return nil end -- then you decide, see SG.openingNear
            unit.climbUntil = nil
            if unit.lift < THROUGH_LOW or unit.lift > THROUGH_HIGH then return nil, "wait" end
        elseif ok and what then
            if unit.controlled then return nil end -- then you decide about doors
            openOnTheWay(unit, what, from, to)
            return nil, "wait"
        elseif not ok then
            if to:TreatAsSolidFloor() then return nil end
            to = nil
        end
    end
    if to then return to:HasStairs() and to:getApparentZ(nx - math.floor(nx), ny - math.floor(ny)) or floor end
    local below = SG.tile(nx, ny, floor - 1)
    if below and below:HasStairs() then return below:getApparentZ(nx - math.floor(nx), ny - math.floor(ny)) end
    return nil
end

-- Moves a machine by (dx, dy) as far as it can, sliding along walls. Returns how far it got, and "wait" at a door or a tall fence.
function SG.move(unit, dx, dy)
    local far, waiting = math.sqrt(dx * dx + dy * dy), nil
    if far == 0 then return 0 end
    local steps, startX, startY = math.ceil(far / STEP), unit.x, unit.y
    dx, dy = dx / steps, dy / steps
    for _ = 1, steps do
        local moved = false
        for _, try in ipairs({ { dx, dy }, { dx, 0 }, { 0, dy } }) do
            if not moved and not waiting and (try[1] ~= 0 or try[2] ~= 0) then
                local z, why = landing(unit, unit.x + try[1], unit.y + try[2])
                waiting = why
                if z then unit.x, unit.y, unit.z, moved = unit.x + try[1], unit.y + try[2], z, true end
            end
        end
        if not moved then break end
    end
    return SG.distance(startX, startY, unit.x, unit.y), waiting
end

-- True when a machine could go straight from one point to another on one floor.
function SG.clearWay(x, y, z, tx, ty, unit)
    local count = math.ceil(SG.distance(x, y, tx, ty) / STEP)
    local from = SG.tile(x, y, z)
    for i = 1, count do
        local to = SG.tile(x + (tx - x) * i / count, y + (ty - y) * i / count, z)
        if to ~= from then
            local ok, what = SG.canPass(from, to, unit)
            if not ok or isDoor(what) then return false end -- through a door only from its middle, see findWay
        end
        from = to
    end
    return from ~= nil
end

-- True when a machine at (x, y) can go straight through the middle of an opening on that side of its tile.
function SG.inFront(x, y, dx, dy)
    return math.abs((dx ~= 0 and y - math.floor(y) or x - math.floor(x)) - 0.5) <= MIDDLE
end

-- The nearest window or door on the edges of these tiles that a flying machine sees straight ahead: { from, to = tiles, state, kind }, see opening. Open ones first.
function SG.openingNear(unit, squares)
    local z, best, nearest = math.floor(unit.z), nil, math.huge
    for _, square in ipairs(squares) do
        for _, way in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
            local other = square:getZ() == z and SG.tile(square:getX() + way[1], square:getY() + way[2], z) or nil
            for _, pair in ipairs(other and { { square, other }, { other, square } } or {}) do
                local state, kind = opening(pair[1], pair[2])
                local x, y = pair[1]:getX() + 0.5, pair[1]:getY() + 0.5
                local far = SG.distance(unit.x, unit.y, x, y) + (state == OPEN and 0 or 100)
                if state and far < nearest and far % 100 <= THROUGH_REACH and SG.clearWay(unit.x, unit.y, z, x, y, unit) then
                    best, nearest = { from = pair[1], to = pair[2], state = state, kind = kind }, far
                end
            end
        end
    end
    return best
end

-- You sent it through an open window or door: first in front of the middle, then through.
function SG.sendThrough(unit, found)
    local function middle(square) return { x = square:getX() + 0.5, y = square:getY() + 0.5 } end
    unit.through = { middle(found.from), middle(found.to) }
    SG.log("INFO", "fly_through", { "id", unit.id, "kind", unit.kind, "what", found.kind, "x", found.to:getX(), "y", found.to:getY(), "z", found.to:getZ() })
end

-- A small heap: the open tile with the lowest cost is always on top.
local function push(heap, node)
    table.insert(heap, node)
    local i = #heap
    while i > 1 do
        local up = math.floor(i / 2)
        if heap[up].cost <= heap[i].cost then break end
        heap[up], heap[i] = heap[i], heap[up]
        i = up
    end
end

local function pop(heap)
    local top, last = heap[1], table.remove(heap)
    if #heap == 0 then return top end
    heap[1] = last
    local i = 1
    while true do
        local small = i
        for child = i * 2, i * 2 + 1 do
            if heap[child] and heap[child].cost < heap[small].cost then small = child end
        end
        if small == i then return top end
        heap[small], heap[i] = heap[i], heap[small]
        i = small
    end
end

local AROUND = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 }, { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 } }

local AROUND = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 }, { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 } }
local DOOR_COST = 2 -- a door is worth a small detour

-- The shortest way on one floor, as a list of points, or nil. near = how many tiles short of the goal is enough.
-- With touch, a tile, it ends where the machine can reach that tile.
function SG.findWay(x, y, z, tx, ty, unit, near, touch)
    local goalX, goalY, done, looked = math.floor(tx), math.floor(ty), {}, 0
    local open, best = { { x = math.floor(x), y = math.floor(y), walked = 0, cost = 0 } }, {}
    while #open > 0 and looked < MAX_TILES do
        local node = pop(open)
        local key = node.x .. "," .. node.y
        if not done[key] then
            done[key], looked = true, looked + 1
            local from = SG.tile(node.x, node.y, z)
            local there = math.max(math.abs(node.x - goalX), math.abs(node.y - goalY)) <= (touch and 1 or near or 0)
            if there and (not touch or SG.canTouch(from, touch)) then
                local way, first = {}, nil
                while node.from do
                    table.insert(way, 1, { x = node.x + 0.5, y = node.y + 0.5, z = z })
                    first, node = node, node.from
                end
                if first and first.open and not SG.inFront(x, y, first.x - node.x, first.y - node.y) then
                    table.insert(way, 1, { x = node.x + 0.5, y = node.y + 0.5, z = z })
                end
                return way
            end
            for _, d in ipairs(AROUND) do
                local nx, ny = node.x + d[1], node.y + d[2]
                local next = nx .. "," .. ny
                if not done[next] then
                    local ok, what = SG.canPass(from, SG.tile(nx, ny, z), unit)
                    local walked = node.walked + ((d[1] ~= 0 and d[2] ~= 0) and 1.41 or 1) + (isDoor(what) and what ~= OPEN and DOOR_COST or 0)
                    if ok and (not best[next] or walked < best[next]) then
                        best[next] = walked
                        push(open, { x = nx, y = ny, walked = walked, from = node, open = what == OPEN, cost = walked + SG.distance(nx, ny, goalX, goalY) })
                    end
                end
            end
        end
    end
    return nil
end
