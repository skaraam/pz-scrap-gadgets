-- What each machine is and can do. Everything else reads this table.
-- Speeds are tiles per second: a person walks about 2 and runs about 4.2, up to 5.2 with the best skill. Heights are parts of one floor, lengths are tiles.
-- size is how much room it needs, from its middle. wheel is the wheels' radius. storage lists the sizes of its boxes.
-- holds is the end of the name of its text, Holds_...
-- The Strider's solar roof has its height in the model, because it leans.
-- hands is where its shoulders are. recoil is what one shot does to a machine that flies: battery percent, milliseconds longer until the next shot, and how hard it is pushed back and tipped.
-- drain is battery percent per second while moving, idle while switched on. Gas is in litres.
require "ScrapGadgets/Log"
local SG = ScrapGadgets

local FOLLOW, STAY, AUTO, OFFENSE = "Follow", "Stay", "Auto", "Offense"
local HOOD, ROOF = { height = 0.21, back = -0.37 }, { height = 0.13, back = 0 }

SG.MACHINES = {
    Pawn = { speed = 3.2, tank = 1, gasOnly = true, bomb = true, modes = { FOLLOW, STAY }, size = 0.25, wheel = 0.07, storage = { 5 }, holds = "BombRack" },
    Peashooter = { speed = 0, tank = 3, idle = 0.015, modes = { STAY, AUTO, OFFENSE }, turret = { height = 0.171, back = 0 }, size = 0.45, storage = { 15 }, holds = "AmmoBox" },
    Cassie = { speed = 1.6, tank = 4, drain = 0.10, idle = 0.01, haul = true, modes = { FOLLOW, STAY, AUTO }, solar = HOOD, size = 0.6, wheel = 0.158, storage = { 50, 50 }, holds = "Cargo",
        hands = { side = 0.249, back = -0.595, height = 0.1025 } },
    Envoyager = { speed = 4.5, tank = 2, drain = 0.10, idle = 0.01, scout = true, modes = { FOLLOW, STAY, AUTO }, solar = { height = 0.145, back = 0.14 },
        head = { height = 0.266, back = -0.186 }, size = 0.45, wheel = 0.149, storage = { 10 }, holds = "Box" },
    Valo = { speed = 3.2, tank = 2, drain = 0.16, idle = 0.05, haul = true, flies = true, modes = { FOLLOW, STAY, AUTO }, solar = ROOF, size = 0.5, storage = { 20 }, holds = "Cargo",
        hands = { side = 0.180, back = -0.102, height = 0.04 } },
    Strider = { speed = 4.2, tank = 3, drain = 0.12, idle = 0.01, ride = true, modes = { FOLLOW, STAY }, solar = { height = 0, back = 0.54 }, size = 0.5, wheel = 0.121, storage = { 10 }, holds = "Basket" },
    Bastard = { speed = 1.5, tank = 4, drain = 0.12, idle = 0.015, modes = { FOLLOW, STAY, AUTO, OFFENSE }, turret = { height = 0.243, back = 0.17 }, solar = HOOD, size = 0.6, wheel = 0.158, storage = { 50 }, holds = "AmmoAndCargo" },
    Abby = { speed = 2.8, tank = 2, drain = 0.20, idle = 0.06, flies = true, modes = { FOLLOW, STAY, AUTO, OFFENSE }, turret = { height = -0.05, back = 0 }, solar = ROOF, size = 0.5, legs = 0.046, storage = { 10 }, holds = "AmmoBox",
        recoil = { battery = 0.25, wait = 500, push = 2.1, tip = 85 } },
}

function SG.isMachine(item) return item ~= nil and SG.MACHINES[item:getType()] ~= nil and item:getModule() == "ScrapGadgets" end

function SG.hasMode(def, mode)
    for _, name in ipairs(def.modes) do if name == mode then return true end end
    return false
end

-- A machine's battery, gas, condition and so on. Saved in the item, so it stays with the machine.
function SG.dataOf(item)
    local all = item:getModData()
    if not all.ScrapGadgets then
        local def = SG.MACHINES[item:getType()]
        all.ScrapGadgets = { battery = def.gasOnly and 0 or 50, gas = 0, condition = 100, mode = "Stay" }
    end
    return all.ScrapGadgets
end

-- Where the player's body is: left behind while controlling a machine. Other mods may use this too.
function SG.bodyPlace(player)
    local home = SG.memory(player).home
    if home then return home.x, home.y, home.z, true end
    return player:getX(), player:getY(), player:getZ(), false
end

-- Machines used in a recipe keep their charge and wear, and their cargo falls out instead of vanishing.
local CARRIED = { "battery", "gas", "condition", "solar", "railgun" }
function SG.onRebuilt(recipeData, player)
    local used, made = recipeData:getAllConsumedItems(), recipeData:getAllCreatedItems()
    local square, sum = player:getCurrentSquare(), {}
    for i = 0, used:size() - 1 do
        local item = used:get(i)
        if SG.isMachine(item) then
            SG.spill(item, square)
            local data = SG.dataOf(item)
            sum.condition = math.min(sum.condition or 100, data.condition)
            sum.battery = math.max(sum.battery or 0, data.battery)
            sum.gas = (sum.gas or 0) + data.gas
            for _, key in ipairs({ "solar", "railgun" }) do sum[key] = sum[key] or data[key] end
        end
    end
    for i = 0, made:size() - 1 do
        local item = made:get(i)
        if SG.isMachine(item) then
            local def, data = SG.MACHINES[item:getType()], SG.dataOf(item)
            for _, key in ipairs(CARRIED) do if sum[key] ~= nil then data[key] = sum[key] end end
            data.gas = math.min(data.gas, def.tank)
            if not def.solar then data.solar = nil end
            if not def.turret then data.railgun = nil end
            sum.gas = math.max(0, (sum.gas or 0) - data.gas)
            SG.log("INFO", "machine_rebuilt", { "kind", item:getType(), "battery", math.floor(data.battery), "condition", math.floor(data.condition) })
        end
    end
end

-- The things in a container item, as a list. The hidden boxes inside a machine are looked into, not listed.
function SG.contents(item, found)
    found = found or {}
    if not instanceof(item, "InventoryContainer") then return found end
    local items = item:getInventory():getItems()
    for i = 0, items:size() - 1 do
        local thing = items:get(i)
        if thing:hasModData() and thing:getModData().ScrapGadgetsBox then SG.contents(thing, found) else table.insert(found, thing) end
    end
    return found
end

-- Empties a machine onto the ground.
function SG.spill(item, square)
    if not square then return 0 end
    local all = SG.contents(item)
    for _, thing in ipairs(all) do
        thing:getContainer():Remove(thing)
        square:AddWorldInventoryItem(thing, ZombRandFloat(0.2, 0.8), ZombRandFloat(0.2, 0.8), 0)
    end
    return #all
end

-- Furniture that is picked up in the world is always the script item Base.Moveable. Its type is the name of its picture, also after loading a save.
-- The game asks this for every item that a recipe could use, so the screwdriver and the items named in the recipe are fine.
local function isPicture(item, sheet, first, last)
    if item:getScriptItem():getFullName() ~= "Base.Moveable" then return true end
    local picture = item:getType()
    local number = string.sub(picture, 1, #sheet) == sheet and tonumber(string.sub(picture, #sheet + 1)) or -1
    return number >= first and number <= last
end
function SG.isOldComputer(item) return isPicture(item, "appliances_com_01_", 72, 75) end
function SG.isOldArcade(item) return isPicture(item, "recreational_01_", 16, 23) end

return SG
