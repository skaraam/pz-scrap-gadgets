-- Leaves your body standing where it was while your mind is in a machine.
-- It is one of the game's mannequins with your skin, hair and the look of your clothes. It holds no items, so nothing is doubled.
require "ScrapGadgets/World"
local SG = ScrapGadgets

local SPRITES = { male = "location_shop_mall_01_68", female = "location_shop_mall_01_65" }

local function isBody(object) return instanceof(object, "IsoMannequin") and object:hasModData() and object:getModData().ScrapGadgetsBody == true end

local function removeFrom(square)
    local objects, count = square:getObjects(), 0
    for i = objects:size() - 1, 0, -1 do
        local object = objects:get(i)
        if isBody(object) then
            square:transmitRemoveItemFromSquare(object)
            count = count + 1
        end
    end
    return count
end

local function scriptFor(skin, female)
    local name = "ScrapGadgets" .. tostring(skin)
    if getScriptManager():getMannequinScript(name) then return name end
    SG.log("WARN", "body_skin_unknown", { "skin", skin })
    return female and "ScrapGadgetsFemaleBody01" or "ScrapGadgetsMaleBody01"
end

local function stand(player, square)
    local mine, female = player:getHumanVisual(), player:isFemale()
    local body = IsoMannequin.new(getCell(), square, getSprite(female and SPRITES.female or SPRITES.male))
    body:setSquare(square)
    body:setMannequinScriptName(scriptFor(mine:getSkinTexture(), female)) -- resets everything, so it goes first
    body:setDir(player:getDir())
    body:getHumanVisual():copyFrom(mine) -- skin, hair, beard, dirt, blood and bandages
    local clothes = ItemVisuals.new()
    player:getItemVisuals(clothes) -- fills the list. Without a list the game answers with an empty one, and the body is naked.
    body:getWornItems():setFromItemVisuals(clothes)
    body:getModData().ScrapGadgetsBody = true
    square:AddSpecialObject(body)
end

-- Only a picture: when it can't be made, control still works.
function SG.leaveBody(player, home)
    local square = SG.tile(home.x, home.y, home.z)
    if not square then return end
    removeFrom(square)
    local ok, err = pcall(stand, player, square)
    if ok then
        SG.log("DEBUG", "body_left", { "x", square:getX(), "y", square:getY(), "skin", player:getHumanVisual():getSkinTexture(), "clothes", player:getWornItems():size() })
    else
        removeFrom(square)
        SG.log("ERROR", "body_failed", { "error", '"' .. tostring(err) .. '"' })
    end
end

-- Takes the body away. When its part of the map isn't loaded, that happens as soon as it is.
function SG.takeBody(player, home)
    local memory = SG.memory(player)
    memory.oldBodies = memory.oldBodies or {}
    table.insert(memory.oldBodies, { x = home.x, y = home.y, z = home.z })
    SG.clearBodies(player)
end

function SG.clearBodies(player)
    local old = SG.memory(player).oldBodies
    if not old then return end
    for i = #old, 1, -1 do
        local square = SG.tile(old[i].x, old[i].y, old[i].z)
        if square then
            SG.log("DEBUG", "body_taken", { "found", removeFrom(square) })
            table.remove(old, i)
        end
    end
    if #old == 0 then SG.memory(player).oldBodies = nil end
end
