-- Guildion -- core/init.lua
-- Bootstrap: the shared namespace, event dispatch, the OnLoad queue, chat output, slash
-- registration. Every other file starts with `local _, GM = ...` and hangs its module on GM.
local ADDON_NAME, GM = ...

-- The release's folder name. addon/tools/deploy.sh ships test builds as a second addon,
-- GuildionDev, so a test build never overwrites the installed release. The two share every
-- global (GuildionDB, /gc, frame names), so the release always wins: GuildionDev goes inert
-- when Guildion is loaded too, whichever of the two the client loads first.
local RELEASE = "Guildion"
GM.DEV_OFF = "Guildion Dev is off while Guildion is enabled. Disable one of them in the AddOns list."

local GetMetadata = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
local IsLoaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded

GM.name = ADDON_NAME
GM.isDev = ADDON_NAME == "GuildionDev"
-- Inert: no frames, no events, no slash command, no OnLoad, never a read of GuildionDB. Only
-- ever true for GuildionDev.
GM.inert = false

local function ReleaseLoaded()
  if not IsLoaded then
    return false
  end
  local ok, loaded = pcall(IsLoaded, RELEASE)
  return ok and loaded and true or false
end

local function GoInert()
  if GM.inert then
    return
  end
  GM.inert = true
  DEFAULT_CHAT_FRAME:AddMessage("|cffff8800Guildion Dev|r: " .. GM.DEV_OFF)
end

if GM.isDev and ReleaseLoaded() then
  GoInert()
end

-- An inert GuildionDev leaves the global to the release.
if not GM.inert then
  _G.Guildion = GM
end
GM.version = GetMetadata(ADDON_NAME, "Version") or "dev"
-- The short slash command. Every text that names the command (chat lines, the help, the
-- window's status line) reads it from here, so renaming it, should another addon turn out to
-- own "/gc", is this one line. "/guildion" always works.
GM.COMMAND = "/gc"
GM.eventHandlers = {}
GM.loadQueue = {}
GM.loaded = false

function GM.Print(msg)
  DEFAULT_CHAT_FRAME:AddMessage("|cffffd100" .. ADDON_NAME .. "|r: " .. tostring(msg))
end

-- How often each error message was seen this login. A stormable event would otherwise fill
-- the chat frame with the same line; the tally keeps the repeats reachable for a debug command.
GM.errors = {}

-- Every handler runs under pcall: one that throws must not stop the others from seeing the
-- event, and an error inside OnEvent would otherwise be swallowed by the client's error frame.
local function Safely(fn, ...)
  local ok, err = pcall(fn, ...)
  if ok then
    return
  end
  local message = tostring(err)
  local seen = (GM.errors[message] or 0) + 1
  GM.errors[message] = seen
  if seen == 1 then
    GM.Print("error: " .. message)
  end
end

-- The same guard for callbacks that are not event handlers: record/session.lua tells the
-- window about changes through it, so a bug in ui/ can never stop a recorder mid-write.
GM.Safely = Safely

-- GuildionDev runs its load queue at PLAYER_LOGIN, once every addon has loaded and it knows
-- whether the release came too; until then it hears only the two events that decide it.
local function Waiting(event)
  return GM.isDev and not GM.loaded and event ~= "ADDON_LOADED" and event ~= "PLAYER_LOGIN"
end

local frame
if not GM.inert then
  frame = CreateFrame("Frame", ADDON_NAME .. "EventFrame")
  GM.eventFrame = frame
  frame:SetScript("OnEvent", function(_, event, ...)
    local list = GM.eventHandlers[event]
    if not list or Waiting(event) then
      return
    end
    for i = 1, #list do
      if GM.inert then
        return
      end
      Safely(list[i], event, ...)
    end
  end)
end

-- fn(event, ...) is called for every `event`; handlers run in registration order.
function GM.RegisterEvent(event, fn)
  if GM.inert then
    return
  end
  local list = GM.eventHandlers[event]
  if not list then
    list = {}
    GM.eventHandlers[event] = list
    frame:RegisterEvent(event)
  end
  list[#list + 1] = fn
end

-- Runs fn once our SavedVariables exist (ADDON_LOADED for this addon), or at once if that
-- already happened. Before that moment GuildionDB is nil.
function GM.OnLoad(fn)
  if GM.inert then
    return
  end
  if GM.loaded then
    Safely(fn)
    return
  end
  GM.loadQueue[#GM.loadQueue + 1] = fn
end

-- `id` becomes the SLASH_<id>N globals and the SlashCmdList key, so it must be unique across
-- every addon the player runs: use the uppercase addon name.
-- GuildionDev's handler checks GM.inert on every call: when the release loads after it, the
-- release's registration takes the same id, and one left behind must still do nothing.
function GM.RegisterSlash(id, commands, fn)
  if GM.inert then
    return
  end
  for i = 1, #commands do
    _G["SLASH_" .. id .. i] = commands[i]
  end
  local handler = fn
  if GM.isDev then
    handler = function(...)
      if not GM.inert then
        return fn(...)
      end
    end
  end
  SlashCmdList[id] = handler
end

local function RunLoadQueue()
  GM.loaded = true
  local queue = GM.loadQueue
  GM.loadQueue = {}
  for i = 1, #queue do
    Safely(queue[i])
  end
end

local ownLoaded = false

-- Registered first, so the load queue runs before any ADDON_LOADED handler added later.
GM.RegisterEvent("ADDON_LOADED", function(_, addon)
  if GM.isDev and addon == RELEASE then
    GoInert()
    return
  end
  if addon ~= ADDON_NAME or GM.loaded then
    return
  end
  if GM.isDev then
    ownLoaded = true
    return
  end
  RunLoadQueue()
end)

-- Also first on PLAYER_LOGIN, so the queue runs before the PLAYER_LOGIN handlers added later.
if GM.isDev then
  GM.RegisterEvent("PLAYER_LOGIN", function()
    if GM.loaded or not ownLoaded then
      return
    end
    if ReleaseLoaded() then
      GoInert()
      return
    end
    RunLoadQueue()
  end)
end
