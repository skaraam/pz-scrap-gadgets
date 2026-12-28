-- Who knows the blueprints. With Project Reverse, a Time Traveler knows them all from the start.
-- Everyone else learns them from the magazines. This mod works without Project Reverse.
require "ScrapGadgets/BlueprintList"
local SG = ScrapGadgets

function SG.eachBlueprint(fn)
    for _, magazine in ipairs(SG.BLUEPRINTS) do
        for _, recipe in ipairs(magazine) do fn(recipe) end
    end
end

-- After all mods are loaded, so the order of the mods doesn't matter.
local function offer()
    if not (ProjectReverse and ProjectReverse.addBlueprint) then return SG.log("INFO", "blueprints", { "source", "magazines" }) end
    SG.eachBlueprint(ProjectReverse.addBlueprint)
    SG.log("INFO", "blueprints", { "source", "ProjectReverse" })
end
Events.OnGameStart.Add(offer)

return SG
