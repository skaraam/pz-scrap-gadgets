-- Controllers. While you control or ride a machine, the small screen of the Control Deck gets the buttons: the sticks steer and look, and the buttons
-- do what they usually do in the game, also when you changed them in its options. The game shows at the bottom of the screen what each one does now.
require "ScrapGadgets/Path"
local SG = ScrapGadgets

local DEAD, LOOK = 0.15, 0.3 -- how far a stick has to move before it steers, and before it looks around
local AHEAD, FARTHEST = 5, 9 -- tiles: where a camera looks, and how far away the crosshair gets at most
local LOCK, FAR_COUNTS = 14, 1.5 -- aiming this close to a zombie locks on to it, in degrees, and how many degrees a tile of distance counts
local OPENINGS, PROMPT_MS = 3, 200 -- how many tiles ahead it looks for a window or door to fly through, and how often

-- Whether this player uses a controller right now. The first player can take the mouse or the controller at any time.
function SG.usesPad(player)
    local num = player:getPlayerNum()
    return player:getJoypadBind() ~= -1 and getJoypadData(num) ~= nil and (num ~= 0 or not wasMouseActiveMoreRecentlyThanJoypad())
end

-- Where a stick points in the world, and how far from 0 to 1. Up on the screen is north-west.
local function stick(axis, bind)
    local right, below = axis:getValueX(bind), axis:getValueY(bind)
    local push = math.min(1, math.sqrt(right * right + below * below))
    if push < DEAD then return 0, 0, 0 end
    local dx, dy = right + below, below - right
    local far = math.sqrt(dx * dx + dy * dy)
    return dx / far, dy / far, push
end

function SG.padSteer(player)
    if player:getJoypadBind() == -1 then return 0, 0, 0 end
    return stick(CharacterJoypadAxis2dBinding.Movement, player:getJoypadBind())
end

local function isDown(name, player) return CharacterJoypadButtonBinding[name]:isDown(player:getJoypadBind()) end

-- Where the machine looks or aims with a controller, dx, dy = where it drives. Returns the place, whether you hold the aim, and whether you pull the trigger.
function SG.padLook(player, unit, dx, dy)
    local ours = getJoypadFocus(player:getPlayerNum()) == SG.panelOf(player) -- not while a menu is open
    local ax, ay, push = stick(CharacterJoypadAxis2dBinding.Aiming, player:getJoypadBind())
    local held = ours and push >= LOOK
    if not held then
        if dx ~= 0 or dy ~= 0 then ax, ay = dx, dy else ax, ay = SG.wayOf(unit.aim) end
    end
    local far, trigger = AHEAD, ours and isDown("Attack", player)
    if unit.def.turret then
        far = math.min(SG.rangeOf(unit), FARTHEST) * (held and push or 1)
        held = held or ours and isDown("PrecisionAim", player) -- the trigger alone aims straight ahead
    end
    return unit.x + ax * far, unit.y + ay * far, held, trigger
end

-- The zombie that a turret aims at with a controller: the one closest to where you point, and rather a near one. Or nil.
function SG.zombieToward(unit, x, y)
    local wanted, found, best = SG.headingTo(x - unit.x, y - unit.y), nil, math.huge
    SG.eachZombie(unit.x, unit.y, unit.z, SG.rangeOf(unit), function(zombie)
        local zx, zy = zombie:getX(), zombie:getY()
        local off = math.abs(SG.off(wanted, SG.headingTo(zx - unit.x, zy - unit.y)))
        local score = off + SG.distance(unit.x, unit.y, zx, zy) * FAR_COUNTS
        if off <= LOCK and score < best and SG.clearShot(unit, zx, zy, zombie:getZ()) then found, best = zombie, score end
    end)
    return found
end

-- The window or door that a flying machine looks at, or nil.
local function openingAhead(unit)
    if not unit.def.flies then return nil end
    local dx, dy = SG.wayOf(unit.aim)
    local squares = {}
    for far = 0, OPENINGS do
        local square = SG.tile(unit.x + dx * far, unit.y + dy * far, unit.z)
        if square and square ~= squares[#squares] then table.insert(squares, square) end
    end
    local found = SG.openingNear(unit, squares)
    if not found then return nil end
    local tx, ty = found.to:getX() + 0.5 - unit.x, found.to:getY() + 0.5 - unit.y
    return dx * tx + dy * ty > 0 and found or nil -- not one behind it
end

local function buttonFor(name, usual) return CharacterJoypadButtonBinding[name]:getJoypadButton() or usual end

-- What each button does now, as { text by button }. The game asks for it to show it at the bottom of the screen.
local function prompts(player, session)
    local unit, texts = session.unit, {}
    if session.riding then
        texts[Joypad.LBumper] = SG.text(unit.data.kickMode and "PadMotor" or "PadKick")
    else
        local found = openingAhead(unit)
        texts[buttonFor("Interact", Joypad.AButton)] = SG.text(found and found.state == "open" and "FlyThrough" .. found.kind or "PadUse")
    end
    texts[buttonFor("InteractOptions", Joypad.XButton)] = SG.text("PadMenu")
    texts[buttonFor("CancelAction", Joypad.BButton)] = SG.text(session.riding and "PadGetOff" or "PadReturn")
    return texts
end

function SG.padPrompt(player, button)
    local session = SG.session(player)
    return session and session.prompts and session.prompts[button]
end

-- Gives the buttons to the machine's screen, unless a menu or the game's cursor uses them right now. Called all the time, because menus let go of them when they close.
-- lastfocus is what had them a frame ago. The bag only closes when nothing takes over from it, so this waits for that.
function SG.holdPad(player, session)
    local num = player:getPlayerNum()
    local data, panel = getJoypadData(num), SG.panelOf(player)
    if not data or not panel then return end
    if data.focus == nil and data.lastfocus == nil and not getCell():getDrag(num) then setJoypadFocus(num, panel) end
    local now = getTimestampMs()
    if now >= (session.promptsAt or 0) then session.prompts, session.promptsAt = prompts(player, session), now + PROMPT_MS end
end

-- Gives the buttons back to the game. Nothing may lead back to a screen that is gone.
function SG.dropPad(num, panel)
    local data = getJoypadData(num)
    if not data then return end
    if data.prevfocus == panel then data.prevfocus = nil end
    if data.prevprevfocus == panel then data.prevprevfocus = nil end
    if data.focus == panel then setJoypadFocus(num, nil) end
end

-- The game does what it does with this button when no window has the controller.
local function passOn(num, button, data)
    local buttons = getButtonPrompts(num)
    buttons:clearButtonBindings()
    for _, binding in ipairs(CharacterJoypadButtonBinding.allBindings()) do buttons:getBestButtonBindingAction(binding, nil) end
    data.controller:onPressButtonNoFocus(button)
end

-- A button was pressed while the machine's screen has the controller.
function SG.padPressed(player, panel, button, data)
    local num, session = player:getPlayerNum(), SG.session(player)
    if not session then return SG.dropPad(num, panel) end
    local unit = session.unit
    if button == buttonFor("CancelAction", Joypad.BButton) then return SG.stopControl(player, "button") end
    if session.riding and button == Joypad.LBumper then return player:Say(SG.setKickMode(unit, not unit.data.kickMode)) end
    session.promptsAt = 0
    if not session.riding and button == buttonFor("Interact", Joypad.AButton) then
        local found = openingAhead(unit)
        if found and found.state == "open" then return SG.sendThrough(unit, found) end
        local line = SG.interact(player, unit)
        if line then player:Say(line) end
        return
    end
    local passed = { Joypad.AButton, Joypad.XButton, Joypad.YButton, Joypad.Start, Joypad.Back } -- the others would kick, reload or crouch
    for _, one in ipairs(passed) do if button == one then return passOn(num, button, data) end end
end

-- The directional pad opens the game's wheels. They are about your own hands, so only while you ride.
function SG.padWheel(player, name, data)
    local session = SG.session(player)
    if session and session.riding then ISDPadWheels[name](data) end
end

-- Lets you pick a tile with the game's own cursor, for example to send a machine there. done(square) is called when you did.
local Cursor
function SG.pickTile(player, prompt, allowed, done)
    if not Cursor then -- the game loads its cursors after this file
        Cursor = ISBuildingObject:derive("ScrapGadgetsCursor")
        function Cursor:tryBuild(x, y, z)
            local square = SG.tile(x, y, z)
            if square then self.done(square) end
            getCell():setDrag(nil, self.player)
        end
        function Cursor:onJoypadPressButton(index, joypadData, button)
            if button == Joypad.AButton then
                if self.canBeBuild then self:tryBuild(self.xJoypad, self.yJoypad, self.zJoypad) end
            elseif button == Joypad.BButton then
                getCell():setDrag(nil, self.player)
            end
        end
        function Cursor:getAPrompt() return self.canBeBuild and self.prompt or nil end
        function Cursor:getLBPrompt() return nil end
        function Cursor:getRBPrompt() return nil end
        function Cursor:isValid(square) return square ~= nil and square:TreatAsSolidFloor() and self.allowed(square) end
        function Cursor:render(x, y, z, square)
            local color = self.canBeBuild and getCore():getGoodHighlitedColor() or getCore():getBadHighlitedColor()
            self:getFloorCursorSprite():RenderGhostTileColor(x, y, z, color:getR(), color:getG(), color:getB(), 0.8)
        end
    end
    local num, o = player:getPlayerNum(), setmetatable({}, Cursor)
    Cursor.__index = Cursor
    o:init()
    o:setSprite("")
    o:setNorthSprite("")
    o.character, o.player, o.noNeedHammer, o.skipBuildAction = player, num, true, true
    o.prompt, o.allowed, o.done = prompt, allowed, done
    if getJoypadData(num) then setJoypadFocus(num, nil) end -- the bag may still have the buttons
    getCell():setDrag(o, num)
end
