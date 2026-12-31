-- Shooting for armed machines, and the Pawn's bomb.
require "ScrapGadgets/Storage"
require "ScrapGadgets/Motion"
local SG = ScrapGadgets

local SCRAP = "ScrapGadgets.ScrapBullets"
-- A normal zombie has a health of about 2. name = the same in every language, key = the end of the name of its text, Ammo_... box = the closed box of this ammo, holds = how many are in it.
SG.AMMO = {
    [SCRAP] = { key = "ScrapBullets", damage = 0.7, sound = "GeneratorBackfire", noise = 35, gas = 0.004 },
    ["Base.Bullets9mm"] = { name = "9mm", damage = 1.0, box = "Base.Bullets9mmBox", holds = 50 },
    ["Base.Bullets38"] = { name = ".38", damage = 1.0, box = "Base.Bullets38Box", holds = 50 },
    ["Base.Bullets45"] = { name = ".45", damage = 1.2, box = "Base.Bullets45Box", holds = 50 },
    ["Base.Bullets357"] = { name = ".357", damage = 1.5, box = "Base.Bullets357Box", holds = 50 },
    ["Base.Bullets44"] = { name = ".44", damage = 1.7, box = "Base.Bullets44Box", holds = 20 },
    ["Base.556Bullets"] = { name = "5.56", damage = 1.5, box = "Base.556Box", holds = 20 },
    ["Base.3030Bullets"] = { name = ".30-30", damage = 1.8, box = "Base.3030Box", holds = 20 },
    ["Base.308Bullets"] = { name = ".308", damage = 2.0, box = "Base.308Box", holds = 20 },
    ["Base.ShotgunShells"] = { key = "ShotgunShells", damage = 1.8, box = "Base.ShotgunShellsBox", holds = 25 },
}
local NORMAL_SOUND, NORMAL_NOISE = "M16Shoot", 50
local RAILGUN = { damage = 2.4, sound = "MSR700Shoot", noise = 15, battery = 1.5 }
function SG.ammoName(id) return SG.AMMO[id].name or SG.text("Ammo_" .. SG.AMMO[id].key) end

SG.PAYLOADS = { "Base.PipeBomb", "Base.Aerosolbomb", "Base.Molotov" }

local RANGE, RAIL_RANGE, FIRE_MS, SCAN_MS, COUNT_MS = 10, 16, 700, 250, 500
local PISTOL = 1.2 -- the damage of a shot with a normal kick
local HAND_FIRE_MS = 350 -- you shoot faster than a machine by itself. The railgun is as slow as always.
local ON_TARGET = 9 -- the barrel must point this close to the target, in degrees
local CLOSE = 3 -- a zombie this near is a danger, even when it hasn't noticed anyone
local AIM_WIDTH, BODY_WIDTH = 0.45, 0.8 -- tiles beside the line of fire
local STANDING, LYING = { tall = 0.72, wide = 0.22 }, { tall = 0.18, wide = 0.34 } -- a zombie's body: how tall in floors, and how far to each side in tiles

local weapon -- only used to tell the game who hit whom

function SG.rangeOf(unit) return unit.data.railgun and RAIL_RANGE or RANGE end

-- The ammo it fires next and how many it has, or nil and 0. It stays with one kind until that is empty. A railgun fires only scrap bullets.
-- Counting takes time, so it is done twice a second.
local FIRST = { [SCRAP] = true, ["Base.Bullets9mm"] = true } -- what an endless supply is made of when nothing is in the storage
function SG.infiniteAmmo(unit, id) return SG.infinite(unit, id == SCRAP and "scrap" or "ammo") end
function SG.ammoOf(unit)
    local now = getTimestampMs()
    if now < (unit.countAt or 0) then return unit.ammoKind, unit.ammoCount end
    unit.countAt = now + COUNT_MS
    local kind, count
    for id, ammo in pairs(SG.AMMO) do
        if id == SCRAP or not unit.data.railgun then
            local n = SG.countStored(unit, id) + (ammo.box and SG.countStored(unit, ammo.box) * ammo.holds or 0)
            if n == 0 and FIRST[id] and SG.infiniteAmmo(unit, id) then n = 1 end
            if n > 0 and (not kind or id == unit.data.lastAmmo or (kind ~= unit.data.lastAmmo and id < kind)) then kind, count = id, n end
        end
    end
    unit.ammoKind, unit.ammoCount = kind, count or 0
    return unit.ammoKind, unit.ammoCount
end

-- Call this after its storage changed.
function SG.recount(unit) unit.countAt = 0 end

-- Takes one round out of the storage. It opens a closed box by itself.
local function feed(player, unit, id)
    if SG.infiniteAmmo(unit, id) then
        unit.data.lastAmmo = id
        return true
    end
    local ammo = SG.AMMO[id]
    local round = SG.takeStored(unit, id)
    if not round and ammo.box and SG.takeStored(unit, ammo.box) then
        for _ = 2, ammo.holds do
            local item = instanceItem(id)
            if not SG.store(player, unit, item) then SG.tile(unit.x, unit.y, unit.z):AddWorldInventoryItem(item, 0.5, 0.5, 0) end
        end
        round = instanceItem(id)
    end
    if not round then return false end
    unit.data.lastAmmo, unit.ammoCount = id, math.max(0, (unit.ammoCount or 1) - 1)
    return true
end

-- The bomb in a Pawn's rack, or nil.
function SG.payloadOf(unit)
    for _, id in ipairs(SG.PAYLOADS) do
        if SG.countStored(unit, id) > 0 then return id end
    end
    return nil
end

-- Why it can't fire, or nil.
function SG.gunTrouble(unit)
    local kind = SG.ammoOf(unit)
    if not kind then return SG.text("OutOfAmmo") end
    if unit.data.railgun then return unit.data.battery < RAILGUN.battery and not unit.plugged and SG.text("BatteryTooLow") or nil end
    if kind == SCRAP and unit.data.gas <= 0 then return SG.text("BulletsNeedGas") end
    return nil
end

-- How far a point is beside the line from a to b, and how far along it, in tiles.
local function beside(ax, ay, bx, by, x, y)
    local far = SG.distance(ax, ay, bx, by)
    if far == 0 then return SG.distance(ax, ay, x, y), 0, 0 end
    local ux, uy = (bx - ax) / far, (by - ay) / far
    local along = (x - ax) * ux + (y - ay) * uy
    return math.abs((x - ax) * uy - (y - ay) * ux), along, far
end

local function bodyInTheWay(player, unit, x, y)
    local bx, by, bz = SG.bodyPlace(player)
    if math.floor(bz) ~= math.floor(unit.z) then return false end
    local off, along, far = beside(unit.x, unit.y, x, y, bx, by)
    return off < BODY_WIDTH and along > 0.3 and along < far + 0.5
end

-- The windows on the way between two tiles of one floor, by the same way as the game's own line of sight.
local function windowsOn(x0, y0, x1, y1, z)
    local found, steps, last = {}, math.max(math.abs(x1 - x0), math.abs(y1 - y0)), SG.tile(x0, y0, z)
    local function look(a, b)
        local window = a and b and a:getWindowTo(b)
        if window then table.insert(found, window) end
    end
    for i = 1, steps do
        local next = SG.tile(math.floor(x0 + 0.5 + (x1 - x0) * i / steps), math.floor(y0 + 0.5 + (y1 - y0) * i / steps), z)
        if last and next then
            local ax, ay, bx, by = last:getX(), last:getY(), next:getX(), next:getY()
            if ax == bx or ay == by then
                look(last, next)
            else -- around both sides of the corner
                local one, two = SG.tile(ax, by, z), SG.tile(bx, ay, z)
                look(last, one) look(one, next) look(last, two) look(two, next)
            end
        end
        last = next
    end
    return found
end

-- More than two planks, or metal. Bullets pass between fewer planks and through bars, like your own.
local function covered(window)
    local one, two = window:getBarricadeOnSameSquare(), window:getBarricadeOnOppositeSquare()
    return (one ~= nil and one:isBlockVision()) or (two ~= nil and two:isBlockVision())
end

-- Whether a shot gets to a place, and the windows it goes through. The same rules as for your own shots: glass doesn't stop it, closed curtains and doors do.
function SG.clearShot(unit, x, y, z)
    local x0, y0, z0, x1, y1 = math.floor(unit.x), math.floor(unit.y), math.floor(unit.z), math.floor(x), math.floor(y)
    local result = tostring(LosUtil.lineClear(getCell(), x0, y0, z0, x1, y1, math.floor(z), false))
    if result == "Clear" or result == "ClearThroughOpenDoor" then return true, {} end
    if result ~= "ClearThroughWindow" or math.floor(z) ~= z0 then return false, {} end
    local windows = windowsOn(x0, y0, x1, y1, z0)
    for _, window in ipairs(windows) do
        if covered(window) then return false, {} end
    end
    return #windows > 0, windows
end

-- A shot breaks the closed glass on its way. The pieces fall on the other side.
local function breakGlass(unit, x, y)
    local clear, windows = SG.clearShot(unit, x, y, unit.z)
    local broken = 0
    for _, window in ipairs(windows) do
        if clear and not window:IsOpen() and not window:isDestroyed() then
            local square = window:getSquare()
            local beyond = window:isNorth() and unit.y >= square:getY() or not window:isNorth() and unit.x >= square:getX()
            window:addBrokenGlass(beyond)
            window:smashWindow()
            broken = broken + 1
        end
    end
    return broken
end

local function strike(player, zombie, damage)
    weapon = weapon or instanceItem("Base.Pistol")
    zombie:Hit(weapon, player, 0, true, 1) -- the stagger and the blood, but no damage of its own
    local left = zombie:getHealth() - damage
    if left > 0 then
        zombie:setHealth(left)
        return false
    end
    zombie:Kill(weapon, player)
    return true
end

-- Calls fn(zombie, distance) for every living zombie near a point on the same floor.
function SG.eachZombie(x, y, z, reach, fn)
    local zombies = getCell():getZombieList()
    for i = 0, zombies:size() - 1 do
        local zombie = zombies:get(i)
        if math.abs(zombie:getX() - x) <= reach and math.abs(zombie:getY() - y) <= reach and not zombie:isDead() and math.floor(zombie:getZ()) == math.floor(z) then
            local far = SG.distance(zombie:getX(), zombie:getY(), x, y)
            if far <= reach then fn(zombie, far) end
        end
    end
end

-- How likely a shot hits, in percent. spread is from 0, a calm aim, to 1.
function SG.hitChance(unit, far, spread) return math.max(5, 95 - 35 * far / SG.rangeOf(unit) - 55 * (spread or 0)) end

-- One shot at a point. zombie may be nil. byHand = you pull the trigger, with this spread. Returns why not, or nil. "Reloading" and "Turning" are never shown.
function SG.fire(player, unit, x, y, zombie, byHand)
    local now = getTimestampMs()
    if now < (unit.fireAt or 0) then return "Reloading" end
    local problem = SG.gunTrouble(unit)
    if problem then return problem end
    if math.abs(SG.off(unit.aim, SG.headingTo(x - unit.x, y - unit.y))) > ON_TARGET then return "Turning" end
    if bodyInTheWay(player, unit, x, y) then return SG.text("InTheWay") end
    local data, rail, id = unit.data, unit.data.railgun, SG.ammoOf(unit)
    local kind = SG.AMMO[id]
    if not feed(player, unit, id) then
        SG.recount(unit)
        return SG.text("OutOfAmmo")
    end
    local wait = SG.recoil(unit, (rail and RAILGUN.damage or kind.damage) / PISTOL) -- a flying gun has to steady itself first
    unit.fireAt, unit.kick = now + (byHand and not rail and HAND_FIRE_MS or FIRE_MS) + wait, rail and 0.12 or 0.07
    if rail then SG.useBattery(unit, RAILGUN.battery) elseif kind.gas then SG.useGas(unit, kind.gas) end

    local square, noise = SG.tile(unit.x, unit.y, unit.z), rail and RAILGUN.noise or kind.noise or NORMAL_NOISE
    square:playSound(rail and RAILGUN.sound or kind.sound or NORMAL_SOUND)
    addSound(unit.item:getWorldItem(), math.floor(unit.x), math.floor(unit.y), math.floor(unit.z), noise, noise)
    getCell():addLamppost(IsoLightSource.new(math.floor(unit.x), math.floor(unit.y), math.floor(unit.z), rail and 0.3 or 1, rail and 0.7 or 0.8, rail and 1 or 0.4, 4, 3))

    local broken, hit, killed = breakGlass(unit, x, y), false, false
    if zombie then
        local far = SG.distance(unit.x, unit.y, zombie:getX(), zombie:getY())
        hit = ZombRand(100) < SG.hitChance(unit, far, byHand)
        if hit then killed = strike(player, zombie, (rail and RAILGUN.damage or kind.damage) * SG.setting("WeaponDamage") / 100) end
    end
    SG.log("DEBUG", "shot", { "id", unit.id, "kind", unit.kind, "railgun", rail == true, "target", zombie ~= nil, "hit", hit, "killed", killed, "glass", broken, "left", unit.ammoCount })
    return nil
end

-- Not provocative: it only shoots a zombie that is after you, or already close to you or the machine.
local function dangerous(player, unit, zombie, far)
    if far <= CLOSE or zombie:getTarget() == player then return true end
    local bx, by, bz = SG.bodyPlace(player)
    return math.floor(bz) == math.floor(zombie:getZ()) and SG.distance(zombie:getX(), zombie:getY(), bx, by) <= CLOSE
end

-- Auto for weapons, and with all = true, Offense: every zombie it can hit. Returns true while there is something to shoot at.
function SG.guard(player, unit, all)
    local now = getTimestampMs()
    if now >= (unit.scanAt or 0) then
        unit.scanAt, unit.target = now + SCAN_MS, nil
        local nearest = math.huge
        if not SG.gunTrouble(unit) then
            SG.eachZombie(unit.x, unit.y, unit.z, SG.rangeOf(unit), function(zombie, far)
                if far < nearest and (all or dangerous(player, unit, zombie, far)) and SG.clearShot(unit, zombie:getX(), zombie:getY(), zombie:getZ())
                    and not bodyInTheWay(player, unit, zombie:getX(), zombie:getY()) then
                    nearest, unit.target = far, zombie
                end
            end)
        end
    end
    local target = unit.target
    if not target or target:isDead() then return false end
    unit.wantAim = SG.headingTo(target:getX() - unit.x, target:getY() - unit.y)
    SG.fire(player, unit, target:getX(), target:getY(), target)
    return true
end

-- The zombie whose body is under the mouse, or nil. When there are several, the one whose middle is closest.
-- A body stands up from its place on the ground, so on the screen its chest covers ground that is one or two tiles behind it.
function SG.zombieUnder(num, unit)
    local mouseX, mouseY, found, best = getMouseX(), getMouseY(), nil, 1
    SG.eachZombie(unit.x, unit.y, unit.z, SG.rangeOf(unit), function(zombie)
        local x, y, z, body = zombie:getX(), zombie:getY(), zombie:getZ(), zombie:isProne() and LYING or STANDING
        local middle = isoToScreenX(num, x, y, z)
        local tile = (isoToScreenX(num, x + 1, y, z) - middle) * 2 -- how wide a tile is on the screen right now
        local off = math.abs(mouseX - middle) / (tile * body.wide)
        local slack = tile * 0.05
        if off < best and mouseY < isoToScreenY(num, x, y, z) + slack and mouseY > isoToScreenY(num, x, y, z + body.tall) - slack and SG.clearShot(unit, x, y, z) then
            found, best = zombie, off
        end
    end)
    return found
end

-- The first zombie on the line from the machine to a point, or nil.
function SG.targetOn(unit, x, y)
    local found, first = nil, math.huge
    local range = SG.rangeOf(unit)
    local far = SG.distance(unit.x, unit.y, x, y)
    if far < 0.3 then return nil end
    local endX, endY = unit.x + (x - unit.x) / far * range, unit.y + (y - unit.y) / far * range
    SG.eachZombie(unit.x, unit.y, unit.z, range, function(zombie)
        local off, along = beside(unit.x, unit.y, endX, endY, zombie:getX(), zombie:getY())
        if off <= AIM_WIDTH and along > 0 and along < first and SG.clearShot(unit, zombie:getX(), zombie:getY(), zombie:getZ()) then
            found, first = zombie, along
        end
    end)
    return found
end

-- The Pawn goes off, together with what it carries.
function SG.detonate(player, unit, reason)
    local payload, square = SG.payloadOf(unit), SG.tile(unit.x, unit.y, unit.z)
    if not payload or not square then return end
    local bomb = SG.takeStored(unit, payload)
    SG.destroy(player, unit, reason)
    IsoTrap.new(player, bomb, getCell(), square):triggerExplosion()
    SG.log("INFO", "pawn_exploded", { "id", unit.id, "payload", payload, "x", square:getX(), "y", square:getY(), "reason", reason })
end
