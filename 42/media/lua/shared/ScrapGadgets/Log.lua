-- Shared table, settings and logger for Scrap Gadgets.
ScrapGadgets = ScrapGadgets or {}
local SG = ScrapGadgets

SG.VERSION = "0.4.1"
SG.LEVEL_NAMES = { "TRACE", "DEBUG", "INFO", "WARN", "ERROR" }
SG.LEVELS = { TRACE = 1, DEBUG = 2, INFO = 3, WARN = 4, ERROR = 5 }
SG.logLevel = 3 -- INFO. Players change it in Options, Mods. See client/ScrapGadgets/Options.lua.
SG.debugMenu = false -- the test menu. Players switch it on in Options, Mods.

-- Used when a save was made before the setting existed. The settings are in sandbox-options.txt.
local DEFAULTS = { SignalRange = 60, BatteryUse = 100, GasUse = 100, ZombieDamage = 100, WeaponDamage = 100, MagazineChance = 100 }
function SG.setting(name)
    local value = SandboxVars and SandboxVars.ScrapGadgets and SandboxVars.ScrapGadgets[name]
    if value == nil then return DEFAULTS[name] end
    return value
end

-- A text in the player's language, from Translate/<language>/IG_UI.json. The values fill in %1, %2 and so on.
function SG.text(key, a, b, c)
    local id = "IGUI_ScrapGadgets_" .. key
    if c ~= nil then return getText(id, tostring(a), tostring(b), tostring(c)) end
    if b ~= nil then return getText(id, tostring(a), tostring(b)) end
    if a ~= nil then return getText(id, tostring(a)) end
    return getText(id)
end

-- True when a table has anything in it. The game's Lua has no next().
function SG.any(t)
    if t then for _ in pairs(t) do return true end end
    return false
end

function SG.logs(level) return SG.LEVELS[level] >= SG.logLevel end

-- fields is a flat list: { "key", value, "key", value }
function SG.log(level, event, fields)
    if not SG.logs(level) then return end
    local line = "[ScrapGadgets] level=" .. level .. " event=" .. event
    if fields then
        for i = 1, #fields, 2 do
            line = line .. " " .. tostring(fields[i]) .. "=" .. tostring(fields[i + 1])
        end
    end
    print(line)
end

-- What this mod remembers about a player. Saved with the character.
function SG.memory(player)
    local data = player:getModData()
    data.ScrapGadgets = data.ScrapGadgets or {}
    return data.ScrapGadgets
end

return SG
