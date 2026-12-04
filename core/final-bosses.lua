-- Guildion -- core/final-bosses.lua
-- The last boss of each raid, by Blizzard's DungeonEncounterID: its kill is the moment the
-- window offers to copy the log (ui/closeout.lua). The ids are the ones
-- lib/constants/expansions/encounters.ts maps; a raid whose ids are not known yet (the WoW
-- Forever raids) has no entry, and its log is offered when the recording ends instead.
local _, GM = ...

GM.FINAL_BOSSES = {
  [672] = "Ragnaros", -- Molten Core
  [1084] = "Onyxia", -- Onyxia's Lair
  [617] = "Nefarian", -- Blackwing Lair
  [793] = "Hakkar", -- Zul'Gurub
  [723] = "Ossirian the Unscarred", -- Ruins of Ahn'Qiraj
  [717] = "C'Thun", -- Temple of Ahn'Qiraj
  [1114] = "Kel'Thuzad", -- Naxxramas
}
