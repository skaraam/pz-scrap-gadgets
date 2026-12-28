-- The small screen of the Control Deck while you control or ride a machine, and a machine's status in words.
require "ISUI/ISPanel"
require "ScrapGadgets/Weapons"
require "ScrapGadgets/Damage"
local SG = ScrapGadgets

local WIDTH, LINE, PAD = 310, 18, 8

-- One line for each thing worth knowing. lines.warn is the number of the line that is bad news, or nil.
function SG.statusLines(unit)
    local data, def, lines = unit.data, unit.def, {}
    local function add(line, ...) -- the line, and after it every text that isn't empty
        for _, key in ipairs({ ... }) do
            if key ~= "" then line = line .. ", " .. SG.text(key) end
        end
        table.insert(lines, line)
    end
    if not def.gasOnly then
        add(SG.text("Battery", math.floor(data.battery)), unit.plugged and "Charging" or unit.engine and "EngineRunning" or "", data.solar and "WithSolar" or "")
    end
    add(SG.text("Gas", string.format("%.1f", data.gas), def.tank))
    local stage = SG.stageOf(unit)
    add(SG.text("Condition", math.max(0, math.floor(data.condition))), stage == 1 and "WillBreak" or stage == 2 and "Damaged" or "")
    if stage <= 2 then lines.warn = #lines end
    if def.turret then
        local kind, count = SG.ammoOf(unit)
        add(kind and SG.text("Ammo", count, SG.ammoName(kind)) or SG.text("NoAmmo"), data.railgun and "WithRailgun" or "")
    end
    if def.bomb then
        local payload = SG.payloadOf(unit)
        add(payload and SG.text("Carries", getItemNameFromFullType(payload)) or SG.text("CarriesNothing"))
    end
    local weight, most = SG.cargo(unit)
    add(SG.text("Storage", string.format("%.1f", weight), most))
    add(SG.text("ModeLine", data.goal and SG.text(data.goal.back and "ComingBack" or "OnItsWay") or SG.text("Mode_" .. data.mode)))
    return lines
end

local Panel = ISPanel:derive("ScrapGadgetsPanel")

function Panel:prerender()
    local session = SG.session(self.player)
    if not session then return end
    local lines = SG.statusLines(self.unit)
    table.remove(lines) -- the mode doesn't matter while you steer
    if not session.riding then
        table.insert(lines, SG.text("Signal", math.floor(session.away or 0), SG.setting("SignalRange")))
    end
    table.insert(lines, SG.text(session.riding and "LookRiding" or "Look"))
    if self.unit.def.turret then table.insert(lines, SG.text("AimAndShoot")) end
    if self.unit.def.bomb then table.insert(lines, SG.text("BlowItUp")) end
    if not session.riding then
        table.insert(lines, SG.text(self.unit.def.haul and (self.unit.def.flies and "KeyThings" or "KeyDoorsThings") or self.unit.def.flies and "KeyLights" or "KeyDoors"))
    end
    table.insert(lines, SG.text(session.riding and "KeyGetOff" or "KeyReturn", getKeyName(SG.returnKey())))
    self:setHeight(PAD * 2 + LINE * (#lines + 1))
    self:drawRect(0, 0, self.width, self.height, 0.75, 0.03, 0.06, 0.05)
    self:drawRectBorder(0, 0, self.width, self.height, 0.9, 0.35, 0.75, 0.5)
    self:drawText(string.upper(self.unit.kind), PAD, PAD, 0.5, 1, 0.65, 1, UIFont.Small)
    for i, line in ipairs(lines) do
        local bad = i == lines.warn
        self:drawText(line, PAD, PAD + LINE * i, bad and 1 or 0.75, bad and 0.45 or 0.95, bad and 0.35 or 0.8, 1, UIFont.Small)
    end
end

local shown

function SG.hidePanel()
    if shown then shown:removeFromUIManager() end
    shown = nil
end

function SG.showPanel(player, unit)
    SG.hidePanel()
    shown = Panel:new(getCore():getScreenWidth() - WIDTH - 90, 90, WIDTH, 100)
    shown.player, shown.unit, shown.moveWithMouse = player, unit, true
    shown:initialise()
    shown:addToUIManager()
end

-- The marks on the world map. The map window exists only after it was opened once, so there is a spare one that is never shown.
local spare
local function mapMarks()
    if ISWorldMap_instance then return ISWorldMap_instance.mapAPI:getSymbolsAPIv2() end
    if not spare then
        spare = UIWorldMap.new({}):getAPIv3()
        spare:setMapItem(MapItem.getSingleton())
    end
    return spare:getSymbolsAPIv2()
end

-- Marks a lost machine on the world map, until you control or pack it up again.
function SG.markOnMap(unit)
    local ok, err = pcall(function()
        local mark = mapMarks():addTexture("Asterisk", unit.x, unit.y)
        mark:setRGBA(0.1, 0.35, 0.8, 1)
        mark:setAnchor(0.5, 0.5)
        unit.place.mark = { x = unit.x, y = unit.y }
    end)
    SG.log(ok and "INFO" or "ERROR", "machine_marked", { "id", unit.id, "x", math.floor(unit.x), "y", math.floor(unit.y), "error", not ok and err or "none" })
end

function SG.unmark(place)
    if not place.mark then return end
    local at = place.mark
    place.mark = nil
    local ok, err = pcall(function()
        local marks = mapMarks()
        for i = marks:getSymbolCount() - 1, 0, -1 do
            local mark = marks:getSymbolByIndex(i)
            if mark:isTexture() and math.abs(mark:getWorldX() - at.x) < 0.1 and math.abs(mark:getWorldY() - at.y) < 0.1 then marks:removeSymbolByIndex(i) end
        end
    end)
    if not ok then SG.log("ERROR", "unmark_failed", { "error", '"' .. tostring(err) .. '"' }) end
end
