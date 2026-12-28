-- Machines in the world. A machine is one item on the ground. While it is switched on that item is hidden, and Draw.lua draws the machine
-- where it really is, so it can move and turn smoothly. The item only follows when the machine stops or gets too far from it.
-- The machine's place is saved with the character. Its item is found again by its mark.
require "ScrapGadgets/Machines"
local SG = ScrapGadgets

local MISSING_CHECKS, MISSING_WHILE_STEERED = 120, 3 -- updates in a row before a machine counts as taken away
local ITEM_LAG, SEARCH = 3, 4 -- tiles the item may stay behind, and how far around its place it is looked for
local REDRAW = 256 -- tells the game that a tile looks different now
local HIDDEN_SCALE = 0.5 -- anything but 1, see hide()

SG.units = {} -- by id: machines whose part of the map is loaded

function SG.tile(x, y, z) return getCell():getGridSquare(math.floor(x), math.floor(y), math.floor(z)) end
function SG.distance(ax, ay, bx, by) return math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2) end

function SG.machinesOf(player)
    local memory = SG.memory(player)
    memory.machines = memory.machines or {}
    return memory.machines
end

-- The models face north. x grows to the east and y to the south.
-- In the game's Lua the remainder of a negative number is negative.
function SG.fullTurn(angle) return (angle % 360 + 360) % 360 end -- from 0 up to 360
function SG.headingTo(dx, dy) return SG.fullTurn(math.deg(math.atan2(dx, -dy))) end
function SG.wayOf(heading) return math.sin(math.rad(heading)), -math.cos(math.rad(heading)) end

-- The id of the machine an item is, or nil.
function SG.markOf(item)
    if not item or not item:hasModData() then return nil end
    local data = item:getModData().ScrapGadgets
    return data and data.id or nil
end

local function itemAt(square, id)
    local objects = square and square:getWorldObjects()
    for i = 0, (objects and objects:size() or 0) - 1 do
        local item = objects:get(i):getItem()
        if SG.markOf(item) == id then return item end
    end
    return nil
end

local function itemNear(x, y, z, id)
    for dx = -SEARCH, SEARCH do
        for dy = -SEARCH, SEARCH do
            local item = itemAt(SG.tile(x + dx, y + dy, z), id)
            if item then return item end
        end
    end
    return nil
end

local function takeUp(item)
    local object = item:getWorldItem()
    if not object then return end
    local square = object:getSquare()
    square:transmitRemoveItemFromSquare(object)
    square:removeWorldObject(object)
    item:setWorldItem(nil)
end
SG.takeUp = takeUp

-- The game always draws items on the ground, setDoRender does nothing for them. So a hidden item gets a tiny see-through model.
-- The game also keeps a finished picture of each item, and only makes a new one when the item's size changed. So the size changes too.
-- Both are saved with the item. They are undone as soon as nobody runs the machine anymore, or it would stay invisible.
-- When drawing fails, SG.plain shows the items again: that doesn't look as good, but nothing is invisible.
local function hide(item, hidden)
    hidden = hidden and not SG.plain
    if hidden then item:setWorldStaticModel("ScrapGadgets.Hidden") else item:getModData().worldStaticModel = nil end -- nil: back to its own model
    item:setWorldScale(hidden and HIDDEN_SCALE or 1)
    local object = item:getWorldItem()
    if object then object:invalidateRenderChunkLevel(REDRAW) end
end

function SG.unhide(unit) hide(unit.item, false) end

-- Keeps the saved place up to date and lets the item follow. settled = the machine stands still.
function SG.show(unit, settled)
    local place, target, object = unit.place, SG.tile(unit.x, unit.y, unit.z), unit.item:getWorldItem()
    place.x, place.y, place.z, place.heading = unit.x, unit.y, unit.z, unit.heading
    if not target or not object then return end
    local square = object:getSquare()
    if square == target then return end
    local behind = math.max(math.abs(square:getX() - target:getX()), math.abs(square:getY() - target:getY()))
    if not settled and not SG.plain and behind < ITEM_LAG and square:getZ() == target:getZ() then return end
    takeUp(unit.item)
    target:AddWorldInventoryItem(unit.item, unit.x - math.floor(unit.x), unit.y - math.floor(unit.y), 0)
    hide(unit.item, true)
    place.itemX, place.itemY, place.itemZ = target:getX(), target:getY(), target:getZ()
end

local function itemPlace(place) return place.itemX or place.x, place.itemY or place.y, place.itemZ or place.z end

local function assemble(player, id, place, item)
    local unit = { id = id, kind = item:getType(), item = item, place = place, player = player, x = place.x, y = place.y, z = place.z, heading = place.heading or 0, aim = place.heading or 0,
        lift = 0, vx = 0, vy = 0, spin = 0, aimSpin = 0, rolled = 0, rotor = 0, rotorSpeed = 0, clock = ZombRandFloat(0, 60) }
    unit.def, unit.data = SG.MACHINES[unit.kind], SG.dataOf(item)
    SG.units[id] = unit
    local square = item:getWorldItem():getSquare()
    place.itemX, place.itemY, place.itemZ = square:getX(), square:getY(), square:getZ()
    hide(item, true)
    SG.openBoxes(unit)
    return unit
end

-- Called when a machine is no longer in its place: picked up, used up or destroyed.
local function forget(player, id)
    local place, unit = SG.machinesOf(player)[id], SG.units[id]
    SG.machinesOf(player)[id] = nil
    SG.units[id] = nil
    if unit then
        SG.quiet(unit)
        hide(unit.item, false)
    end
    if place then SG.unmark(place) end
end

-- The machine, or nil and why: "away" when its part of the map isn't loaded, "gone" when it isn't there.
function SG.unit(player, id)
    local place = SG.machinesOf(player)[id]
    if not place then return nil, "gone" end
    local x, y, z = itemPlace(place)
    local square, unit = SG.tile(x, y, z), SG.units[id]
    if not square then
        if unit then SG.quiet(unit) end
        SG.units[id] = nil
        return nil, "away"
    end
    local object = unit and unit.item:getWorldItem()
    if object and object:getSquare() == square then
        place.missing = nil
        return unit
    end
    place.missing = (place.missing or 0) + 1
    if unit then hide(unit.item, false) end -- maybe somebody carries it away
    local last = place.missing >= (unit and unit.controlled and MISSING_WHILE_STEERED or MISSING_CHECKS)
    local item = itemAt(square, id) or (last or place.missing == 1) and itemNear(x, y, z, id) or nil
    if item then
        if unit then SG.quiet(unit) end
        place.missing = nil
        return assemble(player, id, place, item)
    end
    if last then
        SG.log("INFO", "machine_taken", { "id", id })
        forget(player, id)
    end
    return nil, "gone"
end

-- Switches off everything a dead player ran, so somebody else can switch it on. The items show again where the machines stand.
function SG.letGo(player)
    local units = {}
    for _, unit in pairs(SG.units) do if unit.player == player then table.insert(units, unit) end end
    for _, unit in ipairs(units) do
        SG.show(unit, true)
        SG.quiet(unit)
        hide(unit.item, false)
        SG.units[unit.id] = nil
    end
    if #units > 0 then SG.log("INFO", "machines_let_go", { "count", #units }) end
end

-- Machines of somebody who died far away from them were saved hidden. The ones that still run are hidden again by assemble().
local function onLoadSquare(square)
    local objects = square:getWorldObjects()
    for i = 0, objects:size() - 1 do
        local item = objects:get(i):getItem()
        if SG.markOf(item) then
            item:getModData().worldStaticModel = nil
            item:setWorldScale(1)
        end
    end
end
Events.LoadGridsquare.Add(onLoadSquare)

-- Puts a machine on the ground and switches it on.
function SG.deploy(player, item, square, x, y)
    local id = "m" .. ZombRand(1000000000)
    local data = SG.dataOf(item)
    data.id, data.mode, data.goal = id, "Stay", nil
    local place = { x = square:getX() + (x or 0.5), y = square:getY() + (y or 0.5), z = square:getZ(), heading = 0, kind = item:getType() }
    if not item:getWorldItem() then square:AddWorldInventoryItem(item, 0.5, 0.5, 0) end
    SG.machinesOf(player)[id] = place
    SG.log("INFO", "machine_deployed", { "id", id, "kind", place.kind, "x", square:getX(), "y", square:getY(), "z", place.z })
    return assemble(player, id, place, item)
end

function SG.notEmpty(unit) return #SG.contents(unit.item) > 0 end

-- Back into your inventory. Returns why not, or nil.
function SG.packUp(player, unit)
    if SG.notEmpty(unit) then return SG.text("EmptyFirst") end
    if not player:getInventory():hasRoomFor(player, unit.item) then return SG.text("TooHeavyForMe") end
    SG.closeBoxes(unit)
    takeUp(unit.item)
    forget(player, unit.id)
    unit.data.id, unit.data.goal = nil, nil
    player:getInventory():AddItem(unit.item)
    SG.log("INFO", "machine_packed", { "id", unit.id, "kind", unit.kind })
    return nil
end

-- Takes the machine out of the world. `leftovers` are dropped in its place, together with the cargo.
function SG.destroy(player, unit, reason, leftovers)
    local square = SG.tile(unit.x, unit.y, unit.z)
    if square then
        SG.spill(unit.item, square)
        for _, id in ipairs(leftovers or {}) do square:AddWorldInventoryItem(instanceItem(id), ZombRandFloat(0.2, 0.8), ZombRandFloat(0.2, 0.8), 0) end
    end
    takeUp(unit.item)
    forget(player, unit.id)
    SG.log("INFO", "machine_destroyed", { "id", unit.id, "kind", unit.kind, "reason", reason })
end

-- Calls fn(unit) for every machine that is loaded, in a fixed order.
function SG.eachUnit(player, fn)
    local ids = {}
    for id in pairs(SG.machinesOf(player)) do table.insert(ids, id) end
    table.sort(ids)
    for index, id in ipairs(ids) do
        local unit = SG.unit(player, id)
        if unit then fn(unit, index) end
    end
end
