-- Guildion -- ui/strip.lua
-- The footer strip of the main window. One strip, three modes, one state machine:
--   "buttons"  the active tab's actions (tab.buttons),
--   "confirm"  a question with Yes and Cancel, for the one destructive action (Delete),
--   "copy"     the export string in a single-line edit box, selected, ready for Ctrl+C.
-- An addon cannot write to the clipboard. The only way out of the game is an edit box with
-- its text selected and the player pressing Ctrl+C, so "copy" is where an export ends.
-- Anything that closes the window, and any change of tab, puts the strip back to "buttons".
local _, GM = ...

GM.strip = {}
local strip = GM.strip
local ui = GM.ui

strip.mode = "buttons"
-- Where each string goes in the app. Every copy box says one of these once the player has
-- pressed Ctrl+C in it: the close-out panel's (ui/closeout.lua) and the footer's alike.
strip.PASTE_RAID = "Paste it in Guildion: Raids, Wrap up, Addon log."
strip.PASTE_GUILD = "Paste it in Guildion: Roster, Import, From the game."
strip.COPIED = "%s selected. Press Ctrl+C."
strip.DONE = "Copied. %s"

local host -- the window's footer frame
local shownFor -- the tab key the buttons were last laid out for
strip.confirmBar, strip.copyBar = {}, {} -- the widgets of the two other modes
local confirm, copy = strip.confirmBar, strip.copyBar

local function ActiveButtons()
  local tab = GM.main.ActiveTab()
  return tab and tab.buttons or {}
end

-- spec = { text, kind, onClick = fn(), enabled = fn() -> flag or nil, shown = fn() -> flag
-- or nil, hint = text or nil }. The button is made once per spec and kept on it: the client's
-- red panel button, or one of ours of `kind` on a client without it. `shown` takes the button
-- out of the row while it answers false; `hint` is what the status line says while the mouse
-- is over the button greyed out, since a disabled button cannot say why itself.
local function ButtonFor(spec)
  if not spec.button then
    spec.button = ui.MakePanelButton(host, spec.kind)
    ui.FitButton(spec.button, spec.text)
    spec.button:SetScript("OnClick", function()
      spec.onClick()
    end)
    if spec.hint then
      spec.button:SetMotionScriptsWhileDisabled(true)
      spec.button:HookScript("OnEnter", function(self)
        if not self:IsEnabled() then
          GM.main.SetStatus(spec.hint)
        end
      end)
      spec.button:HookScript("OnLeave", function()
        if GM.main.StatusText() == spec.hint then
          GM.main.SetStatus("")
        end
      end)
    end
  end
  return spec.button
end

local function Visible(spec)
  return not spec.shown or spec.shown() and true or false
end

-- Which of the active tab's buttons are in the row, as one string: a change re-runs the layout.
local function VisibleKey()
  local specs, key = ActiveButtons(), ""
  for i = 1, #specs do
    key = key .. (Visible(specs[i]) and "1" or "0")
  end
  return key
end
local laidOutKey

-- Hides everything that does not belong to `mode`, and only that: a hidden edit box gives the
-- keyboard and its selection back, and the layout runs again on every resize. Hiding the copy
-- box for an instant there would leave the status line promising a Ctrl+C that copies nothing.
local function HideOthers(mode)
  local keep = {}
  if mode == "buttons" then
    local specs = ActiveButtons()
    for i = 1, #specs do
      if specs[i].button and Visible(specs[i]) then
        keep[specs[i].button] = true -- the other tabs' buttons still go, and the unshown ones
      end
    end
  end
  for i = 1, #GM.main.tabs do
    local specs = GM.main.tabs[i].buttons or {}
    for j = 1, #specs do
      if specs[j].button and not keep[specs[j].button] then
        specs[j].button:Hide()
      end
    end
  end
  if mode ~= "confirm" then
    confirm.question:Hide()
    confirm.yes:Hide()
    confirm.cancel:Hide()
  end
  if mode ~= "copy" then
    copy.back:Hide()
    copy.box:Hide()
  end
end

local function ShowIn(flow, how, widget, ...)
  flow[how](flow, widget, ...)
  widget:Show()
end

-- Places what the mode shows; everything else is hidden. Run again after a resize.
function strip.Layout()
  if not host then
    return
  end
  HideOthers(strip.mode)
  local flow = ui.Flow(host, { middle = true })
  if strip.mode == "confirm" then
    ShowIn(flow, "AddRight", confirm.cancel)
    ShowIn(flow, "AddRight", confirm.yes)
    if flow:Fill(confirm.question, 60) then
      ui.Fit(confirm.question, confirm.text, confirm.question:GetWidth())
      confirm.question:Show()
    else
      confirm.question:Hide() -- too narrow for it: the buttons alone, rather than a cut question
    end
    return
  end
  if strip.mode == "copy" then
    ShowIn(flow, "AddRight", copy.back)
    ShowIn(flow, "Fill", copy.box)
    return
  end
  local specs = ActiveButtons()
  for i = 1, #specs do
    if Visible(specs[i]) then
      ShowIn(flow, "Add", ButtonFor(specs[i]))
    end
  end
  laidOutKey = VisibleKey()
end

-- The line strip.Copy put up, while it is still the one showing. Copy mode ends by many routes
-- (Back, ESC, another row, a change of tab, the window closing), and "… selected, Ctrl+C …"
-- with no box to copy from would be a lie on all but the first two.
local copyStatus

local function DropCopyStatus()
  if copyStatus and GM.main.StatusText() == copyStatus then
    GM.main.SetStatus("")
  end
  copyStatus = nil
end

local function SetMode(mode)
  local leavingCopy = strip.mode == "copy" and mode ~= "copy"
  strip.mode = mode
  if mode ~= "copy" and copy.box then
    copy.box:ClearFocus()
    copy.box.onCopied = nil
  end
  if leavingCopy then
    DropCopyStatus()
  end
  strip.Layout()
  strip.Paint()
end

-- Back to the tab's buttons. Safe to call at any time, in any mode.
function strip.Reset()
  confirm.onYes = nil
  SetMode("buttons")
end

-- Asks before something that cannot be undone. onYes runs only on the Yes button.
function strip.Confirm(question, yesText, onYes)
  confirm.text, confirm.onYes = question, onYes
  ui.FitButton(confirm.yes, yesText)
  SetMode("confirm")
end

function strip.Select(box)
  -- From the start: SetText leaves the cursor at the end of a string far wider than the
  -- box, scrolled out of sight. The player should see what they are about to copy.
  box:SetCursorPosition(0)
  box:HighlightText()
end

-- An edit box for a string to copy: box.copyText is the string, which typing cannot change, and
-- box.onCopied() runs once the player pressed Ctrl+C in it. An addon cannot read the clipboard,
-- so the key is the only sign there is. The handler waits a frame: the client copies the
-- selection after OnKeyDown, and whatever onCopied does to the box must come after that.
-- Shared by the footer's copy mode and the close-out panel (ui/closeout.lua).
function strip.MakeCopyBox(parent)
  local box = ui.FlattenEditBox(CreateFrame("EditBox", nil, parent))
  box:SetHeight(20)
  box:SetScript("OnTextChanged", function(self, userInput)
    if userInput then
      self:SetText(self.copyText or "")
      strip.Select(self)
    end
  end)
  -- A click inside the box drops the selection and leaves Ctrl+C with nothing to copy, while the
  -- status line still says the string is selected. Select it again.
  box:SetScript("OnMouseUp", strip.Select)
  -- Cmd+C copies on a Mac. IsMetaKeyDown is read as a global at the press, so a client without
  -- it still takes Ctrl+C.
  box:SetScript("OnKeyDown", function(self, key)
    local held = IsControlKeyDown() or (IsMetaKeyDown and IsMetaKeyDown())
    if key ~= "C" or not held or not self.onCopied then
      return
    end
    local copied = self.onCopied
    C_Timer.After(0, function()
      if self.onCopied == copied then
        copied()
      end
    end)
  end)
  return box
end

-- Shows `text` selected and focused, ready for Ctrl+C, and says so in the status line.
-- onCopied (optional) runs after the player's Ctrl+C.
function strip.Copy(text, status, onCopied)
  copy.text = text
  SetMode("copy")
  copy.box.copyText = text
  copy.box.onCopied = onCopied
  copy.box:SetText(text)
  strip.Select(copy.box)
  copy.box:SetFocus()
  GM.main.SetStatus(status)
  copyStatus = status
end

-- The status line after a Ctrl+C: what was copied is out of the game, and where it goes. The
-- line stays when the box goes (copyStatus still names the line before it).
local function Copied(paste)
  GM.main.SetStatus(string.format(strip.DONE, paste), "profit")
end

-- Exports a session into the copy box: the GM1 string, or the plain JSON with raw. Opens the
-- window where the session lives. Returns true, or false and the reason (also shown).
function strip.Export(s, raw)
  local text, reason
  if raw then
    text = GM.payload.Json(s)
  else
    text, reason = GM.payload.Export(s)
  end
  -- Raid is the live view, so only the session being recorded belongs there. A stale one
  -- (no stop, but nothing recording it any more) is a row on History, which is where the
  -- player copied it from; Raid would answer them with "Not recording."
  GM.main.Reveal(s == GM.session.Current() and "raid" or "history", s.id)
  if not text then
    GM.main.SetStatus(reason, "loss")
    return false, reason
  end
  -- Raw JSON is for debugging: it is not what the app takes, so its copy marks nothing.
  local onCopied = not raw and function()
    GM.session.MarkCopied(s)
    Copied(strip.PASTE_RAID)
  end or nil
  strip.Copy(text, string.format(strip.COPIED, GM.util.FormatBytes(#text)), onCopied)
  if GM.closeout then
    GM.closeout.Exported(s.id) -- a close-out still waiting for combat to end has nothing left to offer
  end
  return true
end

strip.GUILD_COPIED = "%d members (%s) selected. Press Ctrl+C."

local function WindowShown()
  return GM.main.frame and GM.main.frame:IsShown()
end

-- Reads the guild roster and puts the snapshot in the copy box, on the Guild tab. The read
-- waits for the server, so the status line says so meanwhile. Whatever the player did in the
-- meantime (another tab, closing the window), the answer lands on Guild; a success opens a
-- closed window, a failure then goes to chat only and leaves the window alone.
function strip.ExportGuild()
  GM.main.Reveal("guild")
  strip.Reset()
  GM.main.SetStatus("Reading the guild roster…")
  GM.guild.Request(function(snap, why)
    local text, reason
    if snap then
      text, reason = GM.guild.Export(snap)
    else
      reason = why
    end
    if not text then
      if WindowShown() then
        GM.main.Reveal("guild")
        GM.main.SetStatus(reason, "loss")
      else
        GM.Print(reason)
      end
      return
    end
    GM.main.Reveal("guild")
    strip.Copy(text, string.format(strip.GUILD_COPIED, #snap.members, GM.util.FormatBytes(#text)), function()
      Copied(strip.PASTE_GUILD)
    end)
  end)
end

-- Enabled states follow the data on every paint; a change of tab starts over.
function strip.Paint()
  if not host then
    return
  end
  if shownFor ~= GM.main.active then
    shownFor = GM.main.active
    strip.Reset()
    return
  end
  if strip.mode == "buttons" and laidOutKey ~= VisibleKey() then
    strip.Layout()
  end
  local specs = ActiveButtons()
  for i = 1, #specs do
    if specs[i].button and specs[i].enabled then
      specs[i].button:SetEnabled(specs[i].enabled() and true or false)
    end
  end
end

local function BuildConfirm()
  confirm.question = ui.MakeLabel(host, "small", "text")
  confirm.question:SetJustifyH("LEFT")
  confirm.yes = ui.MakePanelButton(host, "primary")
  confirm.yes:SetScript("OnClick", function()
    local onYes = confirm.onYes
    strip.Reset()
    if onYes then
      onYes()
    end
  end)
  confirm.cancel = ui.MakePanelButton(host, "quiet")
  ui.FitButton(confirm.cancel, "Cancel")
  confirm.cancel:SetScript("OnClick", strip.Reset)
end

local function BuildCopy()
  copy.back = ui.MakePanelButton(host, "quiet")
  ui.FitButton(copy.back, "Back")
  copy.back:SetScript("OnClick", strip.Reset)
  copy.box = strip.MakeCopyBox(host)
  -- ESC with the box focused comes here and not to the window: one ESC leaves copy mode,
  -- the next one closes the window.
  copy.box:SetScript("OnEscapePressed", strip.Reset)
end

GM.main.OnBuild(function(f)
  host = f.footer
  BuildConfirm()
  BuildCopy()
  f:HookScript("OnHide", strip.Reset)
end)
GM.main.OnPaint(strip.Paint)
GM.main.OnLayout(strip.Layout)
