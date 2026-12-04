-- Guildion -- ui/main.lua
-- The main window: our own frame (ui/frame.lua), the tabs across the top under the banner
-- (Raid, Log, History; Settings is the gear at the far right), the footer with the active tab's
-- buttons on the left and the version and recording mark on the right, the status line above
-- the footer, and the hooks the rest of ui/ builds into. It knows no tab by name but the two it opens on (main.DefaultTab): every view
-- registers itself with main.AddTab, ui/strip.lua builds the footer through main.OnBuild. The window is built on first use: a player who never opens
-- it pays nothing for it.
--
-- ui/ reads sessions only through record/session.lua's API and hears about changes through
-- session.OnChange. No recorder ever calls into ui/.
local _, GM = ...

GM.main = {}
local main = GM.main
local ui = GM.ui
local T = GM.theme

main.NAME = "GuildionWindow"
-- 360 high is the smallest the Raid tab's eight full groups fit under the 58 px banner, the
-- tabs and the 44 px footer (raid_test measures it); 500 wide the narrowest the History tab's
-- columns fit at the 12 px row font (sessions_test).
main.MIN_W, main.MIN_H = 500, 360
-- Short enough to fit the status line at the smallest window: a line cut off in the middle is
-- the one line the player must not miss. main_test measures it.
main.LOCKED = "Saved data is from a newer version of the addon. Update it."

main.tabs = {} -- in AddTab order
main.active = nil -- the chosen tab's key

local builders, painters, layouts = {}, {}, {}
local status = { text = "", token = "textDim" }

-- tab = { key, label, Build = fn(panel), Paint = fn(), Layout = fn() or nil,
--         Select = fn(sessionId) or nil, buttons = { spec, ... } or nil }
-- label is the name on the tab's top tab (Settings is the gear and shows none).
-- Build runs once, when the window is built; Paint whenever the tab is on screen and something
-- changed; Layout after a resize; Select when main.Reveal names a session. `buttons` are the
-- tab's actions in the footer; ui/strip.lua describes a spec.
function main.AddTab(tab)
  main.tabs[#main.tabs + 1] = tab
end

-- fn(window) runs once when the window is built, after the tabs. For parts of the window
-- that are not a tab (the footer strip).
function main.OnBuild(fn)
  builders[#builders + 1] = fn
end

-- fn() runs on every paint, after the active tab's own Paint.
function main.OnPaint(fn)
  painters[#painters + 1] = fn
end

-- fn() runs after a resize, after the tabs' own Layout.
function main.OnLayout(fn)
  layouts[#layouts + 1] = fn
end

local function Tab(key)
  for i = 1, #main.tabs do
    if main.tabs[i].key == key then
      return main.tabs[i]
    end
  end
  return nil
end

-- The chosen tab's table, or nil before the window was first shown.
function main.ActiveTab()
  return Tab(main.active)
end

local function Each(list)
  for i = 1, #list do
    list[i]()
  end
end

-- The line above the footer: what just happened, or what to do next. token is a theme
-- colour (default textDim; "loss" for a refusal). While the saved data is locked the line is
-- taken: the player must not miss why nothing works.
function main.SetStatus(text, token)
  status.text, status.token = text or "", token or "textDim"
  main.Paint()
end

-- What the status line says now, whatever put it there. ui/strip.lua asks before taking its
-- own line away, so it never wipes something that happened since.
function main.StatusText()
  return status.text
end

local function PaintStatus(f)
  local text, token = status.text, status.token
  if GM.db.locked then
    text, token = main.LOCKED, "loss"
  end
  ui.SetColor(f.status, token)
  ui.Fit(f.status, text, f.status:GetWidth())
end

local function PaintMeta(f)
  local recording = GM.session.Current() and true or false
  f.version:SetText("v" .. GM.version)
  f.mark:SetShown(recording)
  f.recording:SetShown(recording)
  f.metaFlow()
end

local ticking = false
local ArmTicker

-- A recording has clocks on screen (the session's length, the pull in progress), so the
-- window repaints once a second while it is open and a session is. No session, no timer.
local function Tick()
  ticking = false
  if not main.frame:IsShown() then
    return
  end
  main.Paint()
end

function ArmTicker()
  if ticking or not GM.session.Current() then
    return
  end
  ticking = true
  C_Timer.After(1, Tick)
end

function main.Paint()
  local f = main.frame
  if not f or not f:IsShown() then
    return
  end
  PaintMeta(f)
  PaintStatus(f)
  local tab = Tab(main.active)
  if tab and tab.Paint then
    tab.Paint()
  end
  Each(painters)
  ArmTicker()
end

local pending = false

-- session.OnChange fires on every roster event. The window notes that something changed and
-- repaints once, on the next frame; hidden, it does not even do that.
function main.RequestPaint()
  if pending or not main.frame or not main.frame:IsShown() then
    return
  end
  pending = true
  C_Timer.After(0, function()
    pending = false
    main.Paint()
  end)
end

function main.Layout()
  if main.frame then
    main.frame.tabs:Layout()
  end
  for i = 1, #main.tabs do
    if main.tabs[i].Layout then
      main.tabs[i].Layout()
    end
  end
  Each(layouts)
  main.Paint()
end

function main.SetTab(key)
  if not Tab(key) then
    return
  end
  local changed = main.active ~= key
  main.active = key
  for i = 1, #main.tabs do
    local tab = main.tabs[i]
    if tab.panel then
      tab.panel:SetShown(tab.key == key)
    end
  end
  main.frame.tabs:Select(key)
  if changed then
    status.text, status.token = "", "textDim"
  end
  main.Paint()
end

-- The tabs across the top, under the banner. Settings, when registered, is the gear at the
-- far right; the rest are text tabs in the order they were added.
local function BuildTabs(f)
  local text, gear = {}, nil
  for i = 1, #main.tabs do
    local tab = main.tabs[i]
    if tab.key == "settings" then
      gear = tab.key
    else
      text[#text + 1] = { key = tab.key, text = tab.label }
    end
  end
  f.tabs = ui.MakeTopTabs(f, {
    tabs = text,
    gear = gear,
    onSelect = function(key)
      main.SetTab(key)
    end,
  })
  f.tabs:SetPoint("TOPLEFT", f.banner, "BOTTOMLEFT", f.inset, 0)
  f.tabs:SetPoint("TOPRIGHT", f.banner, "BOTTOMRIGHT", -f.inset, 0)
  for i = 1, #main.tabs do
    local tab = main.tabs[i]
    tab.button = f.tabs.byKey[tab.key]
    tab.panel = CreateFrame("Frame", nil, f.body)
    tab.panel:SetAllPoints(f.body)
    tab.panel:Hide()
    tab.Build(tab.panel)
  end
  f.tabs:Layout()
end

-- The footer's right end: the version, then (while a session records) the green mark and the
-- word; laid from the right, and the box is as wide as what it holds. No separator and a 4 px
-- gap: at the minimum width a tab's footer buttons need all the rest of the footer.
local function BuildMeta(f)
  f.meta = CreateFrame("Frame", nil, f.footerBar)
  f.meta:SetPoint("TOPRIGHT", f.footerBar, "TOPRIGHT", -(f.inset + ui.WINDOW.grip), 0)
  f.meta:SetPoint("BOTTOMRIGHT", f.footerBar, "BOTTOMRIGHT", -(f.inset + ui.WINDOW.grip), 0)
  f.version = ui.MakeLabel(f.meta, "small", "textDim")
  f.mark = f.meta:CreateTexture(nil, "ARTWORK")
  f.mark:SetTexture(ui.ART.knob)
  f.mark:SetSize(8, 8)
  f.mark:SetVertexColor(T.C.profit[1], T.C.profit[2], T.C.profit[3], 1)
  f.recording = ui.MakeLabel(f.meta, "small", "profit")
  f.recording:SetText("recording")
  function f.metaFlow()
    local flow = ui.Flow(f.meta, { middle = true, gap = 4 })
    for _, piece in ipairs({ f.recording, f.mark }) do
      if piece:IsShown() then
        flow:AddRight(piece, piece == f.mark and 8 or nil)
      end
    end
    flow:AddRight(f.version)
    f.meta:SetWidth(flow:Width())
  end
  f.metaFlow()
end

local function Build()
  local f = ui.MakeWindow(main.NAME, {
    title = "Guildion",
    minW = main.MIN_W,
    minH = main.MIN_H,
    onMoved = function(point)
      GM.db.SaveWindow({ point = point })
    end,
    onResized = function(width, height)
      GM.db.SaveWindow({ width = width, height = height })
    end,
    onScaled = function(scale)
      GM.db.SaveWindow({ scale = scale })
    end,
  })
  f:Place(GM.db.Window())

  -- Bottom up: the footer bar on the window's bottom edge (the active tab's buttons on the
  -- left in f.footer, the version and the recording mark on the right), the status line on
  -- it, and the body between the tabs and the status line. Every piece hangs off its
  -- neighbour, so a resize needs no arithmetic. The meta stops short of the scale grip.
  f.footerBar = CreateFrame("Frame", nil, f)
  f.footerBar:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
  f.footerBar:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
  f.footerBar:SetHeight(44)
  f.footerLine = f.footerBar:CreateTexture(nil, "BORDER")
  f.footerLine:SetTexture(ui.ART.white)
  f.footerLine:SetHeight(1)
  f.footerLine:SetPoint("TOPLEFT", f.footerBar, "TOPLEFT", f.inset, 0)
  f.footerLine:SetPoint("TOPRIGHT", f.footerBar, "TOPRIGHT", -f.inset, 0)
  f.footerLine:SetVertexColor(T.C.edge[1], T.C.edge[2], T.C.edge[3], T.ALPHA.sectionRing)
  BuildMeta(f)

  f.footer = CreateFrame("Frame", nil, f.footerBar)
  f.footer:SetPoint("LEFT", f.footerBar, "LEFT", f.inset, 0)
  f.footer:SetPoint("RIGHT", f.meta, "LEFT", -8, 0)
  f.footer:SetHeight(ui.BUTTON.height)
  f.status = ui.MakeLabel(f, "small", "textDim")
  f.status:SetPoint("BOTTOMLEFT", f.footerBar, "TOPLEFT", f.inset + 2, 5)
  f.status:SetPoint("BOTTOMRIGHT", f.footerBar, "TOPRIGHT", -f.inset - 2, 5)
  f.status:SetJustifyH("LEFT")
  f.body = CreateFrame("Frame", nil, f)
  BuildTabs(f)
  f.body:SetPoint("TOPLEFT", f.tabs, "BOTTOMLEFT", 0, -8)
  f.body:SetPoint("BOTTOMRIGHT", f.status, "TOPRIGHT", 2, 5)
  for i = 1, #builders do
    builders[i](f)
  end
  -- After every background of the window and its tabs registered.
  ui.SetOpacity(GM.db.Setting("windowOpacity"))

  f:HookScript("OnSizeChanged", main.Layout)
  f:HookScript("OnShow", main.Paint)
  -- The status line says what just happened. Nothing just happened when the window comes back,
  -- so it does not come back with it. (After the builders: the strip clears its own line first.)
  f:HookScript("OnHide", function()
    status.text, status.token = "", "textDim"
  end)
  return f
end

-- The tab the window opens on: Raid while a session records, else History; the first tab
-- when this build has neither (the shell's own tests use stand-in tabs).
function main.DefaultTab()
  local want = GM.session.Current() and "raid" or "history"
  if Tab(want) then
    return want
  end
  return main.tabs[1] and main.tabs[1].key
end

-- The window is published only once Build ran to the end: a tab that throws halfway would
-- otherwise leave a shell on main.frame that every later /gc shows and every export writes
-- into. Nothing beats the next attempt building it again.
function main.Show()
  local f = main.frame
  if not f then
    f = Build()
    main.frame = f
  end
  -- Every opening starts on the live view while there is one, else on History. Show on a window
  -- already open changes nothing.
  if not f:IsShown() and main.tabs[1] then
    main.SetTab(main.DefaultTab())
  end
  f:Show()
end

function main.Toggle()
  if main.frame and main.frame:IsShown() then
    main.frame:Hide()
    return
  end
  main.Show()
end

-- Opens the window on a tab and, when the tab can, on one session.
function main.Reveal(key, sessionId)
  main.Show()
  main.SetTab(key)
  local tab = Tab(key)
  if tab and tab.Select and sessionId then
    tab.Select(sessionId)
  end
end

-- Settings > Interface > Reset: the default size, centred, scale 1. Place applies the scale.
function main.ResetWindow()
  local default = GM.db.DEFAULTS.window
  GM.db.SaveWindow({ point = false, width = default.width, height = default.height, scale = 1 })
  if main.frame then
    main.frame:Place(GM.db.Window())
  end
end

GM.session.OnChange(function()
  main.RequestPaint()
end)
