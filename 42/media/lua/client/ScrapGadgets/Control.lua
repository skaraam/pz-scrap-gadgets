-- Controlling or riding a machine. The game works out sight, light and the loaded map from the player's own character,
-- so the character moves along unseen while a copy of the body stays behind. On a Strider you are really there.
-- The way back is saved with the character, so a game saved in between still brings you home.
require "ScrapGadgets/Brain"
require "ScrapGadgets/Body"
require "ScrapGadgets/Panel"
require "ScrapGadgets/Aim"
require "ScrapGadgets/Ride"
require "ScrapGadgets/Pad"
local SG = ScrapGadgets

local MACHINE_REACH, BODY_REACH = 1.3, 2 -- tiles between a zombie and the machine, or your body
local CALM_REACH = 7 -- zombies this near a flying machine must not bite the unseen character under it
local REPORT_MS = 2000
local AIMING_SPEED = 0.6
local CHEST = 0.495 -- floors above the ground, the same height the game uses for aiming
local BLUE = { 0.45, 0.8, 1 }
local CLICK_MS, MENU_FRAMES = 500, 2 -- how short a click is, as in the game, and how long the game has to open its menu

local sessions = {} -- by player number, only while controlling or riding

function SG.session(player) return sessions[player:getPlayerNum()] end
function SG.isControlling(player) return SG.memory(player).home ~= nil end

local function zombieWithin(x, y, z, reach)
    local found = false
    SG.eachZombie(x, y, z, reach, function() found = true end)
    return found
end

-- Zombies chased the machine, not you. Without this they would follow you home.
local function shakeOff(player)
    local zombies, count = getCell():getZombieList(), 0
    for i = 0, zombies:size() - 1 do
        local zombie = zombies:get(i)
        if zombie:getTarget() == player then
            zombie:setTarget(nil)
            zombie:clearAggroList()
            count = count + 1
        end
    end
    return count
end

local function setRemote(player, on)
    player:setDoRender(not on)
    player:setAuthorizeMeleeAction(not on)
    player:setAuthorizeShoveStomp(not on)
    player:setIgnoreContextKey(on)
    player:setIgnoreAutoVault(on)
    player:setBlockMovement(on)
end

local function moveTo(player, x, y, z)
    player:teleportTo(math.floor(x), math.floor(y), math.floor(z))
    player:setX(x)
    player:setY(y)
    player:setLastX(x)
    player:setLastY(y)
end

-- The character goes where the machine goes. The game sees no walking, so no steps, no sweat and no hunger from running.
local function carry(player, unit)
    player:setX(unit.x)
    player:setY(unit.y)
    player:setZ(unit.z)
    player:setLastX(unit.x)
    player:setLastY(unit.y)
    player:setLastZ(unit.z)
end

local function calm(player, session, unit)
    SG.eachZombie(unit.x, unit.y, unit.z, CALM_REACH, function(zombie)
        if not session.calmed[zombie] and not zombie:isUseless() then
            zombie:setUseless(true)
            zombie:setTarget(nil)
            session.calmed[zombie] = true
        end
    end)
    for zombie in pairs(session.calmed) do
        if zombie:isDead() then
            session.calmed[zombie] = nil
        elseif SG.distance(zombie:getX(), zombie:getY(), unit.x, unit.y) > CALM_REACH + 2 then
            zombie:setUseless(false)
            session.calmed[zombie] = nil
        end
    end
end

local function wakeUp(session)
    for zombie in pairs(session.calmed) do
        if not zombie:isDead() then zombie:setUseless(false) end
    end
    session.calmed = {}
end

-- Which way the left stick or the movement keys point, in the world, and how far from 0 to 1. Up on the screen is north-west.
local function steering(player)
    local padX, padY, push = SG.padSteer(player)
    if push > 0 or player:getPlayerNum() ~= 0 then return padX, padY, push end
    local core = getCore()
    local function down(name) return isKeyDown(core:getKey(name)) and 1 or 0 end
    local right, below = down("Right") - down("Left"), down("Backward") - down("Forward")
    local dx, dy = right + below, below - right
    local far = math.sqrt(dx * dx + dy * dy)
    if far == 0 then return 0, 0, 0 end
    return dx / far, dy / far, 1
end

-- Returns nil when it worked, or why it didn't.
local function begin(player, unit, riding)
    if isClient() then return SG.text("SinglePlayer") end
    if SG.isControlling(player) or SG.session(player) then return SG.text("AlreadyControl") end
    if player:getVehicle() then return SG.text("LeaveVehicle") end
    if player:isAsleep() then return SG.text("Asleep") end
    if not riding and not SG.hasPower(unit) then return SG.text("NoPower") end -- without power you can still kick a Strider
    local x, y, z = player:getX(), player:getY(), player:getZ()
    local far = SG.distance(x, y, unit.x, unit.y)
    if riding then
        if far > 2 or math.floor(z) ~= math.floor(unit.z) then return SG.text("StandNext") end
    else
        if not SG.hasDeck(player) then return SG.text("NeedDeck") end
        if far > SG.setting("SignalRange") then return SG.text("TooFar") end
        if zombieWithin(x, y, z, BODY_REACH) then return SG.text("ZombieClose") end
    end

    if getJoypadData(player:getPlayerNum()) then setJoypadFocus(player:getPlayerNum(), nil) end -- the bag may still have the controller
    ISTimedActionQueue.clear(player)
    unit.controlled, unit.data.goal, unit.way, unit.target, unit.lure, unit.job = true, nil, nil, nil, false, nil
    local session = { unit = unit, riding = riding, startedAt = getTimestampMs(), reportAt = 0, farthest = 0, calmed = {}, pressed = true, keyPressed = true } -- true: let go of the button first
    sessions[player:getPlayerNum()] = session
    if riding then
        SG.mount(player, unit)
        SG.memory(player).riding = true
    else
        local home = { x = x, y = y, z = z }
        SG.memory(player).home = home
        SG.leaveBody(player, home)
        session.arrow = getWorldMarkers():addPlayerHomingPoint(player, math.floor(x), math.floor(y), BLUE[1], BLUE[2], BLUE[3], 1)
        setRemote(player, true)
        moveTo(player, unit.x, unit.y, unit.z)
    end
    SG.showPanel(player, unit)
    SG.unmark(unit.place)
    SG.log("INFO", riding and "ride_started" or "control_started", { "id", unit.id, "kind", unit.kind, "bodyX", math.floor(x), "bodyY", math.floor(y), "bodyZ", math.floor(z), "distance", math.floor(far) })
    return nil
end

function SG.startControl(player, unit) return begin(player, unit, false) end
function SG.startRide(player, unit) return begin(player, unit, true) end

function SG.stopControl(player, reason)
    local memory, session = SG.memory(player), SG.session(player)
    local home = memory.home
    if not home and not session and not memory.riding then return end
    sessions[player:getPlayerNum()] = nil
    memory.riding = nil
    SG.hidePanel(player)
    SG.endAim(player:getPlayerNum())
    if session then
        session.unit.controlled, session.unit.through = nil, nil
        wakeUp(session)
        if session.arrow then getWorldMarkers():removeHomingPoint(session.arrow) end
    end
    if not home then
        SG.dismount(player, session and session.unit)
        SG.log("INFO", "ride_ended", { "reason", reason })
        return
    end
    setRemote(player, false)
    local away = SG.distance(player:getX(), player:getY(), home.x, home.y)
    local lost = shakeOff(player)
    if not player:isDead() then moveTo(player, home.x, home.y, home.z) end
    memory.home = nil
    SG.takeBody(player, home)
    SG.log("INFO", "control_ended", { "reason", reason, "distance", math.floor(away), "farthest", session and math.floor(session.farthest) or "unknown",
        "seconds", session and math.floor((getTimestampMs() - session.startedAt) / 1000) or "unknown", "zombiesShakenOff", lost })
end

-- Why control has to end now, and what to say, or nil.
local function trouble(player, session, home, away)
    local unit = session.unit
    if SG.units[unit.id] ~= unit then return "machine_gone", SG.text("MachineGone") end
    if session.riding then
        if player:isKnockedDown() then return "knocked_down" end
        return nil
    end
    if not SG.hasPower(unit) then return "no_power", SG.text("RanOut") end
    if not unit.def.flies and zombieWithin(unit.x, unit.y, unit.z, MACHINE_REACH) then return "machine_attacked", SG.text("MachineAttacked") end
    if zombieWithin(home.x, home.y, home.z, BODY_REACH) then return "body_in_danger", SG.text("BodyInDanger") end
    if away > SG.setting("SignalRange") then return "signal_lost", SG.text("SignalLost") end
    if not SG.tile(home.x, home.y, home.z) then return "body_not_loaded", SG.text("SignalLost") end
    return nil
end

local function overWindow()
    if UIManager.isMouseOverInventory() then return true end
    local windows = UIManager.getUI()
    for i = 0, windows:size() - 1 do
        if windows:get(i):isMouseOver() then return true end
    end
    return false
end

-- Where the mouse points in the world. Like the game's own aiming, this is at chest height and not on the ground: that is where you see things to aim at.
local function mousePoint(player, unit)
    local num, z = player:getPlayerNum(), math.floor(unit.z) + CHEST
    return screenToIsoX(num, getMouseX(), getMouseY(), z), screenToIsoY(num, getMouseX(), getMouseY(), z)
end

local function blowUp(player, session)
    if not SG.payloadOf(session.unit) then return player:Say(SG.text("NothingExplodes")) end
    SG.stopControl(player, "pawn_exploded") -- your mind leaves before the blast
    SG.detonate(player, session.unit, "trigger")
end

-- You look with the mouse or the right stick: the camera or turret turns there, and your sight with it. On a Strider you look ahead, and around with the right mouse button or the stick.
local function look(player, session, x, y, held, seconds)
    local unit = session.unit
    local wanted = SG.headingTo(x - unit.x, y - unit.y)
    if SG.distance(x, y, unit.x, unit.y) < 0.3 then wanted = unit.aim end
    if session.riding and not held then wanted = unit.heading end
    SG.turnAim(unit, wanted, seconds)
    local dx, dy = SG.wayOf(unit.aim)
    player:setTargetAndCurrentDirection(dx, dy)
end

-- A door, gate or garage door next to the machine: the one it looks at most. Also returns on which side it is.
local function doorAhead(unit)
    local here, best, most, side = SG.tile(unit.x, unit.y, unit.z), nil, 0.3, { 0, 0 }
    local lookX, lookY = SG.wayOf(unit.aim)
    local x, y = unit.x - math.floor(unit.x) - 0.5, unit.y - math.floor(unit.y) - 0.5
    for _, way in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
        local next = SG.tile(unit.x + way[1], unit.y + way[2], unit.z)
        local door = next and here:getDoorTo(next)
        local fits = door and way[1] * lookX + way[2] * lookY + (way[1] * x + way[2] * y) or 0 -- also counts how close it is to that side
        if fits > most then best, most, side = door, fits, way end
    end
    return best, side[1], side[2]
end

local function switchNear(unit)
    local here = SG.tile(unit.x, unit.y, unit.z)
    for _, way in ipairs({ { 0, 0 }, { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
        local square = SG.tile(unit.x + way[1], unit.y + way[2], unit.z)
        if square and SG.canTouch(here, square) then
            for i = 0, square:getObjects():size() - 1 do
                local object = square:getObjects():get(i)
                if instanceof(object, "IsoLightSwitch") and object:canSwitchLight() then return object, square end
            end
        end
    end
    return nil
end

-- The interact key: a door in front of it, or else what lies on the ground, or else a light switch. Returns what to say, or nil.
function SG.interact(player, unit)
    if SG.reaching(unit) then return nil end
    local door, dx, dy = nil, 0, 0
    if not unit.def.flies then door, dx, dy = doorAhead(unit) end -- flying machines are too light to push one
    if door then
        if door:isBarricaded() then return SG.text("Barricaded") end
        if not door:IsOpen() and (door:isLocked() or door:isLockedByKey()) and not player:getInventory():haveThisKeyId(door:getKeyId()) then return SG.text("Locked") end
        unit.openedDoor = nil
        return SG.reachFor(unit, math.floor(unit.x) + 0.5 + dx / 2, math.floor(unit.y) + 0.5 + dy / 2, false, function() return not SG.useDoor(unit, door) and SG.text("Blocked") or nil end)
    end
    if unit.def.haul then
        local line = SG.loadGround(player, unit, function(count, full) return count + (full and 1 or 0) > 0 and (full and SG.text("Full") or count == 1 and SG.text("PickedOne") or SG.text("PickedMany", count)) or nil end)
        if line ~= false then return line end
    end
    local switch, square = switchNear(unit)
    if switch then
        return SG.reachFor(unit, square:getX() + 0.5, square:getY() + 0.5, false, function()
            switch:toggle()
            SG.log("DEBUG", "light_switch", { "id", unit.id, "on", switch:isActivated() })
        end)
    end
    return SG.text("NothingToUse")
end

local function useKey(player, session)
    local pressed = isKeyDown(getCore():getKey("Interact"))
    if pressed and not session.keyPressed and not session.riding and player:getPlayerNum() == 0 then
        local line = SG.interact(player, session.unit)
        if line then player:Say(line) end
    end
    session.keyPressed = pressed
end

-- The game takes a right click only when it begins and ends on the same thing. While you ride, the ground moves on under the mouse, so often it doesn't.
-- Then this opens the same menu. clear = the mouse isn't over a window.
local function menuClick(player, session, clear)
    local down, now = isMouseButtonDown(1), getTimestampMs()
    if down and not session.rightDown then session.clickAt = clear and now or nil end
    if not down and session.rightDown and session.clickAt and now - session.clickAt < CLICK_MS then session.menuIn = MENU_FRAMES end
    session.rightDown = down
    if not session.menuIn then return end
    session.menuIn = session.menuIn - 1
    if session.menuIn > 0 then return end
    session.menuIn = nil
    local square = SG.tile(session.unit.x, session.unit.y, session.unit.z)
    local ground = square and square:getFloor()
    if not ground or getPlayerContextMenu(0):isVisible() then return end
    SG.log("DEBUG", "menu_opened", { "id", session.unit.id, "kind", session.unit.kind })
    ISContextManager.getInstance().createWorldMenu(0, ground, { ground }, getMouseX(), getMouseY())
end

-- One moment of a machine you control. Returns true when it was busy.
function SG.drive(player, seconds)
    local session, home = SG.session(player), SG.memory(player).home
    local unit = session.unit
    local away = home and SG.distance(unit.x, unit.y, home.x, home.y) or 0
    session.farthest, session.away = math.max(session.farthest, away), away
    local reason, line = trouble(player, session, home, away)
    if reason then
        SG.stopControl(player, reason)
        if reason == "signal_lost" then SG.markOnMap(unit) end
        if line then player:Say(line) end
        return false
    end
    if not session.warned and away > SG.setting("SignalRange") * 0.8 then
        session.warned = true
        player:Say(SG.text("SignalWeak"))
    end

    SG.holdPad(player, session)
    local dx, dy, push = steering(player)
    local pad, x, y, held, trigger = SG.usesPad(player), nil, nil, nil, nil
    if pad then
        x, y, held, trigger = SG.padLook(player, unit, dx, dy)
    else
        local clear = player:getPlayerNum() == 0 and not overWindow()
        held, trigger = clear and isMouseButtonDown(1), clear and isMouseButtonDown(0)
        x, y = mousePoint(player, unit)
        if session.riding and player:getPlayerNum() == 0 then menuClick(player, session, clear) end
    end
    if unit.def.turret and held then x, y = SG.aimPoint(player:getPlayerNum(), x, y) end
    look(player, session, x, y, held, seconds)

    local busy = false
    if session.riding then
        busy = SG.ride(player, unit, dx, dy, seconds, push)
        if dx ~= 0 or dy ~= 0 then ISTimedActionQueue.clear(player) end
    elseif unit.through and dx == 0 and dy == 0 then
        busy = SG.flyThrough(unit, seconds)
    elseif dx ~= 0 or dy ~= 0 then
        unit.through = nil -- you take over again
        local speed = SG.speedOf(unit) * push * (unit.def.turret and held and AIMING_SPEED or 1) -- you walk slower while aiming, too
        busy = unit.def.speed > 0 and SG.steer(unit, dx, dy, speed, seconds, unit.aim) > 0
    elseif unit.def.flies then
        SG.turn(unit, unit.aim, seconds)
    end
    if not session.riding then ISTimedActionQueue.clear(player) end -- your hands are far away
    SG.hover(unit, true, seconds)
    if unit.def.flies then calm(player, session, unit) end
    carry(player, unit)
    if unit.def.turret then
        if SG.aimTurret(player, unit, x, y, held, trigger, seconds, pad) then busy = true end
    elseif unit.def.bomb and trigger and not session.pressed then
        blowUp(player, session)
    end
    session.pressed = trigger
    if SG.session(player) ~= session then return false end -- the Pawn went off
    useKey(player, session)
    if SG.logs("DEBUG") and getTimestampMs() >= session.reportAt then
        session.reportAt = getTimestampMs() + REPORT_MS
        SG.log("DEBUG", "control", { "id", unit.id, "x", math.floor(unit.x), "y", math.floor(unit.y), "z", unit.z, "distance", math.floor(away),
            "battery", math.floor(unit.data.battery), "gas", string.format("%.2f", unit.data.gas), "tilesSeen", SG.countSeen(player) })
    end
    return busy
end

-- How many tiles around the player the game shows, out of 289. Tells from the log whether sight works.
function SG.countSeen(player)
    local num, seen = player:getPlayerNum(), 0
    local x, y, z = math.floor(player:getX()), math.floor(player:getY()), math.floor(player:getZ())
    for dx = -8, 8 do
        for dy = -8, 8 do
            local square = SG.tile(x + dx, y + dy, z)
            if square and square:isCanSee(num) then seen = seen + 1 end
        end
    end
    return seen
end
