-- Right-click menus: a machine in the world, the Control Deck, and containers haulers must leave alone.
require "ScrapGadgets/Main"
require "ScrapGadgets/Service"
local SG = ScrapGadgets

local NEAR = 2.5 -- tiles: this close you can use a machine without a Control Deck

local function report(player, problem) if type(problem) == "string" then player:Say(problem) end end

local function setMode(player, unit, mode)
    unit.data.mode, unit.data.goal, unit.job, unit.way, unit.lap, unit.stuckFor = mode, nil, nil, nil, nil, nil
    unit.target, unit.scanAt, unit.prey, unit.preyAt, unit.homeward = nil, 0, nil, 0, nil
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

-- With a controller there is no place that you clicked, so you pick one with a cursor.
local function pick(player, unit, key, load)
    SG.pickTile(player, SG.text(key), function(square)
        local x, y = SG.bodyPlace(player)
        return SG.distance(x, y, square:getX() + 0.5, square:getY() + 0.5) <= SG.setting("SignalRange")
    end, function(square) if SG.units[unit.id] == unit then send(player, unit, square, load) end end)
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

local function toggleKick(player, unit) player:Say(SG.setKickMode(unit, not unit.data.kickMode)) end

local function sub(context, title, onTop)
    local menu = ISContextMenu:getNew(context)
    local option = onTop and context:addOptionOnTop(title) or context:addOption(title)
    context:addSubMenu(option, menu)
    return menu, option
end

-- A text that is shown while you point at an option. It belongs to the menu, so it never stays on the screen when that one is gone.
local function explain(menu, option, text)
    option.toolTip = ISWorldObjectContextMenu.addToolTip()
    option.toolTip:setOwner(menu)
    option.toolTip.description = text
end

local function disable(menu, option, why)
    option.notAvailable = true
    explain(menu, option, why)
end

-- The last entry, so that its text doesn't cover the others.
local function addStatus(menu, unit)
    local option = menu:addOption(SG.text("Status"))
    explain(menu, option, table.concat(SG.statusLines(unit), " <LINE> "))
    option.toolTip:setName(unit.kind)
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
    if not near and not deck then return disable(context, title, SG.text("GoToIt")) end
    if not near and far > SG.setting("SignalRange") then return disable(context, title, SG.text("OutOfRange")) end

    for _, mode in ipairs(unit.def.modes) do
        menu:setOptionChecked(menu:addOption(SG.text("Mode_" .. mode), player, setMode, unit, mode), unit.data.mode == mode and not unit.data.goal)
    end
    if unit.def.speed > 0 then menu:addOption(SG.text("CallBack"), player, callBack, unit) end
    if unit.def.ride then
        menu:addOption(SG.text("Ride"), player, ride, unit)
        menu:setOptionChecked(menu:addOption(SG.text("KickMode"), player, toggleKick, unit), unit.data.kickMode == true)
    end
    local control = menu:addOption(SG.text("Control"), player, startControl, unit)
    if not deck then disable(menu, control, SG.text("YouNeedDeck")) end
    if unit.def.speed > 0 and (square or SG.usesPad(player)) then
        local function add(key, load)
            if SG.usesPad(player) then menu:addOption(SG.text("PadPick", SG.text(key)), player, pick, unit, key, load) else menu:addOption(SG.text(key), player, send, unit, square, load) end
        end
        add(unit.def.bomb and (SG.payloadOf(unit) and "SendBlowUp" or "SendLure") or "Send")
        if unit.def.haul then add("SendLoad", true) end
    end
    if SG.testing() then SG.addInfinite(menu, player, unit) end
    if unit.def.haul then
        local list = sub(menu, SG.text("FetchOnAuto"))
        for _, kind in ipairs(SG.FETCH) do
            list:setOptionChecked(list:addOption(SG.text("Fetch_" .. kind.key), player, toggleFetch, unit, kind.name), unit.data.fetch ~= nil and unit.data.fetch[kind.name] == true)
        end
    end
    for _, job in ipairs(near and SG.loadOptions(player, unit) or {}) do menu:addOption(SG.jobName(job), player, SG.service, unit, job) end
    for _, job in ipairs(near and SG.SERVICE or {}) do
        if job.offered(player, unit) then
            local option = menu:addOption(SG.jobName(job), player, SG.service, unit, job)
            local missing = job.missing and job.missing(player, unit)
            if missing then disable(menu, option, missing) end
        end
    end
    addStatus(menu, unit)
end

local function getOff(player, unit) if SG.session(player) and SG.session(player).unit == unit then SG.stopControl(player, "menu") end end

-- The Strider that you ride. For everything else you get off first.
local function addRidden(context, player, unit)
    local menu = sub(context, unit.kind, true)
    menu:setOptionChecked(menu:addOption(SG.text("KickMode"), player, toggleKick, unit), unit.data.kickMode == true)
    menu:addOption(SG.text("PadGetOff"), player, getOff, unit)
    if SG.testing() then SG.addInfinite(menu, player, unit) end
    addStatus(menu, unit)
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
    if #units == 0 then disable(menu, menu:addOption(SG.text("NoMachines")), SG.text("DeckReach", SG.setting("SignalRange"))) end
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

local function flyThrough(player, unit, found) if unit.controlled then SG.sendThrough(unit, found) end end

-- While you fly a machine: a right click on an open window or door sends it through. It never goes through one just because you steer against it.
local function addThrough(context, player, unit, squares)
    local found = SG.openingNear(unit, squares)
    if not found then return end
    local option = context:addOptionOnTop(SG.text("FlyThrough" .. found.kind), player, flyThrough, unit, found)
    if found.state ~= "open" then disable(context, option, SG.text(found.state)) end
end

-- The tile that you clicked. With a controller, the game means your own tile and those in front of you, so the nearest one ahead comes first.
local function squaresOf(player, worldObjects)
    local squares, known = {}, {}
    for _, object in ipairs(worldObjects) do
        local square = object:getSquare()
        if square and not known[square] then
            known[square] = true
            table.insert(squares, square)
        end
    end
    if not SG.usesPad(player) then return squares, 1 end
    local way = player:getForwardDirection()
    local x, y = player:getX() + way:getX(), player:getY() + way:getY()
    local function far(square) return SG.distance(square:getX() + 0.5, square:getY() + 0.5, x, y) end
    table.sort(squares, function(a, b) return far(a) < far(b) end)
    return squares, #squares
end

-- Everything there is to do at these tiles, as a list of functions that each add it to a menu.
local function choices(player, squares, count)
    local all, haulers, seen = {}, false, {}
    for i = 1, count do
        local square = squares[i]
        local x, y, z = square:getX() + 0.5, square:getY() + 0.5, square:getZ()
        SG.eachUnit(player, function(unit)
            if unit.def.haul then haulers = true end
            if not seen[unit] and math.floor(unit.z) == z and SG.distance(unit.x, unit.y, x, y) <= 1.2 then
                seen[unit] = true
                table.insert(all, function(context) addMachine(context, player, unit) end)
            end
        end)
        local objects = square:getWorldObjects()
        for n = 0, objects:size() - 1 do
            local item = objects:get(n):getItem()
            if item and SG.isMachine(item) and not SG.machinesOf(player)[SG.markOf(item) or ""] then
                table.insert(all, function(context) context:addOption(SG.text("SwitchOn", item:getType()), player, switchOn, item, square) end)
            end
        end
    end
    if SG.hasDeck(player) and SG.any(SG.machinesOf(player)) then
        table.insert(all, function(context) addDeck(sub(context, getItemNameFromFullType("ScrapGadgets.ControlDeck")), player, squares[1]) end)
    end
    for i = 1, haulers and count or 0 do
        for n = 0, squares[i]:getObjects():size() - 1 do
            local object = squares[i]:getObjects():get(n)
            if object:getContainerCount() > 0 and not instanceof(object, "IsoMannequin") then
                local off = SG.offLimits(object)
                table.insert(all, function(context) context:addOption(SG.text(off and "LetIn" or "KeepOut"), player, setOffLimits, object, not off) end)
                return all
            end
        end
    end
    return all
end

-- test = the game only asks whether there is anything to show. It does that for controllers.
local function onWorldMenu(num, context, worldObjects, test)
    if isClient() then return end
    local player = getSpecificPlayer(num)
    if not player or player:isDead() then return end
    local squares, count = squaresOf(player, worldObjects)
    if #squares == 0 then return end
    local session = SG.session(player)
    if session then
        local flies = session.unit.def.flies
        if test then
            if session.riding or SG.testing() or flies and SG.openingNear(session.unit, squares) then ISWorldObjectContextMenu.setTest() end
            return
        end
        if session.riding then return addRidden(context, player, session.unit) end
        if flies then addThrough(context, player, session.unit, squares) end
        if SG.testing() then SG.addInfinite(context, player, session.unit) end
        return
    end
    local all = choices(player, squares, count)
    if test then
        if #all > 0 then ISWorldObjectContextMenu.setTest() end
        return
    end
    for _, add in ipairs(all) do add(context) end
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
