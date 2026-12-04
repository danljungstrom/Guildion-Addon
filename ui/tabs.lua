-- Guildion -- ui/tabs.lua
-- The window's tabs.
local _, GM = ...
local ui = GM.ui
local T = GM.theme
local SetRGB = ui.private.SetRGB

-- ---------------------------------------------------------------------------
-- Top tabs: text tabs from the left, the gear (Settings) a fixed square at the far right.
-- Square bottoms standing on the 1 px tab line; the active tab covers the line with its foot
-- and gets a gold sheen and glow. Spare width spreads as equal padding across the text tabs.
-- ---------------------------------------------------------------------------

-- opts = { tabs = { { key, text }, ... }, gear = key or nil, onSelect = fn(key) }
--   bar.byKey[key], bar.list (left to right, the gear last)
--   bar:Layout()     measures and places the tabs in the bar's width
--   bar:MinWidth()   the narrowest bar the tabs fit in
--   bar:Select(key [, byPlayer])  marks it active; byPlayer plays the tab sound and reports it
ui.TOP_TAB = { height = 24, pad = 14, gap = 4, gear = 34, icon = 14, line = 1 }

local function PlayTabSound()
  if SOUNDKIT and SOUNDKIT.IG_CHARACTER_INFO_TAB and PlaySound then
    pcall(PlaySound, SOUNDKIT.IG_CHARACTER_INFO_TAB)
  end
end

local function MakeTopTab(bar, key)
  local tab = CreateFrame("Button", nil, bar)
  tab.key = key
  tab:SetHeight(ui.TOP_TAB.height)
  -- Square at the bottom (OpenBottom): a tab stands on the tab line, so its sides run all the
  -- way down to it and only its top corners are round.
  tab.fill = ui.Nine(tab, "control", "round", "BACKGROUND"):OpenBottom()
  tab.ring = ui.Nine(tab, "control", "ring", "BORDER"):OpenBottom()
  tab.ring:SetColor(T.C.edge, T.ALPHA.edge)
  -- The foot: the active tab's body over the tab line below it, 1 px in from each side so the
  -- line's ends meet the tab's side strokes and the tab opens into the page.
  tab.foot = tab:CreateTexture(nil, "BACKGROUND", nil, 1)
  tab.foot:SetTexture(ui.ART.white)
  tab.foot:SetPoint("TOPLEFT", tab, "BOTTOMLEFT", 1, 0)
  tab.foot:SetPoint("TOPRIGHT", tab, "BOTTOMRIGHT", -1, 0)
  tab.foot:SetHeight(ui.TOP_TAB.line)
  SetRGB(tab.foot.SetVertexColor, tab.foot, T.C.body)
  tab.sheen = tab:CreateTexture(nil, "ARTWORK")
  tab.sheen:SetTexture(ui.ART.white)
  tab.sheen:SetPoint("TOPLEFT", tab, "TOPLEFT", 2, -2)
  tab.sheen:SetPoint("BOTTOMRIGHT", tab, "BOTTOMRIGHT", -2, 0)
  ui.Gradient(tab.sheen, "VERTICAL", T.C.accent, T.C.accent, 0, T.ALPHA.sheen)
  tab.glow = tab:CreateTexture(nil, "ARTWORK", nil, 1)
  tab.glow:SetTexture(ui.ART.glow)
  tab.glow:SetBlendMode("ADD")
  tab.glow:SetPoint("TOPLEFT", tab, "TOPLEFT", 0, 0)
  tab.glow:SetPoint("BOTTOMRIGHT", tab, "BOTTOMRIGHT", 0, 0)
  SetRGB(tab.glow.SetVertexColor, tab.glow, T.C.accent, T.ALPHA.glow)
  tab.hover = ui.Nine(tab, "control", "hover", "HIGHLIGHT"):OpenBottom()
  tab.hover:SetBlendMode("ADD")
  tab.hover:SetColor(T.C.accent, T.ALPHA.glow)
  return tab
end

local function PaintTopTab(tab)
  local on = tab.active
  tab.fill:SetColor(on and T.C.body or T.C.bannerDark, on and 1 or 0.6)
  tab.ring:SetAlpha(on and 1 or 0.4)
  tab.foot:SetShown(on)
  tab.sheen:SetShown(on)
  tab.glow:SetShown(on)
  local colour = on and T.C.head or T.C.textDim
  if tab.label then
    SetRGB(tab.label.SetTextColor, tab.label, colour)
  else
    SetRGB(tab.icon.SetVertexColor, tab.icon, colour)
  end
end

function ui.MakeTopTabs(parent, opts)
  local bar = CreateFrame("Frame", nil, parent)
  bar:SetHeight(ui.TOP_TAB.height)
  bar.line = bar:CreateTexture(nil, "BORDER")
  bar.line:SetTexture(ui.ART.white)
  bar.line:SetHeight(ui.TOP_TAB.line)
  bar.line:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, 0)
  bar.line:SetPoint("TOPRIGHT", bar, "BOTTOMRIGHT", 0, 0)
  SetRGB(bar.line.SetVertexColor, bar.line, T.C.edge, T.ALPHA.sectionRing)
  bar.byKey, bar.list, bar.text = {}, {}, {}

  for _, spec in ipairs(opts.tabs) do
    local tab = MakeTopTab(bar, spec.key)
    tab.label = ui.MakeLabel(tab, "tab", "textDim")
    tab.label:SetPoint("CENTER", tab, "CENTER", 0, 0)
    tab.label:SetText(spec.text)
    tab.natural = ui.TextWidth("tab", spec.text) + 2 * ui.TOP_TAB.pad
    bar.byKey[spec.key], bar.list[#bar.list + 1], bar.text[#bar.text + 1] = tab, tab, tab
  end
  if opts.gear then
    local gear = MakeTopTab(bar, opts.gear)
    gear.icon = gear:CreateTexture(nil, "OVERLAY")
    gear.icon:SetTexture(ui.ART.gear)
    gear.icon:SetSize(ui.TOP_TAB.icon, ui.TOP_TAB.icon)
    gear.icon:SetPoint("CENTER", gear, "CENTER", 0, 0)
    gear:SetWidth(ui.TOP_TAB.gear)
    gear:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", 0, 0)
    bar.byKey[opts.gear], bar.list[#bar.list + 1], bar.gear = gear, gear, gear
  end

  for _, tab in ipairs(bar.list) do
    tab:SetScript("OnClick", function()
      bar:Select(tab.key, true)
    end)
  end

  function bar.MinWidth(self)
    local width = 0
    for _, tab in ipairs(self.text) do
      width = width + tab.natural
    end
    width = width + ui.TOP_TAB.gap * (#self.text - 1)
    if self.gear then
      width = width + ui.TOP_TAB.gap + ui.TOP_TAB.gear
    end
    return width
  end

  function bar.Layout(self)
    local spare = math.max(0, self:GetWidth() - self:MinWidth())
    local extra = math.floor(spare / math.max(1, #self.text))
    local previous
    for _, tab in ipairs(self.text) do
      tab:ClearAllPoints()
      if previous then
        tab:SetPoint("BOTTOMLEFT", previous, "BOTTOMRIGHT", ui.TOP_TAB.gap, 0)
      else
        tab:SetPoint("BOTTOMLEFT", self, "BOTTOMLEFT", 0, 0)
      end
      tab:SetWidth(tab.natural + extra)
      previous = tab
    end
  end

  function bar.Select(self, key, byPlayer)
    for _, tab in ipairs(self.list) do
      tab.active = tab.key == key
      PaintTopTab(tab)
    end
    if byPlayer then
      PlayTabSound()
      if opts.onSelect then
        opts.onSelect(key)
      end
    end
  end

  bar:Select(nil)
  return bar
end
