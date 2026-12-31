-- Draws the machines that are switched on, in every frame, exactly where they are.
-- The game draws an item on the ground from a finished picture. Turning or moving the item needs a new picture, which would make it blink.
require "ScrapGadgets/World"
require "ScrapGadgets/Hands"
local SG = ScrapGadgets

local ROTOR = { side = 0.307, height = 0.106 } -- where the four rotors sit
local BOB, SWAY, TILT_SHAKE = 0.022, 2.5, 3 -- hovering: floors up and down, degrees left and right. A machine that is about to break shakes.

local HULLS = { Cassie = true, Bastard = true, Envoyager = true, Pawn = true } -- with wheels, in four pictures
-- A Strider leans, so its pieces are there once for each step of it. In degrees, and in tiles from the middle.
local LEAN, STEER, LEAN_STEP, WHEEL_STEP = 10, 14, 2, 4
local PIVOT, FORK, REAR = 0.279, 0.112, -0.521 -- where the handlebar turns, the front wheel ahead of that, and the rear wheel

-- A shot tips a flying gun, so its pieces are there for each step of that, and the body and the roof for eight directions. In degrees.
local TIP_STEP, TIP_STEPS, TIP_MIDDLE = 3.5, 3, 0.1 -- the last one: how high the middle is that it tips around, in floors
local FLOOR = 2.45 -- one floor in tiles

local function tipped(unit, pieces)
    local jolt = unit.jolt
    local step = jolt and SG.clamp(math.floor(jolt.tip / TIP_STEP + 0.5), -TIP_STEPS, TIP_STEPS) or 0
    if step == 0 then return pieces end
    local sin, cos, wayX, wayY = math.sin(math.rad(step * TIP_STEP)), math.cos(math.rad(step * TIP_STEP)), SG.wayOf(jolt.way - unit.heading)
    for _, piece in ipairs(pieces) do
        -- how far in front of the middle it sits, seen along the shot, and how high
        local ahead, high = piece.side * wayX + piece.back * wayY, (piece.height - TIP_MIDDLE) * FLOOR
        local move = ahead * cos - high * sin - ahead
        piece.side, piece.back = piece.side + wayX * move, piece.back + wayY * move
        piece.height = TIP_MIDDLE + (ahead * sin + high * cos) / FLOOR
        if piece.model ~= "Rotor" then
            local way = math.floor(SG.fullTurn(jolt.way - piece.angle) / 45 + 0.5) % 8
            local name = ({ AbbyBody = "AbbyTip", SolarTop = "AbbyRoofTip", TurretHead = "AbbyTurretTip", RailgunHead = "AbbyRailgunTip" })[piece.model]
            if name == "AbbyTip" or name == "AbbyRoofTip" then
                if step < 0 then way = (way + 4) % 8 end -- down in front is up at the back
                piece.model = name .. way * TIP_STEPS + math.abs(step) - 1
            else
                piece.model = name .. step + TIP_STEPS
            end
        end
    end
    return pieces
end

-- The pieces of a machine: its model, how far from the middle it sits (side, back), how high, and which way it points.
function SG.pieces(unit)
    local def, pieces = unit.def, {}
    local function add(model, spot, angle)
        table.insert(pieces, { model = model, side = spot.side or 0, back = spot.back or 0, height = (spot.height or 0) + (def.legs or 0), angle = angle })
    end
    local quarter = (def.wheel or 1) * math.pi / 2 -- the spokes look the same again after a quarter turn
    local rolled = math.floor(unit.rolled % quarter / quarter * 4) % 4
    if def.ride then
        local lean, steer = (unit.lean or 0) * LEAN, (unit.lean or 0) * STEER
        local step, wheel = math.floor((lean + LEAN) / LEAN_STEP + 0.5), SG.clamp(math.floor((lean + 8) / WHEEL_STEP + 0.5), 0, 4)
        local side, ahead = math.sin(math.rad(steer)) * FORK, math.cos(math.rad(steer)) * FORK
        add("StriderFrame" .. step, {}, unit.heading)
        add("StriderFront" .. step, { back = -PIVOT }, unit.heading + steer)
        add("StriderWheel" .. wheel * 4 + rolled, { back = -REAR }, unit.heading)
        add("StriderWheel" .. wheel * 4 + rolled, { side = side, back = -PIVOT - ahead }, unit.heading + steer)
        if unit.data.solar then add("StriderRoof" .. wheel, def.solar, unit.heading) end
    elseif HULLS[unit.kind] then
        add(unit.kind .. "Body" .. rolled, {}, unit.heading)
    else
        add(unit.kind .. "Body", {}, unit.heading)
    end
    if def.turret then
        add(unit.data.railgun and "RailgunHead" or "TurretHead", { height = def.turret.height, back = def.turret.back }, unit.aim)
        pieces[#pieces].gun = true
    end
    if def.head then add("EnvoyagerHead", def.head, unit.aim) end
    if unit.data.solar and def.solar and not def.ride then add("SolarTop", def.solar, unit.heading) end
    if def.hands then
        for _, side in ipairs({ -1, 1 }) do
            local picture, turned = SG.armPose(unit, side)
            add(unit.kind .. "Arm" .. picture, { side = def.hands.side * side, back = def.hands.back, height = def.hands.height }, unit.heading + turned)
        end
    end
    if def.flies then
        for i, x in ipairs({ -1, 1, -1, 1 }) do
            local turn = i <= 2 and unit.rotor or -unit.rotor -- half of them turn the other way, like on a real drone
            add("Rotor", { side = x * ROTOR.side, back = (i <= 2 and -1 or 1) * ROTOR.side, height = ROTOR.height }, turn + i * 40)
        end
    end
    return tipped(unit, pieces)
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

-- The first time a model is drawn, the game still has to load it, and it is missing for a moment. So every step of leaning, tipping and reaching is drawn once,
-- far too small to see, one in each frame.
local waiting = {}
local function warmUp(square, unit)
    local kind = unit.kind
    if not waiting[kind] then
        waiting[kind] = {}
        for _, name in ipairs(SG.SHAPES) do if string.sub(name, 1, #kind) == kind then table.insert(waiting[kind], name) end end
    end
    local name = table.remove(waiting[kind])
    if not name then return end
    local item = instanceItem("ScrapGadgets.Display")
    item:setWorldScale(0.01)
    item:setWorldStaticModel("ScrapGadgets." .. name)
    Render3DItem(item, square, unit.x, unit.y, unit.z, 0)
end

local function draw(num, unit)
    local square = SG.tile(unit.x, unit.y, unit.z)
    if not square or not SG.canSee(num, unit, square) then return end
    if unit.def.ride or unit.def.recoil or unit.def.hands then warmUp(square, unit) end
    local dx, dy, up, turn = wobble(unit)
    local kick, jolt = unit.kick or 0, unit.jolt
    if jolt then
        local ax, ay = SG.wayOf(jolt.way)
        dx, dy = dx - ax * jolt.back, dy - ay * jolt.back
    end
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
        if kick > 0 and piece.gun then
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
