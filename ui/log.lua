-- Guildion -- ui/log.lua
-- The Log tab: the session being recorded, pull by pull and drop by drop. The Pulls and Loot
-- columns the old Current tab had until 0.6.0, moved as they were; the Raid tab (ui/raid.lua) took
-- the header and the buttons, and this tab's footer repeats End raid, Mark kill and Mark wipe.
local _, GM = ...

GM.logTab = { key = "log", label = "Log" }
local tab = GM.logTab
local ui = GM.ui
local util = GM.util
local T = GM.theme

tab.NO_PULLS = "No boss pulled yet."
tab.NO_LOOT = "No loot recorded yet."

local GetItemInfo = GetItemInfo or (C_Item and C_Item.GetItemInfo)
local GetItemIcon = GetItemIcon or (C_Item and C_Item.GetItemIconByID)

-- ---------------------------------------------------------------------------
-- What the tab says, as plain values: what the tests read
-- ---------------------------------------------------------------------------

-- One pull: { name, result, token, length }. A pull still open runs until `now`.
function tab.PullRow(pull, now)
  local result, token = "Wipe", "loss"
  if not pull.stop then
    result, token = "in progress", "accent"
  elseif pull.kill then
    result, token = "Kill", "profit"
  end
  return { name = pull.name, result = result, token = token, length = util.FormatClock((pull.stop or now) - pull.start) }
end

-- One drop: { name, quality, icon, who, qty }. An item the client has not cached yet has no
-- name and no quality: it shows as its id, dim, until GET_ITEM_INFO_RECEIVED repaints it.
function tab.LootRow(s, drop)
  local name, _, quality, _, _, _, _, _, _, icon = GetItemInfo(drop.item)
  local player = s.players[drop.p]
  return {
    name = name or ("Item " .. drop.item),
    quality = quality,
    icon = icon or (GetItemIcon and GetItemIcon(drop.item)) or T.TEX.unknownItem,
    who = player and player.n or "?",
    qty = drop.qty or 1,
  }
end

-- ---------------------------------------------------------------------------
-- Rows
-- ---------------------------------------------------------------------------

-- Measured in tab.Build, not here: while the addon loads the client can still answer 0 for the
-- width of a string, and a column measured then would stay 0 px wide for the whole session.
local RESULT_WIDTH, CLOCK_WIDTH

local function BuildPullRow(parent, poolIndex)
  local row = ui.DressRow(CreateFrame("Button", nil, parent), { zebra = poolIndex })
  row.name = ui.MakeLabel(row, "small", "accentSoft")
  row.name:SetJustifyH("LEFT")
  row.result = ui.MakeLabel(row, "small", "text")
  row.result:SetJustifyH("RIGHT")
  row.length = ui.MakeLabel(row, "small", "textDim")
  row.length:SetJustifyH("RIGHT")
  local flow = ui.Flow(row, { left = 4, right = 4, gap = 6, middle = true })
  flow:AddRight(row.length, CLOCK_WIDTH)
  flow:AddRight(row.result, RESULT_WIDTH)
  row.name:SetPoint("LEFT", row, "LEFT", 4, 0)
  row.name:SetPoint("RIGHT", row.result, "LEFT", -6, 0)
  return row
end

local function FillPullRow(row, pull)
  local text = tab.PullRow(pull, util.Now())
  ui.Fit(row.name, text.name, row.name:GetWidth())
  row.result:SetText(text.result)
  ui.SetColor(row.result, text.token)
  row.length:SetText(text.length)
end

local function BuildLootRow(parent, poolIndex)
  local row = ui.DressRow(CreateFrame("Button", nil, parent), { zebra = poolIndex })
  row.icon = row:CreateTexture(nil, "ARTWORK")
  row.icon:SetSize(12, 12)
  row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) -- icon files have a border baked in
  row.icon:SetPoint("LEFT", row, "LEFT", 4, 0)
  row.who = ui.MakeLabel(row, "small", "textDim")
  row.who:SetJustifyH("RIGHT")
  row.who:SetPoint("RIGHT", row, "RIGHT", -4, 0)
  row.name = ui.MakeLabel(row, "small", "text")
  row.name:SetJustifyH("LEFT")
  row.name:SetPoint("LEFT", row.icon, "RIGHT", 4, 0)
  row.name:SetPoint("RIGHT", row.who, "LEFT", -6, 0)
  return row
end

local function FillLootRow(row, drop)
  local text = tab.LootRow(tab.session, drop)
  row.icon:SetTexture(text.icon)
  -- The looter first: its width decides what is left for the item's name.
  row.who:SetText(text.who)
  local color = text.quality and T.QUALITY[text.quality] or T.C.textDim
  row.name:SetTextColor(color[1], color[2], color[3])
  local label = text.qty > 1 and (text.name .. " x" .. text.qty) or text.name
  ui.Fit(row.name, label, row.name:GetWidth())
end

-- ---------------------------------------------------------------------------
-- The panel
-- ---------------------------------------------------------------------------

local function Column(panel, title, opts)
  local column = { title = ui.MakeLabel(panel, "small", "textDim") }
  column.title:SetText(title)
  column.list = ui.MakeScrollList(panel, opts)
  column.list.well:SetPoint("TOPLEFT", column.title, "BOTTOMLEFT", 0, -3)
  return column
end

function tab.Build(panel)
  RESULT_WIDTH = ui.TextWidth("small", "in progress")
  CLOCK_WIDTH = ui.TextWidth("small", "000:00")
  tab.panel = panel
  -- Two columns that meet at the panel's centre line: pulls left, loot right. The titles sit
  -- where the History tab's column header does, so the lists line up between the tabs.
  tab.pulls = Column(panel, "Pulls", { emptyText = tab.NO_PULLS, buildRow = BuildPullRow, fillRow = FillPullRow })
  tab.pulls.title:SetPoint("TOPLEFT", panel, "TOPLEFT", 2, 0)
  tab.pulls.list.well:SetPoint("BOTTOMRIGHT", panel, "BOTTOM", -3, 0)
  tab.loot = Column(panel, "Loot", { emptyText = tab.NO_LOOT, buildRow = BuildLootRow, fillRow = FillLootRow })
  tab.loot.title:SetPoint("TOP", tab.pulls.title, "TOP", 0, 0)
  tab.loot.title:SetPoint("LEFT", panel, "CENTER", 3, 0)
  tab.loot.list.well:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", 0, 0)
  -- Nothing recording: the Raid tab's inset panel and words, so the two read as one view.
  tab.idle = GM.raidTab.MakeIdle(panel)
end

local function Newest(list)
  local out = {}
  for i = #list, 1, -1 do
    out[#out + 1] = list[i]
  end
  return out
end

local function SetRecording(flag)
  tab.pulls.title:SetShown(flag)
  tab.pulls.list.well:SetShown(flag)
  tab.loot.title:SetShown(flag)
  tab.loot.list.well:SetShown(flag)
  GM.raidTab.ShowIdle(tab.idle, not flag)
end

function tab.Paint()
  local s = GM.session.Current()
  tab.session = s
  SetRecording(s ~= nil)
  if not s then
    GM.raidTab.PaintIdle(tab.idle)
    return
  end
  tab.pulls.list:SetItems(Newest(s.encounters))
  tab.loot.list:SetItems(Newest(s.loot))
end

-- End raid, Mark kill, Mark wipe: the Raid tab's actions without Start, always in the row.
tab.buttons = GM.raidTab.Actions(false)

-- An item the client had to fetch has arrived: its name and colour can be shown now.
GM.RegisterEvent("GET_ITEM_INFO_RECEIVED", function()
  GM.main.RequestPaint()
end)

GM.main.AddTab(tab)
