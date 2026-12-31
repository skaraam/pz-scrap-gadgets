-- Auto for haulers: finds what you asked for near you, on the ground and in containers, and loads it.
require "ScrapGadgets/Storage"
require "ScrapGadgets/Path"
require "ScrapGadgets/Hands"
local SG = ScrapGadgets

local SEARCH_TILES, SCAN_MS, LOAD_MS, GIVE_UP_MS = 10, 2500, 500, 60000

local LOGS = { Log = true, LogStacks2 = true, LogStacks3 = true, LogStacks4 = true, Plank = true, TreeBranch2 = true, Sapling = true, UnusableWood = true }
local METAL = { ScrapMetal = true, SheetMetal = true, SmallSheetMetal = true, MetalBar = true, MetalPipe = true, IronScrap = true, SteelScrap = true, AluminumScrap = true,
    CopperScrap = true, IronBar = true, SteelBar = true, IronBarHalf = true, SteelBarHalf = true, EngineParts = true, HeavyChain = true, Nails = true, Screws = true }
local function category(...)
    local names = {}
    for _, name in ipairs({ ... }) do names[name] = true end
    return function(item) return names[item:getDisplayCategory()] == true end
end

-- In the order of the menu. name is saved with the machine, key is the end of the name of its text, Fetch_... match(item) tells whether an item belongs to it.
SG.FETCH = {
    { name = "Food", key = "Food", match = function(item) return item:getDisplayCategory() == "Food" and not (instanceof(item, "Food") and item:isRotten()) end },
    { name = "Logs and planks", key = "Logs", match = function(item) return LOGS[item:getType()] == true end },
    { name = "Metal", key = "Metal", match = function(item) return METAL[item:getType()] == true end },
    { name = "Materials", key = "Materials", match = category("Material") },
    { name = "Electronics", key = "Electronics", match = category("Electronics") },
    { name = "Medicine", key = "Medicine", match = category("FirstAid", "Bandage") },
    { name = "Ammo", key = "Ammo", match = category("Ammo") },
    { name = "Tools", key = "Tools", match = category("Tool", "ToolWeapon") },
    { name = "Anything on the ground", key = "Ground", ground = true, match = function() return true end },
}

-- Never: machines, favorites, and a solar panel that stands there to charge machines.
local function leave(item) return SG.markOf(item) ~= nil or SG.isMachine(item) or item:isFavorite() or item:getFullType() == "ScrapGadgets.SolarPanel" end

-- Things that don't fit are left, so one heavy thing doesn't keep it from the others.
local function wanted(unit, item, onGround)
    if leave(item) then return false end
    for _, kind in ipairs(SG.FETCH) do
        if unit.data.fetch[kind.name] and (onGround or not kind.ground) and kind.match(item) then
            if SG.boxFor(unit.player, unit, item) then return true end
            unit.noRoom = true
            return false
        end
    end
    return false
end

local function wantedIn(unit, container)
    local items = container:getItems()
    for i = 0, items:size() - 1 do
        if wanted(unit, items:get(i)) then return items:get(i) end
    end
    return nil
end

local function wantedOn(unit, square)
    local objects = square:getWorldObjects()
    for i = 0, objects:size() - 1 do
        local item = objects:get(i):getItem()
        if item and wanted(unit, item, true) then return item end
    end
    return nil
end

function SG.offLimits(object) return object:hasModData() and object:getModData().ScrapGadgetsKeep == true end

local function key(square) return square:getX() .. "," .. square:getY() .. "," .. square:getZ() end

local function onlyGround(unit)
    for _, kind in ipairs(SG.FETCH) do
        if unit.data.fetch[kind.name] and not kind.ground then return false end
    end
    return true
end

-- Something to load on this tile: from a container that hasn't been searched yet we can't know, so it is worth a look.
local function worthIt(unit, square)
    if wantedOn(unit, square) then return true end
    if onlyGround(unit) then return false end
    local objects = square:getObjects()
    for i = 0, objects:size() - 1 do
        local object = objects:get(i)
        if object:getContainerCount() > 0 and not SG.offLimits(object) and not instanceof(object, "IsoMannequin") then
            for n = 0, object:getContainerCount() - 1 do
                local container = object:getContainerByIndex(n)
                if not container:isExplored() or wantedIn(unit, container) then return true end
            end
        end
    end
    return false
end

local function findJob(player, unit)
    local bx, by, bz = SG.bodyPlace(player)
    local now, best, nearest = getTimestampMs(), nil, math.huge
    if math.floor(bz) ~= math.floor(unit.z) then return nil end
    unit.noRoom = false
    for dx = -SEARCH_TILES, SEARCH_TILES do
        for dy = -SEARCH_TILES, SEARCH_TILES do
            local square = SG.tile(bx + dx, by + dy, bz)
            if square then
                local far = SG.distance(unit.x, unit.y, square:getX() + 0.5, square:getY() + 0.5)
                if far < nearest and now >= (unit.skip[key(square)] or 0) and worthIt(unit, square) then best, nearest = square, far end
            end
        end
    end
    return best
end

local function skip(unit, square, why)
    unit.skip[key(square)] = getTimestampMs() + GIVE_UP_MS
    unit.job, unit.lookAt = nil, getTimestampMs() + 300
    SG.log("DEBUG", "fetch_skipped", { "id", unit.id, "x", square:getX(), "y", square:getY(), "reason", why })
end

local function load(player, unit, item, container)
    local box = SG.boxFor(player, unit, item)
    if not box then return false end
    if container then
        container:Remove(item)
        container:setDrawDirty(true)
        if container:getParent() then ItemPickerJava.updateOverlaySprite(container:getParent()) end
    else
        SG.takeUp(item)
    end
    box:AddItem(item)
    box:setDrawDirty(true)
    SG.log("DEBUG", "loaded", { "id", unit.id, "item", item:getFullType() })
    return true
end

-- Takes one wanted thing from the tile. Returns false when there is nothing more to take.
local function take(player, unit, square)
    local item, from = wantedOn(unit, square), nil
    local objects = square:getObjects()
    for i = 0, onlyGround(unit) and -1 or objects:size() - 1 do
        local object = objects:get(i)
        if item then break end
        if not SG.offLimits(object) and not instanceof(object, "IsoMannequin") then
            for n = 0, object:getContainerCount() - 1 do
                local container = object:getContainerByIndex(n)
                if not container:isExplored() then -- the game fills a container when it is first opened
                    ItemPickerJava.fillContainer(container, player)
                    container:setExplored(true)
                end
                item = item or wantedIn(unit, container)
                if item then
                    from = container
                    break
                end
            end
        end
    end
    return item ~= nil and load(player, unit, item, from)
end

-- There is more, but it doesn't fit. It says so once, and again after you took something out.
local function tellFull(player, unit)
    local weight, most = SG.cargo(unit)
    if unit.fullAt and weight < unit.fullAt - 0.5 then unit.fullAt = nil end
    if not unit.noRoom or unit.fullAt then return end
    unit.fullAt = weight
    SG.say(player, unit, weight > most / 2 and "IsFull" or "TooHeavyForIt")
end

-- Returns true while it is busy fetching.
function SG.fetch(player, unit, seconds)
    local data, now = unit.data, getTimestampMs()
    if not SG.any(data.fetch) then return false end
    unit.skip = unit.skip or {}
    if not unit.job then
        if now < (unit.lookAt or 0) then return false end
        unit.lookAt = now + SCAN_MS
        unit.job = findJob(player, unit)
        if not unit.job then
            tellFull(player, unit)
            return false
        end
    end

    local square = unit.job
    local bx, by = SG.bodyPlace(player)
    if SG.distance(square:getX(), square:getY(), bx, by) > SEARCH_TILES * 2 then
        unit.job = nil
        return false
    end
    local result = SG.walk(unit, { x = square:getX() + 0.5, y = square:getY() + 0.5, z = square:getZ() }, 1, seconds, square)
    if result ~= "arrived" then
        unit.stuckFor = result == "stuck" and (unit.stuckFor or 0) + seconds or 0
        if unit.stuckFor > 3 then
            unit.stuckFor = 0
            skip(unit, square, "no_way")
        end
        return true
    end
    if unit.grabbing or now < (unit.loadAt or 0) then return true end
    unit.loadAt, unit.grabbing = now + LOAD_MS, true
    SG.reachFor(unit, square:getX() + 0.5, square:getY() + 0.5, wantedOn(unit, square) ~= nil, function()
        unit.grabbing = nil
        if unit.job == square and not (take(player, unit, square) and worthIt(unit, square)) then unit.job, unit.lookAt = nil, 0 end
    end)
    return true
end

-- Calls fn(item, square) for everything on the ground within reach that it may load.
local function eachNear(unit, fn)
    local here = SG.tile(unit.x, unit.y, unit.z)
    for dx = -1, 1 do
        for dy = -1, 1 do
            local square = SG.tile(unit.x + dx, unit.y + dy, unit.z)
            if square and SG.canTouch(here, square) then
                local objects = square:getWorldObjects()
                for i = objects:size() - 1, 0, -1 do
                    local item = objects:get(i):getItem()
                    if item and not leave(item) then fn(item, square) end
                end
            end
        end
    end
end

-- Loads everything that lies on the ground within reach, and then calls done(count, full): how many things, and whether something didn't fit.
-- Returns false when nothing lies there, and otherwise what done returns, if it happens right away.
function SG.loadGround(player, unit, done)
    local things, x, y, nearest = 0, nil, nil, math.huge
    eachNear(unit, function(_, square)
        local far = SG.distance(unit.x, unit.y, square:getX() + 0.5, square:getY() + 0.5)
        things = things + 1
        if far < nearest then x, y, nearest = square:getX() + 0.5, square:getY() + 0.5, far end
    end)
    if things == 0 then return false end
    local line = SG.reachFor(unit, x, y, true, function()
        local count, full = 0, false
        eachNear(unit, function(item) if load(player, unit, item) then count = count + 1 else full = true end end)
        return done(count, full)
    end)
    if things > 1 and unit.def.hands then SG.reachFor(unit, x, y, true, function() end) end -- with both hands
    return line
end
