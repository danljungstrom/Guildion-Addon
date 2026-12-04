-- Guildion -- ui/layout.lua
-- Layout toolkit: GM.ui, colours, labels, measuring, Fit, FitButton, Flow, Stack. Every other
-- ui/ file builds on it; nothing here adds pixel offsets by hand. The toolkit as a whole:
-- Widget factories: a 1.15 port of the JinxCore UI toolkit (jinxaddons repo). Same ui.* names
-- and the same rules, rewritten for the modern client:
--   * the window and every widget are our own frames and art (ui/frame.lua, ui/art.lua): no
--     Blizzard template,
--   * layout is MEASURED: ui.Flow, ui.Stack, ui.Fit and ui.FitButton place things from the
--     widths the client reports; nothing here adds up pixel offsets by hand,
--   * every colour comes from ui/theme.lua,
--   * closures over the frame; scripts are (self, ...) handlers.
local _, GM = ...

GM.ui = {}
local ui = GM.ui
local T = GM.theme

local function SetRGB(setter, target, c, a)
  setter(target, c[1], c[2], c[3], a or 1)
end

-- ---------------------------------------------------------------------------
-- Labels and measuring
-- ---------------------------------------------------------------------------

-- A token the theme does not have raises where the typo is (ui/theme.lua): a fallback colour
-- would make it look like a choice.
function ui.SetColor(fs, token)
  SetRGB(fs.SetTextColor, fs, T.C[token or "text"])
end

-- A FontString with no font object throws on SetText in the game, and the caller's typo is
-- then reported from deep inside a repaint. Named here, where the key is.
local function Font(fontKey)
  local font = T.FONT[fontKey or "row"]
  assert(font, "no theme font named " .. tostring(fontKey))
  return font
end

function ui.MakeLabel(parent, fontKey, colorToken)
  local fs = parent:CreateFontString(nil, "OVERLAY", Font(fontKey))
  ui.SetColor(fs, colorToken or "text")
  -- Word wrap is on by default: a name too long for a 16 px row would run onto a second line
  -- and draw over the row below it. A boxed label is clipped instead, and ui.Fit cuts it.
  fs:SetWordWrap(false)
  return fs
end

-- One hidden FontString per theme font name, to measure text on without putting it on screen.
local ruler

local function RulerHost()
  if not ruler then
    ruler = CreateFrame("Frame", nil, UIParent)
    ruler:Hide()
    ruler.strings = {}
  end
  return ruler
end

local function RulerString(font)
  local host = RulerHost()
  local fs = host.strings[font]
  if not fs then
    fs = host:CreateFontString(nil, "OVERLAY", font)
    host.strings[font] = fs
  end
  return fs
end

-- The width `text` takes in a font, without putting it on screen: a column is as wide as the
-- widest thing it can hold ("2026-09-16 18:00"), measured, not guessed.
function ui.TextWidth(fontKey, text)
  local fs = RulerString(Font(fontKey))
  fs:SetText(text)
  return fs:GetStringWidth()
end

-- The height one line of a font takes: a caption over a column of rows.
function ui.TextHeight(fontKey)
  local fs = RulerString(Font(fontKey))
  fs:SetText("Hg")
  return fs:GetStringHeight()
end

-- The one borrowed string the fallback below measures on.
local probe

-- The width the text on `fs` would take with nothing bounding it. GetStringWidth answers with
-- the BOX for a label whose width is pinned (SetWidth, or anchors on both sides), so a boxed
-- label asked that way always reads as fitting and is never cut.
local function Unbounded(fs)
  if fs.GetUnboundedStringWidth then
    return fs:GetUnboundedStringWidth()
  end
  -- A client without it: the same text in the same font on the probe, which has no box.
  -- GetFontObject answers with a font OBJECT, so it goes to SetFontObject; CreateFontString
  -- wants a NAME, and the object it would take as one leaves a label with no font at all.
  -- One probe, made once and borrowed by every font: never a widget per measurement.
  if not probe then
    probe = RulerHost():CreateFontString(nil, "OVERLAY", Font())
  end
  probe:SetFontObject(fs:GetFontObject())
  probe:SetText(fs:GetText())
  return probe:GetStringWidth()
end

-- How many bytes the escape starting at `i` takes, and whether a colour is open after it
-- (nil: unchanged). The client draws "|" followed by one of cTHr as a code and never as text.
local function EscapeStep(text, i)
  local code = string.sub(text, i + 1, i + 1)
  if code == "|" then
    return 2, nil -- "||" is ONE drawn pipe: a cut between the two shows a stray code
  end
  if code == "c" then
    return 10, true -- "|cffRRGGBB"
  end
  if code == "r" then
    return 2, false
  end
  if code == "T" then
    -- "|Ttexture:size|t", an inline icon.
    local stop = string.find(text, "|t", i + 2, true)
    return stop and (stop + 2 - i) or (#text + 1 - i), nil
  end
  if code == "H" then
    -- "|Hitem:...|h[Name]|h": the whole link is one unit. A cut anywhere inside it leaves a
    -- hyperlink the client draws as its raw codes.
    local stop = string.find(text, "|h", i + 2, true)
    stop = stop and string.find(text, "|h", stop + 2, true)
    return stop and (stop + 2 - i) or (#text + 1 - i), nil
  end
  return 1, nil
end

-- Byte offsets where `text` may be cut, each with whether a colour code is still open there.
-- A cut never lands inside a UTF-8 sequence or inside an escape: half of either is garbage
-- on screen.
local function SafeCuts(text)
  local cuts, opens = { 0 }, { false }
  local i, open = 1, false
  while i <= #text do
    local step = 1
    local byte = string.byte(text, i)
    if byte == 124 then -- "|"
      local opened
      step, opened = EscapeStep(text, i)
      if opened ~= nil then
        open = opened
      end
    elseif byte >= 240 then
      step = 4
    elseif byte >= 224 then
      step = 3
    elseif byte >= 192 then
      step = 2
    end
    i = i + step
    cuts[#cuts + 1] = i - 1
    opens[#opens + 1] = open
  end
  return cuts, opens
end

-- Puts `text` on `fs`, ending it in "..." when it is wider than `width` pixels. Returns the
-- string shown and whether it was cut. A width of 0 or less (nothing measured yet) leaves
-- the text whole rather than trimming it to nothing.
function ui.Fit(fs, text, width)
  text = text or ""
  fs:SetText(text)
  if not width or width <= 0 or Unbounded(fs) <= width then
    return text, false
  end
  local cuts, opens = SafeCuts(text)
  -- Prefix widths only grow with the cut, so the longest prefix that fits is a binary search.
  local lo, hi, shown = 1, #cuts - 1, ""
  while lo <= hi do
    local mid = math.floor((lo + hi) / 2)
    local try = string.sub(text, 1, cuts[mid]) .. "..." .. (opens[mid] and "|r" or "")
    fs:SetText(try)
    if Unbounded(fs) <= width then
      shown, lo = try, mid + 1
    else
      hi = mid - 1
    end
  end
  fs:SetText(shown)
  return shown, true
end

-- Sizes `button` to its label: the measured text plus opts.pad (default the button's own pad,
-- else 16), kept between opts.min and opts.max. A label too long for opts.max is cut inside the
-- button. Returns the width, so a row can go on from it.
function ui.FitButton(button, text, opts)
  opts = opts or {}
  local pad = opts.pad or button.pad or 16
  button:SetText(text or "")
  local width = Unbounded(button.label) + pad
  if opts.max and width > opts.max then
    ui.Fit(button.label, text, opts.max - pad)
    width = opts.max
  end
  if opts.min and width < opts.min then
    width = opts.min
  end
  button:SetWidth(width)
  return width
end

-- ---------------------------------------------------------------------------
-- Flow and Stack: offsets are consequences of measured sizes
-- ---------------------------------------------------------------------------

-- A row across `parent`. opts: left and right insets (default 0), gap between widgets
-- (default 4), y offset (default 0), middle = true to centre the row's widgets vertically
-- instead of hanging them from the parent's top edge.
--   flow:Add(widget [, width])       next from the left; width defaults to the widget's own
--   flow:AddRight(widget [, width])  next from the right
--   flow:Fill(widget [, minWidth])   everything between the two; false when less than
--                                    minWidth is left, and the widget is then unanchored
--   flow:Width()                     what AddRight took, without the last gap
-- Layout only: a Flow never shows or hides anything. Run it again after a resize.
function ui.Flow(parent, opts)
  opts = opts or {}
  local flow = { x = opts.left or 0, right = opts.right or 0, gap = opts.gap or 4, y = opts.y or 0 }
  local leftPoint = opts.middle and "LEFT" or "TOPLEFT"
  local rightPoint = opts.middle and "RIGHT" or "TOPRIGHT"

  -- How much of the row `widget` takes. A width the caller asked for is a BOX and is applied;
  -- without one, a label is left alone and only measured: SetWidth would pin it to the text it
  -- happens to hold now, and the next run of this row would place its neighbours against that
  -- old string. Rounded up, so a half pixel of text never lands under the widget beside it.
  local function Advance(widget, width)
    if width then
      widget:SetWidth(width)
      return width
    end
    if widget:GetObjectType() == "FontString" then
      return math.ceil(Unbounded(widget))
    end
    width = widget:GetWidth()
    widget:SetWidth(width)
    return width
  end

  function flow.Add(self, widget, width)
    widget:ClearAllPoints()
    widget:SetPoint(leftPoint, parent, leftPoint, self.x, self.y)
    self.x = self.x + Advance(widget, width) + self.gap
    return widget
  end

  function flow.AddRight(self, widget, width)
    widget:ClearAllPoints()
    widget:SetPoint(rightPoint, parent, rightPoint, -self.right, self.y)
    self.right = self.right + Advance(widget, width) + self.gap
    return widget
  end

  -- How much of the row AddRight took, from the right inset to the last widget's left edge.
  function flow.Width(self)
    return math.max(0, self.right - (opts.right or 0) - self.gap)
  end

  function flow.Fill(self, widget, minWidth)
    widget:ClearAllPoints()
    if parent:GetWidth() - self.x - self.right < (minWidth or 1) then
      return false
    end
    widget:SetPoint(leftPoint, parent, leftPoint, self.x, self.y)
    widget:SetPoint(rightPoint, parent, rightPoint, -self.right, self.y)
    return true
  end

  return flow
end

-- A column down `parent`. opts: top, left, right insets (default 0), gap (default 6).
--   stack:Add(widget, height [, stretch])   under the last one; stretch = true also pins
--                                            the right edge, else the widget keeps its width
--   stack:Height(bottom)                     what the column needs, plus a bottom inset
function ui.Stack(parent, opts)
  opts = opts or {}
  local stack = { y = opts.top or 0, left = opts.left or 0, right = opts.right or 0, gap = opts.gap or 6, used = false }

  function stack.Add(self, widget, height, stretch)
    widget:ClearAllPoints()
    widget:SetPoint("TOPLEFT", parent, "TOPLEFT", self.left, -self.y)
    if stretch then
      widget:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -self.right, -self.y)
    end
    widget:SetHeight(height)
    self.y = self.y + height + self.gap
    self.used = true
    return widget
  end

  function stack.Height(self, bottom)
    return self.y - (self.used and self.gap or 0) + (bottom or 0)
  end

  return stack
end
-- A template's parts and its mixin's methods are plain fields of the frame table, and a client
-- may lack any of them: rawget asks for one without going through the widget's methods.
local function Part(frame, key)
  return frame and rawget(frame, key) or nil
end

-- Helpers the other toolkit files share (each file is its own chunk, so locals do not cross).
ui.private = { SetRGB = SetRGB, Font = Font, Unbounded = Unbounded, Part = Part }
