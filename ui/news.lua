-- Guildion -- ui/news.lua
-- What's New: this version's notes in a popup, shown once per version a few seconds after
-- login (never in combat: it waits for PLAYER_REGEN_ENABLED), when the welcome is not due.
-- Closing it by any means marks the version seen (db newsSeen). Settings > About opens it any
-- time.
local _, GM = ...

GM.news = {}
local news = GM.news
local ui = GM.ui

news.NAME = "GuildionNews"
news.DELAY = 4 -- seconds after login
news.WIDTH = 500

-- Newest first. `tab` names the tab a line's Open button goes to.
news.NOTES = {
  {
    version = "0.8.0",
    items = {
      { text = "Sync now for the Guildion sync app", tab = "settings" },
    },
  },
  {
    version = "0.7.0",
    items = {
      { text = "A new window: banner, tabs on top, our own art" },
      { text = "The guild roster export has its own Guild tab", tab = "guild" },
      { text = "Settings is the gear tab, in four sections", tab = "settings" },
      { text = "Switches apply the moment you flip them", tab = "settings" },
      { text = "Scale the window with the grip in its corner" },
      { text = "Window opacity in Settings, Interface", tab = "settings" },
      { text = "The minimap coin is centred and round" },
      { text = "An entry in the minimap's AddOns menu, where there is one" },
      { text = "This note, once per version" },
      { text = "A short welcome on a first install" },
    },
  },
}
-- CHANGELOG bullets of the newest version that get no line of their own (version_test counts
-- bullets minus this against the items). 0.8.0: the outbox and the quiet roster read are
-- invisible, so the one Sync now line covers all three bullets.
news.FOLDED = 2

local function Parts(version)
  local parts = {}
  for n in string.gmatch(version or "", "%d+") do
    parts[#parts + 1] = tonumber(n)
  end
  return parts
end

-- Whether version a is newer than b ("" is older than everything).
function news.Newer(a, b)
  local pa, pb = Parts(a), Parts(b)
  for i = 1, math.max(#pa, #pb) do
    local x, y = pa[i] or 0, pb[i] or 0
    if x ~= y then
      return x > y
    end
  end
  return false
end

function news.Notes()
  return news.NOTES[1]
end

-- Whether the first-run welcome comes first. ui/welcome.lua owns the rule once it exists;
-- until then (and in a build without it) the same rule, inline.
function news.WelcomeDue()
  if GM.welcome then
    return GM.welcome.Due()
  end
  return not GM.db.Setting("welcomeSeen") and #GM.session.All() == 0
end

function news.Due()
  if GM.db.locked or news.WelcomeDue() then
    return false
  end
  return news.Newer(GM.version, GM.db.Setting("newsSeen"))
end

function news.MarkSeen()
  GM.db.SetSetting("newsSeen", GM.version)
end

local function Build()
  local notes = news.Notes()
  local lineH = ui.BUTTON.height + 4
  local f = ui.MakePopup(news.NAME, { title = "What's new in " .. GM.version, width = news.WIDTH, height = ui.POPUP.banner + 2 * ui.WINDOW.inset + #notes.items * lineH + ui.BUTTON.height + 12 })
  f.lines = {}
  local stack = ui.Stack(f.body, { top = 8, gap = 4 })
  for _, item in ipairs(notes.items) do
    local line = CreateFrame("Frame", nil, f.body)
    line.item = item
    line.dot = line:CreateTexture(nil, "ARTWORK")
    line.dot:SetTexture(ui.ART.knob)
    line.dot:SetSize(6, 6)
    line.dot:SetPoint("LEFT", line, "LEFT", 2, 0)
    line.dot:SetVertexColor(GM.theme.C.head[1], GM.theme.C.head[2], GM.theme.C.head[3], 1)
    line.text = ui.MakeLabel(line, "row", "text")
    line.text:SetPoint("LEFT", line.dot, "RIGHT", 8, 0)
    line.text:SetJustifyH("LEFT")
    if item.tab then
      line.open = ui.MakePanelButton(line, "quiet")
      ui.FitButton(line.open, "Open")
      line.open:SetPoint("RIGHT", line, "RIGHT", 0, 0)
      line.open:SetScript("OnClick", function()
        f:Hide()
        GM.main.Reveal(item.tab)
      end)
    end
    stack:Add(line, ui.BUTTON.height, true)
    f.lines[#f.lines + 1] = line
  end
  f.done = ui.MakePanelButton(f.body, "primary")
  ui.FitButton(f.done, "Close")
  f.done:SetPoint("BOTTOMRIGHT", f.body, "BOTTOMRIGHT", 0, 0)
  f.done:SetScript("OnClick", function()
    f:Hide()
  end)
  f:HookScript("OnHide", news.MarkSeen)
  f:HookScript("OnShow", function()
    for _, line in ipairs(f.lines) do
      local room = news.WIDTH - 2 * ui.WINDOW.inset - 16 - (line.open and line.open:GetWidth() + 8 or 0)
      ui.Fit(line.text, line.item.text, room)
    end
  end)
  return f
end

function news.Show()
  news.frame = news.frame or Build()
  news.frame:Show()
end

-- The login scheduler: after the first PLAYER_ENTERING_WORLD, wait DELAY seconds; in combat,
-- wait for it to end. Only once a session (a /reload logs in again and asks again).
local pending = false

-- The welcome goes first on a first install; What's New otherwise.
local function Try()
  local show
  if GM.welcome and GM.welcome.Due() then
    show = GM.welcome.Show
  elseif news.Due() then
    show = news.Show
  else
    return
  end
  if InCombatLockdown() then
    pending = true
    return
  end
  pending = false
  show()
end

GM.RegisterEvent("PLAYER_ENTERING_WORLD", function()
  if news.scheduled then
    return
  end
  news.scheduled = true
  C_Timer.After(news.DELAY, Try)
end)

GM.RegisterEvent("PLAYER_REGEN_ENABLED", function()
  if pending then
    Try()
  end
end)
