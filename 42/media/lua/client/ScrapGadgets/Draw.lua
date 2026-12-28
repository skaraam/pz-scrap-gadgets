-- Draws the machines that are switched on, in every frame, exactly where they are.
-- The game draws an item on the ground from a finished picture. Turning or moving the item needs a new picture, which would make it blink.
require "ScrapGadgets/World"
local SG = ScrapGadgets

local ROTOR = { side = 0.307, height = 0.106 } -- where the four rotors sit
local BOB, SWAY, TILT_SHAKE = 0.022, 2.5, 3 -- hovering: floors up and down, degrees left and right. A machine that is about to break shakes.

local HULLS = { Cassie = true, Bastard = true, Envoyager = true, Strider = true, Pawn = true } -- with wheels, in four pictures

-- The pieces of a machine: its model, how far from the middle it sits (side, back), how high, and which way it points.
function SG.pieces(unit)
    local def, pieces = unit.def, {}
    local function add(model, spot, angle)
        table.insert(pieces, { model = model, side = spot.side or 0, back = spot.back or 0, height = (spot.height or 0) + (def.legs or 0), angle = angle })
    end
    if HULLS[unit.kind] then
        local quarter = def.wheel * math.pi / 2 -- the spokes look the same again after a quarter turn
        add(unit.kind .. "Body" .. math.floor(unit.rolled % quarter / quarter * 4) % 4, {}, unit.heading)
    else
        add(unit.kind .. "Body", {}, unit.heading)
    end
    if def.turret then add(unit.data.railgun and "RailgunHead" or "TurretHead", { height = def.turret.height, back = def.turret.back }, unit.aim) end
    if def.head then add("EnvoyagerHead", def.head, unit.aim) end
    if unit.data.solar and def.solar then add("SolarTop", def.solar, unit.heading) end
    if def.flies then
        for i, x in ipairs({ -1, 1, -1, 1 }) do
            local turn = i <= 2 and unit.rotor or -unit.rotor -- half of them turn the other way, like on a real drone
            add("Rotor", { side = x * ROTOR.side, back = (i <= 2 and -1 or 1) * ROTOR.side, height = ROTOR.height }, turn + i * 40)
        end
    end
    return pieces
end

-- Hovering and shaking. Returns moves in x, y, height and heading.
local function wobble(unit)
    local x, y, up, turn = 0, 0, 0, 0
    if unit.lift > 0.1 then
        up = BOB * math.sin(unit.clock * 2.1) + BOB * 0.4 * math.sin(unit.clock * 3.7 + 1)
        turn = SWAY * math.sin(unit.clock * 0.9)
        x, y = 0.02 * math.sin(unit.clock * 1.3), 0.02 * math.sin(unit.clock * 1.1 + 2)
    end
    local shake = unit.shake or 0 -- from 0 to 1, see Damage.lua
    if shake > 0 then
        x, y = x + shake * 0.02 * math.sin(unit.clock * 53), y + shake * 0.02 * math.sin(unit.clock * 47)
        turn = turn + shake * TILT_SHAKE * math.sin(unit.clock * 41)
    end
    return x, y, up, turn
end

-- A room you can't look into hides what is in it, like the game's own things.
function SG.canSee(num, unit, square)
    if unit.controlled or square:isCouldSee(num) then return true end
    return square:getRoom() == nil and math.floor(unit.z) <= math.floor(getSpecificPlayer(num):getZ())
end

local function draw(num, unit)
    local square = SG.tile(unit.x, unit.y, unit.z)
    if not square or not SG.canSee(num, unit, square) then return end
    local dx, dy, up, turn = wobble(unit)
    local kick = unit.kick or 0
    unit.shown = unit.shown or {}
    for i, piece in ipairs(SG.pieces(unit)) do
        local item = unit.shown[i]
        if not item then
            item = instanceItem("ScrapGadgets.Display")
            unit.shown[i] = item
        end
        if item:getWorldStaticModel() ~= "ScrapGadgets." .. piece.model then item:setWorldStaticModel("ScrapGadgets." .. piece.model) end
        local fx, fy = SG.wayOf(unit.heading + turn)
        local x, y = unit.x + dx - fx * piece.back - fy * piece.side, unit.y + dy - fy * piece.back + fx * piece.side
        if kick > 0 and (piece.model == "TurretHead" or piece.model == "RailgunHead") then
            local ax, ay = SG.wayOf(unit.aim)
            x, y = x - ax * kick, y - ay * kick
        end
        Render3DItem(item, square, x, y, unit.z + unit.lift + piece.height + up, SG.fullTurn(piece.angle + turn))
    end
end

-- Shows the items on the ground instead when drawing doesn't work, so a machine is never invisible. It looks less smooth.
local function goPlain(why, level)
    SG.plain = true
    SG.log(level, "draw_off", { "reason", '"' .. why .. '"' })
    for _, unit in pairs(SG.units) do SG.unhide(unit) end
end

local function drawAll(num)
    if SG.plain then return end
    if not getCore():isOption3DGroundItem() then return goPlain("3D items on the ground are off in the options", "INFO") end
    for _, unit in pairs(SG.units) do
        if unit.player:getPlayerNum() == num and unit.item:getWorldItem() and not unit.place.missing then
            local ok, err = pcall(draw, num, unit)
            if not ok then
                return goPlain(unit.kind .. ": " .. tostring(err), "ERROR")
            end
        end
    end
end

Events.RenderOpaqueObjectsInWorld.Add(drawAll)
