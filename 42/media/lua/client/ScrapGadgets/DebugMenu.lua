-- Right-click menus for testing: the test menu, and endless battery, ammo and so on for each machine. You switch both on together in the options. Single-player only.
require "ScrapGadgets/Menu"
local SG = ScrapGadgets

local ORDER = { "Peashooter", "Pawn", "Cassie", "Bastard", "Envoyager", "Valo", "Abby", "Strider" }

local function status(player)
    local text = "Controlling: " .. (SG.session(player) and "yes" or "no") .. ", tiles seen around me: " .. SG.countSeen(player) .. " of 289"
    SG.eachUnit(player, function(unit) text = text .. ". " .. unit.kind .. ": " .. table.concat(SG.statusLines(unit), ", ") end)
    SG.log("INFO", "status", { "text", '"' .. text .. '"' })
    player:Say(text)
end

local function ready(kind)
    return function(player, square)
        local item = instanceItem("ScrapGadgets." .. kind)
        local data, def = SG.dataOf(item), SG.MACHINES[kind]
        data.gas, data.battery = def.tank, def.gasOnly and 0 or 100
        local unit = SG.deploy(player, item, square)
        if def.turret then
            for _ = 1, 100 do SG.store(player, unit, instanceItem("ScrapGadgets.ScrapBullets")) end
        end
        if def.bomb then SG.store(player, unit, instanceItem("Base.PipeBomb")) end
    end
end

local function give(ids)
    return function(player)
        for id, count in pairs(ids) do
            for _ = 1, count do player:getInventory():AddItem(id) end
        end
    end
end

local function learnAll(player)
    SG.eachBlueprint(function(recipe) player:learnRecipe(recipe) end)
    return "Now I know how to build them all."
end

local function change(fn)
    return function(player)
        local count = 0
        SG.eachUnit(player, function(unit)
            fn(unit)
            count = count + 1
        end)
        return count == 0 and "No machines here" or nil
    end
end

-- Things to fetch, a little away from you.
local function scatter(player, square)
    for i, id in ipairs({ "Base.Plank", "Base.Plank", "Base.ScrapMetal", "Base.TinnedBeans", "Base.Bandage", "Base.Hammer" }) do
        local x, y = square:getX() + (i * 2) % 5 - 2, square:getY() + i % 4 - 1
        local place = SG.tile(x, y, square:getZ())
        if place and place:TreatAsSolidFloor() then place:AddWorldInventoryItem(instanceItem(id), 0.5, 0.5, 0) end
    end
end

local function run(player, name, action, square)
    SG.log("INFO", "test_menu", { "action", '"' .. name .. '"' })
    local ok, problem = pcall(action, player, square)
    if not ok then
        SG.log("ERROR", "test_menu_failed", { "action", '"' .. name .. '"', "error", '"' .. tostring(problem) .. '"' })
        problem = "That failed, see the log"
    end
    if type(problem) == "string" then player:Say(problem) end
end

-- Things without end, for each machine by itself. Only offered while the test menu is switched on, and only then do they work.
local INFINITE = {
    { what = "condition", name = "durability", fill = function(unit) unit.data.condition = 100 end },
    { what = "battery", name = "battery", has = function(def) return not def.gasOnly end, fill = function(unit) unit.data.battery = 100 end },
    { what = "gas", name = "fuel", fill = function(unit) unit.data.gas = unit.def.tank end },
    { what = "ammo", name = "normal ammo", has = function(def) return def.turret ~= nil end, fill = function(unit) unit.data.lastAmmo = nil end },
    { what = "scrap", name = "scrap ammo", has = function(def) return def.turret ~= nil end, fill = function(unit) unit.data.lastAmmo = "ScrapGadgets.ScrapBullets" end },
}

local function setInfinite(player, unit, kinds, on)
    unit.data.infinite = unit.data.infinite or {}
    for _, kind in ipairs(kinds) do
        unit.data.infinite[kind.what] = on or nil
        if on then kind.fill(unit) end
        SG.log("INFO", "infinite", { "id", unit.id, "kind", unit.kind, "what", kind.what, "on", on })
    end
    SG.recount(unit)
end

function SG.addInfinite(context, player, unit)
    local menu, kinds, all = ISContextMenu:getNew(context), {}, true
    context:addSubMenu(context:addOption("[TEST] " .. unit.kind .. ": infinite ..."), menu)
    for _, kind in ipairs(INFINITE) do
        if not kind.has or kind.has(unit.def) then
            local on = SG.infinite(unit, kind.what)
            table.insert(kinds, kind)
            all = all and on
            menu:setOptionChecked(menu:addOption((on and "Disable" or "Enable") .. " infinite " .. kind.name, player, setInfinite, unit, { kind }, not on), on)
        end
    end
    menu:addOption(all and "Disable all" or "Enable all", player, setInfinite, unit, kinds, not all)
end

local function onMenu(num, context, worldObjects, test)
    if test or not SG.testing() then return end
    local player = getSpecificPlayer(num)
    if not player or player:isDead() then return end
    local square = worldObjects[1] and worldObjects[1]:getSquare() or player:getCurrentSquare()
    local menu = ISContextMenu:getNew(context)
    context:addSubMenu(context:addOption("Scrap Gadgets: test"), menu)
    local function add(to, name, action) to:addOption(name, player, run, name, action, square) end
    if SG.session(player) then
        add(menu, "Return to my body", function(p) SG.stopControl(p, "menu") end)
        add(menu, "Show status", status)
        return
    end
    local place = ISContextMenu:getNew(menu)
    menu:addSubMenu(menu:addOption("Place here, full and loaded"), place)
    for _, kind in ipairs(ORDER) do add(place, kind, ready(kind)) end
    add(menu, "Give a Control Deck", give({ ["ScrapGadgets.ControlDeck"] = 1 }))
    add(menu, "Give ammo, bombs, upgrades and repair parts", give({ ["ScrapGadgets.ScrapBullets"] = 50, ["Base.Bullets9mm"] = 30, ["Base.PipeBomb"] = 1, ["Base.Molotov"] = 1,
        ["ScrapGadgets.SolarPanel"] = 1, ["ScrapGadgets.RailgunKit"] = 1, ["Base.ScrapMetal"] = 3, ["Base.ElectronicsScrap"] = 3 }))
    add(menu, "Give the magazines", give({ ["ScrapGadgets.ScrapMag1"] = 1, ["ScrapGadgets.ScrapMag2"] = 1, ["ScrapGadgets.ScrapMag3"] = 1, ["ScrapGadgets.ScrapMag4"] = 1 }))
    add(menu, "Learn all blueprints", learnAll)
    add(menu, "Scatter things to fetch here", scatter)
    add(menu, "Machines: fill up and fix", change(function(unit) unit.data.battery, unit.data.gas, unit.data.condition = unit.def.gasOnly and 0 or 100, unit.def.tank, 100 end))
    add(menu, "Machines: battery almost empty", change(function(unit) if not unit.def.gasOnly then unit.data.battery = 16 end end))
    add(menu, "Machines: a bit damaged (45%)", change(function(unit) unit.data.condition = 45 end))
    add(menu, "Machines: badly damaged (25%)", change(function(unit) unit.data.condition = 25 end))
    add(menu, "Machines: almost wrecked (8%)", change(function(unit) unit.data.condition = 8 end))
    add(menu, "Machines: install the upgrades", change(function(unit)
        if unit.def.solar then unit.data.solar = true end
        if unit.def.turret then unit.data.railgun = true end
    end))
    add(menu, "Show status", status)
end

Events.OnFillWorldObjectContextMenu.Add(onMenu)
