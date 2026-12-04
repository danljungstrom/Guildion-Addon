-- Guildion -- ui/lists.lua
-- Wells, rows and scroll lists.
local _, GM = ...
local ui = GM.ui
local T = GM.theme
local SetRGB = ui.private.SetRGB

-- ---------------------------------------------------------------------------
-- Well: a recessed panel
-- ---------------------------------------------------------------------------
-- A column header over a list's well: its height and the gap under it. A tab without a header
-- starts its panel this far down too, so the panel does not jump when the tab changes.
ui.HEADER_H, ui.HEADER_GAP = 14, 2

-- A well: the recess a list or a panel sits in, our rounded fill and a dim ring.
function ui.MakeWell(parent)
  local well = CreateFrame("Frame", nil, parent)
  well.fill = ui.Nine(well, "control", "round", "BACKGROUND")
  well.fill:SetColor(T.C.well, 1)
  well.ring = ui.Nine(well, "control", "ring", "BORDER")
  well.ring:SetColor(T.C.chromeDim, 1)
  return well
end

-- A slim vertical scroll bar: a 4 px pill track and thumb. The caller hides it when nothing
-- scrolls and sets its range.
ui.SCROLLBAR = { width = 4, thumb = 24 }

function ui.MakeScrollBar(parent)
  local bar = CreateFrame("Slider", nil, parent)
  bar:SetOrientation("VERTICAL")
  bar:SetWidth(ui.SCROLLBAR.width)
  bar:SetValueStep(1)
  bar:SetObeyStepOnDrag(true)
  local track = bar:CreateTexture(nil, "BACKGROUND")
  track:SetTexture(ui.ART.pill)
  track:SetAllPoints(bar)
  SetRGB(track.SetVertexColor, track, T.C.well)
  local thumb = bar:CreateTexture(nil, "OVERLAY")
  thumb:SetTexture(ui.ART.pill)
  thumb:SetSize(ui.SCROLLBAR.width, ui.SCROLLBAR.thumb)
  SetRGB(thumb.SetVertexColor, thumb, T.C.chrome)
  bar:SetThumbTexture(thumb)
  bar.track, bar.thumb = track, thumb
  return bar
end

-- ---------------------------------------------------------------------------
-- Rows: hover and selection, as two different things
-- ---------------------------------------------------------------------------

-- Hover is a texture in the HIGHLIGHT layer, which the client shows only while the mouse is
-- over the row: no OnEnter / OnLeave to collide with the row's own scripts. It is a flat
-- rowHover fill, blended additively. Selection is a separate fill under the text that
-- row:SetSelected(flag) toggles: persistent, and visibly not the hover.
-- opts.zebra = the row's POOL index: even rows get the faint rowAlt fill and every row a
-- hairline along its bottom edge, so a dense table reads in lines. Keyed on the pool position,
-- not on the data: the stripes are furniture and must not move when the list scrolls.
function ui.DressRow(row, opts)
  opts = opts or {}
  row.hover = row:CreateTexture(nil, "HIGHLIGHT")
  row.hover:SetAllPoints(row)
  SetRGB(row.hover.SetColorTexture, row.hover, T.C.rowHover)
  row.hover:SetBlendMode("ADD")

  if opts.zebra then
    if opts.zebra % 2 == 0 then
      row.alt = row:CreateTexture(nil, "BACKGROUND")
      row.alt:SetAllPoints(row)
      SetRGB(row.alt.SetColorTexture, row.alt, T.C.rowAlt)
    end
    row.line = row:CreateTexture(nil, "BACKGROUND", nil, 1)
    row.line:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 0)
    row.line:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", 0, 0)
    row.line:SetHeight(1)
    SetRGB(row.line.SetColorTexture, row.line, T.C.hairline)
  end

  -- BORDER, the layer above BACKGROUND: the selection must draw over the zebra stripe.
  row.selection = row:CreateTexture(nil, "BORDER")
  row.selection:SetAllPoints(row)
  SetRGB(row.selection.SetColorTexture, row.selection, T.C.rowSelect, T.ALPHA.rowSelect)
  row.selection:Hide()

  function row.SetSelected(self, flag)
    self.selection:SetShown(flag and true or false)
  end

  return row
end

-- ---------------------------------------------------------------------------
-- Scroll list: a well of pooled rows, our own wheel offset and a plain slider
-- ---------------------------------------------------------------------------

-- Deliberately not FauxScrollFrameTemplate: that template brings Blizzard's gold scroll bar
-- into one of our windows. A list is an offset into the data, and the slider and the wheel both
-- just move it.
-- opts = { rowHeight (default 16), pad (default 4), emptyText,
--          buildRow = fn(parent, poolIndex) -> row,   a Button; give it ui.DressRow
--          fillRow = fn(row, item, dataIndex) }
--   list:SetItems(items)   new data; the offset is kept, and pulled back into range
--   list:Paint()           rows for the height there is now; call it after a resize
--   list:ScrollTo(index)   brings that data index into view
--   list.well              the frame to anchor; list.rows, list.bar, list.empty, list.pool
function ui.MakeScrollList(parent, opts)
  local rowHeight, pad = opts.rowHeight or 16, opts.pad or 4
  local list = { items = {}, offset = 0, pool = {} }

  list.well = ui.MakeWell(parent)
  list.bar = ui.MakeScrollBar(list.well)
  list.bar:SetPoint("TOPRIGHT", list.well, "TOPRIGHT", -pad, -pad)
  list.bar:SetPoint("BOTTOMRIGHT", list.well, "BOTTOMRIGHT", -pad, pad)

  -- The rows end where the bar begins: anchored to it, not to a sum of its width and insets.
  list.rows = CreateFrame("Frame", nil, list.well)
  list.rows:SetPoint("TOPLEFT", list.well, "TOPLEFT", pad, -pad)
  list.rows:SetPoint("BOTTOMRIGHT", list.bar, "BOTTOMLEFT", -2, 0)

  list.empty = ui.MakeLabel(list.rows, "small", "textDim")
  list.empty:SetPoint("LEFT", list.rows, "LEFT", 4, 0)
  list.empty:SetPoint("RIGHT", list.rows, "RIGHT", -4, 0)
  list.empty:SetJustifyH("CENTER")
  -- Wraps on a narrow window: the hint is a sentence, and a cut sentence loses its end.
  list.empty:SetWordWrap(true)
  list.empty:SetHeight(ui.TextHeight("small") * 4)
  list.empty:SetText(opts.emptyText or "")

  local function Row(i)
    local row = list.pool[i]
    if row then
      return row
    end
    row = opts.buildRow(list.rows, i)
    row:SetHeight(rowHeight)
    local above = list.pool[i - 1]
    if above then
      row:SetPoint("TOPLEFT", above, "BOTTOMLEFT", 0, 0)
      row:SetPoint("TOPRIGHT", above, "BOTTOMRIGHT", 0, 0)
    else
      row:SetPoint("TOPLEFT", list.rows, "TOPLEFT", 0, 0)
      row:SetPoint("TOPRIGHT", list.rows, "TOPRIGHT", 0, 0)
    end
    list.pool[i] = row
    return row
  end

  local painting = false

  function list.Paint(self)
    local visible = math.max(0, math.floor(self.rows:GetHeight() / rowHeight))
    local maxOffset = math.max(0, #self.items - visible)
    self.offset = GM.util.Clamp(self.offset, 0, maxOffset)
    for i = 1, math.max(visible, #self.pool) do
      local item = i <= visible and self.items[self.offset + i] or nil
      if item then
        local row = Row(i)
        opts.fillRow(row, item, self.offset + i)
        row:Show()
      elseif self.pool[i] then
        self.pool[i]:Hide()
      end
    end
    -- Moving the slider to match must not come back here as a scroll.
    painting = true
    self.bar:SetMinMaxValues(0, maxOffset)
    self.bar:SetValue(self.offset)
    self.bar:SetShown(maxOffset > 0)
    painting = false
    self.empty:SetShown(#self.items == 0)
  end

  function list.SetItems(self, items)
    self.items = items or {}
    self:Paint()
  end

  function list.ScrollTo(self, index)
    local visible = math.max(1, math.floor(self.rows:GetHeight() / rowHeight))
    if index <= self.offset then
      self.offset = index - 1
    elseif index > self.offset + visible then
      self.offset = index - visible
    end
    self:Paint()
  end

  list.bar:SetScript("OnValueChanged", function(_, value)
    if painting then
      return
    end
    list.offset = math.floor(value + 0.5)
    list:Paint()
  end)

  -- Three rows per notch. The rows do not take the wheel themselves, so it reaches the well.
  list.well:EnableMouseWheel(true)
  list.well:SetScript("OnMouseWheel", function(_, delta)
    list.bar:SetValue(list.offset - delta * 3)
  end)

  return list
end
