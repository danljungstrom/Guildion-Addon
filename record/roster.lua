-- Guildion -- record/roster.lua
-- Reads the group, keeps the session's player table, and turns joins and leaves into
-- presence intervals. "Present" means in the group, online or not. Within that, a member who is
-- offline or (in a raid) in another zone than the recorder gets an absence interval, and the
-- raid subgroup each member was last seen in is kept for the window's Raid tab.
local _, GM = ...

GM.roster = {}
local roster = GM.roster
local util = GM.util

-- Derived lookups for one session, rebuilt from the stored rows whenever another session
-- table shows up (a new session, or the same one after a /reload), or the session's presence or
-- absence list is a new table: session.Close rewrites both as filtered copies, so the indexes
-- held here would point at the wrong rows. Never saved.
local cache = { session = nil, byName = {}, open = {}, away = {} }

-- The app treats names as unique ignoring case. string.lower folds ASCII only, which is
-- enough: the game itself capitalises names one way.
local function Key(name)
  return string.lower(name)
end

-- session.absence and session.groups came with 0.6.0: a session an older version wrote has
-- neither, and gets them the first time a scan writes into it.
local function Absence(s)
  if type(s.absence) ~= "table" then
    s.absence = {}
  end
  return s.absence
end

local function Groups(s)
  if type(s.groups) ~= "table" then
    s.groups = {}
  end
  return s.groups
end

local function Cache(s)
  if cache.session == s and cache.presence == s.presence and cache.absence == s.absence then
    return cache
  end
  cache = { session = s, presence = s.presence, absence = s.absence, byName = {}, open = {}, away = {} }
  for i = 1, #s.players do
    cache.byName[Key(s.players[i].n)] = i
  end
  for i = 1, #s.presence do
    if not s.presence[i].to then
      cache.open[s.presence[i].p] = i
    end
  end
  local absence = type(s.absence) == "table" and s.absence or {}
  for i = 1, #absence do
    if not absence[i].to then
      cache.away[absence[i].p] = i
    end
  end
  return cache
end

-- GetGuildInfo(unit) answers only for units the client can see, so false means "not seen
-- in the recorder's guild YET"; a later scan can still turn it true.
local function SameGuild(unit)
  local mine = GetGuildInfo("player")
  return mine ~= nil and GetGuildInfo(unit) == mine
end

-- One raid member, or nil while the client is still loading that row.
local function RaidMember(i, zone)
  local name, _, subgroup, level, _, class, memberZone, online = GetRaidRosterInfo(i)
  if not name or name == UNKNOWNOBJECT then
    return nil
  end
  -- Right after a join, and for a moment after the recorder's own login, the client has the
  -- member but not their zone. Counting them as here keeps a pull's roster complete; the
  -- alternative drops a raider who really is standing on the boss.
  -- The online flag can arrive late the same way: nil is not yet known, and only false is offline.
  local state = "here"
  if online == false then
    state = "offline"
  elseif memberZone ~= nil and memberZone ~= zone then
    state = "away"
  end
  return {
    name = util.StripRealm(name),
    class = class,
    level = level,
    guild = SameGuild("raid" .. i),
    here = state == "here",
    state = state,
    zone = state == "away" and memberZone or nil,
    group = subgroup,
  }
end

local function ScanRaid(skipUnloaded)
  local list = {}
  local zone = GetRealZoneText()
  for i = 1, GetNumGroupMembers() do
    local member = RaidMember(i, zone)
    if member then
      list[#list + 1] = member
    elseif not skipUnloaded then
      return nil
    end
  end
  return list
end

local function ScanUnits(units, skipUnloaded)
  local list = {}
  for i = 1, #units do
    local full = util.UnitFullName(units[i])
    local name = full and util.StripRealm(full)
    if not name or name == UNKNOWNOBJECT then
      if not skipUnloaded then
        return nil
      end
    else
      local _, class = UnitClass(units[i])
      list[#list + 1] = {
        name = name,
        class = class,
        level = UnitLevel(units[i]),
        guild = SameGuild(units[i]),
        here = UnitIsConnected(units[i]) and true or false,
        -- A party member has no zone in this API, so a party records offline and nothing else.
        state = UnitIsConnected(units[i]) and "here" or "offline",
        group = 1,
      }
    end
  end
  return list
end

-- The group right now: { { name, class, level, guild, here, state, zone, group } }, or nil
-- while the client is still loading names (another GROUP_ROSTER_UPDATE follows). `here` =
-- online and in the recorder's zone (raid), or online (party, where the API has no zone per
-- member). `state` says the same in words: "here", "away" (zone is where) or "offline".
-- `skipUnloaded` answers with the members the client does know instead of nil.
function roster.Scan(skipUnloaded)
  if IsInRaid(GM.session.HOME) then
    return ScanRaid(skipUnloaded)
  end
  local units = { "player" }
  for i = 1, GetNumSubgroupMembers() do
    units[#units + 1] = "party" .. i
  end
  return ScanUnits(units, skipUnloaded)
end

-- The player's index, adding them when new. nil once the player table is full.
local function Ensure(s, c, member)
  local key = Key(member.name)
  local index = c.byName[key]
  if not index then
    if #s.players >= GM.LIMITS.players then
      return nil
    end
    index = #s.players + 1
    s.players[index] = { n = member.name, c = member.class or "UNKNOWN", lvl = member.level or 0, guild = false }
    c.byName[key] = index
  end

  local player = s.players[index]
  if member.class and player.c == "UNKNOWN" then
    player.c = member.class
  end
  if member.level and member.level > 0 then
    player.lvl = member.level -- offline members can report level 0
  end
  player.guild = player.guild or member.guild
  return index
end

local function CloseAbsence(s, c, index, now)
  local row = c.away[index] and s.absence[c.away[index]]
  if row then
    row.to = math.max(now, row.from)
  end
  c.away[index] = nil
end

-- An absence row per stretch a member spends offline or away. A member who moves from one
-- zone to another while away closes one row and opens the next: the tooltip says where.
local function NoteState(s, c, index, member, now)
  local kind = (member.state == "away" or member.state == "offline") and member.state or nil
  local absence = Absence(s)
  local open = c.away[index] and absence[c.away[index]]
  if open and (open.kind ~= kind or open.zone ~= member.zone) then
    CloseAbsence(s, c, index, now)
    open = nil
  end
  if kind and not open and #absence < GM.LIMITS.absenceRows then
    absence[#absence + 1] = { p = index, kind = kind, zone = member.zone, from = now }
    c.away[index] = #absence
  end
  if member.group then
    Groups(s)[index] = member.group
  end
end

-- Writes a scan into the session: a player row and an open interval per member. `closeMissing`
-- also ends the interval of everyone the scan did not list, which only a complete scan may do:
-- in a partial one a member the client has not loaded yet would look like a leaver.
local function Apply(s, list, closeMissing)
  local now = util.Now()
  local c = Cache(s)
  local seen = {}

  for i = 1, #list do
    local index = Ensure(s, c, list[i])
    if index then
      seen[index] = true
      if not c.open[index] and #s.presence < GM.LIMITS.presence then
        s.presence[#s.presence + 1] = { p = index, from = now }
        c.open[index] = #s.presence
      end
      NoteState(s, c, index, list[i], now)
    end
  end

  if closeMissing then
    for index, row in pairs(c.open) do
      if not seen[index] then
        s.presence[row].to = math.max(now, s.presence[row].from)
        c.open[index] = nil
      end
    end
    -- Gone from the group: whatever absence was open ends with the membership.
    for index in pairs(c.away) do
      if not seen[index] then
        CloseAbsence(s, c, index, now)
      end
    end
  end

  if s.guild == "" then
    s.guild = GetGuildInfo("player") or ""
  end
  GM.session.Touch(s)
end

-- A battleground or arena puts the recorder in a second, instance group, and the unit ids and
-- GetRaidRosterInfo answer for that one. Nothing in it belongs to the raid log.
local function InPvPInstance()
  local kind = select(2, IsInInstance())
  return kind == "pvp" or kind == "arena"
end

-- Diffs the group against the open presence intervals. Returns the scan, or nil when the
-- group could not be read (nothing is changed then).
function roster.Update(s)
  if InPvPInstance() then
    return nil
  end
  local list = roster.Scan()
  if not list then
    return nil
  end
  Apply(s, list, true)
  return list
end

-- The player's index, adding them from a name alone. For a looter the group scan has not
-- delivered yet: class and level stay unknown until a scan upgrades them. nil at the cap.
function roster.EnsureName(s, name)
  return Ensure(s, Cache(s), { name = util.StripRealm(name), guild = false })
end

-- Player indexes of everyone online and in the instance, ascending, at most 40: the roster
-- of a pull.
function roster.Snapshot(s)
  local list = roster.Update(s)
  if not list and not InPvPInstance() then
    -- A pull happens now and is snapshotted once. One member the client has not loaded yet
    -- must not turn the whole roster of the fight into an empty list, so the members it does
    -- know are recorded; the presence diff stays strict and runs again on the next event.
    list = roster.Scan(true) or {}
    Apply(s, list, false)
  end
  list = list or {}
  local c = Cache(s)
  local indexes = {}
  -- Two group members can share one player row (the same name on two realms), and the pull's
  -- roster is a list of player rows: each one belongs in it once.
  local added = {}
  for i = 1, #list do
    local index = c.byName[Key(list[i].name)]
    if list[i].here and index and not added[index] and #indexes < GM.LIMITS.rosterSize then
      added[index] = true
      indexes[#indexes + 1] = index
    end
  end
  table.sort(indexes)
  return indexes
end

function roster.IndexOf(s, name)
  return Cache(s).byName[Key(util.StripRealm(name))]
end

GM.session.OnRefresh(roster.Update)
