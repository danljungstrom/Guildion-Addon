-- Guildion -- ui/welcome.lua
-- The first-run welcome: three pages in a popup, shown once on a first install (no saved
-- sessions, welcomeSeen unset) after the login delay and never in combat (ui/news.lua's
-- scheduler shows it instead of What's New). Skip, Back, Next "n / 3", Done opens the window.
-- Closing it by any means marks it seen, and this version's news with it.
local _, GM = ...

GM.welcome = {}
local welcome = GM.welcome
local ui = GM.ui

welcome.NAME = "GuildionWelcome"
welcome.WIDTH, welcome.HEIGHT = 460, 300

local function Pages()
  return {
    { title = "What Guildion records", text = "While you raid it records attendance, pulls and loot, in the game only. It never talks to the internet: you copy the log out yourself." },
    { title = "Recording", text = "It starts by itself when you enter a raid. Turn that off here or in Settings, and start it from the minimap button's menu instead.", switch = true },
    { title = "Exporting", text = "When the raid ends, copy the log from the window's footer. " .. GM.strip.PASTE_RAID },
  }
end

function welcome.Due()
  if GM.db.locked or GM.db.Setting("welcomeSeen") then
    return false
  end
  return #GM.session.All() == 0
end

function welcome.MarkSeen()
  GM.db.SetSetting("welcomeSeen", true)
  GM.news.MarkSeen()
end

local function Paint(f)
  local page = f.pages[f.page]
  f.title:SetText(page.title)
  f.pageText:SetText(page.text)
  f.counter:SetText(f.page .. " / " .. #f.pages)
  f.back:SetShown(f.page > 1)
  ui.FitButton(f.next, f.page == #f.pages and "Done" or "Next")
  f.autoRecord:SetShown(page.switch == true)
  if page.switch then
    f.autoRecord:Refresh()
  end
end

local function Build()
  local f = ui.MakePopup(welcome.NAME, { title = "", width = welcome.WIDTH, height = welcome.HEIGHT })
  f.pages, f.page = Pages(), 1
  f.pageText = ui.MakeLabel(f.body, "row", "text")
  f.pageText:SetWordWrap(true)
  f.pageText:SetJustifyH("LEFT")
  f.pageText:SetJustifyV("TOP")
  f.pageText:SetPoint("TOPLEFT", f.body, "TOPLEFT", 0, -10)
  f.pageText:SetPoint("TOPRIGHT", f.body, "TOPRIGHT", 0, -10)
  f.pageText:SetHeight(4 * ui.TextHeight("row") + 6)
  f.autoRecord = ui.MakeSwitchRow(f.body, {
    label = "Record automatically in a raid",
    get = function()
      return GM.db.Setting("autoRecord")
    end,
    set = function(value)
      if GM.db.SetSetting("autoRecord", value) then
        GM.session.Evaluate()
      end
    end,
  })
  f.autoRecord:SetPoint("TOPLEFT", f.pageText, "BOTTOMLEFT", 0, -8)
  f.autoRecord:SetPoint("TOPRIGHT", f.pageText, "BOTTOMRIGHT", 0, -8)
  f.autoRecord:Layout()

  f.skip = ui.MakePanelButton(f.body, "quiet")
  ui.FitButton(f.skip, "Skip")
  f.back = ui.MakePanelButton(f.body, "quiet")
  ui.FitButton(f.back, "Back")
  f.next = ui.MakePanelButton(f.body, "primary")
  ui.FitButton(f.next, "Next")
  f.counter = ui.MakeLabel(f.body, "small", "textDim")
  f.skip:SetPoint("BOTTOMLEFT", f.body, "BOTTOMLEFT", 0, 0)
  f.next:SetPoint("BOTTOMRIGHT", f.body, "BOTTOMRIGHT", 0, 0)
  f.back:SetPoint("RIGHT", f.next, "LEFT", -8, 0)
  f.counter:SetPoint("RIGHT", f.back, "LEFT", -12, 0)

  f.skip:SetScript("OnClick", function()
    f:Hide()
  end)
  f.back:SetScript("OnClick", function()
    f.page = math.max(1, f.page - 1)
    Paint(f)
  end)
  f.next:SetScript("OnClick", function()
    if f.page == #f.pages then
      f:Hide()
      GM.main.Show()
      return
    end
    f.page = f.page + 1
    Paint(f)
  end)
  f:HookScript("OnHide", welcome.MarkSeen)
  return f
end

function welcome.Show()
  welcome.frame = welcome.frame or Build()
  welcome.frame.page = 1
  Paint(welcome.frame)
  welcome.frame:Show()
end
