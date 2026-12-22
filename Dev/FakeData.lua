-- Données fictives de /couch demo, absentes du paquet publié. Les objets existent (infobulles natives), mais les
-- personnages, les prix et certaines quantités sont inventés.
local _, ns = ...

local HOUR, DAY = 3600, 86400
local GOLD, SILVER = 10000, 100

local ALCHEMY, SMITHING, TAILORING, ENCHANTING = 171, 164, 197, 333
local ENGINEERING, LEATHERWORKING, COOKING, FIRST_AID = 202, 165, 185, 129
local HERBALISM, MINING = 182, 186

local recipes = {}

-- Liste plate : objet, quantité, objet, quantité…
local function reagentList(...)
  local list, values = {}, { ... }
  for i = 1, #values, 2 do
    list[#list + 1] = { itemID = values[i], quantity = values[i + 1] }
  end
  return list
end

local function addItem(skillLine, itemID, ...)
  recipes[itemID] = { skillLine = skillLine, itemID = itemID, reagents = reagentList(...) }
end

-- Un enchantement ne produit pas d'objet : il est décrit par son sort.
local function addSpell(skillLine, spellID, ...)
  recipes[spellID] = { skillLine = skillLine, spellID = spellID, reagents = reagentList(...) }
end

addItem(ALCHEMY, 13510, 8846, 30, 13423, 10, 13468, 1, 8925, 1)
addItem(ALCHEMY, 13511, 13463, 30, 13467, 10, 13468, 1, 8925, 1)
addItem(ALCHEMY, 13512, 13463, 30, 13465, 10, 13468, 1, 8925, 1)
addItem(ALCHEMY, 13452, 13465, 2, 13466, 2, 8925, 1)
addItem(ALCHEMY, 13446, 13464, 2, 13465, 1, 8925, 1)
addItem(ALCHEMY, 13444, 13463, 3, 13467, 2, 8925, 1)
addItem(ALCHEMY, 13457, 7068, 1, 13463, 1, 8925, 1)
addItem(ALCHEMY, 13456, 7070, 1, 13463, 1, 8925, 1)
addItem(ALCHEMY, 13458, 7067, 1, 13463, 1, 8925, 1)
addItem(ALCHEMY, 13445, 13423, 2, 8838, 1, 8925, 1)
addItem(ALCHEMY, 9206, 8838, 1, 8846, 1, 8925, 1)
addItem(ALCHEMY, 12360, 12359, 1, 12363, 1)
addItem(ALCHEMY, 9149, 3575, 4, 9262, 1, 8831, 4, 4625, 4)
addItem(SMITHING, 12784, 12360, 20, 12364, 2, 8170, 2)
addItem(SMITHING, 12640, 12359, 80, 12360, 12, 12364, 4)
addItem(SMITHING, 12404, 12365, 1)
addItem(TAILORING, 14046, 14048, 5, 8170, 2, 14341, 1)
addItem(TAILORING, 14155, 14048, 4, 14342, 1, 14341, 1)
addSpell(ENCHANTING, 20034, 14344, 4, 12811, 2)
addItem(ENGINEERING, 10646, 4338, 1, 10505, 3, 10560, 1)
addItem(LEATHERWORKING, 15564, 8170, 5)
addItem(LEATHERWORKING, 15062, 15417, 14, 8170, 8, 14341, 1)
addItem(COOKING, 20452, 20424, 1, 3713, 1)
addItem(COOKING, 13928, 13755, 1, 3713, 1)
addItem(FIRST_AID, 14530, 14047, 2)

-- Prix en cuivre. L'orbe de piété (12811) n'en a pas, pour montrer un coût incomplet.
local prices = {
  [8846] = 45 * SILVER, [13423] = 60 * SILVER, [13468] = 21 * GOLD, [8925] = 25 * SILVER,
  [13463] = 55 * SILVER, [13467] = 70 * SILVER, [13465] = 50 * SILVER, [13466] = 35 * SILVER,
  [13464] = 45 * SILVER, [7068] = 2 * GOLD, [7070] = 1 * GOLD, [7067] = 80 * SILVER,
  [8838] = 20 * SILVER, [12359] = 40 * SILVER, [12363] = 9 * GOLD, [3575] = 15 * SILVER,
  [9262] = 6 * GOLD, [8831] = 18 * SILVER, [4625] = 30 * SILVER, [12360] = 11 * GOLD,
  [12364] = 3 * GOLD, [8170] = 12 * SILVER, [12365] = 8 * SILVER, [14048] = 90 * SILVER,
  [14341] = 50 * SILVER, [14342] = 14 * GOLD, [14344] = 5 * GOLD, [4338] = 9 * SILVER,
  [10505] = 22 * SILVER, [10560] = 1 * GOLD, [15417] = 4 * GOLD, [20424] = 30 * SILVER,
  [3713] = 2 * SILVER, [13755] = 16 * SILVER, [14047] = 11 * SILVER,
}

local GUILD, FRIENDS = "guild", "friends"

function ns.createFakeData(now)
  local function profession(skillLine, level, scannedAgo, known)
    return {
      skillLine = skillLine, level = level, maxLevel = 300, recipes = known,
      scannedAt = scannedAgo and now - scannedAgo,
    }
  end

  local members = {
    {
      name = "Sylwen Brumeval", class = "DRUID", mine = true, online = true, groups = { GUILD, FRIENDS },
      professions = {
        profession(ALCHEMY, 285, 3 * HOUR, { 13446, 13444, 13445, 9206, 9149 }),
        profession(HERBALISM, 300, 3 * HOUR),
        profession(COOKING, 225, DAY, { 13928 }),
        profession(FIRST_AID, 300, DAY, { 14530 }),
      },
    },
    {
      name = "Torgar Noirmont", class = "PALADIN", mine = true, online = false,
      lastSeen = now - 3 * DAY, groups = { GUILD },
      professions = {
        profession(SMITHING, 270, 3 * DAY, { 12404 }),
        profession(MINING, 290),
      },
    },
    {
      name = "Lyrandel Aubétoile", class = "MAGE", online = true, groups = { GUILD },
      professions = {
        profession(ALCHEMY, 300, 2 * HOUR,
          { 13510, 13511, 13512, 13452, 13446, 13444, 13457, 13456, 13458, 13445, 9206, 12360, 9149 }),
        profession(TAILORING, 300, 2 * HOUR, { 14046, 14155 }),
      },
    },
    {
      name = "Brakk Tranchefer", class = "WARRIOR", online = false, lastSeen = now - 2 * HOUR,
      groups = { GUILD, FRIENDS },
      professions = {
        profession(SMITHING, 300, 2 * HOUR, { 12784, 12640, 12404 }),
        profession(ALCHEMY, 300, 5 * DAY, { 13510, 13452, 13446, 13457 }),
      },
    },
    {
      name = "Mélisse Vertfeuille", class = "HUNTER", online = false, lastSeen = now - 30 * HOUR,
      groups = { FRIENDS },
      professions = {
        profession(ALCHEMY, 295, 2 * DAY, { 13510, 13446, 13457, 12360, 9149 }),
        profession(LEATHERWORKING, 300, 2 * DAY, { 15564, 15062 }),
        profession(COOKING, 300, 2 * DAY, { 20452, 13928 }),
      },
    },
    {
      name = "Ozrik Brasemèche", class = "ROGUE", online = true, groups = { FRIENDS },
      professions = {
        profession(ENGINEERING, 300, 4 * HOUR, { 10646 }),
        profession(ENCHANTING, 300, 4 * HOUR, { 20034 }),
      },
    },
    {
      name = "Isaure Clairval", class = "PRIEST", online = false, lastSeen = now - 12 * DAY,
      groups = { GUILD },
      professions = {
        profession(TAILORING, 280, 12 * DAY, { 14046 }),
        profession(ENCHANTING, 265, 12 * DAY, { 20034 }),
      },
    },
    -- Joueurs qui n'ont pas l'addon : on ne connaît que leur nom et leur groupe.
    { name = "Torvin Rochebrune", class = "SHAMAN", online = true, groups = { GUILD } },
    { name = "Edda Grisemine", class = "WARLOCK", online = false, groups = { FRIENDS } },
  }

  return {
    groups = {
      { id = GUILD, name = "Guilde d'exemple", isGuild = true, shared = true },
      { id = FRIENDS, name = "Communauté d'exemple", shared = true },
    },
    members = members,
    recipes = recipes,
    prices = prices,
    pricesAt = now - 9 * HOUR,
    lastSync = now - 12 * 60,
    placedOrders = {
      {
        recipeID = 13510, quantity = 5, player = "Lyrandel Aubétoile", reagents = "ME", status = "accepted",
        createdAt = now - 30 * HOUR, canPrepare = true, checked = true, missing = reagentList(8846, 120, 13423, 50, 13468, 5, 8925, 5),
      },
      {
        recipeID = 13446, quantity = 20, player = "Brakk Tranchefer", reagents = "ME", status = "new",
        createdAt = now - 12 * 60, canPrepare = true, checked = true, missing = reagentList(13464, 40, 8925, 20),
      },
      {
        recipeID = 9149, quantity = 1, player = "Mélisse Vertfeuille", reagents = "CRAFTER",
        status = "crafted", createdAt = now - 2 * HOUR, missing = {},
      },
    },
    receivedOrders = {
      {
        recipeID = 13445, quantity = 3, player = "Brakk Tranchefer", reagents = "DISCUSS", status = "new",
        createdAt = now - 3 * HOUR, note = "Pour le raid de vendredi",
      },
      {
        recipeID = 14530, quantity = 10, player = "Mélisse Vertfeuille", reagents = "CLIENT", status = "accepted",
        createdAt = now - 2 * DAY,
      },
    },
  }
end
