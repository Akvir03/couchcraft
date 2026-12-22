-- Données enregistrées : valeurs par défaut et format. Module pur, sans API du jeu.
local _, ns = ...

local Store = {}
ns.Store = Store

Store.VERSION = 1

local DEFAULT_WINDOW = { width = 854, height = 588, scale = 1, tab = "catalog" }
local DEFAULT_MINIMAP = { shown = true, angle = 215 } -- angle en degrés autour de la minicarte

-- Réglages de l'onglet Options
local DEFAULT_OPTIONS = {
  shareGuild = true,
  shareCommunities = {},
  notifyChat = true,
  notifySound = true,
  cleanupDays = 60,
  removeLeft = true,
  noExternal = false,
  externalSync = false,
  relay = false,
}

local function copy(source)
  local result = {}
  for key, value in pairs(source) do
    result[key] = type(value) == "table" and copy(value) or value
  end
  return result
end

-- Complète une table sauvegardée ; une valeur absente ou du mauvais type est remplacée.
local function fill(target, defaults)
  for key, value in pairs(defaults) do
    if type(target[key]) ~= type(value) then
      target[key] = type(value) == "table" and copy(value) or value
    end
  end
  return target
end

function Store.defaultWindow()
  return copy(DEFAULT_WINDOW)
end

-- Tables de données. mine reste sur ce PC : dates de scan et de passage de mes personnages.
local DATA_TABLES = { "characters", "recipes", "orders", "linkRequests", "mine" }

local function same(a, b)
  if type(a) ~= "table" or type(b) ~= "table" then return a == b end
  for key, value in pairs(a) do
    if not same(value, b[key]) then return false end
  end
  for key in pairs(b) do
    if a[key] == nil then return false end
  end
  return true
end

function Store.prepare(saved, now)
  local db = type(saved) == "table" and saved or {}
  if type(db.version) ~= "number" then db.version = Store.VERSION end
  for key, defaults in pairs({ window = DEFAULT_WINDOW, minimap = DEFAULT_MINIMAP, options = DEFAULT_OPTIONS }) do
    if type(db[key]) ~= "table" then db[key] = {} end
    fill(db[key], defaults)
  end
  for _, key in ipairs(DATA_TABLES) do
    if type(db[key]) ~= "table" then db[key] = {} end
  end

  local broken = {}
  for name, profile in pairs(db.characters) do
    if not ns.Profile.check(profile, now) then broken[#broken + 1] = name end
  end
  for _, name in ipairs(broken) do db.characters[name] = nil end
  return db
end

---------------------------------------------------------------------------
-- Fiches de personnages
---------------------------------------------------------------------------
-- Copie à modifier avant de la donner à saveCharacter, ou nil si le personnage est inconnu.
function Store.copyCharacter(db, name)
  return db.characters[name] and copy(db.characters[name])
end

-- Enregistre la fiche seulement si elle a changé. Renvoie vrai dans ce cas.
function Store.saveCharacter(db, name, profile, now)
  local current = db.characters[name]
  local signature = ns.Signature.compute(profile)
  if current and current.signature == signature then return false end
  profile.signature = signature
  -- La date avance toujours, sinon la version précédente pourrait l'emporter ailleurs.
  profile.updatedAt = current and math.max(now, current.updatedAt + 1) or now
  db.characters[name] = profile
  return true
end

-- Option de retrait : elle vaut pour tous mes personnages.
function Store.setNoExternal(db, noExternal, now)
  db.options.noExternal = noExternal
  for name in pairs(db.mine) do
    local profile = Store.copyCharacter(db, name)
    if profile then
      profile.noExternal = noExternal
      Store.saveCharacter(db, name, profile, now)
    end
  end
end

function Store.resetOptions(db, now)
  db.options = copy(DEFAULT_OPTIONS)
  Store.setNoExternal(db, db.options.noExternal, now)
end

---------------------------------------------------------------------------
-- Dictionnaire des recettes
---------------------------------------------------------------------------
-- recipe : itemID (absent pour un enchantement), skillLineID, reagents
-- Renvoie vrai si le dictionnaire a changé.
function Store.saveRecipe(db, recipeID, recipe, locale, name)
  local current = db.recipes[recipeID]
  local updated = {
    itemID = recipe.itemID, skillLineID = recipe.skillLineID, reagents = recipe.reagents,
    names = copy(current and current.names or {}),
  }
  updated.names[locale] = name
  if same(current, updated) then return false end
  db.recipes[recipeID] = updated
  return true
end
