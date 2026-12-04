-- Guildion -- ui/controls.lua
-- Buttons, edit boxes, switches, sliders and dropdowns.
local _, GM = ...
local ui = GM.ui
local T = GM.theme
local SetRGB = ui.private.SetRGB
local Font = ui.private.Font

-- ---------------------------------------------------------------------------
-- Button
-- ---------------------------------------------------------------------------

local function Dimmed(c, factor)
  return { c[1] * factor, c[2] * factor, c[3] * factor }
end

-- kind: "primary" (the one action a screen is for), "accent" or "quiet" (default).
--   button:SetText(text), button:GetText()
--   button:SetActive(flag)   the CHOSEN one of a group (a tab): marked by colour, never by
--                            its label, so choosing never changes a width
--   button:Enable() / Disable() / SetEnabled(flag) repaint: disabled is the same colours dimmed
-- The factory owns OnEnter, OnLeave, OnMouseDown, OnMouseUp and OnHide; callers set OnClick.
-- Drawn on our own art: a rounded fill and ring (ui.Nine), a rounded ADD glow on the HIGHLIGHT layer
-- (the client shows it under the mouse; hidden while disabled), the label 1 px down while
-- pressed. `kind` is a T.BTN key; its font is a T.FONT role.
ui.BUTTON = { height = 22, pad = 20 }

function ui.MakeButton(parent, kind)
  local k = T.BTN[kind or "quiet"]
  local b = CreateFrame("Button", nil, parent)
  b:SetHeight(20)
  b.fill = ui.Nine(b, "control", "round", "BACKGROUND")
  b.ring = ui.Nine(b, "control", "ring", "BORDER")
  -- The glow under the mouse: our rounded rim-lit 9-slice, so it keeps the button's corners.
  b.hover = ui.Nine(b, "control", "hover", "HIGHLIGHT")
  b.hover:SetBlendMode("ADD")
  b.hover:SetColor(T.C.accent, T.ALPHA.glow)
  b.label = b:CreateFontString(nil, "OVERLAY", Font(k.font))
  b.label:SetPoint("CENTER", b, "CENTER", 0, 0)

  local function Paint(state)
    local on = b.active and k.on or nil
    local bg = (on and on.bg) or k.bg
    if state == "over" then
      bg = k.over
    elseif state == "down" then
      bg = k.down
    end
    local border = (on and on.border) or k.border
    local text = (on and on.text) or k.text
    local enabled = b:IsEnabled()
    if not enabled then
      bg, border, text = Dimmed(bg, T.DIM.surface), Dimmed(border, T.DIM.surface), Dimmed(text, T.DIM.text)
    end
    b.fill:SetColor(bg, 1)
    b.ring:SetColor(border, 1)
    b.hover:SetShown(enabled)
    SetRGB(b.label.SetTextColor, b.label, text)
    -- A pressed label sits 1 px lower: a button that does not move when clicked feels dead.
    b.label:SetPoint("CENTER", b, "CENTER", 0, state == "down" and -1 or 0)
    b.state = state
  end

  function b.SetText(self, text)
    self.label:SetText(text)
  end

  function b.GetText(self)
    return self.label:GetText()
  end

  function b.SetActive(self, flag)
    flag = flag and true or false
    if self.active == flag then
      return
    end
    self.active = flag
    Paint("normal")
  end

  -- Paint reads IsEnabled, so it runs after the client's own flag flipped. SetEnabled is
  -- wrapped too: the client's version does not go through the two functions below.
  local enable, disable = b.Enable, b.Disable
  function b.Enable(self)
    enable(self)
    Paint("normal")
  end

  function b.Disable(self)
    disable(self)
    Paint("normal")
  end

  function b.SetEnabled(self, flag)
    if flag then
      self:Enable()
    else
      self:Disable()
    end
  end

  local function PaintIfEnabled(state)
    return function()
      if b:IsEnabled() then
        Paint(state)
      end
    end
  end

  b:SetScript("OnEnter", PaintIfEnabled("over"))
  b:SetScript("OnMouseDown", PaintIfEnabled("down"))
  -- The cursor can leave the button between the press and the release, and no OnLeave follows
  -- a release: the button decides from where the mouse actually is, not from the release.
  b:SetScript("OnMouseUp", function()
    if b:IsEnabled() then
      Paint(b:IsMouseOver() and "over" or "normal")
    end
  end)
  b:SetScript("OnLeave", function()
    Paint("normal")
  end)
  -- Hidden while hovered leaves no OnLeave: reset, so it comes back looking normal.
  b:SetScript("OnHide", function()
    Paint("normal")
  end)

  Paint("normal")
  return b
end

-- ---------------------------------------------------------------------------
-- Panel button: the same button, panel-sized
-- ---------------------------------------------------------------------------

-- Every footer and dialog button is one look, our own art. Callers set OnClick.
function ui.MakePanelButton(parent, kind)
  local b = ui.MakeButton(parent, kind or "primary")
  b.pad = ui.BUTTON.pad
  b:SetHeight(ui.BUTTON.height)
  return b
end

-- ---------------------------------------------------------------------------
-- EditBox: flat, in our colours
-- ---------------------------------------------------------------------------

-- Recessed like a well, on our own art: any EditBox, no template needed.
function ui.FlattenEditBox(box)
  box.fill = ui.Nine(box, "control", "round", "BACKGROUND")
  box.fill:SetColor(T.C.well, 1)
  box.ring = ui.Nine(box, "control", "ring", "BORDER")
  box.ring:SetColor(T.C.chromeDim, 1)
  box:SetFontObject(Font("row"))
  SetRGB(box.SetTextColor, box, T.C.text)
  box:SetTextInsets(6, 6, 0, 0)
  box:SetAutoFocus(false) -- a box that grabs the keyboard when shown eats the player's movement keys
  box:SetMaxLetters(0) -- 0 = no limit: an export string is thousands of characters
  -- A box built from no template has no OnEscapePressed, and a focused one goes on eating the
  -- player's movement keys with no way out. A caller that needs more replaces this script and
  -- must let the keyboard go itself, or hooks it.
  box:SetScript("OnEscapePressed", function(self)
    self:ClearFocus()
  end)
  return box
end

-- ---------------------------------------------------------------------------
-- Dropdown: a value picker, and a menu, in our own chrome
-- ---------------------------------------------------------------------------

-- Deliberately not UIDropDownMenu: its list is the game's SHARED menu frame, so styling it
-- reaches into every other addon's menus, and using it taints Blizzard's own.
-- opts = { host, anchor, listWidth, textWidth }
--   host       the frame the list belongs to (default: parent). Hiding it hides the list.
--   anchor     what the list hangs under (default: the control itself). A menu with no
--              visible control (the minimap button's) anchors it to something else.
--   textWidth  the widest value it must show; the control is sized to it
--   dropdown:SetItems({ { text =, value =, checked = }, ... })
--   dropdown.provider = fn() -> items      asked again on every open
--   dropdown.onSelect = fn(value, index)
--   dropdown:OpenList(), dropdown:CloseList(), dropdown:SetText(text)
--   dropdown:Refresh(text)                 shows the current value
-- The CALLER owns the current value: it marks `checked` and hears OnSelect. The widget never
-- decides what is selected, so it cannot disagree with the state it displays.
-- One strata above DIALOG, where the settings window lives: a floating list belongs over every
-- window the addon has, including one opened on top of another.
local LIST_STRATA = "FULLSCREEN_DIALOG"

function ui.MakeDropdown(parent, opts)
  opts = opts or {}
  local ROW, PAD = 16, 4
  local host = opts.host or parent
  local dd = ui.MakeButton(parent, "quiet")
  dd.items, dd.rows = {}, {}

  -- A value reads from the left, like a field; a command's label is centred.
  dd.label:ClearAllPoints()
  dd.label:SetPoint("LEFT", dd, "LEFT", 6, 0)
  dd.label:SetPoint("RIGHT", dd, "RIGHT", -16, 0)
  dd.label:SetJustifyH("LEFT")
  dd.arrow = dd:CreateTexture(nil, "OVERLAY")
  dd.arrow:SetTexture(T.TEX.arrow)
  dd.arrow:SetSize(8, 8)
  dd.arrow:SetPoint("RIGHT", dd, "RIGHT", -5, 0)
  SetRGB(dd.arrow.SetVertexColor, dd.arrow, T.C.textDim)
  if opts.textWidth then
    dd:SetWidth(opts.textWidth + 28) -- the label's inset and the arrow
  end
  dd.Refresh = dd.SetText

  -- A click anywhere else closes the list: a transparent button over the whole screen, one
  -- level under the list. Both sit in LIST_STRATA: a list opened from the settings window
  -- (DIALOG) would otherwise unfold behind it, and a catcher below that window would let the
  -- click that should have closed the list land in it instead. They are hidden whenever the
  -- list is, so nothing of the addon's is covered while it is shut.
  local level = host:GetFrameLevel() + 20
  dd.catcher = CreateFrame("Button", nil, host)
  dd.catcher:SetAllPoints(UIParent)
  dd.catcher:SetFrameStrata(LIST_STRATA)
  dd.catcher:SetFrameLevel(level)
  dd.catcher:RegisterForClicks("AnyUp") -- a right click outside must close the list too
  dd.catcher:Hide()

  dd.list = CreateFrame("Frame", nil, host)
  dd.list.fill = ui.Nine(dd.list, "control", "round", "BACKGROUND")
  dd.list.fill:SetColor(T.C.panelBG, 1)
  dd.list.ring = ui.Nine(dd.list, "control", "ring", "BORDER")
  dd.list.ring:SetColor(T.C.chrome, 1)
  dd.list:SetFrameStrata(LIST_STRATA)
  dd.list:SetFrameLevel(level + 1)
  dd.list:SetPoint("TOPLEFT", opts.anchor or dd, "BOTTOMLEFT", 0, -2)
  -- A list that opens near an edge must stay on the screen, and it must take the mouse itself:
  -- without that the wheel goes through it and scrolls the table it is floating over.
  dd.list:SetClampedToScreen(true)
  dd.list:EnableMouse(true)
  dd.list:EnableMouseWheel(true)
  dd.list:SetScript("OnMouseWheel", function() end)
  dd.list:Hide()
  -- Whatever hides the list (a pick, a click outside, the window closing) takes the catcher
  -- along, or a screen-sized invisible button goes on eating every click on the screen.
  dd.list:SetScript("OnHide", function()
    dd.catcher:Hide()
  end)

  function dd.CloseList(self)
    self.list:Hide()
    -- Not only through the list's OnHide: hiding a frame whose parent is already hidden fires
    -- no script, and the catcher would be left covering the screen.
    self.catcher:Hide()
  end

  dd.catcher:SetScript("OnClick", function()
    dd:CloseList()
  end)

  function dd.OpenList(self)
    if self.provider then
      self:SetItems(self.provider())
    end
    self.list:Show()
    self.catcher:Show() -- after the list, so the catcher can never outlive it
  end

  local function Row(i)
    local row = dd.rows[i]
    if row then
      return row
    end
    row = CreateFrame("Button", nil, dd.list)
    row:SetHeight(ROW)
    local above = dd.rows[i - 1]
    if above then
      row:SetPoint("TOPLEFT", above, "BOTTOMLEFT", 0, 0)
      row:SetPoint("TOPRIGHT", above, "BOTTOMRIGHT", 0, 0)
    else
      row:SetPoint("TOPLEFT", dd.list, "TOPLEFT", PAD, -PAD)
      row:SetPoint("TOPRIGHT", dd.list, "TOPRIGHT", -PAD, -PAD)
    end
    ui.DressRow(row)
    row.label = ui.MakeLabel(row, "small", "text")
    row.label:SetPoint("LEFT", row, "LEFT", 4, 0)
    row.label:SetPoint("RIGHT", row, "RIGHT", -4, 0)
    row.label:SetJustifyH("LEFT")
    row:SetScript("OnClick", function()
      local item = dd.items[i]
      dd:CloseList()
      if item and dd.onSelect then
        dd.onSelect(item.value, i)
      end
    end)
    dd.rows[i] = row
    return row
  end

  function dd.SetItems(self, items)
    self.items = items or {}
    -- The list's width first, then the rows' text fitted against the width a row really has.
    self.list:SetSize(opts.listWidth or self:GetWidth(), #self.items * ROW + 2 * PAD)
    for i = 1, #self.items do
      local row, item = Row(i), self.items[i]
      ui.Fit(row.label, item.text, row.label:GetWidth())
      ui.SetColor(row.label, item.checked and "accentSoft" or "text")
      row:Show()
    end
    for i = #self.items + 1, #self.rows do
      self.rows[i]:Hide()
    end
  end

  dd:SetScript("OnClick", function()
    if dd.list:IsShown() then
      dd:CloseList()
    else
      dd:OpenList()
    end
  end)

  -- The list is parented to the host, not to the control, so hiding the control on its own
  -- (a tab changing, a row being rebuilt) would leave the list hanging under nothing.
  dd:HookScript("OnHide", function()
    dd:CloseList()
  end)

  return dd
end

-- ---------------------------------------------------------------------------
-- Switch: a pill track and a round knob. On: a gold gradient, knob right. Off: dark, knob left.
-- ---------------------------------------------------------------------------

--   switch:SetChecked(flag), switch:GetChecked()
--   switch.onToggle = fn(checked)     after the player clicked (the client toggles first)
--   switch:SetEnabled(flag)           a disabled one is dimmed and takes no click
ui.SWITCH = { width = 34, height = 18, knob = 14, inset = 2 }

function ui.MakeSwitch(parent)
  local s = CreateFrame("CheckButton", nil, parent)
  s:SetSize(ui.SWITCH.width, ui.SWITCH.height)
  s.track = s:CreateTexture(nil, "BACKGROUND")
  s.track:SetTexture(ui.ART.pill)
  s.track:SetAllPoints(s)
  s.knob = s:CreateTexture(nil, "ARTWORK")
  s.knob:SetTexture(ui.ART.knob)
  s.knob:SetSize(ui.SWITCH.knob, ui.SWITCH.knob)
  s.hover = s:CreateTexture(nil, "HIGHLIGHT")
  s.hover:SetTexture(ui.ART.pill)
  s.hover:SetAllPoints(s)
  s.hover:SetBlendMode("ADD")
  SetRGB(s.hover.SetVertexColor, s.hover, T.C.accent, T.ALPHA.glow / 2)

  local function Paint()
    local on = s:GetChecked() and true or false
    s.knob:ClearAllPoints()
    if on then
      s.track:SetVertexColor(1, 1, 1, 1)
      ui.Gradient(s.track, "VERTICAL", T.C.switchOnLo, T.C.switchOnHi)
      s.knob:SetPoint("RIGHT", s, "RIGHT", -ui.SWITCH.inset, 0)
      SetRGB(s.knob.SetVertexColor, s.knob, T.C.text)
    else
      ui.Gradient(s.track, "VERTICAL", T.C.switchOff, T.C.switchOff)
      SetRGB(s.track.SetVertexColor, s.track, T.C.switchOff)
      s.knob:SetPoint("LEFT", s, "LEFT", ui.SWITCH.inset, 0)
      SetRGB(s.knob.SetVertexColor, s.knob, T.C.textDim)
    end
    s:SetAlpha(s:IsEnabled() and 1 or T.DIM.text)
  end

  -- The client's own methods, captured before they are wrapped. The client answers GetChecked
  -- with true or nil; the switch answers true or false.
  local setChecked, getChecked, enable, disable = s.SetChecked, s.GetChecked, s.Enable, s.Disable
  function s.SetChecked(self, flag)
    setChecked(self, flag and true or false)
    Paint()
  end
  function s.GetChecked(self)
    return getChecked(self) and true or false
  end
  function s.Enable(self)
    enable(self)
    Paint()
  end
  function s.Disable(self)
    disable(self)
    Paint()
  end
  function s.SetEnabled(self, flag)
    if flag then
      self:Enable()
    else
      self:Disable()
    end
  end
  s:SetScript("OnClick", function(self)
    Paint()
    if self.onToggle then
      self.onToggle(self:GetChecked())
    end
  end)
  s:SetChecked(false)
  return s
end

-- ---------------------------------------------------------------------------
-- Slider: a thin track, a round thumb. opts = { min, max, step, width }
-- ---------------------------------------------------------------------------

--   slider.onChange = fn(value)       the player moved it
--   slider:SetValueQuietly(value)     paint a saved value without reporting it
--   slider:SetEnabled(flag)
ui.SLIDER = { height = 14, track = 4, thumb = 12 }

function ui.MakeSlider(parent, opts)
  local s = CreateFrame("Slider", nil, parent)
  s:SetOrientation("HORIZONTAL")
  s:SetSize(opts.width, ui.SLIDER.height)
  s:SetMinMaxValues(opts.min, opts.max)
  s:SetValueStep(opts.step)
  s:SetObeyStepOnDrag(true)
  s.track = s:CreateTexture(nil, "BACKGROUND")
  s.track:SetTexture(ui.ART.pill)
  s.track:SetHeight(ui.SLIDER.track)
  s.track:SetPoint("LEFT", s, "LEFT", 0, 0)
  s.track:SetPoint("RIGHT", s, "RIGHT", 0, 0)
  SetRGB(s.track.SetVertexColor, s.track, T.C.switchOff)
  s.thumb = s:CreateTexture(nil, "ARTWORK")
  s.thumb:SetTexture(ui.ART.knob)
  s.thumb:SetSize(ui.SLIDER.thumb, ui.SLIDER.thumb)
  SetRGB(s.thumb.SetVertexColor, s.thumb, T.C.switchOnHi)
  s:SetThumbTexture(s.thumb)

  local quiet = false
  s:SetScript("OnValueChanged", function(self, value)
    if not quiet and self.onChange then
      self.onChange(value)
    end
  end)
  function s.SetValueQuietly(self, value)
    quiet = true
    self:SetValue(value)
    quiet = false
  end
  function s.SetEnabled(self, flag)
    if flag then
      self:Enable()
    else
      self:Disable()
    end
    self:SetAlpha(flag and 1 or T.DIM.text)
  end
  return s
end
