-- What machines carry. Every machine is a storage that you open like a bag on the ground: cargo, ammo and bombs are normal items in it.
-- The game allows only 50 on one tile of ground, also inside bags lying there. So the things are in hidden boxes inside the machine, which don't count.
-- The loot window shows these boxes in place of the machine.
require "ISUI/ISInventoryPage"
require "ScrapGadgets/World"
local SG = ScrapGadgets

local SIDES = { "LeftSide", "RightSide" }

function SG.boxName(unit, index)
    local holds = SG.text("Holds_" .. unit.def.holds)
    if #unit.def.storage == 1 then return SG.text("Box", unit.kind, holds) end
    return SG.text("BoxOfTwo", unit.kind, holds, SG.text(SIDES[index]))
end

-- Finds the machine's boxes and makes missing ones. Loose things in the machine move into them.
function SG.openBoxes(unit)
    local inside, loose = unit.item:getInventory(), {}
    unit.boxes = {}
    for i = 0, inside:getItems():size() - 1 do
        local item = inside:getItems():get(i)
        local index = item:hasModData() and item:getModData().ScrapGadgetsBox
        if index then unit.boxes[index] = item else table.insert(loose, item) end
    end
    for index, size in ipairs(unit.def.storage) do
        if not unit.boxes[index] then
            local box = instanceItem("ScrapGadgets.Storage" .. size)
            box:getModData().ScrapGadgetsBox = index
            inside:AddItem(box)
            unit.boxes[index] = box
        end
        unit.boxes[index]:setName(SG.boxName(unit, index))
    end
    for _, item in ipairs(loose) do
        inside:Remove(item)
        if not SG.store(unit.player, unit, item) then SG.tile(unit.x, unit.y, unit.z):AddWorldInventoryItem(item, 0.5, 0.5, 0) end
    end
end

-- Only for an empty machine that is packed up.
function SG.closeBoxes(unit)
    for _, box in ipairs(unit.boxes) do unit.item:getInventory():Remove(box) end
    unit.boxes = {}
end

-- The first of its boxes that has room for the item, or nil.
function SG.boxFor(player, unit, item)
    for _, box in ipairs(unit.boxes) do
        if box:getInventory():hasRoomFor(player, item) then return box:getInventory() end
    end
    return nil
end

-- Puts an item that is nowhere right now into the machine. Returns false when there is no room.
function SG.store(player, unit, item)
    local box = SG.boxFor(player, unit, item)
    if not box then return false end
    box:AddItem(item)
    box:setDrawDirty(true)
    return true
end

function SG.cargo(unit)
    local weight, most = 0, 0
    for _, box in ipairs(unit.boxes) do weight, most = weight + box:getInventory():getCapacityWeight(), most + box:getInventory():getCapacity() end
    return weight, most
end

function SG.countStored(unit, id)
    local count = 0
    for _, box in ipairs(unit.boxes) do count = count + box:getInventory():getCountTypeRecurse(id) end
    return count
end

-- Takes one item of a kind out of the machine, or returns nil.
function SG.takeStored(unit, id)
    for _, box in ipairs(unit.boxes) do
        local item = box:getInventory():getFirstTypeRecurse(id)
        if item then
            local container = item:getContainer()
            container:Remove(item)
            container:setDrawDirty(true)
            return item
        end
    end
    return nil
end

-- The loot window asks for a button for each container near you.
local addButton = ISInventoryPage.addContainerButton
local function nothing() end
function ISInventoryPage:addContainerButton(container, texture, name, tooltip)
    local item = container:getContainingItem()
    local unit = item and SG.units[SG.markOf(item) or ""]
    if not unit or unit.item ~= item or not unit.boxes[1] then return addButton(self, container, texture, name, tooltip) end
    local button
    for index, box in ipairs(unit.boxes) do
        button = addButton(self, box:getInventory(), texture, SG.boxName(unit, index), SG.boxName(unit, index))
        if button then button.onRightMouseDown = nothing end -- the game's menu would let you grab the hidden box itself
    end
    return button
end
