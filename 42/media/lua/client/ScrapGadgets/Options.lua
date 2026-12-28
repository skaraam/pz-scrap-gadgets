-- Settings in Options, Mods, and the key that brings you back.
require "ScrapGadgets/Control"
local SG = ScrapGadgets

local options
function SG.returnKey() return options and options:getOption("returnKey"):getValue() or Keyboard.KEY_BACK end

Events.OnKeyPressed.Add(function(key)
    if key ~= SG.returnKey() then return end
    local player = getSpecificPlayer(0)
    if player and (SG.isControlling(player) or SG.session(player)) then SG.stopControl(player, "key") end
end)

if not (PZAPI and PZAPI.ModOptions) then return end

options = PZAPI.ModOptions:create("ScrapGadgets", "Scrap Gadgets")
local level = options:addComboBox("logLevel", "IGUI_ScrapGadgets_LogLevel")
for i, name in ipairs(SG.LEVEL_NAMES) do level:addItem(name, i == SG.logLevel) end
options:addKeyBind("returnKey", "IGUI_ScrapGadgets_ReturnKey", Keyboard.KEY_BACK)
options:addTickBox("debugMenu", "IGUI_ScrapGadgets_TestMenu", false)

local function apply()
    local value = options:getOption("logLevel"):getValue()
    if value then SG.logLevel = value end
    SG.debugMenu = options:getOption("debugMenu"):getValue() == true
end
options.apply = apply
Events.OnGameStart.Add(apply)
