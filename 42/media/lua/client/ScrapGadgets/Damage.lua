-- A machine shows how bad it is: first a little smoke, then sparks and dark smoke, and just before it breaks thick black smoke, shaking and flashes.
require "ScrapGadgets/Overlay"
require "ScrapGadgets/Power"
local SG = ScrapGadgets

-- From the worst on. smoke, sparks and rattle: average seconds in between. shade: how dark the smoke is, from 0, black.
local STAGES = {
    { below = 15, smoke = 0.12, shade = 0.08, size = 0.34, sparks = 0.7, count = 9, rattle = 2.5, shake = 1, says = "AboutToBreak" },
    { below = 30, smoke = 0.3, shade = 0.3, size = 0.26, sparks = 2.5, count = 5, rattle = 7, shake = 0.35, says = "BadlyDamaged" },
    { below = 50, smoke = 0.9, shade = 0.6, size = 0.18, sparks = 9, count = 3, rattle = 20, shake = 0.08 },
}

function SG.stageOf(unit)
    for stage, look in ipairs(STAGES) do
        if unit.data.condition < look.below then return stage end
    end
    return #STAGES + 1
end

local function top(unit) return unit.z + unit.lift + (unit.def.turret and 0.22 or 0.16) + (unit.def.legs or 0) end

local function inView(player, unit)
    local square = SG.tile(unit.x, unit.y, unit.z)
    return square ~= nil and SG.canSee(player:getPlayerNum(), unit, square), square
end

function SG.burst(player, unit, count)
    if inView(player, unit) then SG.sparks(player:getPlayerNum(), unit.x, unit.y, top(unit), count) end
end

local function due(unit, name, average, seconds)
    unit.due = unit.due or {}
    unit.due[name] = math.min(unit.due[name] or average, average * 1.6) - seconds
    if unit.due[name] > 0 then return false end
    unit.due[name] = average * ZombRandFloat(0.4, 1.6)
    return true
end

function SG.showDamage(player, unit, seconds)
    local stage = SG.stageOf(unit)
    local look = STAGES[stage]
    if unit.stage and stage < unit.stage and look and look.says then
        SG.say(player, unit, look.says)
        SG.log("INFO", "machine_failing", { "id", unit.id, "kind", unit.kind, "condition", math.floor(unit.data.condition) })
    end
    unit.stage = stage
    local on = look ~= nil and SG.hasPower(unit)
    unit.shake = on and look.shake or 0
    if not on then return end
    local seen, square = inView(player, unit)
    if not seen then return end
    local num, z = player:getPlayerNum(), top(unit)
    if due(unit, "smoke", look.smoke, seconds) then
        SG.puff(num, unit.x + ZombRandFloat(-0.12, 0.12), unit.y + ZombRandFloat(-0.12, 0.12), z, look.shade * ZombRandFloat(0.7, 1.3), look.size)
    end
    if due(unit, "sparks", look.sparks, seconds) then
        SG.sparks(num, unit.x, unit.y, z, look.count)
        square:playSound("RadioZap")
        if stage == 1 then getCell():addLamppost(IsoLightSource.new(square:getX(), square:getY(), square:getZ(), 0.6, 0.8, 1, 4, 2)) end
    end
    if due(unit, "rattle", look.rattle, seconds) then square:playSound(stage == 1 and "GeneratorFailedToStart" or "WindowRattle") end
end
