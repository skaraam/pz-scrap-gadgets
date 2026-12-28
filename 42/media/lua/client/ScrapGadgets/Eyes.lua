-- The Envoyager's camera is a second pair of eyes for you: you see the zombies that it sees, also behind you and around corners.
-- The game lets a mod show zombies, but not light up the ground there. So the ground stays as dark as your own sight makes it.
require "ScrapGadgets/Weapons"
local SG = ScrapGadgets

local HALF_CONE, FAR, ALL_AROUND = 65, 17, 5 -- degrees left and right of the camera, and tiles
local LOOK_MS, KEEP_MS = 200, 1200 -- how often it looks, and how long a zombie stays visible after that

-- A zombie in a room that the game doesn't show would seem to walk on the roof.
local function canShow(num, zombie)
    local square = zombie:getCurrentSquare()
    return square ~= nil and (square:getRoom() == nil or square:isCouldSee(num))
end

function SG.camera(player, unit)
    if not unit.def.head then return end
    local num, now, seen = player:getPlayerNum(), getTimestampMs(), unit.seen or {}
    unit.seen = seen
    if now >= (unit.eyesAt or 0) then
        unit.eyesAt = now + LOOK_MS
        local x, y = SG.bodyPlace(player)
        if SG.hasPower(unit) and SG.distance(x, y, unit.x, unit.y) <= SG.setting("SignalRange") then
            local count = 0
            SG.eachZombie(unit.x, unit.y, unit.z, FAR, function(zombie, far)
                local off = far > ALL_AROUND and math.abs(SG.off(unit.aim, SG.headingTo(zombie:getX() - unit.x, zombie:getY() - unit.y))) or 0
                if off <= HALF_CONE and canShow(num, zombie) and SG.clearShot(unit, zombie:getX(), zombie:getY(), zombie:getZ()) then
                    seen[zombie], count = now + KEEP_MS, count + 1
                end
            end)
            if count ~= unit.seeing then
                unit.seeing = count
                SG.log("TRACE", "camera", { "id", unit.id, "zombies", count })
            end
        end
    end
    -- The game hides what you can't see yourself just before this, in every frame.
    for zombie, till in pairs(seen) do
        if now > till or zombie:isDead() then seen[zombie] = nil else zombie:setAlphaAndTarget(num, 1) end
    end
end
