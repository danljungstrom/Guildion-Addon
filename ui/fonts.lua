-- Guildion -- ui/fonts.lua
-- The font roles of the addon's look (spec section 2). Each role is one font object, made once
-- with CreateFont and named GuildionFont<Role>; a FontString takes it by name like the client's
-- own. A file the client cannot load (SetFont answers false, or the font holds no file after)
-- falls back to the role's client font, so the addon never shows a blank label. The fallbacks
-- are kept in GM.fonts.fellBack for /gc debug.
local _, GM = ...
local T = GM.theme

GM.fonts = {}
local fonts = GM.fonts

local DIR = [[Interface\AddOns\]] .. GM.name .. [[\media\fonts\]]
fonts.FILES = {
  decorative = DIR .. "CinzelDecorative-Bold.ttf",
  cinzel = DIR .. "Cinzel-Regular.ttf",
  marcellus = DIR .. "Marcellus-Regular.ttf",
}

-- size in UI units, face from FILES, fallback: the client font a role becomes if its file does
-- not load. `client = true` would skip our file on purpose (a role whose glyph coverage is not
-- ours). `name` shows player and realm names: Marcellus covers every Latin-1 Supplement and
-- Latin Extended-A letter except U+017F (long s), which is archaic and cannot occur in a WoW
-- character name, so the glyph check exempts it and names stay in Marcellus.
fonts.ROLES = {
  title = { face = "decorative", size = 18, fallback = "GameFontNormalHuge" },
  tab = { face = "cinzel", size = 11, fallback = "GameFontNormal" },
  head = { face = "cinzel", size = 13, fallback = "GameFontNormal" },
  caption = { face = "cinzel", size = 10, fallback = "GameFontNormalSmall" },
  row = { face = "marcellus", size = 12, fallback = "GameFontHighlight" },
  desc = { face = "marcellus", size = 10.5, fallback = "GameFontHighlightSmall" },
  button = { face = "marcellus", size = 12, fallback = "GameFontNormal" },
  small = { face = "marcellus", size = 11, fallback = "GameFontNormalSmall" },
  name = { face = "marcellus", size = 11, fallback = "GameFontHighlightSmall" },
}

fonts.fellBack = {}

local function ObjectName(role)
  return "GuildionFont" .. role:gsub("^%l", string.upper)
end

local function Build(role, spec)
  local name = ObjectName(role)
  local font = _G[name] or CreateFont(name)
  local loaded = false
  if not spec.client then
    loaded = font:SetFont(fonts.FILES[spec.face], spec.size, "") ~= false and font:GetFont() ~= nil
  end
  if not loaded then
    font:SetFontObject(spec.fallback)
    if not spec.client then
      fonts.fellBack[#fonts.fellBack + 1] = role
    end
  end
  font:SetShadowColor(0, 0, 0, 0.8)
  font:SetShadowOffset(1, -1)
  T.FONT[role] = name
end

function fonts.Load()
  fonts.fellBack = {}
  local roles = {}
  for role in pairs(fonts.ROLES) do
    roles[#roles + 1] = role
  end
  table.sort(roles) -- a stable order, so fellBack reads the same every run
  for _, role in ipairs(roles) do
    Build(role, fonts.ROLES[role])
  end
end

-- At file load, not on ADDON_LOADED: the views read T.FONT when they build, and a /reload runs
-- every file again.
fonts.Load()
