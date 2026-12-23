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
    name = name, class = profile.class, mine = record ~= nil,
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

-- Qui fournit les composants, vu par le client et par le crafteur
local PROVIDERS = {
  client = { client = "ME", crafter = "CRAFTER", discuss = "DISCUSS" },
  crafter = { client = "CLIENT", crafter = "ME", discuss = "DISCUSS" },
}

-- Rien à acheter si le crafteur fournit les composants, ou si l'objet est déjà fabriqué.
local function needsReagents(order)
  return order.matsBy ~= "crafter" and (order.status == "new" or order.status == "accepted")
end

-- Composants à acheter pour une commande. stock est entamé au passage : ce qui sert
-- à une commande ne compte plus pour les suivantes.
local function missingReagents(order, recipe, stock, countItem)
  local missing = {}
  if not recipe or not needsReagents(order) then return missing end
  for _, reagent in ipairs(recipe.reagents) do
    local itemID, needed = reagent.itemID, reagent.quantity * order.quantity
    stock[itemID] = stock[itemID] or countItem(itemID)
    local used = math.min(stock[itemID], needed)
    stock[itemID] = stock[itemID] - used
    if needed > used then missing[#missing + 1] = { itemID = itemID, quantity = needed - used } end
  end
  return missing
end

-- En cours d'abord, puis la plus récente
local function compareOrders(a, b)
  local finishedA, finishedB = ns.Orders.isFinished(a), ns.Orders.isFinished(b)
  if finishedA ~= finishedB then return finishedB end
  if a.createdAt ~= b.createdAt then return a.createdAt > b.createdAt end
  return a.id < b.id
end

-- Commandes de tous mes personnages : passées, puis reçues
local function addOrders(lists, db, now, countItem)
  local placed, stock = {}, {}
  for id, order in pairs(db.orders) do
    local role = ns.Orders.role(db, order)
    if role and ns.Orders.check(id, order, now) then
      local list, state = lists[role], db.orderStates[id]
      local canPrepare = role == "client" and needsReagents(order)
      list[#list + 1] = {
        id = id, recipeID = order.recipeID, quantity = order.quantity, note = order.note,
        player = role == "client" and order.to or order.from, reagents = PROVIDERS[role][order.matsBy],
        status = ns.Orders.statusAt(order, now), createdAt = order.createdAt,
        canPrepare = canPrepare, checked = canPrepare and state ~= nil and state.checked == true,
      }
      if role == "client" then placed[#placed + 1] = list[#list] end
    end
  end
  table.sort(placed, compareOrders)
  for _, order in ipairs(placed) do
    order.missing = missingReagents(db.orders[order.id], db.recipes[order.recipeID], stock, countItem)
  end
end

local function buildOrders(db, now, countItem)
  local lists = { client = {}, crafter = {} }
  for _, source in ipairs(ns.TestMode.sources(db)) do addOrders(lists, source, now, countItem) end
  table.sort(lists.client, compareOrders)
  table.sort(lists.crafter, compareOrders)
  return lists.client, lists.crafter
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
  local placed, received = buildOrders(db, now, countItem)
  return {
    members = members, recipes = buildRecipes(db),
    groups = roster.groups, lastSync = db.lastSync, prices = prices or {}, pricesAt = pricesAt,
    placedOrders = placed, receivedOrders = received,
  }
end
