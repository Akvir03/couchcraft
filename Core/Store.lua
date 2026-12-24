-- Données enregistrées : valeurs par défaut et format. Module pur, sans API du jeu.
local _, ns = ...

local Store = {}
ns.Store = Store

Store.VERSION = 2 -- 2 : les commandes ont un suivi

local DEFAULT_WINDOW = { width = 854, height = 588, scale = 1, tab = "catalog" }
local DEFAULT_MINIMAP = { shown = true, angle = 215 } -- angle en degrés autour de la minicarte

-- Réglages de l'onglet Options
local DEFAULT_OPTIONS = {
  shareGuild = true,
  shareCommunities = {},
  language = "auto", -- « auto » : comme le jeu ; sinon « frFR » ou « enUS »
  notifyChat = true,
  notifySound = true,
  mailDelivered = true, -- marquer livrée après l'envoi d'une livraison (panneau du courrier)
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

-- Tables de données. Les six dernières restent sur ce PC :
--   mine       mes personnages : dates de scan, dernier passage, groupes
--   presence   [nom] = { seen = vu en ligne, since = fiche reçue la première fois }
--   forgotten  [nom] = trace d'une fiche retirée, pour ne pas la reprendre aussitôt
--   pricesAt   [faction] = dernière mise à jour des prix d'Auctionator
--   orderStates  [identifiant] = ce que ce PC sait d'une commande (voir Orders.lua)
--   ownOrders    [identifiant] = commande entre deux de mes personnages
local DATA_TABLES = {
  "characters", "recipes", "orders", "linkRequests",
  "mine", "presence", "forgotten", "pricesAt", "orderStates", "ownOrders",
}

local DAY = 86400
local FORGET_AFTER = 30 * DAY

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
  for key, defaults in pairs({ window = DEFAULT_WINDOW, minimap = DEFAULT_MINIMAP, options = DEFAULT_OPTIONS }) do
    if type(db[key]) ~= "table" then db[key] = {} end
    fill(db[key], defaults)
  end
  for _, key in ipairs(DATA_TABLES) do
    if type(db[key]) ~= "table" then db[key] = {} end
  end
  if db.version == 1 then ns.Orders.upgrade(db) end
  if type(db.version) ~= "number" or db.version < Store.VERSION then db.version = Store.VERSION end

  local broken = {}
  for name, profile in pairs(db.characters) do
    if not ns.Profile.check(profile, now) then broken[#broken + 1] = name end
  end
  for _, name in ipairs(broken) do db.characters[name] = nil end

  local oldLinks = {}
  for uid, request in pairs(db.linkRequests) do
    if not ns.Links.check(request, now) then oldLinks[#oldLinks + 1] = uid end
  end
  for _, uid in ipairs(oldLinks) do db.linkRequests[uid] = nil end
  ns.Orders.clean(db, now)
  if db.test ~= nil then ns.TestMode.prepare(db, now) end

  local expired = {}
  for name, trace in pairs(db.forgotten) do
    if now - trace.removedAt > FORGET_AFTER then expired[#expired + 1] = name end
  end
  for _, name in ipairs(expired) do db.forgotten[name] = nil end
  return db
end

---------------------------------------------------------------------------
-- Fiches de personnages
---------------------------------------------------------------------------
-- Copie à modifier avant de la donner à saveCharacter, ou nil si le personnage est inconnu.
function Store.copyCharacter(db, name)
  return db.characters[name] and copy(db.characters[name])
end

-- Reporte mes options sur la fiche d'un de mes personnages : retrait et groupes cochés.
-- Une communauté est désignée par son numéro seul : son nom ne regarde pas les autres groupes.
-- L'identifiant de compte relie mes personnages entre eux : il ne sort que si c'est utile.
local function applyOptions(db, record, profile)
  profile.noExternal = db.options.noExternal
  local isExternal = db.options.externalSync and not db.options.noExternal
  profile.accountUid = isExternal and db.accountUid or nil
  if not record.groups then return end -- groupes pas encore lus
  profile.guild = db.options.shareGuild and record.groups.guild or nil
  profile.communities = {}
  for clubId in pairs(record.groups.communities) do
    if db.options.shareCommunities[clubId] then profile.communities[clubId] = true end
  end
end

-- Enregistre la fiche seulement si elle a changé. Renvoie vrai dans ce cas.
function Store.saveCharacter(db, name, profile, now)
  if db.mine[name] then applyOptions(db, db.mine[name], profile) end
  local current = db.characters[name]
  local signature = ns.Signature.compute(profile)
  if current and current.signature == signature then return false end
  profile.signature = signature
  -- La date avance toujours, sinon la version précédente pourrait l'emporter ailleurs.
  profile.updatedAt = current and math.max(now, current.updatedAt + 1) or now
  db.characters[name] = profile
  return true
end

-- À appeler après un changement d'option : elles valent pour tous mes personnages.
function Store.refreshMine(db, now)
  for name in pairs(db.mine) do
    local profile = Store.copyCharacter(db, name)
    if profile then Store.saveCharacter(db, name, profile, now) end
  end
end

function Store.setNoExternal(db, noExternal, now)
  db.options.noExternal = noExternal
  Store.refreshMine(db, now)
end

-- Identifiant aléatoire : 32 chiffres hexadécimaux, sans rapport avec le compte ni le joueur.
function Store.newUid(random)
  local parts = {}
  for index = 1, 8 do parts[index] = ("%04x"):format(random(0, 65535)) end
  return table.concat(parts)
end

-- external : { icons = { [recipeID] = numéro }, items = { [itemID] = { [langue] = nom } } }
-- N'existe que si l'option est activée. L'identifiant de compte, lui, est gardé sur ce PC.
function Store.setExternalSync(db, enabled, now, createUid)
  db.options.externalSync = enabled
  if enabled then
    db.accountUid = db.accountUid or createUid()
    db.external = fill(type(db.external) == "table" and db.external or {}, { icons = {}, items = {} })
  else
    db.external = nil
  end
  Store.refreshMine(db, now)
end

function Store.setShared(db, clubId, shared, now)
  db.options.shareCommunities[clubId] = shared or nil
  Store.refreshMine(db, now)
end

function Store.resetOptions(db, now)
  db.options, db.external = copy(DEFAULT_OPTIONS), nil
  Store.refreshMine(db, now)
end

-- groups : { guild, communities = { [clubId] = true } }, les groupes réels du personnage
function Store.setGroups(db, name, groups, now)
  db.mine[name] = db.mine[name] or { scans = {} }
  db.mine[name].groups = groups
  local profile = Store.copyCharacter(db, name)
  return profile ~= nil and Store.saveCharacter(db, name, profile, now)
end

function Store.belongs(profile, clubId)
  return profile.guild == clubId or profile.communities[clubId] == true
end

---------------------------------------------------------------------------
-- Fiches des autres joueurs
---------------------------------------------------------------------------
local function presenceOf(db, name)
  local presence = db.presence[name] or {}
  db.presence[name] = presence
  return presence
end

-- Une date plus ancienne ne recule jamais la dernière.
function Store.markSeen(db, name, at)
  local presence = presenceOf(db, name)
  presence.seen = math.max(presence.seen or 0, at)
end

-- Reçoit une fiche. Renvoie vrai si elle est gardée. me : personnage connecté.
function Store.receive(db, name, received, me, now)
  local profile = ns.Profile.isName(name) and ns.Profile.clean(received, now)
  if not profile then return false end
  local current = db.characters[name]
  if current and current.signature == profile.signature then return false end
  if not ns.Merge.isNewer(profile, current) then return false end
  if name == me and current then
    -- Ce que le jeu me montre fait foi : ma fiche repasse devant.
    current.updatedAt = profile.updatedAt + 1
    return false
  end
  local trace = db.forgotten[name]
  if trace and not ns.Merge.isNewer(profile, trace) then return false end
  db.forgotten[name] = nil
  db.characters[name] = profile
  local presence = presenceOf(db, name)
  presence.since = presence.since or now
  return true
end

-- Retire les personnages non vus depuis longtemps et ceux qui ont quitté leur groupe.
-- hasLeft(name, profile) : vrai seulement si on en est sûr. Renvoie le nombre de fiches retirées.
function Store.clean(db, now, hasLeft)
  local old, left = {}, {}
  for name, profile in pairs(db.characters) do
    if not db.mine[name] then
      local presence = db.presence[name] or {}
      local lastNews = math.max(presence.seen or 0, presence.since or 0, profile.updatedAt)
      if db.options.removeLeft and hasLeft(name, profile) then
        left[#left + 1] = name
      elseif now - lastNews > db.options.cleanupDays * DAY then
        old[#old + 1] = name
      end
    end
  end
  for _, name in ipairs(old) do
    local profile = db.characters[name]
    db.forgotten[name] = {
      signature = profile.signature, updatedAt = profile.updatedAt, removedAt = now,
      guild = profile.guild, communities = profile.communities,
    }
    db.characters[name], db.presence[name] = nil, nil
  end
  -- Pas de trace pour un départ : la liste des membres suffit à refuser sa fiche.
  for _, name in ipairs(left) do db.characters[name], db.presence[name] = nil, nil end
  return #old + #left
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
