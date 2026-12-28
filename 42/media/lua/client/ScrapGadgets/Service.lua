-- What you do to a machine with your hands: fuel, ammo, payload, upgrades, repair and packing up.
-- name goes to the log, key is the end of the name of its text, Job_...
-- Each entry of SG.SERVICE says when it is offered, what is missing, how long it takes and what it does.
require "TimedActions/ISBaseTimedAction"
require "ScrapGadgets/Panel"
require "ScrapGadgets/Weapons"
local SG = ScrapGadgets

local SOLAR_SKILL, RAILGUN_SKILL, REPAIR = 5, 7, 25

local function find(player, id) return player:getInventory():getFirstTypeRecurse(id) end

local function spend(item)
    local container = item:getContainer()
    if container then container:Remove(item) end
end

local function give(player, id, count)
    for _ = 1, count or 1 do player:getInventory():AddItem(id) end
end

function SG.hasDeck(player) return find(player, "ScrapGadgets.ControlDeck") ~= nil end

local function gasItem(player)
    return player:getInventory():getFirstEvalRecurse(function(item)
        local tank = item:getFluidContainer()
        return tank ~= nil and tank:contains(Fluid.Petrol) and not tank:isMixture() and tank:getAmount() > 0.01
    end)
end

-- These two only save you the dragging. The same things can be moved by hand in the loot window.
local function takeOut(player, unit, ids)
    for id in pairs(ids) do
        local item = SG.takeStored(unit, id)
        while item do
            player:getInventory():AddItem(item)
            item = SG.takeStored(unit, id)
        end
    end
    SG.recount(unit)
end

local function putIn(player, unit, ids)
    for _, id in ipairs(ids) do
        local item = find(player, id)
        while item do
            local from = item:getContainer()
            from:Remove(item)
            if not SG.store(player, unit, item) then
                from:AddItem(item)
                SG.recount(unit)
                return SG.text("Full")
            end
            item = find(player, id)
        end
    end
    SG.recount(unit)
end

local ROUNDS, BOMBS = {}, {} -- everything that is ammo, and everything that is a bomb
for id, ammo in pairs(SG.AMMO) do
    ROUNDS[id] = true
    if ammo.box then ROUNDS[ammo.box] = true end
end
for _, id in ipairs(SG.PAYLOADS) do BOMBS[id] = true end

local function carries(unit, ids)
    for id in pairs(ids) do
        if SG.countStored(unit, id) > 0 then return true end
    end
    return false
end

local function skillOf(player) return player:getPerkLevel(Perks.Electricity) end

SG.SERVICE = {
    { name = "Fill with gas", key = "FillGas", time = 120, sound = "GeneratorAddFuel",
        offered = function(_, unit) return unit.data.gas < unit.def.tank - 0.05 end,
        missing = function(player) return not gasItem(player) and SG.text("NoGas") or nil end,
        apply = function(player, unit)
            while unit.data.gas < unit.def.tank - 0.01 do
                local item = gasItem(player)
                if not item then break end
                local tank = item:getFluidContainer()
                local move = math.min(tank:getAmount(), unit.def.tank - unit.data.gas)
                tank:adjustAmount(tank:getAmount() - move)
                item:syncItemFields()
                unit.data.gas = unit.data.gas + move
                if move < 0.005 then break end
            end
        end },
    { name = "Take the ammo out", key = "TakeAmmo", time = 60,
        offered = function(_, unit) return unit.def.turret ~= nil and carries(unit, ROUNDS) end,
        apply = function(player, unit) takeOut(player, unit, ROUNDS) end },
    { name = "Take the bomb out", key = "TakeBomb", time = 80,
        offered = function(_, unit) return unit.def.bomb and carries(unit, BOMBS) end,
        apply = function(player, unit) takeOut(player, unit, BOMBS) end },
    { name = "Install a solar roof", key = "AddSolar", time = 400,
        offered = function(_, unit) return unit.def.solar and not unit.data.solar end,
        missing = function(player)
            if skillOf(player) < SOLAR_SKILL then return SG.text("NeedsElectrical", SOLAR_SKILL) end
            return not find(player, "ScrapGadgets.SolarPanel") and SG.text("NeedsSolar") or nil
        end,
        apply = function(player, unit)
            spend(find(player, "ScrapGadgets.SolarPanel"))
            unit.data.solar = true
        end },
    { name = "Take the solar roof off", key = "RemoveSolar", time = 200,
        offered = function(_, unit) return unit.data.solar == true end,
        apply = function(player, unit)
            unit.data.solar = nil
            give(player, "ScrapGadgets.SolarPanel")
        end },
    { name = "Install the railgun", key = "AddRailgun", time = 500,
        offered = function(_, unit) return unit.def.turret and not unit.data.railgun end,
        missing = function(player)
            if skillOf(player) < RAILGUN_SKILL then return SG.text("NeedsElectrical", RAILGUN_SKILL) end
            return not find(player, "ScrapGadgets.RailgunKit") and SG.text("NeedsRailgun") or nil
        end,
        apply = function(player, unit)
            spend(find(player, "ScrapGadgets.RailgunKit"))
            unit.data.railgun = true
            SG.recount(unit)
        end },
    { name = "Take the railgun off", key = "RemoveRailgun", time = 250,
        offered = function(_, unit) return unit.data.railgun == true end,
        apply = function(player, unit)
            unit.data.railgun = nil
            SG.recount(unit)
            give(player, "ScrapGadgets.RailgunKit")
        end },
    { name = "Repair", key = "Repair", time = 250, sound = "BlowTorch",
        offered = function(_, unit) return unit.data.condition < 99.5 end,
        missing = function(player) return not (find(player, "Base.ScrapMetal") and find(player, "Base.ElectronicsScrap")) and SG.text("NeedsScrap") or nil end,
        apply = function(player, unit)
            spend(find(player, "Base.ScrapMetal"))
            spend(find(player, "Base.ElectronicsScrap"))
            unit.data.condition = math.min(100, unit.data.condition + REPAIR)
        end },
    { name = "Pack up", key = "PackUp", time = 100,
        offered = function() return true end,
        missing = function(_, unit) return SG.notEmpty(unit) and SG.text("EmptyFirst") or nil end,
        apply = function(player, unit) return SG.packUp(player, unit) end },
}

function SG.jobName(job) return job.key and SG.text("Job_" .. job.key) or job.name end

-- One entry for each kind of ammo and payload you carry.
function SG.loadOptions(player, unit)
    local options, inventory = {}, player:getInventory()
    if unit.def.turret then
        for id, ammo in pairs(SG.AMMO) do
            local function count() return inventory:getCountTypeRecurse(id) + (ammo.box and inventory:getCountTypeRecurse(ammo.box) * ammo.holds or 0) end
            if count() > 0 and (not unit.data.railgun or id == "ScrapGadgets.ScrapBullets") then
                table.insert(options, { name = SG.text("Load", SG.ammoName(id), count()), time = 100,
                    missing = function() return count() == 0 and SG.text("NothingToLoad") or nil end,
                    apply = function() return putIn(player, unit, { id, ammo.box }) end })
            end
        end
    elseif unit.def.bomb and not SG.payloadOf(unit) then
        for _, id in ipairs(SG.PAYLOADS) do
            if inventory:getCountTypeRecurse(id) > 0 then
                table.insert(options, { name = SG.text("StrapOn", getItemNameFromFullType(id)), time = 150,
                    missing = function() return not find(player, id) and SG.text("NothingToStrap") or nil end,
                    apply = function()
                        local item = find(player, id)
                        item:getContainer():Remove(item)
                        SG.store(player, unit, item)
                    end })
            end
        end
    end
    table.sort(options, function(a, b) return a.name < b.name end)
    return options
end

ISScrapGadgetsService = ISBaseTimedAction:derive("ISScrapGadgetsService")
local Action = ISScrapGadgetsService

function Action:isValid()
    return SG.units[self.unit.id] == self.unit and SG.distance(self.unit.x, self.unit.y, self.character:getX(), self.character:getY()) < 2.5
        and not (self.job.missing and self.job.missing(self.character, self.unit))
end

function Action:waitToStart()
    self.character:faceLocationF(self.unit.x, self.unit.y)
    return self.character:shouldBeTurning()
end

function Action:start()
    self:setActionAnim("Loot")
    self.character:SetVariable("LootPosition", "Low")
    if self.job.sound then self.sound = self.character:playSound(self.job.sound) end
end

function Action:stopSound() if self.sound then self.character:stopOrTriggerSound(self.sound) end end

function Action:stop()
    self:stopSound()
    ISBaseTimedAction.stop(self)
end

function Action:perform()
    self:stopSound()
    local ok, problem = pcall(self.job.apply, self.character, self.unit)
    SG.log(ok and "INFO" or "ERROR", "service", { "id", self.unit.id, "kind", self.unit.kind, "job", '"' .. self.job.name .. '"', "problem", '"' .. tostring(problem or "none") .. '"' })
    if ok and problem then self.character:Say(problem) end
    self.character:getInventory():setDrawDirty(true)
    ISBaseTimedAction.perform(self)
end

function Action:new(character, unit, job)
    local o = ISBaseTimedAction.new(self, character)
    o.unit, o.job, o.maxTime = unit, job, character:isTimedActionInstant() and 1 or job.time
    return o
end

-- Walks to the machine and does the job.
function SG.service(player, unit, job)
    local square = SG.tile(unit.x, unit.y, unit.z)
    if not square or not luautils.walkAdj(player, square) then return end
    unit.data.mode, unit.data.goal = "Stay", nil -- it waits for you
    ISTimedActionQueue.add(Action:new(player, unit, job))
end
