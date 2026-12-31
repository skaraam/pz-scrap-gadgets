-- Aiming a turret by hand, made to feel like the game's own guns: hold the right mouse button to aim, the aim gets steadier while you hold still,
-- the left button shoots, and moving, turning and each shot make it unsteady again. It uses the aim pictures and colors you chose in the game's options.
-- The game's own aiming needs a gun in your hands, so this is a copy of the feeling, not the same code.
require "ScrapGadgets/Weapons"
require "ScrapGadgets/Overlay"
require "ScrapGadgets/Pad"
local SG = ScrapGadgets

local STEADY_SECONDS = 1.1 -- from a wild aim to a calm one
local MOVE_SPREAD, TURN_SPREAD, SHOT_SPREAD = 0.45, 0.5, 0.3 -- how much moving, fast turning and a shot unsettle it
local PICK_MS, EMPTY_MS = 60, 400
local CLOSEST, PICTURE = 5, 16 -- pixels: crosshair lines at a sure hit, and the size of the pictures. The same as in the game.
local GOOD = 50 -- a chance to hit, in percent, that gets the good color
local CHEST = 0.495 -- floors above the ground, where the crosshair of a controller is
local MENU_MS = 220 -- a shorter right click still opens the menu

local aims = {} -- by player number, only while aiming

function SG.aimOf(num) return aims[num] end

function SG.endAim(num)
    aims[num] = nil
    if ISWorldObjectContextMenu then ISWorldObjectContextMenu.disableWorldMenu = false end
end

-- Where the turret aims: at the zombie under the mouse or closest to where the stick points, or else at that place itself.
function SG.aimPoint(num, x, y)
    local aim = aims[num]
    if aim then aim.padX, aim.padY = x, y end
    local zombie = aim and aim.on and aim.pointed
    if not zombie or zombie:isDead() then return x, y end
    return zombie:getX(), zombie:getY()
end

-- One moment of a turret that you control. x, y = where it aims in the world. pad = with a controller. Returns true when it shot.
function SG.aimTurret(player, unit, x, y, held, trigger, seconds, pad)
    local num, now = player:getPlayerNum(), getTimestampMs()
    local aim = aims[num]
    if not held then
        if aim then
            aim.releasedAt = aim.releasedAt or now
            if now - aim.releasedAt > 150 then SG.endAim(num) end -- the menu would open right when the button is let go
            aim.on = false
        end
        return false
    end
    if not aim or not aim.on then
        aim = { on = true, startedAt = now, spread = 1, unit = unit }
        aims[num] = aim
    end
    ISWorldObjectContextMenu.disableWorldMenu = not pad and now - aim.startedAt > MENU_MS

    local top = SG.speedOf(unit)
    local floor = (top > 0 and math.min(1, SG.speedNow(unit) / top) * MOVE_SPREAD or 0) + math.min(1, math.abs(unit.aimSpin) / 200) * TURN_SPREAD
    if aim.spread > floor then aim.spread = math.max(floor, aim.spread - seconds / STEADY_SECONDS) else aim.spread = math.min(floor, aim.spread + seconds * 4) end
    if now >= (aim.pickAt or 0) then
        aim.pickAt = now + PICK_MS
        if pad then aim.pointed = SG.zombieToward(unit, aim.padX or x, aim.padY or y) else aim.pointed = SG.zombieUnder(num, unit) end
        aim.target = aim.pointed or SG.targetOn(unit, x, y) -- pointing beside one still hits what the shot passes
    end
    local target = aim.target
    if target and target:isDead() then target, aim.target, aim.pointed = nil, nil, nil end
    local far = target and SG.distance(unit.x, unit.y, target:getX(), target:getY()) or math.min(SG.rangeOf(unit), SG.distance(unit.x, unit.y, x, y))
    aim.chance = SG.hitChance(unit, far, aim.spread)
    if target then
        local good = aim.chance >= GOOD
        target:setOutlineHighlight(num, true)
        target:setOutlineHighlightCol(num, good and getCore():getGoodHighlitedColor() or getCore():getBadHighlitedColor())
    end
    aim.at = pad and { x = target and target:getX() or x, y = target and target:getY() or y, z = math.floor(unit.z) + CHEST } or nil -- the mouse shows it by itself
    if not pad and not getCore():getOptionShowCursorWhileAiming() then Mouse.setCursorVisible(false) end -- the game shows it again by itself

    if not trigger then
        aim.told = nil
        return false
    end
    local problem = SG.fire(player, unit, x, y, target, aim.spread)
    if not problem then
        aim.spread = math.min(1, aim.spread + SHOT_SPREAD)
        return true
    end
    if problem ~= "Reloading" and problem ~= "Turning" and not aim.told then
        aim.told = true
        if now >= (unit.clickAt or 0) then
            unit.clickAt = now + EMPTY_MS
            SG.tile(unit.x, unit.y, unit.z):playSound("PistolJam") -- the click of an empty gun
        end
        player:Say(problem)
    end
    return false
end

local function picture(name, ...) return getTexture("media/ui/Reticle/" .. string.format(name, ...) .. ".png") end

-- Called by the overlay in every frame. Sizes and distances are the same as for the game's guns.
function SG.drawAim(overlay)
    for num, aim in pairs(aims) do
        if aim.on and aim.chance and not isGamePaused() then
            local core = getCore()
            local size = PICTURE * (core:getOptionReticleCameraZoom() and 1 / core:getZoom(num) or 1)
            local x, y = getMouseX(), getMouseY()
            if aim.at then x, y = isoToScreenX(num, aim.at.x, aim.at.y, aim.at.z), isoToScreenY(num, aim.at.x, aim.at.y, aim.at.z) end
            x, y = x - size / 2, y - size / 2
            local widest = getPlayerScreenWidth(num) * core:getOptionMaxCrosshairOffset() / 100
            local wanted = CLOSEST + (widest - CLOSEST) * (1 - aim.chance / 100)
            aim.gap = aim.gap and aim.gap + (wanted - aim.gap) * 0.1 or wanted
            local r, g, b = 1, 1, 1
            if aim.target then
                local color = aim.chance >= GOOD and core:getGoodHighlitedColor() or core:getBadHighlitedColor()
                r, g, b = color:getR(), color:getG(), color:getB()
            end
            local function draw(what, dx, dy, tinted)
                if what then overlay:drawTextureScaled(what, x + dx, y + dy, size, size, 1, tinted and r or 1, tinted and g or 1, tinted and b or 1) end
            end
            if core:getOptionShowAimTexture() then draw(picture("aimCircle%02d", core:getOptionAimTextureIndex()), 0, 0, true) end
            if aim.target and core:getOptionShowValidTargetReticleTexture() then draw(picture("targetReticle%02d", core:getOptionValidTargetReticleTextureIndex()), 0, 0, true) end
            if core:getOptionShowReticleTexture() then draw(picture("targetReticle%02d", core:getOptionReticleTextureIndex()), 0, 0, true) end
            local style = core:getOptionCrosshairTextureIndex()
            for side, way in ipairs({ { -1, 0 }, { 0, -1 }, { 1, 0 }, { 0, 1 } }) do -- left, top, right, bottom
                draw(picture("crosshair%d%d", style, side - 1), way[1] * aim.gap, way[2] * aim.gap)
            end
        end
    end
end
