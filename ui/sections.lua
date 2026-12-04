-- Guildion -- ui/sections.lua
-- The Settings page's building blocks: a framed section with a heading band and a divider,
-- and its rows (a switch row, a label-and-control row, a note). A section lays its rows out top
-- to bottom and is as tall as they are; a row is as wide as the section's inside.
local _, GM = ...
local ui = GM.ui
local T = GM.theme
local SetRGB = ui.private.SetRGB

ui.SECTION = { head = 28, pad = 14, row = 42, gap = 10, divider = 1 }

local function Tooltip(owner, title, desc)
  owner:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(title)
    if desc then
      GameTooltip:AddLine(desc, T.C.desc[1], T.C.desc[2], T.C.desc[3], true)
    end
    GameTooltip:Show()
  end)
  owner:SetScript("OnLeave", function()
    GameTooltip:Hide()
  end)
end

function ui.MakeSection(parent, title)
  local s = CreateFrame("Frame", nil, parent)
  s.fill = ui.Background(ui.Nine(s, "section", "round", "BACKGROUND"))
  s.fill:SetColor(T.C.sectionFill, 1)
  s.ring = ui.Nine(s, "section", "ring", "BORDER")
  s.ring:SetColor(T.C.edge, T.ALPHA.sectionRing)
  s.head = ui.MakeLabel(s, "head", "head")
  s.head:SetPoint("TOPLEFT", s, "TOPLEFT", ui.SECTION.pad, 0)
  s.head:SetPoint("TOPRIGHT", s, "TOPRIGHT", -ui.SECTION.pad, 0)
  s.head:SetHeight(ui.SECTION.head)
  s.head:SetJustifyH("LEFT")
  s.head:SetText(title)
  s.divider = s:CreateTexture(nil, "ARTWORK")
  s.divider:SetTexture(ui.ART.white)
  s.divider:SetHeight(ui.SECTION.divider)
  s.divider:SetPoint("TOPLEFT", s, "TOPLEFT", ui.SECTION.pad, -ui.SECTION.head)
  s.divider:SetPoint("TOPRIGHT", s, "TOPRIGHT", -ui.SECTION.pad, -ui.SECTION.head)
  SetRGB(s.divider.SetVertexColor, s.divider, T.C.edge, T.ALPHA.sectionRing)
  s.rows = {}

  -- A heading that follows the data (the Guild tab's guild name); Layout fits the new one.
  function s.SetTitle(self, text)
    title = text
    self.head:SetText(text)
  end

  function s.Add(self, row)
    self.rows[#self.rows + 1] = row
    return row
  end

  -- Sizes each row to the section's inside and lets it lay itself out (a note's height follows
  -- its words), then stacks the rows under the divider. Returns the section's height.
  function s.Layout(self)
    local inside = self:GetWidth() - 2 * ui.SECTION.pad
    ui.Fit(self.head, title, inside)
    for _, row in ipairs(self.rows) do
      row:SetWidth(inside)
      if row.Layout then
        row:Layout()
      end
    end
    local stack = ui.Stack(self, { top = ui.SECTION.head + ui.SECTION.divider, left = ui.SECTION.pad, right = ui.SECTION.pad, gap = 0 })
    for _, row in ipairs(self.rows) do
      if row:IsShown() then -- a hidden row (a note with nothing to say) takes no room
        stack:Add(row, row:GetHeight(), true)
      end
    end
    self:SetHeight(stack:Height(ui.SECTION.pad))
    return self:GetHeight()
  end

  return s
end

-- A row's words: the label, and the description under it when there is one; both cut to
-- `width` (the tooltip repeats them in full).
local function Words(row, x, width)
  row.label:ClearAllPoints()
  if row.desc then
    row.label:SetPoint("BOTTOMLEFT", row, "LEFT", x, 1)
    row.desc:ClearAllPoints()
    row.desc:SetPoint("TOPLEFT", row, "LEFT", x, -1)
    row.desc:SetWidth(width)
    ui.Fit(row.desc, row.descText, width)
  else
    row.label:SetPoint("LEFT", row, "LEFT", x, 0)
  end
  row.label:SetWidth(width)
  ui.Fit(row.label, row.labelText, width)
end

local function MakeWords(row, opts)
  row.labelText, row.descText = opts.label, opts.desc
  row.label = ui.MakeLabel(row, "row", "text")
  row.label:SetJustifyH("LEFT")
  if opts.desc then
    row.desc = ui.MakeLabel(row, "desc", "desc")
    row.desc:SetJustifyH("LEFT")
  end
end

-- opts = { label, desc, get, set }. 42 px, the switch on the left, the words beside it; a click
-- anywhere on the row flips it. Refresh paints it from get; SetEnabled greys it.
function ui.MakeSwitchRow(section, opts)
  local row = CreateFrame("Button", nil, section)
  row:SetHeight(ui.SECTION.row)
  row.switch = ui.MakeSwitch(row)
  row.switch:SetPoint("LEFT", row, "LEFT", 0, 0)
  MakeWords(row, opts)
  row.hover = row:CreateTexture(nil, "HIGHLIGHT")
  row.hover:SetTexture(ui.ART.white)
  row.hover:SetAllPoints(row)
  SetRGB(row.hover.SetVertexColor, row.hover, T.C.rowHover, 0.35)

  local function Flip(value)
    opts.set(value)
    row.switch:SetChecked(opts.get())
  end
  row.switch.onToggle = Flip
  row:SetScript("OnClick", function()
    if row.switch:IsEnabled() then
      Flip(not row.switch:GetChecked())
    end
  end)
  Tooltip(row, opts.label, opts.desc)
  Tooltip(row.switch, opts.label, opts.desc)

  function row.Layout(self)
    local x = ui.SWITCH.width + ui.SECTION.gap
    Words(self, x, self:GetWidth() - x)
  end

  function row.Refresh(self)
    self.switch:SetChecked(opts.get())
  end

  function row.SetEnabled(self, flag)
    self.switch:SetEnabled(flag)
    ui.SetColor(self.label, flag and "text" or "textDim")
    if self.desc then
      ui.SetColor(self.desc, flag and "desc" or "textDim")
    end
  end

  return row
end

-- opts = { label, desc, control }: the words on the left, `control` (already sized) on the
-- right edge.
function ui.MakeRow(section, opts)
  local row = CreateFrame("Frame", nil, section)
  row:SetHeight(ui.SECTION.row)
  MakeWords(row, opts)
  row.control = opts.control
  row.control:SetParent(row)

  function row.Layout(self)
    self.control:ClearAllPoints()
    self.control:SetPoint("RIGHT", self, "RIGHT", 0, 0)
    Words(self, 0, self:GetWidth() - self.control:GetWidth() - ui.SECTION.gap)
  end

  function row.SetEnabled(self, flag)
    if self.control.SetEnabled then
      self.control:SetEnabled(flag)
    end
    ui.SetColor(self.label, flag and "text" or "textDim")
  end

  return row
end

-- A note: words in the desc role that wrap to the section's width, as tall as their lines.
function ui.MakeNote(section, text, token)
  local row = CreateFrame("Frame", nil, section)
  row.text = ui.MakeLabel(row, "desc", token or "desc")
  row.text:SetJustifyH("LEFT")
  row.text:SetWordWrap(true)
  row.text:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -4)
  row.text:SetPoint("TOPRIGHT", row, "TOPRIGHT", 0, -4)

  function row.SetText(self, value)
    text = value
    self.text:SetText(value)
  end

  -- Measured: the words' width over the row's width, in whole lines.
  function row.Layout(self)
    local width = math.max(1, self:GetWidth())
    local lines = math.max(1, math.ceil(ui.TextWidth("desc", text) / width))
    self.text:SetText(text)
    self.text:SetHeight(lines * ui.TextHeight("desc"))
    self:SetHeight(lines * ui.TextHeight("desc") + 8)
  end

  row:SetText(text)
  row:SetHeight(ui.TextHeight("desc") + 8)
  return row
end
