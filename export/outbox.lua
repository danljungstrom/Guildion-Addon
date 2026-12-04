-- Guildion -- export/outbox.lua
-- Finished exports for the Guildion sync app, which reads GuildionDB.outbox from the saved
-- variables file outside the game and uploads each entry (docs/ADDON.md, Sync app). An entry is
-- { id, kind, guild, realm, at, data }: `data` is the same GM1 string the copy box shows. The
-- addon never learns whether an upload worked (nothing comes back into the game), so entries are
-- not removed on success: they age out after 14 days or when a kind holds more than 20, and the
-- app ignores an id it has already taken.
local _, GM = ...

GM.outbox = {}
local outbox = GM.outbox
local util = GM.util
local LibDeflate = LibStub("LibDeflate")

outbox.MAX_AGE = 14 * 24 * 3600
outbox.MAX_PER_KIND = 20
outbox.ROSTER_EVERY = 6 * 3600 -- the quiet roster read, at most this often
outbox.ROSTER_FIRST = 60 -- seconds after login before the first one

local function List()
  local data = GM.db.data
  if GM.db.locked or type(data) ~= "table" then
    return nil
  end
  if type(data.outbox) ~= "table" then
    data.outbox = {}
  end
  return data.outbox
end

-- An entry's stamp as a number, or nil when it is none: a hand-edited file can hold text, or a
-- stamp of inf that would otherwise never age out and hold the roster read back for ever.
local function Stamp(e)
  local at = tonumber(e.at)
  if not util.IsFinite(at) then
    return nil
  end
  return at
end

-- Drops entries older than MAX_AGE, malformed ones, and the oldest of a kind past MAX_PER_KIND.
function outbox.Prune(now)
  local list = List()
  if not list then
    return
  end
  now = now or util.Now()
  local kept, perKind = {}, {}
  for i = #list, 1, -1 do -- newest last in the list, so walk back to keep the newest
    local e = list[i]
    local at = type(e) == "table" and Stamp(e)
    if at and type(e.id) == "string" and type(e.kind) == "string" and type(e.data) == "string"
      and now - at <= outbox.MAX_AGE then
      e.at = at
      perKind[e.kind] = (perKind[e.kind] or 0) + 1
      if perKind[e.kind] <= outbox.MAX_PER_KIND then
        table.insert(kept, 1, e)
      end
    end
  end
  GM.db.data.outbox = kept
end

-- Adds or replaces (same kind and id) an entry, newest last.
function outbox.Add(entry)
  local list = List()
  if not list then
    return
  end
  entry.at = entry.at or util.Now()
  for i = #list, 1, -1 do
    if type(list[i]) == "table" and list[i].kind == entry.kind and list[i].id == entry.id then
      table.remove(list, i)
    end
  end
  list[#list + 1] = entry
  outbox.Prune(entry.at)
end

-- Drops the entry of that kind and id, if there is one.
function outbox.Remove(kind, id)
  local list = List()
  if not list then
    return
  end
  for i = #list, 1, -1 do
    if type(list[i]) == "table" and list[i].kind == kind and list[i].id == id then
      table.remove(list, i)
    end
  end
end

-- True while the outbox holds an entry of that kind and id.
function outbox.Has(kind, id)
  for _, e in ipairs(List() or {}) do
    if type(e) == "table" and e.kind == kind and e.id == id then
      return true
    end
  end
  return false
end

function outbox.AddRaid(s)
  local text = GM.payload.Export(s)
  if not text then
    return -- too large to export: the copy box says why when the player tries
  end
  outbox.Add({ id = tostring(s.id), kind = "raid", guild = s.guild, realm = s.realm, data = text })
end

-- The roster's fingerprint: Adler-32 of its payload without the moment it was read, so an
-- unchanged roster keeps its id and the app sees it once.
function outbox.RosterId(snap)
  local tbl = GM.guild.Build(snap)
  tbl.takenAt = nil
  return string.format("%08x", LibDeflate:Adler32(GM.json.Encode(tbl)))
end

-- A short roster from a quiet read is not kept: the player never saw it come up short, and the
-- next quiet read is only hours away. The player's own read goes in short or not; its payload
-- says partial, and chat has told them.
function outbox.AddRoster(snap, quiet)
  if quiet and snap.partial then
    return
  end
  local text = GM.guild.Export(snap)
  if not text then
    return
  end
  outbox.Add({ id = outbox.RosterId(snap), kind = "guild", guild = snap.guild, realm = snap.realm, data = text })
end

-- Every closed recording, a stale one closed at load ("resume") included: nothing is lost by
-- offering the app a log it already has.
-- A recording with nobody else in it and no pull (a solo test, a group that never formed) is
-- no raid: the app would only file it under "matches no raid". The close-out panel offers no
-- copy for it either.
function outbox.WorthSyncing(s)
  return #s.players > 1 or #s.encounters > 0
end

-- A closed recording still changes: a Gargul unaward or sweep after the close touches it, and
-- the entry must be the export as it is now. A deleted (or pruned) recording leaves the outbox.
GM.session.OnChange(function(s, what)
  if what == "delete" then
    outbox.Remove("raid", tostring(s.id))
    return
  end
  local closed = what == "close" or (what == "touch" and s.stop ~= nil)
  if closed and outbox.WorthSyncing(s) then
    outbox.AddRaid(s)
  end
end)

GM.guild.OnSnapshot(outbox.AddRoster)

-- When this guild's roster was last read: the newest stamp among its guild entries (an unchanged
-- roster replaces its entry with a fresh one). Kept in the saved data, so a /reload (Sync now)
-- does not start over. The outbox is the account's, so only entries of the player's guild and
-- realm count: an alt in another guild gets its own read. The same name and realm guild.Read
-- stores in the snapshot.
function outbox.LastRosterRead()
  local name = GetGuildInfo("player")
  if not name or name == "" then
    return 0
  end
  name = util.Truncate(name, GM.LIMITS.textBytes)
  local realm = GetRealmName()
  local newest = 0
  for _, e in ipairs(List() or {}) do
    local at = type(e) == "table" and Stamp(e)
    if at and e.kind == "guild" and e.guild == name and e.realm == realm and at > newest then
      newest = at
    end
  end
  return newest
end

local retryAfterCombat = false -- a turn was skipped for combat: read once when it ends

-- Reads the roster without the window and without a word in chat (the snapshot lands in the
-- outbox through OnSnapshot). Skipped outside a guild, while the data is locked, and when a read
-- (the player's or a quiet one) landed within half a turn; the next turn tries again. The timer
-- spaces the turns, so half a turn is enough to keep a read from following the player's own.
-- Skipped in combat too, but then tried once more when that fight ends: raid nights are mostly
-- fights, and waiting six more hours would often miss the evening.
local function QuietRead()
  if GM.db.locked or not IsInGuild() then
    return
  end
  if InCombatLockdown() then
    retryAfterCombat = true
    return
  end
  if util.Now() - outbox.LastRosterRead() < outbox.ROSTER_EVERY / 2 then
    return
  end
  GM.guild.Request(function() end, true)
end

local function Schedule(delay)
  C_Timer.After(delay, function()
    GM.Safely(QuietRead)
    Schedule(outbox.ROSTER_EVERY)
  end)
end

GM.RegisterEvent("PLAYER_REGEN_ENABLED", function()
  if not retryAfterCombat then
    return
  end
  retryAfterCombat = false
  GM.Safely(QuietRead)
end)

GM.OnLoad(function()
  outbox.Prune()
  Schedule(outbox.ROSTER_FIRST)
end)
