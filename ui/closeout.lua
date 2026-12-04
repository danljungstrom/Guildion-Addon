-- Guildion -- ui/closeout.lua
-- The close-out panel: when the last boss of a raid dies, or a recording ends, it offers the
-- log, puts it in a copy box selected for Ctrl+C, and says where to paste it. It is drawn over
-- the main window's body on our own rounded panel and gold ring, not as a window of its own, so
-- the raid's groups are what it closes over.
--
-- Steps: "ask" (what happened, and the offer), "copy" (the string, selected and focused),
-- "copied" (where to paste it), "error" (the export failed, and why). It hears the recorders
-- through session.OnLastBoss and session.OnChange; no recorder calls into it.
local _, GM = ...

GM.closeout = {}
local closeout = GM.closeout
local ui = GM.ui
local util = GM.util

closeout.BOSS_TITLE = "Last boss down"
closeout.LEFT_TITLE = "You left %s"
closeout.ENDED_TITLE = "Raid ended"
closeout.COPY_TITLE = "Press Ctrl+C"
closeout.COPIED_TITLE = "Copied"
closeout.ERROR_TITLE = "Nothing to copy"
closeout.ENDED_ERROR = "Raid ended, but nothing to copy: %s"
closeout.NOT_YET_NOTE = "It comes back when you leave the instance or group."
closeout.COPY_LINE = "The whole log (%s) is selected."
closeout.SYNC_COMBAT = "Leave combat first: Sync now reloads the interface."

local PAD = 16 -- inside the ring
local GAP = 8 -- between the lines
local BORDER = 4 -- the panel's edge inside the body

closeout.step = nil -- nil while the panel is closed
closeout.sessionId = nil
closeout.trigger = nil -- "boss" or "end"
closeout.origin = nil -- the trigger that opened the panel: End raid and copy turns `trigger` to "end"

local pending -- { trigger, id, title } held back while the player is in combat
local offeredEnd = {} -- session id -> true: the recording-end panel was offered once
local laidOutLate = false -- the first Show's second Layout, a frame later, is queued

-- "10 kills, 1 wipe, 38 players, 12 drops in 2h 42m"
function closeout.SummaryText(summary)
  return string.format(
    "%s, %s, %s, %s in %s",
    util.Plural(summary.kills, "kill", "kills"),
    util.Plural(summary.wipes, "wipe", "wipes"),
    util.Plural(summary.players, "player", "players"),
    util.Plural(summary.loot, "drop", "drops"),
    util.FormatDuration(summary.duration)
  )
end

-- The recording-end title: the instance the player left, else that the raid ended.
function closeout.EndTitle(s, why)
  local summary = GM.session.Summary(s)
  local last = summary.instances[#summary.instances]
  if why ~= "stop" and last then
    return string.format(closeout.LEFT_TITLE, last)
  end
  return closeout.ENDED_TITLE
end

local panel -- built on first use, inside the main window

local function Button(kind, text, onClick)
  local b = ui.MakePanelButton(panel.buttons, kind)
  ui.FitButton(b, text)
  b:SetScript("OnClick", onClick)
  return b
end

local function Build()
  local body = GM.main.frame.body
  local T = GM.theme
  local f = CreateFrame("Frame", nil, GM.main.frame)
  f.fill = ui.Background(ui.Nine(f, "window", "round", "BACKGROUND"))
  f.fill:SetColor(T.C.body, 1)
  f.ring = ui.Nine(f, "window", "ring", "BORDER")
  f.ring:SetColor(T.C.edge, T.ALPHA.edge)
  -- Over the body and everything in it: the groups' slots and the tables' rows are children of
  -- the body at its level and above.
  f:SetFrameLevel(body:GetFrameLevel() + 20)
  f:EnableMouse(true) -- a click on the panel never reaches the slot under it
  f:SetPoint("TOPLEFT", body, "TOPLEFT", BORDER, -BORDER)
  f:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", -BORDER, BORDER)
  panel = f
  f.title = ui.MakeLabel(f, "head", "head")
  f.title:SetJustifyH("LEFT")
  f.line = ui.MakeLabel(f, "row", "text")
  f.line:SetJustifyH("LEFT")
  f.box = GM.strip.MakeCopyBox(f)
  f.box:SetScript("OnEscapePressed", function()
    closeout.Close()
  end)
  f.note = ui.MakeLabel(f, "small", "textDim")
  f.note:SetJustifyH("LEFT")
  f.buttons = CreateFrame("Frame", nil, f)
  f.endCopy = Button("primary", "End raid and copy", function()
    closeout.EndAndCopy()
  end)
  f.copy = Button("primary", "Copy", function()
    closeout.ShowCopy()
  end)
  f.notYet = Button("quiet", "Not yet", function()
    closeout.Close()
  end)
  f.close = Button("quiet", "Close", function()
    closeout.Close()
  end)
  f.sync = Button("quiet", "Sync now", function()
    -- A reload in a fight would drop the player's UI for seconds: say so instead.
    if InCombatLockdown() then
      f.line.full = closeout.SYNC_COMBAT
      f.line:SetText(closeout.SYNC_COMBAT)
      ui.SetColor(f.line, "loss")
      return
    end
    ReloadUI() -- the client writes the saved variables; the sync app uploads from there
  end)
  f:Hide()
  closeout.panel = f
  return f
end

-- Lays the panel out for the step: the lines down the left, the buttons in a row under them.
-- Measured on every step, since a step changes which lines and buttons are there.
local function Layout(shown)
  local f = panel
  local stack = ui.Stack(f, { top = PAD, left = PAD, right = PAD, gap = GAP })
  stack:Add(f.title, ui.TextHeight("head"), true)
  stack:Add(f.line, ui.TextHeight("row"), true)
  if f.box:IsShown() then
    stack:Add(f.box, f.box:GetHeight(), true)
  end
  local height = 0
  local flow = ui.Flow(f.buttons, { gap = GAP })
  for i = 1, #shown do
    flow:Add(shown[i])
    height = math.max(height, shown[i]:GetHeight())
  end
  stack:Add(f.buttons, height, true)
  if f.note:IsShown() then
    stack:Add(f.note, ui.TextHeight("small"), true)
  end
  local width = f:GetWidth() - 2 * PAD
  ui.Fit(f.title, f.title.full or "", width)
  ui.Fit(f.line, f.line.full or "", width)
  if f.note:IsShown() then
    ui.Fit(f.note, f.note.full or "", width)
  end
end

local function Lines(title, line, note)
  panel.title.full, panel.line.full, panel.note.full = title, line, note
  ui.SetColor(panel.line, "text")
  panel.note:SetShown(note ~= nil)
end

local function ShownButtons()
  local shown = {}
  for _, b in ipairs({ panel.endCopy, panel.copy, panel.notYet, panel.sync, panel.close }) do
    if b:IsShown() then
      shown[#shown + 1] = b
    end
  end
  return shown
end

-- Lays the panel out again for the step it is on: after a resize, and once a frame after it was
-- first shown.
local function Relayout()
  if panel and panel:IsShown() then
    Layout(ShownButtons())
  end
end

local function Show(step, buttons)
  closeout.step = step
  for _, b in ipairs({ panel.endCopy, panel.copy, panel.notYet, panel.sync, panel.close }) do
    b:Hide()
  end
  for i = 1, #buttons do
    buttons[i]:Show()
  end
  panel.box:SetShown(step == "copy")
  panel:Show()
  Layout(buttons)
  -- The client sizes a frame anchored a moment ago only when it next draws, so the first Layout
  -- can read a width of 0 and cut every line to nothing. The next frame has the real one.
  if not laidOutLate then
    laidOutLate = true
    C_Timer.After(0, Relayout)
  end
end

local function Session()
  return closeout.sessionId and GM.session.Find(closeout.sessionId)
end

-- Sync now only helps once the reload would hand the sync app something new: the recording is
-- closed and its entry is in the outbox. A copy from History of the recording still running, or
-- a log too large to export, gets no offer.
local function OffersSync(s)
  if not GM.db.Setting("offerSync") or not s or not s.stop then
    return false
  end
  return GM.outbox ~= nil and GM.outbox.Has("raid", tostring(s.id))
end

-- Step 1. Never takes the keyboard: the raid may have ended in the middle of a sentence.
local function Ask(title)
  local s = Session()
  local summary = closeout.SummaryText(GM.session.Summary(s))
  if closeout.trigger == "boss" then
    Lines(title, summary, closeout.NOT_YET_NOTE)
    Show("ask", { panel.endCopy, panel.notYet })
  else
    Lines(title, summary, nil)
    local buttons = { panel.copy, panel.close }
    if OffersSync(s) then
      table.insert(buttons, 2, panel.sync)
    end
    Show("ask", buttons)
  end
end

local function Copied()
  local s = Session()
  if s then
    GM.session.MarkCopied(s)
    -- Stored, so a /reload keeps it: the last-boss panel finished with a copy, and the end of
    -- the recording has nothing left to offer. A copy from History or /gc export is not this
    -- one: taken mid-raid, it holds only part of the evening.
    if closeout.origin == "boss" and not s.closeoutCopiedAt then
      s.closeoutCopiedAt = util.Now()
    end
  end
  panel.box.onCopied = nil
  panel.box:ClearFocus()
  Lines(closeout.COPIED_TITLE, GM.strip.PASTE_RAID, nil)
  Show("copied", OffersSync(s) and { panel.sync, panel.close } or { panel.close })
end

-- Step 2: the log in the box, selected and focused, waiting for Ctrl+C. `ended`: End raid and
-- copy has just stopped the recording, which a refusal must still say.
function closeout.ShowCopy(ended)
  local s = Session()
  if not s then
    closeout.Close()
    return
  end
  local text, reason = GM.payload.Export(s)
  if not text then
    if ended then
      Lines(closeout.ENDED_TITLE, string.format(closeout.ENDED_ERROR, reason), nil)
    else
      Lines(closeout.ERROR_TITLE, reason, nil)
    end
    ui.SetColor(panel.line, "loss")
    Show("error", { panel.close })
    return
  end
  Lines(closeout.COPY_TITLE, string.format(closeout.COPY_LINE, util.FormatBytes(#text)), nil)
  Show("copy", { panel.close })
  local box = panel.box
  box.copyText = text
  box.onCopied = Copied
  box:SetText(text)
  GM.strip.Select(box)
  box:SetFocus()
end

-- Step 1's End raid and copy: the recording stops, then the copy. Stopping fires the
-- recording-end trigger, which sees this panel already on the session and leaves it.
function closeout.EndAndCopy()
  closeout.trigger = "end"
  local s = Session()
  local ended = s ~= nil and s == GM.session.Current()
  if ended then
    GM.session.Stop()
  end
  closeout.ShowCopy(ended)
end

function closeout.Close()
  closeout.step = nil
  if panel then
    panel.box.onCopied = nil
    panel.box:ClearFocus()
    panel:Hide()
  end
end

function closeout.Shown()
  return closeout.step ~= nil
end

-- Puts the panel on screen for a session. If the window is closed it opens on Raid first.
local function Open(trigger, id, title, step)
  if not GM.db.Setting("promptExport") and step ~= "copy" then
    return
  end
  if not GM.session.Find(id) then
    return
  end
  if not (GM.main.frame and GM.main.frame:IsShown()) then
    GM.main.Reveal("raid")
  end
  panel = panel or Build()
  closeout.trigger, closeout.origin, closeout.sessionId = trigger, trigger, id
  if step == "copy" then
    closeout.ShowCopy()
  else
    Ask(title)
  end
end

-- A request made in combat waits for PLAYER_REGEN_ENABLED: the panel never opens mid-fight.
local function Request(trigger, id, title)
  if InCombatLockdown() then
    pending = { trigger = trigger, id = id, title = title }
    return
  end
  pending = nil
  Open(trigger, id, title)
end

-- History's "Copy for Guildion": straight to step 2, whatever the setting.
function closeout.Copy(id)
  pending = nil
  Open("end", id, nil, "copy")
end

-- The player copied the session another way (/gc export) while a request waited for combat:
-- there is nothing left to offer.
function closeout.Exported(id)
  if pending and pending.id == id then
    pending = nil
  end
end

-- Not for a session the resume path closed (it went stale while the player was offline), and
-- not for one with nothing in it (a Start and Stop to try the addon out): 0.5.0's rule.
local function WorthOffering(s, why)
  if why == "resume" then
    return false
  end
  return #s.players > 1 or #s.encounters > 0
end

GM.session.OnLastBoss(function(s)
  if GM.db.Setting("promptExport") then
    Request("boss", s.id, closeout.BOSS_TITLE)
  end
end)

GM.session.OnChange(function(s, what, why)
  if what ~= "close" or not WorthOffering(s, why) or not GM.db.Setting("promptExport") then
    return
  end
  if offeredEnd[s.id] or s.closeoutCopiedAt then
    return
  end
  offeredEnd[s.id] = true
  if closeout.Shown() and closeout.sessionId == s.id then
    -- On screen already. Still asking from the last boss: the recording stopped under it, so
    -- the offer becomes the recording-end one. Past the ask, the player is copying: leave it.
    if closeout.step == "ask" then
      closeout.trigger = "end"
      Ask(closeout.EndTitle(s, why))
    end
    return
  end
  Request("end", s.id, closeout.EndTitle(s, why))
end)

GM.RegisterEvent("PLAYER_REGEN_ENABLED", function()
  if pending then
    Request(pending.trigger, pending.id, pending.title)
  end
end)

-- The panel belongs to the window: closing the window (its x, Esc, /gc) closes it too.
GM.main.OnBuild(function(f)
  f:HookScript("OnHide", closeout.Close)
end)

-- A resize lays the panel out again for the step it is on.
GM.main.OnLayout(Relayout)
