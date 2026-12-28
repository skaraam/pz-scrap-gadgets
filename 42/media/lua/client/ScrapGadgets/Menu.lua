-- Right-click menus: a machine in the world, the Control Deck, and containers haulers must leave alone.
require "ScrapGadgets/Main"
require "ScrapGadgets/Service"
local SG = ScrapGadgets

local NEAR = 2.5 -- tiles: this close you can use a machine without a Control Deck

local function report(player, problem) if type(problem) == "string" then player:Say(problem) end end

local function setMode(player, unit, mode)
    unit.data.mode, unit.data.goal, unit.job, unit.way, unit.lap, unit.stuckFor = mode, nil, nil, nil, nil, nil
    SG.log("INFO", "mode", { "id", unit.id, "kind", unit.kind, "mode", mode })
    if mode == "Auto" and unit.def.haul and not SG.any(unit.data.fetch) then SG.say(player, unit, "OnlyFollows", SG.text("FetchOnAuto")) end
end

local function toggleFetch(player, unit, name)
    unit.data.fetch = unit.data.fetch or {}
    unit.data.fetch[name] = not unit.data.fetch[name] or nil
    unit.skip, unit.job, unit.lookAt = {}, nil, 0
    SG.log("INFO", "fetch_list", { "id", unit.id, "name", '"' .. name .. '"', "on", unit.data.fetch[name] == true })
end

-- What it goes back to afterwards.
local function modeAfter(unit) return unit.data.goal and unit.data.goal.after or unit.data.mode end

local function send(player, unit, square, load)
    unit.data.goal = { x = square:getX() + 0.5, y = square:getY() + 0.5, z = square:getZ(), load = load, after = modeAfter(unit) }
    unit.way, unit.job, unit.stuckFor = nil, nil, nil
    SG.log("INFO", "sent", { "id", unit.id, "kind", unit.kind, "x", square:getX(), "y", square:getY(), "load", load == true, "payload", SG.payloadOf(unit) or "none" })
end

local function callBack(player, unit)
    unit.data.goal = { back = true, after = modeAfter(unit) }
    unit.way, unit.job, unit.lap, unit.stuckFor, unit.following = nil, nil, nil, nil, true
    SG.log("INFO", "called_back", { "id", unit.id, "kind", unit.kind, "x", math.floor(unit.x), "y", math.floor(unit.y) })
end

local function callAllBack(player, units) for _, unit in ipairs(units) do callBack(player, unit) end end

local function startRide(player, unit) report(player, SG.startRide(player, unit)) end
local function startControl(player, unit) report(player, SG.startControl(player, unit)) end

local function ride(player, unit)
    if SG.distance(player:getX(), player:getY(), unit.x, unit.y) <= 2 then return startRide(player, unit) end
    player:Say(SG.text("StandNext"))
end

local function sub(context, title)
    local menu = ISContextMenu:getNew(context)
    local option = context:addOption(title)
    context:addSubMenu(option, menu)
    return menu, option
end

local function disable(option, why)
    option.notAvailable = true
    option.toolTip = ISWorldObjectContextMenu.addToolTip()
    option.toolTip.description = why
end

local function range(player, unit)
    local x, y, z = SG.bodyPlace(player)
    local far = SG.distance(x, y, unit.x, unit.y)
    return far, far <= NEAR and math.floor(z) == math.floor(unit.z)
end

-- Everything you can do with one machine. square = where you clicked, or nil.
local function addMachine(context, player, unit, square)
    local far, near = range(player, unit)
    local deck = SG.hasDeck(player)
    local menu, title = sub(context, near and unit.kind or SG.text("TilesAway", unit.kind, math.floor(far)))
    title.toolTip = ISWorldObjectContextMenu.addToolTip()
    title.toolTip:setName(unit.kind)
    title.toolTip.description = table.concat(SG.statusLines(unit), " <LINE> ")
    if not near and not deck then return disable(title, SG.text("GoToIt")) end
    if not near and far > SG.setting("SignalRange") then return disable(title, SG.text("OutOfRange")) end

    for _, mode in ipairs(unit.def.modes) do
        menu:setOptionChecked(menu:addOption(SG.text("Mode_" .. mode), player, setMode, unit, mode), unit.data.mode == mode and not unit.data.goal)
    end
    if unit.def.speed > 0 then menu:addOption(SG.text("CallBack"), player, callBack, unit) end
    if unit.def.ride then menu:addOption(SG.text("Ride"), player, ride, unit) end
    local control = menu:addOption(SG.text("Control"), player, startControl, unit)
    if not deck then disable(control, SG.text("YouNeedDeck")) end
    if square and unit.def.speed > 0 then
        menu:addOption(SG.text(unit.def.bomb and (SG.payloadOf(unit) and "SendBlowUp" or "SendLure") or "Send"), player, send, unit, square)
        if unit.def.haul then menu:addOption(SG.text("SendLoad"), player, send, unit, square, true) end
    end
    if unit.def.haul then
        local list = sub(menu, SG.text("FetchOnAuto"))
        for _, kind in ipairs(SG.FETCH) do
            list:setOptionChecked(list:addOption(SG.text("Fetch_" .. kind.key), player, toggleFetch, unit, kind.name), unit.data.fetch ~= nil and unit.data.fetch[kind.name] == true)
        end
    end
    if not near then return end
    for _, job in ipairs(SG.loadOptions(player, unit)) do menu:addOption(SG.jobName(job), player, SG.service, unit, job) end
    for _, job in ipairs(SG.SERVICE) do
        if job.offered(player, unit) then
            local option = menu:addOption(SG.jobName(job), player, SG.service, unit, job)
            local missing = job.missing and job.missing(player, unit)
            if missing then disable(option, missing) end
        end
    end
end

-- The machines that the Control Deck reaches.
local function inRange(player)
    local units, moving = {}, {}
    SG.eachUnit(player, function(unit)
        if range(player, unit) > SG.setting("SignalRange") then return end
        table.insert(units, unit)
        if unit.def.speed > 0 then table.insert(moving, unit) end
    end)
    return units, moving
end

local function addDeck(menu, player, square)
    local units, moving = inRange(player)
    if #moving > 1 then menu:addOption(SG.text("CallAllBack"), player, callAllBack, moving) end
    for _, unit in ipairs(units) do addMachine(menu, player, unit, square) end
    if #units == 0 then disable(menu:addOption(SG.text("NoMachines")), SG.text("DeckReach", SG.setting("SignalRange"))) end
end

local function switchOn(player, item, square)
    if not luautils.walkAdj(player, square) then return end
    local object = item:getWorldItem()
    if object then SG.deploy(player, item, square, object:getOffX(), object:getOffY()) end
end

local function placeDown(player, item)
    local square = player:getCurrentSquare()
    if not square then return end
    player:removeFromHands(item)
    player:getInventory():Remove(item)
    SG.deploy(player, item, square)
end

local function setOffLimits(player, object, on)
    object:getModData().ScrapGadgetsKeep = on or nil
    object:transmitModData()
    SG.log("INFO", "off_limits", { "on", on, "x", object:getX(), "y", object:getY() })
end

local function onWorldMenu(num, context, worldObjects, test)
    if test or isClient() then return end
    local player = getSpecificPlayer(num)
    if not player or player:isDead() or SG.session(player) then return end
    local square = worldObjects[1] and worldObjects[1]:getSquare()
    if not square then return end
    local x, y, z, haulers = square:getX() + 0.5, square:getY() + 0.5, square:getZ(), false
    SG.eachUnit(player, function(unit)
        if unit.def.haul then haulers = true end
        if math.floor(unit.z) == z and SG.distance(unit.x, unit.y, x, y) <= 1.2 then addMachine(context, player, unit) end
    end)
    local objects = square:getWorldObjects()
    for i = 0, objects:size() - 1 do
        local item = objects:get(i):getItem()
        if item and SG.isMachine(item) and not SG.machinesOf(player)[SG.markOf(item) or ""] then
            context:addOption(SG.text("SwitchOn", item:getType()), player, switchOn, item, square)
        end
    end
    if SG.hasDeck(player) and SG.any(SG.machinesOf(player)) then addDeck(sub(context, getItemNameFromFullType("ScrapGadgets.ControlDeck")), player, square) end
    if not haulers then return end
    for i = 0, square:getObjects():size() - 1 do
        local object = square:getObjects():get(i)
        if object:getContainerCount() > 0 and not instanceof(object, "IsoMannequin") then
            local off = SG.offLimits(object)
            context:addOption(SG.text(off and "LetIn" or "KeepOut"), player, setOffLimits, object, not off)
            break
        end
    end
end

local function onInventoryMenu(num, context, items)
    if isClient() then return end
    local player = getSpecificPlayer(num)
    if not player or SG.session(player) then return end
    for _, item in ipairs(ISInventoryPane.getActualItems(items)) do
        if SG.isMachine(item) and item:getContainer() == player:getInventory() then
            context:addOption(SG.text("PutDown", item:getType()), player, placeDown, item)
            return
        elseif item:getFullType() == "ScrapGadgets.ControlDeck" then
            return addDeck(context, player)
        end
    end
end

Events.OnFillWorldObjectContextMenu.Add(onWorldMenu)
Events.OnFillInventoryObjectContextMenu.Add(onInventoryMenu)
