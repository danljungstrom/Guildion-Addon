-- Guildion -- ui/art.lua
-- The addon's own textures (drawn by addon/tools/media/build.mjs, never hand-edited) and the
-- helpers that put them on screen: ui.Nine, a tintable 9-slice; ui.Gradient, a gradient with
-- the older API and a flat tint as fallbacks; ui.Background, the registry the window opacity
-- setting fades (backgrounds only: never text, icons or the edge ring).
local _, GM = ...
local ui = GM.ui

-- GM.name, not "Guildion": a test build is the folder GuildionDev (addon/tools/deploy.sh).
local MEDIA = [[Interface\AddOns\]] .. GM.name .. [[\media\]]
ui.ART = {
  coin = MEDIA .. "coin",
  coinLarge = MEDIA .. "coin128",
  round = MEDIA .. [[ui\round]],
  ring = MEDIA .. [[ui\ring]],
  glow = MEDIA .. [[ui\glow]],
  hover = MEDIA .. [[ui\hover]], -- 9-slice: the rounded glow under the mouse
  pill = MEDIA .. [[ui\pill]],
  knob = MEDIA .. [[ui\knob]],
  grip = MEDIA .. [[ui\grip]],
  gear = MEDIA .. [[ui\gear]],
  white = [[Interface\Buttons\WHITE8X8]],
}

-- A 9-slice's corner on screen, per kind; the file is 32 px with 12 px corners.
ui.NINE = { window = 12, section = 8, control = 6 }
ui.NINE_SLICE = { size = 32, corner = 12 }

local PARTS = { "tl", "tr", "bl", "br", "top", "left", "middle", "right", "bottom" }

local nineMethods = {}

function nineMethods.SetColor(self, c, alpha)
  self.color = { c[1], c[2], c[3], alpha or 1 }
  for _, tex in ipairs(self.list) do
    tex:SetVertexColor(c[1], c[2], c[3], alpha or 1)
  end
end

function nineMethods.SetAlpha(self, alpha)
  self.alpha = alpha
  for _, tex in ipairs(self.list) do
    tex:SetAlpha(alpha)
  end
end

function nineMethods.SetShown(self, shown)
  for _, tex in ipairs(self.list) do
    tex:SetShown(shown)
  end
end

-- Drops the bottom row (a tab sits on its line): the bottom corners and edge go, the sides and
-- middle run square down to the parent's bottom. The dropped parts leave .list, so SetColor,
-- SetAlpha and SetShown never bring them back.
function nineMethods.OpenBottom(self)
  local c = ui.NINE[self.kind]
  for _, key in ipairs({ "bl", "bottom", "br" }) do
    self[key]:Hide()
  end
  local kept = {}
  for _, tex in ipairs(self.list) do
    if tex ~= self.bl and tex ~= self.bottom and tex ~= self.br then
      kept[#kept + 1] = tex
    end
  end
  self.list = kept
  local p = self.parent
  self.left:ClearAllPoints()
  self.left:SetPoint("TOPLEFT", self.tl, "BOTTOMLEFT", 0, 0)
  self.left:SetPoint("BOTTOMRIGHT", p, "BOTTOMLEFT", c, 0)
  self.right:ClearAllPoints()
  self.right:SetPoint("TOPLEFT", self.tr, "BOTTOMLEFT", 0, 0)
  self.right:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", 0, 0)
  self.middle:ClearAllPoints()
  self.middle:SetPoint("TOPLEFT", self.tl, "BOTTOMRIGHT", 0, 0)
  self.middle:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -c, 0)
  return self
end

function nineMethods.IsShown(self)
  return self.list[1]:IsShown()
end

function nineMethods.SetBlendMode(self, mode)
  for _, tex in ipairs(self.list) do
    tex:SetBlendMode(mode)
  end
end

-- ui.Nine(parent, kind, file [, layer [, sublevel]]): nine textures over the whole of parent,
-- the corners kept at ui.NINE[kind], the edges and middle stretched. Returns a table with the
-- parts by name (tl, top, middle, ...), .list in PARTS order, and SetColor / SetAlpha /
-- SetShown / SetBlendMode over all nine.
function ui.Nine(parent, kind, file, layer, sublevel)
  local c = ui.NINE[kind]
  local s = ui.NINE_SLICE.corner / ui.NINE_SLICE.size
  local nine = setmetatable({ list = {}, kind = kind, alpha = 1, parent = parent }, { __index = nineMethods })
  local coords = {
    tl = { 0, s, 0, s }, tr = { 1 - s, 1, 0, s }, bl = { 0, s, 1 - s, 1 }, br = { 1 - s, 1, 1 - s, 1 },
    top = { s, 1 - s, 0, s }, bottom = { s, 1 - s, 1 - s, 1 },
    left = { 0, s, s, 1 - s }, right = { 1 - s, 1, s, 1 - s }, middle = { s, 1 - s, s, 1 - s },
  }
  for _, key in ipairs(PARTS) do
    local tex = parent:CreateTexture(nil, layer or "BACKGROUND", nil, sublevel or 0)
    tex:SetTexture(ui.ART[file or "round"])
    tex:SetTexCoord(coords[key][1], coords[key][2], coords[key][3], coords[key][4])
    nine[key] = tex
    nine.list[#nine.list + 1] = tex
  end
  for _, key in ipairs({ "tl", "tr", "bl", "br" }) do
    nine[key]:SetSize(c, c)
  end
  nine.tl:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
  nine.tr:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, 0)
  nine.bl:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 0, 0)
  nine.br:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 0)
  local function Between(tex, a, aPoint, b, bPoint)
    tex:SetPoint("TOPLEFT", a, aPoint, 0, 0)
    tex:SetPoint("BOTTOMRIGHT", b, bPoint, 0, 0)
  end
  Between(nine.top, nine.tl, "TOPRIGHT", nine.tr, "BOTTOMLEFT")
  Between(nine.bottom, nine.bl, "TOPRIGHT", nine.br, "BOTTOMLEFT")
  Between(nine.left, nine.tl, "BOTTOMLEFT", nine.bl, "TOPRIGHT")
  Between(nine.right, nine.tr, "BOTTOMLEFT", nine.br, "TOPRIGHT")
  Between(nine.middle, nine.tl, "BOTTOMRIGHT", nine.br, "TOPLEFT")
  return nine
end

-- ui.Gradient(texture, orientation, from, to [, fromAlpha [, toAlpha]]): `from` is the left
-- (HORIZONTAL) or bottom (VERTICAL) end. Colour objects on a current client; the eight-number
-- SetGradientAlpha on an older one; a flat tint (the average alpha) when neither works.
-- Returns which it used: "gradient", "alpha" or "flat".
function ui.Gradient(tex, orientation, from, to, fromAlpha, toAlpha)
  fromAlpha, toAlpha = fromAlpha or 1, toAlpha or 1
  if CreateColor then
    local ok = pcall(tex.SetGradient, tex, orientation,
      CreateColor(from[1], from[2], from[3], fromAlpha), CreateColor(to[1], to[2], to[3], toAlpha))
    if ok then
      return "gradient"
    end
  end
  if tex.SetGradientAlpha then
    tex:SetGradientAlpha(orientation, from[1], from[2], from[3], fromAlpha, to[1], to[2], to[3], toAlpha)
    return "alpha"
  end
  tex:SetVertexColor(from[1], from[2], from[3], (fromAlpha + toAlpha) / 2)
  return "flat"
end

-- The backgrounds the window opacity setting fades. Weak keys: a background that goes away
-- (a /reload builds new ones) leaves the registry with it.
local backgrounds = setmetatable({}, { __mode = "k" })
local opacity = 1

-- Registers `surface` (a texture or a ui.Nine) as a background, sets it to the current
-- opacity and returns it.
function ui.Background(surface)
  backgrounds[surface] = true
  surface:SetAlpha(opacity)
  return surface
end

function ui.SetOpacity(alpha)
  opacity = alpha
  for surface in pairs(backgrounds) do
    surface:SetAlpha(alpha)
  end
end
