-- Guildion -- ui/frame.lua
-- The window: our own frame and art (no Blizzard template). A warm near-black rounded body,
-- a 1 px gold ring drawn over the content, an ADD corner glow, a 58 px banner with the coin, the
-- title and the subtitle, a close button. Moved by the banner; sized on the right and bottom
-- edges; scaled 0.6 to 1.4 by the grip in the bottom-right corner, the top-left corner held.
-- The saved point is TOPLEFT of UIParent's TOPLEFT, snapped to whole physical pixels on
-- placement and after every drag, so 1 px lines never shimmer. ui.MakePopup is the same frame,
-- smaller, for What's New and the welcome.
-- A second window that opens over this one takes a higher strata, not a higher level: two
-- windows in one strata interleave, and one window's text shows through the other's fill.
local _, GM = ...
local ui = GM.ui
local T = GM.theme
local SetRGB = ui.private.SetRGB

-- banner: its height; coin: its size and TOPLEFT offset; close: width, height and TOPRIGHT
-- offset; fade: the banner's melt into the body; block: the banner's dark block before the
-- bronze wash; glow: a corner glow's size; inset: content in from the window's edges; grip:
-- the scale grip; edge: the sizing handles' thickness.
ui.WINDOW = {
  banner = 58, coin = 38, coinX = 12, coinY = -10, titleGap = 10, close = { 26, 22, -12, -12 },
  fade = 14, block = 200, glow = 160, inset = 16, grip = 16, edge = 6,
}
ui.POPUP = { banner = 52, coin = 32, coinX = 14, coinY = -10 }
ui.SCALE = { min = 0.6, max = 1.4 }

function ui.ClampScale(scale)
  return GM.util.Clamp(math.floor(scale * 100 + 0.5) / 100, ui.SCALE.min, ui.SCALE.max)
end

-- The scale after dragging the grip `dx` screen units right on a window `width` screen units
-- wide at `scale`: proportional, so the corner follows the mouse.
function ui.ScaleForDrag(scale, width, dx)
  return ui.ClampScale(scale * (width + dx) / width)
end

-- One physical pixel in `frame`'s own units: the UI is 768 units tall at effective scale 1.
function ui.PixelUnit(frame)
  local physicalHeight = GetPhysicalScreenSize and select(2, GetPhysicalScreenSize())
  if not physicalHeight or physicalHeight <= 0 then
    physicalHeight = 768
  end
  return 768 / physicalHeight / frame:GetEffectiveScale()
end

function ui.PixelSnap(value, unit)
  return math.floor(value / unit + 0.5) * unit
end

-- Frames named in UISpecialFrames are hidden by Esc. Listed once, however often a window of
-- this name is built.
local function ListForEscape(name)
  for i = 1, #UISpecialFrames do
    if UISpecialFrames[i] == name then
      return
    end
  end
  tinsert(UISpecialFrames, name)
end

-- The frame both kinds share: body, ring, corner glow, Esc.
local function Shell(name, strata)
  assert(name, "a window needs a name: Esc closes windows by their global name")
  local f = CreateFrame("Frame", name, UIParent)
  f:SetFrameStrata(strata)
  f:SetToplevel(true)
  f:SetClampedToScreen(true)
  f:SetMovable(true)
  -- Our saved variables keep the place; the client's layout cache must not, or it would put a
  -- named window back on top of ours at the next login.
  if f.SetDontSavePosition then
    f:SetDontSavePosition(true)
  end
  f:EnableMouse(true)
  f.inset = ui.WINDOW.inset
  f.fill = ui.Background(ui.Nine(f, "window", "round", "BACKGROUND"))
  f.fill:SetColor(T.C.body, 1)
  -- One corner glow, bottom right. A top-left one would sit under the opaque banner and show
  -- only where it reached past it: a stray smudge between the tabs.
  f.glowBottom = f:CreateTexture(nil, "BACKGROUND", nil, 4)
  f.glowBottom:SetTexture(ui.ART.glow)
  f.glowBottom:SetBlendMode("ADD")
  f.glowBottom:SetSize(ui.WINDOW.glow, ui.WINDOW.glow)
  SetRGB(f.glowBottom.SetVertexColor, f.glowBottom, T.C.accent, T.ALPHA.cornerGlow)
  f.glowBottom:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
  -- The ring is on a frame of its own over everything the window holds, so no content
  -- covers the 1 px edge. It takes no mouse.
  f.edge = CreateFrame("Frame", nil, f)
  f.edge:SetAllPoints(f)
  f.edge:SetFrameLevel(f:GetFrameLevel() + 20)
  f.ring = ui.Nine(f.edge, "window", "ring", "OVERLAY")
  f.ring:SetColor(T.C.edge, T.ALPHA.edge)
  ListForEscape(name)
  return f
end

local function Banner(f, height, coinSize, coinX, coinY, coinFile)
  local b = CreateFrame("Frame", nil, f)
  b:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  b:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
  b:SetHeight(height)
  -- The base: rounded top corners like the body's, square at the bottom (the bottom corner
  -- slices read the file's middle), the dark block's colour on the left, bronze on the right.
  b.base = ui.Background(ui.Nine(b, "window", "round", "BACKGROUND", 1))
  local s = ui.NINE_SLICE.corner / ui.NINE_SLICE.size
  for _, part in ipairs({ "bl", "br", "bottom" }) do
    b.base[part]:SetTexCoord(s, 1 - s, s, 1 - s)
  end
  b.base:SetColor(T.C.bannerDark, 1)
  for _, part in ipairs({ "tr", "right", "br" }) do
    SetRGB(b.base[part].SetVertexColor, b.base[part], T.C.bannerBronze)
  end
  -- The wash: from the end of the dark block to the right corner, dark into bronze.
  f.wash = ui.Background(b:CreateTexture(nil, "BACKGROUND", nil, 2))
  f.wash:SetTexture(ui.ART.white)
  f.wash:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -ui.NINE.window, 0)
  ui.Gradient(f.wash, "HORIZONTAL", T.C.bannerDark, T.C.bannerBronze)
  -- The fade: the banner's last 14 px melt into the body.
  f.fade = ui.Background(b:CreateTexture(nil, "BACKGROUND", nil, 3))
  f.fade:SetTexture(ui.ART.white)
  f.fade:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 0, 0)
  f.fade:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 0, 0)
  f.fade:SetHeight(ui.WINDOW.fade)
  ui.Gradient(f.fade, "VERTICAL", T.C.body, T.C.body, 1, 0)
  f.coin = b:CreateTexture(nil, "ARTWORK")
  f.coin:SetTexture(coinFile)
  f.coin:SetSize(coinSize, coinSize)
  f.coin:SetPoint("TOPLEFT", b, "TOPLEFT", coinX, coinY)
  -- Moved by the banner.
  b:EnableMouse(true)
  b:RegisterForDrag("LeftButton")
  b:SetScript("OnDragStart", function()
    f:StartMoving()
  end)
  f.banner = b
  return b
end

local function CloseButton(f)
  local close = ui.MakeButton(f.banner, "quiet")
  local c = ui.WINDOW.close
  close:SetSize(c[1], c[2])
  close:SetPoint("TOPRIGHT", f.banner, "TOPRIGHT", c[3], c[4])
  close:SetText("\195\151") -- U+00D7, the multiplication sign
  close:SetScript("OnClick", function()
    f:Hide()
  end)
  f.close = close
end

-- After a resize: the wash starts where the dark block ends (half the window at most), and
-- the title and subtitle are cut to the room left of the close button.
local function LayoutBanner(f)
  f.wash:ClearAllPoints()
  f.wash:SetPoint("TOPLEFT", f.banner, "TOPLEFT", math.min(ui.WINDOW.block, f:GetWidth() / 2), 0)
  f.wash:SetPoint("BOTTOMRIGHT", f.banner, "BOTTOMRIGHT", -ui.NINE.window, 0)
  local closeLeft, titleLeft = f.close:GetLeft(), f.title:GetLeft()
  if not closeLeft or not titleLeft then
    return
  end
  local room = closeLeft - titleLeft - 8
  ui.Fit(f.title, f.titleText, room)
  if f.subtitle then
    ui.Fit(f.subtitle, f.subtitleText, room)
  end
end

-- opts = { title, subtitle, width, height, minW, minH, onMoved(point), onResized(w, h),
--          onScaled(scale) }
--   f:Place(saved)          saved = db.Window(): width, height, point (or nil), scale (or nil)
--   f:SetWindowScale(scale) clamped, the top-left corner held
--   f.banner, f.coin, f.title, f.subtitle, f.close, f.scaler, f.sizeRight, f.sizeBottom
-- Content hangs off f.banner (below it) and the window's own edges (f.inset in from them).
function ui.MakeWindow(name, opts)
  opts = opts or {}
  local f = Shell(name, "DIALOG")
  f:SetSize(opts.width or 600, opts.height or 460)
  f:SetPoint("CENTER")
  local minW, minH = opts.minW or 200, opts.minH or 120
  Banner(f, ui.WINDOW.banner, ui.WINDOW.coin, ui.WINDOW.coinX, ui.WINDOW.coinY, ui.ART.coinLarge)
  CloseButton(f)

  f.titleText = opts.title or name
  f.title = ui.MakeLabel(f.banner, "title", "title")
  f.title:SetPoint("TOPLEFT", f.coin, "TOPRIGHT", ui.WINDOW.titleGap, -2)
  f.title:SetText(f.titleText)
  f.subtitleText = opts.subtitle or "RAID LOG FOR THE GUILDION APP"
  f.subtitle = ui.MakeLabel(f.banner, "caption", "desc")
  f.subtitle:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -4)
  f.subtitle:SetText(f.subtitleText)

  local function Clamped(width, height)
    local scale = f:GetScale()
    return GM.util.Clamp(width, minW, UIParent:GetWidth() / scale), GM.util.Clamp(height, minH, UIParent:GetHeight() / scale)
  end

  -- The window's top-left corner as a TOPLEFT/TOPLEFT offset in its own units, snapped.
  local function Corner()
    local unit = ui.PixelUnit(f)
    local ratio = UIParent:GetEffectiveScale() / f:GetEffectiveScale()
    return ui.PixelSnap(f:GetLeft(), unit), ui.PixelSnap(f:GetTop() - UIParent:GetTop() * ratio, unit)
  end

  local function Anchor(x, y)
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", UIParent, "TOPLEFT", x, y)
  end

  -- After a drag, a resize or a scale: the client has re-anchored the window to a point of its
  -- choosing, so it goes back to its top-left corner, on a whole pixel, and that is saved.
  local function Moved()
    f:StopMovingOrSizing()
    if not f.SetDontSavePosition then
      f:SetUserPlaced(false)
    end
    local x, y = Corner()
    Anchor(x, y)
    if opts.onMoved then
      opts.onMoved({ "TOPLEFT", "TOPLEFT", x, y })
    end
  end
  f.banner:SetScript("OnDragStop", Moved)

  function f.Place(self, saved)
    self:SetScale(ui.ClampScale(saved.scale or 1))
    self:SetSize(Clamped(saved.width, saved.height))
    self:ClearAllPoints()
    if saved.point then
      local unit = ui.PixelUnit(self)
      self:SetPoint(saved.point[1], UIParent, saved.point[2], ui.PixelSnap(saved.point[3], unit), ui.PixelSnap(saved.point[4], unit))
    else
      self:SetPoint("CENTER")
    end
  end

  -- `scale` with the top-left corner at (x, y) as it was at scale `from`: the offsets scale by
  -- from / scale, so the corner stays where it is on screen.
  local function ScaleFrom(scale, from, x, y)
    if scale == f:GetScale() then
      return
    end
    f:SetScale(scale)
    local unit = ui.PixelUnit(f)
    Anchor(ui.PixelSnap(x * from / scale, unit), ui.PixelSnap(y * from / scale, unit))
  end

  function f.SetWindowScale(self, scale)
    local x, y = Corner()
    ScaleFrom(ui.ClampScale(scale), self:GetScale(), x, y)
  end

  -- The scale grip.
  local scaler = CreateFrame("Button", nil, f)
  scaler:SetSize(ui.WINDOW.grip, ui.WINDOW.grip)
  scaler:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -4, 4)
  scaler:SetFrameLevel(f:GetFrameLevel() + 21)
  scaler.icon = scaler:CreateTexture(nil, "ARTWORK")
  scaler.icon:SetTexture(ui.ART.grip)
  scaler.icon:SetAllPoints(scaler)
  SetRGB(scaler.icon.SetVertexColor, scaler.icon, T.C.chrome)
  scaler.hover = scaler:CreateTexture(nil, "HIGHLIGHT")
  scaler.hover:SetTexture(ui.ART.grip)
  scaler.hover:SetAllPoints(scaler)
  scaler.hover:SetBlendMode("ADD")
  -- The drag scales from where it started (scale, cursor, corner), never from the last frame's
  -- snapped corner, so rounding cannot creep. It ends on mouse up, when the button is found up
  -- (released over another frame) or when the window hides; each saves what it reached.
  local function StopScaling()
    if not scaler.from then
      return
    end
    scaler:SetScript("OnUpdate", nil)
    scaler.from = nil
    Moved()
    if opts.onScaled then
      opts.onScaled(f:GetScale())
    end
  end
  scaler:SetScript("OnMouseDown", function(self)
    local cursor = GetCursorPosition()
    local x, y = Corner()
    self.from = { cursor = cursor, scale = f:GetScale(), width = f:GetWidth() * f:GetEffectiveScale(), x = x, y = y }
    self:SetScript("OnUpdate", function()
      if IsMouseButtonDown and not IsMouseButtonDown("LeftButton") then
        StopScaling()
        return
      end
      local from = self.from
      ScaleFrom(ui.ScaleForDrag(from.scale, from.width, GetCursorPosition() - from.cursor), from.scale, from.x, from.y)
    end)
  end)
  scaler:SetScript("OnMouseUp", StopScaling)
  f.scaler = scaler
  f:HookScript("OnHide", function()
    StopScaling()
    f:StopMovingOrSizing()
  end)

  -- Width and height: thin handles on the right and bottom edges, under the banner and clear
  -- of the grip. SetResizeBounds replaced SetMinResize (patch 10.0, and the Classic clients
  -- built since); with neither, the size is still clamped on mouse up.
  f:SetResizable(true)
  if f.SetResizeBounds then
    f:SetResizeBounds(minW, minH)
  elseif f.SetMinResize then
    f:SetMinResize(minW, minH)
  end
  local function Sizer(point)
    local h = CreateFrame("Frame", nil, f)
    h:SetFrameLevel(f:GetFrameLevel() + 21)
    h:EnableMouse(true)
    h:SetScript("OnMouseDown", function()
      f:StartSizing(point)
    end)
    h:SetScript("OnMouseUp", function()
      Moved()
      local width, height = Clamped(f:GetWidth(), f:GetHeight())
      f:SetSize(width, height)
      if opts.onResized then
        opts.onResized(width, height)
      end
    end)
    return h
  end
  f.sizeRight = Sizer("RIGHT")
  f.sizeRight:SetWidth(ui.WINDOW.edge)
  f.sizeRight:SetPoint("TOPRIGHT", f.banner, "BOTTOMRIGHT", 0, 0)
  f.sizeRight:SetPoint("BOTTOMRIGHT", scaler, "TOPRIGHT", 4, 0)
  f.sizeBottom = Sizer("BOTTOM")
  f.sizeBottom:SetHeight(ui.WINDOW.edge)
  f.sizeBottom:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", ui.NINE.window, 0)
  f.sizeBottom:SetPoint("BOTTOMRIGHT", scaler, "BOTTOMLEFT", 0, -4)

  LayoutBanner(f)
  f:HookScript("OnSizeChanged", function()
    LayoutBanner(f)
  end)
  f:Hide()
  return f
end

-- A smaller window of the same frame: a 52 px banner with a 32 px coin and a head-role title,
-- the close button, Esc. opts = { title, width, height }. f.body is the room under the banner.
function ui.MakePopup(name, opts)
  local f = Shell(name, "FULLSCREEN")
  f:SetSize(opts.width, opts.height)
  f:SetPoint("CENTER")
  Banner(f, ui.POPUP.banner, ui.POPUP.coin, ui.POPUP.coinX, ui.POPUP.coinY, ui.ART.coin)
  CloseButton(f)
  f.titleText = opts.title or ""
  f.title = ui.MakeLabel(f.banner, "head", "title")
  f.title:SetPoint("LEFT", f.coin, "RIGHT", ui.WINDOW.titleGap, 0)
  f.title:SetText(f.titleText)
  f.banner:SetScript("OnDragStop", function()
    f:StopMovingOrSizing()
  end)
  f.body = CreateFrame("Frame", nil, f)
  f.body:SetPoint("TOPLEFT", f.banner, "BOTTOMLEFT", ui.WINDOW.inset, 0)
  f.body:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -ui.WINDOW.inset, ui.WINDOW.inset)
  LayoutBanner(f)
  f:HookScript("OnSizeChanged", function()
    LayoutBanner(f)
  end)
  f:Hide()
  return f
end
