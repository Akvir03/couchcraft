-- Données enregistrées : valeurs par défaut et format. Module pur, sans API du jeu.
local _, ns = ...

local Store = {}
ns.Store = Store

Store.VERSION = 1

local DEFAULT_WINDOW = { width = 854, height = 588, scale = 1, tab = "catalog" }
local DEFAULT_MINIMAP = { shown = true, angle = 215 } -- angle en degrés autour de la minicarte

-- Réglages de l'onglet Options. Le prototype ne les garde pas d'une session à l'autre.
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

function Store.defaultOptions()
  return copy(DEFAULT_OPTIONS)
end

function Store.prepare(saved)
  local db = type(saved) == "table" and saved or {}
  if type(db.version) ~= "number" then db.version = Store.VERSION end
  if type(db.window) ~= "table" then db.window = {} end
  fill(db.window, DEFAULT_WINDOW)
  if type(db.minimap) ~= "table" then db.minimap = {} end
  fill(db.minimap, DEFAULT_MINIMAP)
  return db
end
