-- Guildion -- ui/guildtab.lua
-- The Guild tab: the guild roster export, on a tab of its own. Until 0.7.0 it was a button on
-- History, where a guild-wide action sat among one raid's actions. One section names the guild
-- and its size and says what the export holds and where it goes; Copy guild roster in the
-- footer reads the roster and opens the copy box (GM.strip.ExportGuild).
local _, GM = ...

GM.guildTab = { key = "guild", label = "Guild" }
local tab = GM.guildTab
local ui = GM.ui

tab.NO_GUILD = "You are not in a guild. Join one to export its roster."
tab.WHAT = "Copies every member's name, class, level, rank and public note. Officer notes are never read, and nothing is saved in the addon."

-- The section's heading: the guild's name, or a plain one outside a guild (or while the client
-- has not told us the name yet).
function tab.Heading()
  local name = IsInGuild() and GetGuildInfo("player")
  return name or "Guild roster"
end

-- "42 members, 7 online"; nil outside a guild or while the roster has not loaded (the client
-- counts 0 then, and "0 members" would be wrong rather than unknown).
function tab.Count()
  if not IsInGuild() then
    return nil
  end
  local total, online = GetNumGuildMembers()
  if not total or total <= 0 then
    return nil
  end
  local word = total == 1 and "member" or "members"
  return string.format("%d %s, %d online", total, word, online or 0)
end

-- Asks the server for a fresh roster so the count is current; GUILD_ROSTER_UPDATE repaints.
local function AskForRoster()
  if not IsInGuild() then
    return
  end
  if C_GuildInfo and C_GuildInfo.GuildRoster then
    pcall(C_GuildInfo.GuildRoster)
  elseif GuildRoster then
    pcall(GuildRoster)
  end
end

function tab.Build(panel)
  local s = ui.MakeSection(panel, tab.Heading())
  s:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, 0)
  s:SetPoint("TOPRIGHT", panel, "TOPRIGHT", 0, 0)
  s.count = s:Add(ui.MakeNote(s, "", "text"))
  s.what = s:Add(ui.MakeNote(s, tab.WHAT))
  s.paste = s:Add(ui.MakeNote(s, GM.strip.PASTE_GUILD))
  tab.section = s
  panel:SetScript("OnShow", function()
    AskForRoster()
    tab.Layout()
  end)
end

-- The heading and the count follow the guild; a note with nothing to say is hidden, and a
-- section skips a hidden row.
local function Fill()
  local s = tab.section
  s:SetTitle(tab.Heading())
  local inGuild = IsInGuild()
  local count
  if inGuild then
    count = tab.Count()
  else
    count = tab.NO_GUILD
  end
  s.count:SetText(count or "")
  s.count:SetShown(count ~= nil)
  ui.SetColor(s.count.text, inGuild and "text" or "desc")
  s.what:SetShown(inGuild)
  s.paste:SetShown(inGuild)
end

function tab.Layout()
  local s = tab.section
  if not s then
    return
  end
  Fill()
  s:SetHeight(s:Layout())
end

function tab.Paint()
  tab.Layout()
end

tab.buttons = {
  {
    text = "Copy guild roster",
    kind = "primary",
    onClick = function()
      GM.strip.ExportGuild()
    end,
    enabled = function()
      return IsInGuild()
    end,
  },
}

-- Joining or leaving a guild changes what the tab says and whether the button can work; a
-- fresh roster changes the count.
GM.RegisterEvent("PLAYER_GUILD_UPDATE", function()
  GM.main.RequestPaint()
end)
GM.RegisterEvent("GUILD_ROSTER_UPDATE", function()
  if GM.main.active == tab.key then
    GM.main.RequestPaint()
  end
end)

GM.main.AddTab(tab)
