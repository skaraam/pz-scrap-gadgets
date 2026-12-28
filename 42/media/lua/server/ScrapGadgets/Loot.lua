-- Puts the magazines where the game's own electronics magazines are found.
require "Items/ProceduralDistributions"
require "ScrapGadgets/Log"
local SG = ScrapGadgets

-- place = weight of volume 1. Later volumes are rarer.
local PLACES = { BookstoreMisc = 1, CrateMagazines = 1, MagazineRackMixed = 0.6, ElectronicStoreMagazines = 4, LibraryMagazines = 1, PostOfficeMagazines = 1, GarageTools = 0.4, ToolStoreBooks = 1, ClosetShelfGeneric = 0.1 }

local function addLoot()
    local chance, added = SG.setting("MagazineChance") / 100, 0
    if chance <= 0 or SG.lootAdded then return end
    SG.lootAdded = true
    for place, weight in pairs(PLACES) do
        local list = ProceduralDistributions.list[place]
        if list and list.items then
            for volume = 1, 4 do
                table.insert(list.items, "ScrapGadgets.ScrapMag" .. volume)
                table.insert(list.items, weight * chance * (volume <= 2 and 1 or 0.6))
            end
            added = added + 1
        else
            SG.log("WARN", "loot_place_missing", { "place", place })
        end
    end
    SG.log("INFO", "loot_added", { "places", added })
end
Events.OnPreDistributionMerge.Add(addLoot)
