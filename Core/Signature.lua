-- Empreinte d'une fiche de personnage : identique tant que rien d'important n'a changé.
-- Module pur, sans API du jeu.
local _, ns = ...

local Signature = {}
ns.Signature = Signature

local MODULUS, MULTIPLIER = 4294967291, 65599 -- plus grand nombre premier sur 32 bits

local function sortedKeys(source)
  local keys = {}
  for key in pairs(source) do keys[#keys + 1] = key end
  table.sort(keys)
  return keys
end

local function sortedCopy(list)
  local result = {}
  for index, value in ipairs(list) do result[index] = value end
  table.sort(result)
  return result
end

-- Les produits restent sous 2^53 : le calcul est exact avec les nombres de Lua.
function Signature.hash(text)
  local value = 5381
  for index = 1, #text do
    value = (value * MULTIPLIER + text:byte(index)) % MODULUS
  end
  -- En deux moitiés : %x n'accepte pas les grands nombres partout.
  return ("%04x%04x"):format(math.floor(value / 65536), value % 65536)
end

-- Champs mis bout à bout dans un ordre fixe. La date et les noms affichés n'y sont pas :
-- ils ne doivent pas faire croire à un changement.
local function describe(profile)
  local parts = {
    tostring(profile.class), tostring(profile.guild), tostring(profile.noExternal == true),
    tostring(profile.accountUid), table.concat(sortedKeys(profile.communities), ","),
  }
  for _, skillLine in ipairs(sortedKeys(profile.professions)) do
    local profession = profile.professions[skillLine]
    local recipes = profession.recipes and table.concat(sortedCopy(profession.recipes), ",") or "?"
    parts[#parts + 1] = ("%s:%s/%s:%s"):format(skillLine, profession.level, profession.maxLevel, recipes)
  end
  return table.concat(parts, "|")
end

function Signature.compute(profile)
  return Signature.hash(describe(profile))
end
