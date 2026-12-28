-- Things drawn over the world: smoke and sparks of damaged machines, and the aim of a turret that you control.
require "ISUI/ISUIElement"
require "ScrapGadgets/World"
local SG = ScrapGadgets

local MOST = 160 -- puffs and sparks at a time
local GRAVITY = 2.2 -- floors per second, for sparks
local PUFF, SPARK = "media/ui/ScrapGadgets/puff.png", "media/ui/ScrapGadgets/spark.png"

local bits = {}

-- A grey cloud that rises, grows and fades. shade is from 0, black, to 1, white.
function SG.puff(num, x, y, z, shade, size)
    if #bits >= MOST then return end
    table.insert(bits, { num = num, picture = PUFF, x = x, y = y, z = z, dx = ZombRandFloat(-0.12, 0.12), dy = ZombRandFloat(-0.12, 0.12), dz = ZombRandFloat(0.25, 0.4),
        age = 0, life = ZombRandFloat(1.1, 1.9), size = size, grow = size * 1.3, alpha = 0.55, r = shade, g = shade, b = shade })
end

function SG.sparks(num, x, y, z, count)
    for _ = 1, count do
        if #bits >= MOST then return end
        table.insert(bits, { num = num, picture = SPARK, x = x, y = y, z = z, dx = ZombRandFloat(-1.1, 1.1), dy = ZombRandFloat(-1.1, 1.1), dz = ZombRandFloat(0.3, 1.1), falls = true,
            age = 0, life = ZombRandFloat(0.2, 0.5), size = ZombRandFloat(0.1, 0.2), grow = 0, alpha = 1, r = 1, g = ZombRandFloat(0.7, 1), b = ZombRandFloat(0.35, 0.9) })
    end
end

function SG.moveBits(seconds)
    for i = #bits, 1, -1 do
        local bit = bits[i]
        bit.age = bit.age + seconds
        if bit.age >= bit.life then
            table.remove(bits, i)
        else
            bit.x, bit.y, bit.z, bit.size = bit.x + bit.dx * seconds, bit.y + bit.dy * seconds, bit.z + bit.dz * seconds, bit.size + bit.grow * seconds
            if bit.falls then bit.dz = bit.dz - GRAVITY * seconds end
        end
    end
end
function SG.countBits() return #bits end

local Overlay = ISUIElement:derive("ScrapGadgetsOverlay")

local function drawBits(overlay)
    for _, bit in ipairs(bits) do
        local x, y = isoToScreenX(bit.num, bit.x, bit.y, bit.z), isoToScreenY(bit.num, bit.x, bit.y, bit.z)
        local tile = (isoToScreenX(bit.num, bit.x + 1, bit.y, bit.z) - x) * 2 -- how wide a tile is on the screen right now
        local size = bit.size * tile
        overlay:drawTextureScaled(getTexture(bit.picture), x - size / 2, y - size / 2, size, size, bit.alpha * (1 - bit.age / bit.life), bit.r, bit.g, bit.b)
    end
end

function Overlay:render()
    if SG.overlayBroken then return end
    local ok, err = pcall(function()
        drawBits(self)
        SG.drawAim(self)
    end)
    if ok then return end
    SG.overlayBroken = true -- once is enough, this runs in every frame
    SG.log("ERROR", "overlay_failed", { "error", '"' .. tostring(err) .. '"' })
end

local shown
-- It has no size, so it never catches the mouse, and it lies behind all windows.
function SG.showOverlay()
    if shown then shown:removeFromUIManager() end
    bits = {}
    shown = Overlay:new(0, 0, 0, 0)
    shown:initialise()
    shown:addToUIManager()
    shown:backMost()
end

Events.OnGameStart.Add(SG.showOverlay)
