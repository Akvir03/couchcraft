-- Données montrées par l'interface, tirées des données enregistrées. Module pur, sans API du jeu.
local _, ns = ...

local LiveData = {}
ns.LiveData = LiveData

-- Un métier de récolte n'a pas de fenêtre à scanner : la date de lecture du niveau suffit.
local function scanDate(record, skillLine)
  if not record then return nil end
  return record.scans[skillLine] or (ns.GATHERING[skillLine] and record.levelsAt) or nil
end

local function buildMember(db, name, me)
  local profile, record = db.characters[name], db.mine[name]
  local member = {
    name = name, class = profile.class, mine = record ~= nil, online = name == me,
    lastSeen = record and record.lastSeen, groups = {}, professions = {},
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

-- Les groupes, les prix et les commandes sont vides : ils viendront avec leurs étapes.
function LiveData.build(db, me)
  local members = {}
  for name in pairs(db.characters) do members[#members + 1] = buildMember(db, name, me) end
  table.sort(members, function(a, b)
    if a.online ~= b.online then return a.online end
    return ns.Text.normalize(a.name) < ns.Text.normalize(b.name)
  end)
  return {
    members = members, recipes = buildRecipes(db),
    groups = {}, prices = {}, placedOrders = {}, receivedOrders = {},
  }
end
