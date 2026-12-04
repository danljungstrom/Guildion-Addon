-- Guildion -- ui/settings.lua
-- Settings, the gear tab of the main window; the minimap button's menu and the game's
-- Esc > Options page open the window on it. Four sections (Recording, Export, Interface,
-- About), two columns when the page is wide enough, scrolling when they outgrow it. Every
-- control writes through db.SetSetting the moment it is used and is painted from db.Setting,
-- so the view holds no state of its own. Saved data from a newer version greys everything.
local _, GM = ...

GM.settings = { key = "settings", label = "Settings" }
local settings = GM.settings
local ui = GM.ui
local T = GM.theme

settings.LOCKED = "Saved by a newer version: update the addon."
settings.PAD = 12 -- room around the columns inside the body
settings.GAP = 10 -- between sections and between the columns
local PAD, GAP = settings.PAD, settings.GAP

-- The switches by section: the setting's key, its label and the one-line description.
settings.SWITCHES = {
  recording = {
    { key = "autoRecord", label = "Record automatically in a raid", desc = "Off: start and stop it from the minimap button's menu." },
    { key = "debugDungeon", label = "Also record 5-player dungeons", desc = "For testing: a dungeon run records like a raid." },
  },
  export = {
    { key = "promptExport", label = "Offer to copy the log when a raid ends", desc = "Opens the copy step when the session ends." },
    { key = "offerSync", label = "Offer Sync now when a raid ends", desc = "For the Guildion sync app: reloads the interface so it can upload the log." },
  },
  interface = {
    { key = "minimapButton", label = "Show the minimap button", desc = "Left-click opens the window, right-click the menu." },
  },
}

-- What else has to happen when a setting changes, by key.
local APPLY = {
  autoRecord = function()
    GM.session.Evaluate()
  end,
  debugDungeon = function()
    GM.session.Evaluate()
  end,
  minimapButton = function()
    if GM.minimap then
      GM.minimap.Apply()
    end
  end,
  windowOpacity = function()
    ui.SetOpacity(GM.db.Setting("windowOpacity"))
  end,
}

local function Set(key, value)
  if GM.db.SetSetting(key, value) and APPLY[key] then
    APPLY[key]()
  end
  settings.Paint()
end

function settings.QualityText(quality)
  if quality >= 5 then
    return T.QUALITY_NAME[5] .. " only"
  end
  return T.QUALITY_NAME[quality] .. " and better"
end

local function QualityItems()
  local items, current = {}, GM.db.Setting("lootQuality")
  for quality = 2, 5 do
    items[#items + 1] = { text = settings.QualityText(quality), value = quality, checked = quality == current }
  end
  return items
end

local function WidestQualityText()
  local widest = 0
  for quality = 2, 5 do
    widest = math.max(widest, ui.TextWidth(T.BTN.quiet.font, settings.QualityText(quality)))
  end
  return widest
end

-- The narrowest column the sections fit in without cutting a label: the widest switch label
-- beside its switch, inside the section's padding.
function settings.ColumnWidth()
  local widest = 0
  for _, list in pairs(settings.SWITCHES) do
    for _, spec in ipairs(list) do
      widest = math.max(widest, ui.SWITCH.width + ui.SECTION.gap + ui.TextWidth("row", spec.label))
    end
  end
  return math.ceil(widest) + 2 * ui.SECTION.pad
end

-- The page width from which the sections go in two columns.
function settings.TwoColumnWidth()
  return 2 * settings.ColumnWidth() + GAP + PAD + 4 + ui.SCROLLBAR.width + 2
end

local function SwitchRows(f, section, list)
  for _, spec in ipairs(list) do
    f.switches[spec.key] = section:Add(ui.MakeSwitchRow(section, {
      label = spec.label,
      desc = spec.desc,
      get = function()
        return GM.db.Setting(spec.key)
      end,
      set = function(value)
        Set(spec.key, value)
      end,
    }))
  end
end

local function BuildRecording(f, content, panel)
  local section = ui.MakeSection(content, "Recording")
  SwitchRows(f, section, { settings.SWITCHES.recording[1] })
  f.loot = ui.MakeDropdown(section, { host = panel, textWidth = WidestQualityText() })
  f.loot.provider = QualityItems
  f.loot.onSelect = function(quality)
    Set("lootQuality", quality)
  end
  f.lootRow = section:Add(ui.MakeRow(section, { label = "Record loot", desc = "The lowest item quality the log keeps.", control = f.loot }))
  SwitchRows(f, section, { settings.SWITCHES.recording[2] })
  return section
end

local function BuildExport(f, content)
  local section = ui.MakeSection(content, "Export")
  SwitchRows(f, section, settings.SWITCHES.export)
  return section
end

local function BuildInterface(f, content)
  local section = ui.MakeSection(content, "Interface")
  SwitchRows(f, section, settings.SWITCHES.interface)
  f.opacity = ui.MakeSlider(section, { min = 0.5, max = 1, step = 0.05, width = 100 })
  f.opacity.onChange = function(value)
    Set("windowOpacity", value)
  end
  section:Add(ui.MakeRow(section, { label = "Window opacity", desc = "Fades the backgrounds, never the words.", control = f.opacity }))
  f.reset = ui.MakePanelButton(section, "quiet")
  ui.FitButton(f.reset, "Reset")
  f.reset:SetScript("OnClick", function()
    if not GM.db.locked then
      GM.main.ResetWindow()
    end
  end)
  section:Add(ui.MakeRow(section, { label = "Reset window size and position", control = f.reset }))
  return section
end

local function BuildAbout(f, content)
  local section = ui.MakeSection(content, "About")
  f.news = ui.MakePanelButton(section, "quiet")
  ui.FitButton(f.news, "What's new")
  f.news:SetScript("OnClick", function()
    if GM.news then
      GM.news.Show()
    end
  end)
  f.version = section:Add(ui.MakeRow(section, { label = "Guildion " .. GM.version, control = f.news }))
  f.commands = section:Add(ui.MakeNote(section, "Open the window with /gc or /guildion."))
  f.pasteRaid = section:Add(ui.MakeNote(section, GM.strip.PASTE_RAID))
  f.pasteGuild = section:Add(ui.MakeNote(section, GM.strip.PASTE_GUILD))
  f.note = section:Add(ui.MakeNote(section, "", "loss"))
  return section
end

-- Builds into the view's panel. settings.frame is published at the end: a control that throws
-- halfway would leave a shell there that every later Paint writes into.
function settings.Build(panel)
  local f = CreateFrame("Frame", nil, panel)
  f:SetAllPoints(panel)
  f.scroll = CreateFrame("ScrollFrame", nil, f)
  f.scroll:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -PAD)
  f.bar = ui.MakeScrollBar(f)
  f.bar:SetPoint("TOPRIGHT", f, "TOPRIGHT", -2, -PAD)
  f.bar:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -2, PAD)
  f.scroll:SetPoint("BOTTOMRIGHT", f.bar, "BOTTOMLEFT", -4, 0)
  f.content = CreateFrame("Frame", nil, f.scroll)
  f.scroll:SetScrollChild(f.content)
  f.bar:SetScript("OnValueChanged", function(_, value)
    f.scroll:SetVerticalScroll(value)
  end)
  f.scroll:SetScript("OnMouseWheel", function(_, delta)
    f.bar:SetValue(f.bar:GetValue() - delta * ui.SECTION.row)
  end)
  f.switches = {}
  f.sections = {
    recording = BuildRecording(f, f.content, panel),
    export = BuildExport(f, f.content),
    interface = BuildInterface(f, f.content),
    about = BuildAbout(f, f.content),
  }
  f.panel = panel
  -- Laid out again whenever it is shown or the page changes size: at build the body has no
  -- size yet.
  f:SetScript("OnShow", settings.Layout)
  f.scroll:SetScript("OnSizeChanged", settings.Layout)
  settings.frame = f
  settings.Layout()
end

-- One column of sections at x, each `width` wide, stacked with GAP between; returns its height.
local function Column(sections, parent, x, width)
  local stack = ui.Stack(parent, { gap = GAP, left = x })
  for _, section in ipairs(sections) do
    section:SetWidth(width)
    stack:Add(section, section:Layout())
  end
  return stack:Height()
end

function settings.Layout()
  local f = settings.frame
  if not f then
    return
  end
  -- The note is a row only while it has something to say: a section skips a hidden row.
  local locked = GM.db.locked
  f.note:SetText(locked and settings.LOCKED or "")
  f.note:SetShown(locked)
  local width = f.scroll:GetWidth()
  if width <= 0 then
    return -- not placed yet: the window anchors the body after its tabs build
  end
  local s = f.sections
  local height
  if width >= 2 * settings.ColumnWidth() + GAP then
    f.columns = 2
    local half = math.floor((width - GAP) / 2)
    height = math.max(Column({ s.recording, s.export }, f.content, 0, half), Column({ s.interface, s.about }, f.content, half + GAP, width - half - GAP))
  else
    f.columns = 1
    height = Column({ s.recording, s.export, s.interface, s.about }, f.content, 0, width)
  end
  f.content:SetSize(width, height)
  -- Our own numbers, not GetVerticalScrollRange: the client answers that from the scroll
  -- child's size as of the last frame, so on the first open it said 0 and the bar stayed
  -- hidden until a resize laid the page out again.
  local range = math.max(0, height - f.scroll:GetHeight())
  f.bar:SetMinMaxValues(0, range)
  f.bar:SetShown(range > 0)
  if f.bar:GetValue() > range then
    f.bar:SetValue(range)
  end
  settings.Paint()
end

function settings.Paint()
  local f = settings.frame
  if not f or not f:IsVisible() then
    return
  end
  local locked = GM.db.locked
  for _, row in pairs(f.switches) do
    row:Refresh()
    row:SetEnabled(not locked)
  end
  f.loot:Refresh(settings.QualityText(GM.db.Setting("lootQuality")))
  f.loot:SetEnabled(not locked)
  f.opacity:SetValueQuietly(GM.db.Setting("windowOpacity"))
  f.opacity:SetEnabled(not locked)
  f.reset:SetEnabled(not locked)
  f.note:SetText(locked and settings.LOCKED or "")
  f.note:SetShown(locked)
end

-- Opens the main window on Settings.
function settings.Show()
  GM.main.Reveal("settings")
end

-- Closes the window when it is showing Settings, else opens it there.
function settings.Toggle()
  if settings.frame and settings.frame:IsVisible() then
    GM.main.frame:Hide()
    return
  end
  settings.Show()
end

GM.main.AddTab(settings)
