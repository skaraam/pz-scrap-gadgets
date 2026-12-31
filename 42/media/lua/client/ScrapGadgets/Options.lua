-- Settings in Options, Mods, the key that brings you back, and the key for kick mode.
require "ScrapGadgets/Control"
local SG = ScrapGadgets

local options
function SG.returnKey() return options and options:getOption("returnKey"):getValue() or Keyboard.KEY_BACK end

function SG.kickKey() return options and options:getOption("kickKey"):getValue() or Keyboard.KEY_K end

Events.OnKeyPressed.Add(function(key)
    if key ~= SG.returnKey() and key ~= SG.kickKey() then return end
    local player = getSpecificPlayer(0)
    local session = player and SG.session(player)
    if key == SG.kickKey() then
        if session and session.riding then player:Say(SG.setKickMode(session.unit, not session.unit.data.kickMode)) end
        return
    end
    if player and (SG.isControlling(player) or SG.session(player)) then SG.stopControl(player, "key") end
end)

if not (PZAPI and PZAPI.ModOptions) then return end

options = PZAPI.ModOptions:create("ScrapGadgets", "Scrap Gadgets")
local level = options:addComboBox("logLevel", "IGUI_ScrapGadgets_LogLevel")
for i, name in ipairs(SG.LEVEL_NAMES) do level:addItem(name, i == SG.logLevel) end
-- Keys need the finished text as their name. The game looks for that text on the screen when you change a key.
options:addKeyBind("returnKey", getText("IGUI_ScrapGadgets_ReturnKey"), Keyboard.KEY_BACK)
options:addKeyBind("kickKey", getText("IGUI_ScrapGadgets_KickKey"), Keyboard.KEY_K)
options:addTickBox("debugMenu", "IGUI_ScrapGadgets_TestMenu", false)

local function apply()
    local value = options:getOption("logLevel"):getValue()
    if value then SG.logLevel = value end
    SG.debugMenu = options:getOption("debugMenu"):getValue() == true
end
options.apply = apply
Events.OnGameStart.Add(apply)
