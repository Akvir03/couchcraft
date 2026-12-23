-- Messages échangés entre joueurs, version 1. Module pur, sans API du jeu.
--   HELLO   prints            « voici l'empreinte de mes données »
--   OFFER   prints            « les miennes sont différentes »
--   INDEX   index             liste des signatures et des dates
--   WANT    ids, giving, prints  fiches demandées, nombre de fiches qui vont suivre, empreinte
--   DATA    items             fiches demandées
--   CHANGED items             fiche qui vient de changer
-- Chaque contenu est rangé par sorte de données (character, link, order2). Une sorte dont le
-- format change prend un nouveau nom : les versions précédentes l'ignorent, sans la redemander.
local _, ns = ...

local Protocol = {}
ns.Protocol = Protocol

Protocol.VERSION = 1

-- Vrai si content est { [sorte] = table dont chaque élément passe isValid(clé, valeur) }
local function byKind(content, isValid)
  if type(content) ~= "table" then return false end
  for kind, entries in pairs(content) do
    if type(kind) ~= "string" or type(entries) ~= "table" then return false end
    for key, value in pairs(entries) do
      if not isValid(key, value) then return false end
    end
  end
  return true
end

local function hasPrints(message)
  if type(message.prints) ~= "table" then return false end
  for kind, print in pairs(message.prints) do
    if type(kind) ~= "string" or type(print) ~= "string" then return false end
  end
  return true
end

local function hasItems(message)
  return byKind(message.items, function(id, item) return type(id) == "string" and type(item) == "table" end)
end

local FORMATS = {
  HELLO = hasPrints,
  OFFER = hasPrints,
  INDEX = function(message)
    return byKind(message.index, function(id, entry)
      return type(id) == "string" and type(entry) == "table"
        and type(entry.signature) == "string" and type(entry.updatedAt) == "number"
    end)
  end,
  WANT = function(message)
    return type(message.giving) == "number" and hasPrints(message)
      and byKind(message.ids, function(_, id) return type(id) == "string" end)
  end,
  DATA = hasItems,
  CHANGED = hasItems,
}

function Protocol.build(kind, group, fields)
  local message = { v = Protocol.VERSION, type = kind, group = group }
  for key, value in pairs(fields) do message[key] = value end
  return message
end

-- Renvoie vrai, ou faux et la raison : version, type ou format.
function Protocol.check(message)
  if type(message) ~= "table" then return false, "format" end
  if message.v ~= Protocol.VERSION then return false, "version" end
  local isValid = FORMATS[message.type]
  if not isValid then return false, "type" end
  if type(message.group) ~= "number" or not isValid(message) then return false, "format" end
  return true
end
