-- Puts the magazines where the game's own electronics magazines are found.
require "Items/ProceduralDistributions"
require "ScrapGadgets/Log"
local SG = ScrapGadgets

-- place = weight of volume 1. Later volumes are rarer.
local PLACES = { BookstoreMisc = 1, CrateMagazines = 1, MagazineRackMixed = 0.6, ElectronicStoreMagazines = 4, LibraryMagazines = 1, PostOfficeMagazines = 1, GarageTools = 0.4, ToolStoreBooks = 1, ClosetShelfGeneric = 0.1 }

-- When a saved game is loaded, the game reads that save's sandbox settings only after the loot lists are done, so MagazineChance would
-- go back to its default. So they are read here first, with the call that the game's own menu uses. New games have no such file yet.
-- A server reads its settings earlier, and its players don't need the loot lists.
local function readSaveSettings()
    if isClient() or (isServer and isServer()) then return end
    if checkSaveFileExists and checkSaveFileExists("map_sand.bin") then getSandboxOptions():loadCurrentGameBinFile() end
end

local function addLoot()
    if SG.lootAdded then return end
    readSaveSettings()
    local setting, added = SG.setting("MagazineChance"), 0
    local chance = setting / 100
    if chance <= 0 then SG.log("INFO", "loot_off", { "chance", setting }) return end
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
    SG.log("INFO", "loot_added", { "places", added, "chance", setting })
end
Events.OnPreDistributionMerge.Add(addLoot)
