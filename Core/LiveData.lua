-- Données montrées par l'interface, tirées des données enregistrées. Module pur, sans API du jeu.
local _, ns = ...

local LiveData = {}
ns.LiveData = LiveData

-- Un métier de récolte n'a pas de fenêtre à scanner : la date de lecture du niveau suffit.
local function scanDate(record, skillLine)
  if not record then return nil end
  return record.scans[skillLine] or (ns.GATHERING[skillLine] and record.levelsAt) or nil
end

local function groupsOf(profile, groups)
  local ids = {}
  for _, group in ipairs(groups) do
    if ns.Store.belongs(profile, group.id) then ids[#ids + 1] = group.id end
  end
  return ids
end

local function buildMember(db, name, me, roster)
  local profile, record = db.characters[name], db.mine[name]
  local presence, known = db.presence[name], roster.members[name]
  local member = {
    name = name, class = profile.class, mine = record ~= nil, isMe = name == me,
    online = name == me or (known ~= nil and known.online == true),
    lastSeen = presence and presence.seen or record and record.lastSeen or known and known.lastSeen,
    groups = groupsOf(profile, roster.groups), professions = {},
  }
  for index, entry in ipairs(ns.Profile.list(profile)) do
    member.professions[index] = {
      skillLine = entry.skillLine, level = entry.level, maxLevel = entry.maxLevel,
      recipes = entry.recipes, scannedAt = scanDate(record, entry.skillLine),
    }
  end
  return member
end

local function buildRecipes(db)
  local recipes = {}
  for recipeID, recipe in pairs(db.recipes) do
    recipes[recipeID] = {
      skillLine = recipe.skillLineID, itemID = recipe.itemID, reagents = recipe.reagents,
      spellID = not recipe.itemID and recipeID or nil, -- un enchantement est décrit par son sort
    }
  end
  return recipes
end

-- Commandes à montrer : les vraies, et celles de test si le mode est activé
local function buildOrders(db, me, now, countItem)
  local rows = {}
  for _, source in ipairs(ns.TestMode.sources(db)) do
    for _, row in ipairs(ns.OrderList.build(source, me, now, countItem)) do rows[#rows + 1] = row end
  end
  return ns.OrderList.sort(rows)
end

-- roster : groupes et membres donnés par le jeu, comme Roster.view()
-- prices : { [itemID] = cuivre }, et pricesAt leur date ; jamais enregistrés avec les données
-- countItem(itemID) : quantité dans les sacs et la banque du personnage connecté
function LiveData.build(db, me, roster, prices, pricesAt, now, countItem)
  local members = {}
  for name in pairs(db.characters) do members[#members + 1] = buildMember(db, name, me, roster) end
  for name, member in pairs(roster.members) do
    if not db.characters[name] then -- n'a pas l'addon, ou pas encore échangé
      members[#members + 1] = {
        name = name, class = member.class, mine = false, online = name == me or member.online == true,
        lastSeen = member.lastSeen, groups = member.groups,
      }
    end
  end
  if ns.TestMode.isActive(db) then
    for _, member in ipairs(ns.TestMode.members(db, roster.groups)) do members[#members + 1] = member end
  end
  table.sort(members, function(a, b)
    if a.online ~= b.online then return a.online end
    return ns.Text.normalize(a.name) < ns.Text.normalize(b.name)
  end)
  return {
    members = members, recipes = buildRecipes(db),
    groups = roster.groups, lastSync = db.lastSync, prices = prices or {}, pricesAt = pricesAt,
    orders = buildOrders(db, me, now, countItem),
  }
end
