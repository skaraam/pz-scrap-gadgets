-- Battery, gas engine, solar roof and power from outside, and the sound a machine makes.
require "ScrapGadgets/World"
local SG = ScrapGadgets

local ENGINE_ON, ENGINE_OFF = 15, 60 -- battery percent where a hybrid's engine starts and stops
local ENGINE_CHARGE, ENGINE_GAS = 0.25, 0.002 -- percent and litres per second
local PLUG_PER_HOUR, SOLAR_PER_HOUR = 60, 8 -- percent per hour in the game
local AWAY_HOURS, AWAY_SUN = 72, 0.35 -- charging while nobody was there: longest time, average light
local NOISE_MS, QUIET_RADIUS, ENGINE_RADIUS = 1000, 5, 22 -- how far zombies hear it, in tiles

-- True while the test menu is switched on. Never in multiplayer.
function SG.testing() return SG.debugMenu == true and not isClient() end

-- While testing, a machine can have something without end: "condition", "battery", "gas", "ammo" or "scrap". See DebugMenu.lua. In a normal game this is never true.
function SG.infinite(unit, what) return unit.data.infinite ~= nil and unit.data.infinite[what] == true and SG.testing() end

local function use(unit, what, amount) if not SG.infinite(unit, what) then unit.data[what] = math.max(0, unit.data[what] - amount) end end
function SG.useBattery(unit, percent) use(unit, "battery", percent * SG.setting("BatteryUse") / 100) end
function SG.useGas(unit, litres) use(unit, "gas", litres * SG.setting("GasUse") / 100) end

local function sunlight(square)
    if not square:isOutside() then return 0 end
    local climate = getClimateManager()
    local clouds = math.min(1, climate:getCloudIntensity() + climate:getRainIntensity() + climate:getFogIntensity() * 0.5)
    return math.max(0, climate:getDayLightStrength() * (1 - 0.75 * clouds))
end

-- A standing solar panel on this tile or next to it.
local function panelNear(square)
    for dx = -1, 1 do
        for dy = -1, 1 do
            local near = SG.tile(square:getX() + dx, square:getY() + dy, square:getZ())
            local objects = near and near:getWorldObjects()
            for i = 0, (objects and objects:size() or 0) - 1 do
                local item = objects:get(i):getItem()
                if item and item:getFullType() == "ScrapGadgets.SolarPanel" then return near end
            end
        end
    end
    return nil
end

-- Electricity from the grid, a running generator or a standing panel, or nil.
function SG.outsidePower(unit)
    local square = SG.tile(unit.x, unit.y, unit.z)
    if not square then return nil end
    -- hasGridPower() is true everywhere while the power is on, also in a field, so it counts only indoors.
    if square:haveElectricity() or (square:hasGridPower() and square:getRoom()) then return "socket" end
    local panel = panelNear(square)
    if panel and sunlight(panel) > 0.15 then return "panel" end
    return nil
end

function SG.hasPower(unit)
    if unit.def.gasOnly then return unit.data.gas > 0 end
    return unit.data.battery > 0 or unit.plugged ~= nil
end

local function charge(unit, square, now)
    local data = unit.data
    local hours = math.max(0, math.min(now - (data.at or now), AWAY_HOURS))
    data.at = now
    if unit.def.gasOnly or hours == 0 then return end
    local gain = 0
    if unit.plugged == "socket" then gain = PLUG_PER_HOUR * hours elseif unit.plugged == "panel" then gain = SOLAR_PER_HOUR * hours end
    if data.solar then gain = gain + SOLAR_PER_HOUR * hours * (hours > 1 and square:isOutside() and AWAY_SUN or sunlight(square)) end
    data.battery = math.min(100, data.battery + gain)
end

local function hush(unit)
    if unit.emitter then
        unit.emitter:stopAll()
        getWorld():returnOwnershipOfEmitter(unit.emitter)
    end
    unit.emitter, unit.sound = nil, nil
end

-- Stops everything a machine does outside itself. Called whenever a machine leaves the world.
function SG.quiet(unit)
    hush(unit)
    unit.engine = false
end

local function hum(unit, name)
    if unit.sound ~= name then
        hush(unit)
        if name then
            unit.emitter = getWorld():getFreeEmitter(unit.x, unit.y, unit.z)
            getWorld():takeOwnershipOfEmitter(unit.emitter) -- so the game doesn't lend it to something else
            unit.emitter:playSoundLoopedImpl(name)
            unit.sound = name
        end
    end
    if unit.emitter then
        unit.emitter:setPos(unit.x, unit.y, unit.z)
        unit.emitter:tick()
    end
end

-- seconds = time in the game world since the last update, busy = it moved or did something.
function SG.power(unit, seconds, busy, now)
    local def, data = unit.def, unit.data
    local square = SG.tile(unit.x, unit.y, unit.z)
    if not square then return end
    if getTimestampMs() >= (unit.plugCheckAt or 0) then
        unit.plugCheckAt = getTimestampMs() + 1000
        unit.plugged = not busy and SG.speedNow(unit) < 0.1 and not def.gasOnly and SG.outsidePower(unit) or nil
    end
    charge(unit, square, now)

    local awake = (busy or data.mode ~= "Stay" or unit.controlled) and not unit.kicks -- while you kick, the motor is off
    if def.gasOnly then
        unit.engine = busy and data.gas > 0
    else
        if awake and not unit.plugged then SG.useBattery(unit, (busy and def.drain or def.idle or 0) * seconds) end
        if not unit.engine and awake and not unit.plugged and data.battery < ENGINE_ON and data.gas > 0 then
            unit.engine = true
            square:playSound("GeneratorStarting")
            SG.log("DEBUG", "engine", { "id", unit.id, "on", true })
        elseif unit.engine and (data.battery >= ENGINE_OFF or data.gas <= 0 or not awake) then
            unit.engine = false
            SG.log("DEBUG", "engine", { "id", unit.id, "on", false })
        end
        if unit.engine then data.battery = math.min(100, data.battery + ENGINE_CHARGE * seconds) end
    end
    if unit.engine then SG.useGas(unit, ENGINE_GAS * seconds) end

    hum(unit, unit.lure and "AlarmClockRingingLoop" or unit.engine and "GeneratorLoop" or (busy or unit.lift > 0.1) and "FridgeHumA" or nil)
    if (busy or unit.engine or unit.lure) and getTimestampMs() >= (unit.noiseAt or 0) then
        unit.noiseAt = getTimestampMs() + NOISE_MS
        local radius = unit.lure and 40 or unit.engine and ENGINE_RADIUS or QUIET_RADIUS
        addSound(unit.item:getWorldItem(), math.floor(unit.x), math.floor(unit.y), math.floor(unit.z), radius, radius)
    end
end
