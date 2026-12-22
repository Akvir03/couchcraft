-- Membres de ma guilde et de mes communautés, et leur présence.
-- Le jeu répond parfois trop tôt après la connexion : un groupe absent n'est retiré de ma fiche
-- qu'après confirmation, et une liste incomplète ne sert jamais à déclarer un départ.
local _, ns = ...

local Roster = {}
ns.Roster = Roster

local READ_DELAY, READ_GAP = 2, 10   -- réunit les événements, puis écart minimal entre deux lectures
local RETRY_DELAY = 5                -- combat, ou guilde pas encore connue
local ABSENCE_DELAY = 10             -- comme pour les métiers
local LOAD_DELAY, LOAD_TRIES = 0.5, 20
local POLL_DELAY = 300               -- la présence dans une communauté n'est pas toujours signalée
local HOUR, DAY, MONTH, YEAR = 3600, 86400, 2629800, 31557600

local groups = {}                    -- [clubId] = { id, name, isGuild, members, ready, complete }
local absences = {}                  -- [clubId] = date de la première absence
local lastRead, planned = nil, false
local read

local function isSecret(value)
  return issecretvalue ~= nil and issecretvalue(value)
end

local function plan(delay)
  if planned then return end
  planned = true
  local gap = lastRead and lastRead + READ_GAP - GetServerTime() or 0
  C_Timer.After(math.max(delay or READ_DELAY, gap), function()
    planned = false
    if InCombatLockdown() then plan(RETRY_DELAY) else read() end
  end)
end

local function isShared(group)
  if group.isGuild then return ns.db.options.shareGuild end
  return ns.db.options.shareCommunities[group.id] == true
end

---------------------------------------------------------------------------
-- Liste des groupes
---------------------------------------------------------------------------
-- Groupes donnés par le jeu, ou nil si la guilde n'est pas encore connue.
local function currentGroups()
  local found = {}
  local guildId = C_Club.GetGuildClubId()
  if IsInGuild() then
    if not guildId then return nil end
    local info = C_Club.GetClubInfo(guildId)
    found[guildId] = { id = guildId, name = info and info.name or "", isGuild = true }
  end
  for _, club in ipairs(C_Club.GetSubscribedClubs()) do
    if club.clubType == Enum.ClubType.Character then
      found[club.clubId] = { id = club.clubId, name = club.name, isGuild = false }
    end
  end
  return found
end

-- Vrai si un groupe connu manque depuis trop peu de temps pour en être sûr.
local function hasDoubt(found)
  local recorded = ns.db.mine[ns.me] and ns.db.mine[ns.me].groups
  if not recorded then return false end
  local known, doubt = {}, false
  if recorded.guild then known[recorded.guild] = true end
  for clubId in pairs(recorded.communities) do known[clubId] = true end
  for clubId in pairs(known) do
    if found[clubId] then
      absences[clubId] = nil
    else
      absences[clubId] = absences[clubId] or GetServerTime()
      if GetServerTime() - absences[clubId] < ABSENCE_DELAY then doubt = true end
    end
  end
  return doubt
end

local function saveMyGroups()
  local mine = { communities = {} }
  for clubId, group in pairs(groups) do
    if group.isGuild then mine.guild = clubId else mine.communities[clubId] = true end
  end
  if ns.Store.setGroups(ns.db, ns.me, mine, GetServerTime()) then ns.Sync.checkMine() end
end

---------------------------------------------------------------------------
-- Membres
---------------------------------------------------------------------------
-- Un joueur connecté par l'application mobile n'a pas l'addon devant lui.
local function isOnline(presence)
  local values = Enum.ClubMemberPresence
  return presence == values.Online or presence == values.Away or presence == values.Busy
end

-- Le jeu donne le temps écoulé depuis la dernière connexion, seulement pour la guilde.
local function lastSeen(info)
  if not info.lastOnlineYear then return nil end
  return GetServerTime() - (info.lastOnlineYear * YEAR + (info.lastOnlineMonth or 0) * MONTH
    + (info.lastOnlineDay or 0) * DAY + (info.lastOnlineHour or 0) * HOUR)
end

local function readMembers(group)
  local members, byId, complete = {}, {}, true
  for _, memberId in ipairs(C_Club.GetClubMembers(group.id)) do
    local info = C_Club.GetMemberInfo(group.id, memberId)
    if info and not isSecret(info.name) and info.name and info.name ~= "" then
      local class = info.classID and C_CreatureInfo.GetClassInfo(info.classID)
      local member = {
        class = class and class.classFile, online = isOnline(info.presence), lastSeen = lastSeen(info),
      }
      members[info.name], byId[memberId] = member, info.name
      if ns.db.characters[info.name] and info.name ~= ns.me then
        local seen = member.online and GetServerTime() or member.lastSeen
        if seen then ns.Store.markSeen(ns.db, info.name, seen) end
      end
    else
      complete = false
    end
  end
  if not members[ns.me] then return end -- pas encore chargé
  local isNew = not group.ready
  group.members, group.byId, group.complete, group.ready = members, byId, complete, true
  if isNew then ns.Sync.groupReady(group.id) end
  ns.dataChanged()
end

local function loadMembers(group, attempt)
  if group.loading and not attempt then return end
  if not attempt then
    group.loading, attempt = true, 1
    if not group.isGuild then C_Club.FocusMembers(group.id) end -- sans cela, aucun nom
  end
  if not C_Club.AreMembersReady(group.id) and attempt < LOAD_TRIES then
    C_Timer.After(LOAD_DELAY, function() loadMembers(group, attempt + 1) end)
    return
  end
  group.loading = false
  if groups[group.id] == group then readMembers(group) end
end

function read()
  lastRead = GetServerTime()
  local found = currentGroups()
  if not found then
    plan(RETRY_DELAY)
    return
  end
  local doubt = hasDoubt(found)
  for clubId, group in pairs(found) do
    if groups[clubId] then groups[clubId].name = group.name else groups[clubId] = group end
  end
  if doubt then
    plan(ABSENCE_DELAY + 1)
  else
    local gone = {}
    for clubId in pairs(groups) do
      if not found[clubId] then gone[#gone + 1] = clubId end
    end
    for _, clubId in ipairs(gone) do groups[clubId] = nil end
    saveMyGroups()
  end
  for clubId, group in pairs(groups) do
    if found[clubId] and isShared(group) then loadMembers(group) end
  end
  ns.dataChanged()
end

---------------------------------------------------------------------------
-- Questions du reste de l'addon
---------------------------------------------------------------------------
function Roster.isMember(clubId, name)
  local group = groups[clubId]
  return group ~= nil and group.ready == true and group.members[name] ~= nil
end

-- Noms des membres en ligne, sans moi
function Roster.online(clubId)
  local names = {}
  for name, member in pairs(groups[clubId] and groups[clubId].members or {}) do
    if member.online and name ~= ns.me then names[#names + 1] = name end
  end
  table.sort(names)
  return names
end

-- La guilde d'abord, puis les communautés par nom
local function sorted()
  local list = {}
  for _, group in pairs(groups) do list[#list + 1] = group end
  table.sort(list, function(a, b)
    if a.isGuild ~= b.isGuild then return a.isGuild end
    if a.name ~= b.name then return a.name < b.name end
    return a.id < b.id
  end)
  return list
end

-- Groupes avec lesquels on peut échanger : cochés, et membres connus
function Roster.sharedGroups()
  local list = {}
  for _, group in ipairs(sorted()) do
    if group.ready and isShared(group) then list[#list + 1] = { id = group.id, isGuild = group.isGuild } end
  end
  return list
end

-- Vrai si le joueur n'est plus dans aucun de ses groupes. Faux au moindre doute.
function Roster.hasLeft(name, profile)
  local clubIds = {}
  if profile.guild then clubIds[1] = profile.guild end
  for clubId in pairs(profile.communities) do clubIds[#clubIds + 1] = clubId end
  for _, clubId in ipairs(clubIds) do
    local group = groups[clubId]
    if not group or not group.ready or not group.complete or group.members[name] then return false end
  end
  return #clubIds > 0
end

-- Un message reçu prouve que le joueur est là, un envoi refusé qu'il ne l'est plus.
function Roster.setOnline(name, online)
  local changed = false
  for _, group in pairs(groups) do
    local member = group.members and group.members[name]
    if member and member.online ~= online then
      member.online = online
      changed = true
    end
  end
  if online and ns.db.characters[name] then ns.Store.markSeen(ns.db, name, GetServerTime()) end
  if changed then ns.dataChanged() end
end

-- Pour l'interface : { groups, members = { [nom] = { class, online, lastSeen, groups } } }
function Roster.view()
  local view = { groups = {}, members = {} }
  for index, group in ipairs(sorted()) do
    local shared = isShared(group)
    view.groups[index] = { id = group.id, name = group.name, isGuild = group.isGuild, shared = shared }
    for name, member in pairs(shared and group.members or {}) do
      local entry = view.members[name] or { groups = {} }
      view.members[name] = entry
      entry.class = entry.class or member.class
      entry.online = entry.online or member.online
      entry.lastSeen = entry.lastSeen or member.lastSeen
      entry.groups[#entry.groups + 1] = group.id
    end
  end
  return view
end

-- État de chaque groupe coché, pour /couch debug sync
function Roster.report()
  local list = {}
  for _, group in ipairs(sorted()) do
    if isShared(group) then
      local entry = { name = group.name, ready = group.ready == true, members = 0, online = 0, addon = 0 }
      for name, member in pairs(group.members or {}) do
        entry.members = entry.members + 1
        if member.online then entry.online = entry.online + 1 end
        if ns.db.characters[name] then entry.addon = entry.addon + 1 end
      end
      list[#list + 1] = entry
    end
  end
  return list
end

---------------------------------------------------------------------------
-- Événements
---------------------------------------------------------------------------
function Roster.refresh()
  plan()
end

local EVENTS = {
  "CLUB_ADDED", "CLUB_REMOVED", "CLUB_UPDATED", "CLUB_MEMBER_ADDED", "CLUB_MEMBER_REMOVED",
  "CLUB_MEMBERS_UPDATED", "CLUB_MEMBER_PRESENCE_UPDATED", "INITIAL_CLUBS_LOADED", "PLAYER_GUILD_UPDATE",
}

local function poll()
  C_Timer.After(POLL_DELAY, function()
    plan()
    poll()
  end)
end

function Roster.start()
  local frame = CreateFrame("Frame")
  for _, event in ipairs(EVENTS) do frame:RegisterEvent(event) end
  frame:SetScript("OnEvent", function(_, event, clubId, memberId, presence)
    if event == "CLUB_MEMBER_PRESENCE_UPDATED" then
      local group = groups[clubId]
      local name = group and group.ready and group.byId[memberId]
      if name then Roster.setOnline(name, isOnline(presence)) end
      return
    end
    plan()
  end)
  plan()
  poll()
end
