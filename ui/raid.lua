-- Guildion -- ui/raid.lua
-- The Raid tab: who is here. While a session records, a header (where, how long, kills and
-- drops, and how many are here, away, offline and gone) over the eight raid groups laid out as
-- the client's raid frames lay them out, one slot per player with its state; a tooltip on a slot
-- tells that player's evening. With nothing recording, the inset panel that says so, and Start.
-- Everything is read from the stored session (record/roster.lua writes it), so a /reload shows
-- the same grid.
local _, GM = ...

GM.raidTab = { key = "raid", label = "Raid" }
local tab = GM.raidTab
local ui = GM.ui
local util = GM.util
local T = GM.theme

tab.IDLE = "Not recording."
-- What starts a recording, which depends on the "Record automatically in a raid" setting.
tab.IDLE_HINT = "Starts when your raid group enters a raid, or press Start."
tab.IDLE_HINT_MANUAL = "Automatic recording is off. Press Start to record."
tab.STARTED = "Recording started."
tab.MARK_HINT = "Mark kill and Mark wipe work while a pull is running."
tab.NO_INSTANCE = "No instance yet"
tab.GROUPS, tab.SLOTS, tab.COLUMNS = 8, 5, 4

-- A state's colour in the header's counts and on a slot's tag.
tab.TOKEN = { here = "profit", away = "warning", offline = "loss", left = "textDim", late = "textDim" }

-- Measured layout: the gaps are fixed, the slot height is what the panel has room for, never
-- more than SLOT_MAX (the raid frames' row) and never less than SLOT_MIN.
local HEADER_H, HEADER_GAP, ROW_GAP, COL_GAP = 16, 4, 4, 4
local SLOT_MAX, SLOT_MIN, SLOT_PAD = 16, 12, 3

local SEP = " · "

local function List(t)
  if type(t) ~= "table" then
    return {}
  end
  return t
end

-- ---------------------------------------------------------------------------
-- What the tab says, as plain values: what the tests read
-- ---------------------------------------------------------------------------

local function FirstPullStart(s)
  local first = List(s.encounters)[1]
  return first and tonumber(first.start) or nil
end

-- Per player index: { state = "here" | "away" | "offline" | "left", joined, late }. A player
-- with no open presence row has left; an open absence row names how a member is not here.
-- Late is derived, never stored: the first join after the first pull began.
function tab.States(s)
  local out = {}
  local presence, absence = List(s.presence), List(s.absence)
  for i = 1, #presence do
    local row = presence[i]
    local st = out[row.p] or { state = "left", joined = row.from }
    st.joined = math.min(st.joined, row.from)
    if not row.to then
      st.state = "here"
    end
    out[row.p] = st
  end
  for i = 1, #absence do
    local row = absence[i]
    local st = out[row.p]
    if st and not row.to and st.state == "here" then
      st.state = row.kind
    end
  end
  local firstPull = FirstPullStart(s)
  for _, st in pairs(out) do
    st.late = firstPull ~= nil and st.joined > firstPull
  end
  return out
end

-- { here, away, offline, left }: how many players are in each state.
function tab.Counts(states)
  local counts = { here = 0, away = 0, offline = 0, left = 0 }
  for _, st in pairs(states) do
    counts[st.state] = counts[st.state] + 1
  end
  return counts
end

-- The header's right half: every count, 0 included, so the line keeps its shape.
function tab.CountsText(counts)
  local parts = {}
  for _, state in ipairs({ "here", "away", "offline", "left" }) do
    parts[#parts + 1] = T.Colorize(counts[state] .. " " .. state, tab.TOKEN[state])
  end
  return table.concat(parts, T.Colorize(SEP, "textDim"))
end

-- The header's left half: where, in gold, then how long and how much, dim.
function tab.HeaderText(summary)
  local where = #summary.instances > 0 and table.concat(summary.instances, ", ") or tab.NO_INSTANCE
  local facts = table.concat({
    util.FormatDuration(summary.duration),
    util.Plural(summary.kills, "kill", "kills"),
    util.Plural(summary.loot, "drop", "drops"),
  }, SEP)
  return T.Colorize(where, "accent") .. "   " .. T.Colorize(facts, "textDim")
end

-- A slot's look for a player's state: the state, and the tag at its right or nil.
function tab.SlotState(st)
  if st.state == "here" then
    return "here", st.late and "late" or nil
  end
  return st.state, st.state
end

-- The groups as lists of player indexes, at most SLOTS each: GROUPS of them in a raid, one in a
-- party. A member sits in the group the client last put them in; one whose group is full (a
-- swap half done) takes the first free slot. A player who left keeps a slot in their last
-- group while one is free there, and is not shown otherwise: the header still counts them.
function tab.Grid(s, states, party)
  local count = party and 1 or tab.GROUPS
  local groups = {}
  for g = 1, count do
    groups[g] = {}
  end
  local seats = List(s.groups)
  local function GroupOf(p)
    if party then
      return 1
    end
    local g = tonumber(seats[p]) or 1
    return util.Clamp(math.floor(g), 1, count)
  end
  local function Seat(p, overflow)
    local own = groups[GroupOf(p)]
    if #own < tab.SLOTS then
      own[#own + 1] = p
      return
    end
    for g = 1, overflow and count or 0 do
      if #groups[g] < tab.SLOTS then
        groups[g][#groups[g] + 1] = p
        return
      end
    end
  end
  local players = #List(s.players)
  for p = 1, players do
    if states[p] and states[p].state ~= "left" then
      Seat(p, true)
    end
  end
  for p = 1, players do
    if states[p] and states[p].state == "left" then
      Seat(p, false)
    end
  end
  return groups
end

local function ClassName(token)
  local names = LOCALIZED_CLASS_NAMES_MALE
  if type(names) == "table" and names[token] then
    return names[token]
  end
  return string.sub(token, 1, 1) .. string.lower(string.sub(token, 2))
end

local function Minutes(seconds)
  return math.floor(math.max(0, seconds) / 60) .. " min"
end

local function AbsenceLine(row, now)
  local length = Minutes((row.to or now) - row.from) .. (row.to and "" or " so far")
  if row.kind == "away" then
    return string.format("Away, %s at %s, %s", row.zone or "elsewhere", util.RealmClock(row.from), length)
  end
  return string.format("Offline at %s, %s", util.RealmClock(row.from), length)
end

-- The tooltip's lines under the name, for player `p` of the session being recorded: class and
-- group ("party" in a party), guild, when they joined, then every stretch away, offline or out
-- of the group, oldest first. Times are the realm's clock.
function tab.TooltipLines(s, p, states, now, party)
  local player = List(s.players)[p] or {}
  local st = states[p] or { joined = s.start }
  local where = party and "party" or ("group " .. (tonumber(List(s.groups)[p]) or 1))
  local lines = { ClassName(player.c or "UNKNOWN") .. ", " .. where }
  if not player.guild then
    lines[#lines + 1] = "Not in your guild"
  end
  lines[#lines + 1] = "Joined " .. util.RealmClock(st.joined) .. (st.late and " (late)" or "")
  local events = {}
  local absence, presence = List(s.absence), List(s.presence)
  for i = 1, #absence do
    if absence[i].p == p then
      events[#events + 1] = { at = absence[i].from, order = #events, text = AbsenceLine(absence[i], now) }
    end
  end
  for i = 1, #presence do
    if presence[i].p == p and presence[i].to then
      events[#events + 1] = { at = presence[i].to, order = #events, text = "Left the group at " .. util.RealmClock(presence[i].to) }
    end
  end
  table.sort(events, function(a, b)
    if a.at ~= b.at then
      return a.at < b.at
    end
    return a.order < b.order
  end)
  for i = 1, #events do
    lines[#lines + 1] = events[i].text
  end
  if #events == 0 then
    lines[#lines + 1] = "Here the whole time"
  end
  return lines
end

-- ---------------------------------------------------------------------------
-- Nothing recording: the inset panel, shared with the Log tab
-- ---------------------------------------------------------------------------

-- The same inset panel the History list sits in, the two lines centred on it, so the tabs read
-- as one window. Returns { well, text, hint }.
function tab.MakeIdle(panel)
  local idle = { well = ui.MakeWell(panel) }
  -- Level with the History tab's list, below where its column header sits.
  idle.well:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, -(ui.HEADER_H + ui.HEADER_GAP))
  idle.well:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", 0, 0)
  idle.text = ui.MakeLabel(idle.well, "row", "text")
  idle.text:SetPoint("BOTTOMLEFT", idle.well, "LEFT", 8, 2)
  idle.text:SetPoint("BOTTOMRIGHT", idle.well, "RIGHT", -8, 2)
  idle.text:SetJustifyH("CENTER")
  idle.hint = ui.MakeLabel(idle.well, "small", "textDim")
  idle.hint:SetPoint("TOPLEFT", idle.well, "LEFT", 8, -2)
  idle.hint:SetPoint("TOPRIGHT", idle.well, "RIGHT", -8, -2)
  idle.hint:SetJustifyH("CENTER")
  return idle
end

function tab.ShowIdle(idle, shown)
  idle.well:SetShown(shown)
  idle.hint:SetShown(shown and not GM.db.locked)
end

function tab.PaintIdle(idle)
  ui.Fit(idle.text, tab.IDLE, idle.text:GetWidth())
  local hint = GM.db.Setting("autoRecord") and tab.IDLE_HINT or tab.IDLE_HINT_MANUAL
  ui.Fit(idle.hint, hint, idle.hint:GetWidth())
end

-- ---------------------------------------------------------------------------
-- The grid
-- ---------------------------------------------------------------------------

local function ShowTooltip(slot)
  local s = tab.session
  if not slot.p or not s then
    return
  end
  local player = s.players[slot.p]
  local c = T.CLASS[player.c] or T.C.text
  GameTooltip:SetOwner(slot, "ANCHOR_RIGHT")
  GameTooltip:SetText(player.n, c[1], c[2], c[3])
  local lines = tab.TooltipLines(s, slot.p, tab.states, util.Now(), tab.party)
  for i = 1, #lines do
    GameTooltip:AddLine(lines[i], T.C.text[1], T.C.text[2], T.C.text[3])
  end
  GameTooltip:Show()
end

local function BuildSlot(group)
  local slot = CreateFrame("Frame", nil, group)
  slot:EnableMouse(true)
  slot.tint = slot:CreateTexture(nil, "BACKGROUND")
  slot.tint:SetAllPoints(slot)
  slot.name = ui.MakeLabel(slot, "name", "text")
  slot.name:SetJustifyH("LEFT")
  slot.tag = ui.MakeLabel(slot, "small", "textDim")
  slot.tag:SetJustifyH("RIGHT")
  slot.dot = ui.MakeLabel(slot, "small", "textDim")
  slot.dot:SetPoint("CENTER", slot, "CENTER", 0, 0)
  slot.dot:SetText("·")
  slot:SetScript("OnEnter", ShowTooltip)
  slot:SetScript("OnLeave", function()
    GameTooltip:Hide()
  end)
  return slot
end

local function BuildGroup(parent, g)
  local group = CreateFrame("Frame", nil, parent)
  group.caption = ui.MakeLabel(group, "caption", "textDim")
  group.caption:SetJustifyH("LEFT")
  group.caption:SetText("Group " .. g)
  group.slots = {}
  for i = 1, tab.SLOTS do
    group.slots[i] = BuildSlot(group)
  end
  return group
end

local function FillSlotView(slot, p)
  slot.p = p
  if not p then
    slot.tint:Hide()
    slot.name:Hide()
    slot.tag:Hide()
    slot.dot:Show()
    return
  end
  slot.dot:Hide()
  local player = tab.session.players[p]
  local state, tag = tab.SlotState(tab.states[p])
  if state == "away" or state == "offline" then
    local c = T.C[tab.TOKEN[state]]
    slot.tint:SetColorTexture(c[1], c[2], c[3], T.ALPHA.slotTint)
    slot.tint:Show()
  else
    slot.tint:Hide()
  end
  -- The tag first: its width decides what is left for the name.
  slot.name:ClearAllPoints()
  slot.name:SetPoint("LEFT", slot, "LEFT", SLOT_PAD, 0)
  if tag then
    slot.tag:SetText(tag)
    ui.SetColor(slot.tag, tab.TOKEN[tag])
    slot.tag:ClearAllPoints()
    slot.tag:SetPoint("RIGHT", slot, "RIGHT", -SLOT_PAD, 0)
    slot.tag:Show()
    slot.name:SetPoint("RIGHT", slot.tag, "LEFT", -SLOT_PAD, 0)
  else
    slot.tag:Hide()
    slot.name:SetPoint("RIGHT", slot, "RIGHT", -SLOT_PAD, 0)
  end
  local c = T.CLASS[player.c] or T.C.text
  slot.name:SetTextColor(c[1], c[2], c[3])
  slot.name:SetAlpha(state == "left" and T.ALPHA.left or 1)
  slot.name:Show()
  ui.Fit(slot.name, player.n, slot.name:GetWidth())
end

-- A tooltip showing for this slot when a paint changes it: fresh lines for whoever sits there
-- now, or gone when the slot emptied. The mouse has not moved, so no OnEnter would do it.
local function RefreshTooltip(slot)
  if not GameTooltip:IsShown() or GameTooltip:GetOwner() ~= slot then
    return
  end
  if slot.p then
    ShowTooltip(slot)
  else
    GameTooltip:Hide()
  end
end

local function FillSlot(slot, p)
  FillSlotView(slot, p)
  RefreshTooltip(slot)
end

-- Places the groups for the size the panel has now: two rows of four in a raid, the first
-- group alone in a party. Run after a resize and when the group kind changes.
function tab.Layout()
  if not tab.grid then
    return
  end
  local captionH = ui.TextHeight("caption")
  local room = tab.grid:GetHeight() - ROW_GAP - 2 * captionH
  local slotH = util.Clamp(math.floor(room / (2 * tab.SLOTS)), SLOT_MIN, SLOT_MAX)
  local width = (tab.grid:GetWidth() - (tab.COLUMNS - 1) * COL_GAP) / tab.COLUMNS
  local rows = ui.Stack(tab.grid, { gap = ROW_GAP })
  for r = 1, 2 do
    rows:Add(tab.rows[r], captionH + tab.SLOTS * slotH, true)
    local flow = ui.Flow(tab.rows[r], { gap = COL_GAP })
    for c = 1, tab.COLUMNS do
      local group = tab.groups[(r - 1) * tab.COLUMNS + c]
      flow:Add(group, width)
      group:SetHeight(captionH + tab.SLOTS * slotH)
      local stack = ui.Stack(group, { gap = 0 })
      stack:Add(group.caption, captionH, true)
      for i = 1, tab.SLOTS do
        stack:Add(group.slots[i], slotH, true)
      end
    end
  end
  tab.laidOut = { width = tab.grid:GetWidth(), height = tab.grid:GetHeight() }
end

function tab.Build(panel)
  tab.panel = panel
  tab.header = CreateFrame("Frame", nil, panel)
  tab.header:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, 0)
  tab.header:SetPoint("TOPRIGHT", panel, "TOPRIGHT", 0, 0)
  tab.header:SetHeight(HEADER_H)
  tab.where = ui.MakeLabel(tab.header, "small", "text")
  tab.where:SetJustifyH("LEFT")
  tab.counts = ui.MakeLabel(tab.header, "small", "text")
  tab.counts:SetJustifyH("RIGHT")
  tab.grid = CreateFrame("Frame", nil, panel)
  tab.grid:SetPoint("TOPLEFT", tab.header, "BOTTOMLEFT", 0, -HEADER_GAP)
  tab.grid:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", 0, 0)
  tab.rows, tab.groups = {}, {}
  for r = 1, 2 do
    tab.rows[r] = CreateFrame("Frame", nil, tab.grid)
  end
  for g = 1, tab.GROUPS do
    tab.groups[g] = BuildGroup(tab.rows[math.floor((g - 1) / tab.COLUMNS) + 1], g)
  end
  tab.idle = tab.MakeIdle(panel)
end

local function SetRecording(flag)
  tab.header:SetShown(flag)
  tab.grid:SetShown(flag)
  tab.ShowIdle(tab.idle, not flag)
end

local function PaintHeader(summary, counts)
  tab.counts:SetText(tab.CountsText(counts))
  local flow = ui.Flow(tab.header, { middle = true, gap = 8 })
  flow:AddRight(tab.counts)
  if flow:Fill(tab.where, 40) then
    ui.Fit(tab.where, tab.HeaderText(summary), tab.where:GetWidth())
    tab.where:Show()
  else
    tab.where:Hide()
  end
end

local function PaintGrid(s, party)
  local grid = tab.Grid(s, tab.states, party)
  tab.rows[2]:SetShown(not party)
  for g = 1, tab.GROUPS do
    local group = tab.groups[g]
    group:SetShown(grid[g] ~= nil)
    if grid[g] then
      group.caption:SetText(party and "Party" or ("Group " .. g))
      for i = 1, tab.SLOTS do
        FillSlot(group.slots[i], grid[g][i])
      end
    end
  end
end

function tab.Paint()
  local s = GM.session.Current()
  tab.session = s
  SetRecording(s ~= nil)
  if not s then
    tab.PaintIdle(tab.idle)
    return
  end
  local laid = tab.laidOut
  if not laid or laid.width ~= tab.grid:GetWidth() or laid.height ~= tab.grid:GetHeight() then
    tab.Layout()
  end
  tab.states = tab.States(s)
  tab.party = not IsInRaid(GM.session.HOME)
  PaintHeader(GM.session.Summary(s), tab.Counts(tab.states))
  PaintGrid(s, tab.party)
end

-- ---------------------------------------------------------------------------
-- The footer's buttons
-- ---------------------------------------------------------------------------

local function OpenPull(s)
  local pull = s and s.encounters[#s.encounters]
  return (pull and not pull.stop) and pull or nil
end

local function Mark(kill)
  return function()
    local pull = OpenPull(GM.session.Current())
    if pull and GM.encounters.MarkResult(kill) then
      GM.main.SetStatus(pull.name .. " marked as a " .. (kill and "kill" or "wipe") .. ".")
    end
  end
end

local function Recording()
  return GM.session.Current() ~= nil
end

local function PullOpen()
  return OpenPull(GM.session.Current()) ~= nil
end

-- The raid's actions as footer specs (ui/strip.lua). The Raid tab's own list (withStart) offers
-- Start while nothing records and End raid, Mark kill and Mark wipe while something does; the
-- Log tab's list has the three always, greyed out when they cannot work. Each call makes new
-- specs: a spec owns its button, and a button belongs to one tab's row.
function tab.Actions(withStart)
  local function Shown()
    return not withStart or Recording()
  end
  local list = {}
  if withStart then
    list[#list + 1] = {
      text = "Start",
      kind = "primary",
      onClick = function()
        GM.session.Start()
        -- Said in the window as well as in chat: an officer who pressed a button in the window
        -- is looking at the window, not at the chat frame. Mark and Delete answer there too.
        if GM.session.Current() then
          GM.main.SetStatus(tab.STARTED)
        end
      end,
      enabled = function()
        return not Recording() and not GM.db.locked
      end,
      shown = function()
        return not Recording()
      end,
    }
  end
  list[#list + 1] = {
    text = "End raid",
    kind = "primary",
    onClick = function()
      GM.session.Stop()
    end,
    enabled = Recording,
    shown = Shown,
  }
  list[#list + 1] = { text = "Mark kill", kind = "quiet", onClick = Mark(true), enabled = PullOpen, shown = Shown, hint = tab.MARK_HINT }
  list[#list + 1] = { text = "Mark wipe", kind = "quiet", onClick = Mark(false), enabled = PullOpen, shown = Shown, hint = tab.MARK_HINT }
  return list
end

tab.buttons = tab.Actions(true)

GM.main.AddTab(tab)
