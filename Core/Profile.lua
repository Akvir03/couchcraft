-- Fiche d'un personnage : construction et contrôle. Module pur, sans API du jeu.
local _, ns = ...

local Profile = {}
ns.Profile = Profile

-- Un métier absent n'est retiré que s'il manque encore après ce délai (secondes) : le jeu
-- peut répondre trop tôt, et une liste incomplète ne doit pas effacer des recettes.
Profile.ABSENCE_DELAY = 10

local MAX_CLOCK_GAP = 300 -- avance tolérée sur l'heure du serveur, en secondes
local MAX_PROFESSIONS, MAX_RECIPES = 20, 3000
local MAX_COMMUNITIES, MAX_NAME, MAX_UID = 100, 80, 64

function Profile.new(class)
  return { class = class, communities = {}, noExternal = false, professions = {} }
end

-- levels : { { skillLine, name, level, maxLevel }… }, tous les métiers donnés par le jeu
-- absences : { [skillLine] = date de la première absence }, gardé d'un appel à l'autre
-- Renvoie vrai s'il faut revérifier plus tard un métier absent.
function Profile.setLevels(profile, levels, absences, now)
  local present = {}
  for _, entry in ipairs(levels) do
    present[entry.skillLine] = true
    absences[entry.skillLine] = nil
    local profession = profile.professions[entry.skillLine] or {}
    profile.professions[entry.skillLine] = profession
    profession.name, profession.level, profession.maxLevel = entry.name, entry.level, entry.maxLevel
  end

  local missing, waiting = {}, false
  for skillLine in pairs(profile.professions) do
    if not present[skillLine] then missing[#missing + 1] = skillLine end
  end
  for _, skillLine in ipairs(missing) do
    absences[skillLine] = absences[skillLine] or now
    if now - absences[skillLine] >= Profile.ABSENCE_DELAY then
      profile.professions[skillLine], absences[skillLine] = nil, nil
    else
      waiting = true
    end
  end
  return waiting
end

-- Remplace la liste des recettes connues. Renvoie faux si le personnage n'a pas ce métier.
function Profile.setRecipes(profile, skillLine, recipeIDs)
  local profession = profile.professions[skillLine]
  if not profession then return false end
  local seen, recipes = {}, {}
  for _, recipeID in ipairs(recipeIDs) do
    if not seen[recipeID] then
      seen[recipeID] = true
      recipes[#recipes + 1] = recipeID
    end
  end
  table.sort(recipes)
  profession.recipes = recipes
  return true
end

-- Cuisine, secourisme et pêche, affichés après les métiers principaux
local SECONDARY = { [185] = true, [129] = true, [356] = true }

-- Métiers de la fiche dans un ordre fixe : { skillLine, name, level, maxLevel, recipes }
function Profile.list(profile)
  local list = {}
  for skillLine, profession in pairs(profile.professions) do
    list[#list + 1] = {
      skillLine = skillLine, name = profession.name, level = profession.level,
      maxLevel = profession.maxLevel, recipes = profession.recipes,
    }
  end
  table.sort(list, function(a, b)
    local secondA, secondB = SECONDARY[a.skillLine] or false, SECONDARY[b.skillLine] or false
    if secondA ~= secondB then return secondB end
    return a.skillLine < b.skillLine
  end)
  return list
end

-- Un nom reçu est affiché tel quel : « | » permettrait d'y glisser des codes de mise en forme.
function Profile.isName(text)
  return type(text) == "string" and text ~= "" and #text <= MAX_NAME and not text:find("[|%c]")
end

-- Identifiant de compte : absent, ou des chiffres hexadécimaux
local function isUid(uid)
  return uid == nil or type(uid) == "string" and #uid <= MAX_UID and uid:find("^%x+$") ~= nil
end

local function hasGroups(profile)
  if profile.guild ~= nil and type(profile.guild) ~= "number" then return false end
  local count = 0
  for clubId in pairs(profile.communities) do
    count = count + 1
    if count > MAX_COMMUNITIES or type(clubId) ~= "number" then return false end
  end
  return true
end

local function isProfession(skillLine, profession)
  if type(skillLine) ~= "number" or type(profession) ~= "table" then return false end
  if type(profession.level) ~= "number" or type(profession.maxLevel) ~= "number" then return false end
  if profession.name ~= nil and not Profile.isName(profession.name) then return false end
  if profession.recipes == nil then return true end
  if type(profession.recipes) ~= "table" or #profession.recipes > MAX_RECIPES then return false end
  for _, recipeID in pairs(profession.recipes) do
    if type(recipeID) ~= "number" then return false end
  end
  return true
end

-- Vrai si la fiche a le bon format et une date plausible.
function Profile.check(profile, now)
  if type(profile) ~= "table" or type(profile.class) ~= "string" or not profile.class:find("^%u+$") or type(profile.signature) ~= "string"
    or type(profile.updatedAt) ~= "number" or type(profile.communities) ~= "table"
    or type(profile.professions) ~= "table" then
    return false
  end
  if profile.updatedAt > now + MAX_CLOCK_GAP or not hasGroups(profile) or not isUid(profile.accountUid) then
    return false
  end
  local count = 0
  for skillLine, profession in pairs(profile.professions) do
    count = count + 1
    if count > MAX_PROFESSIONS or not isProfession(skillLine, profession) then return false end
  end
  return true
end

-- Copie d'une fiche reçue, réduite aux champs connus. Renvoie nil si elle est invalide.
function Profile.clean(received, now)
  if not Profile.check(received, now) then return nil end
  local profile = Profile.new(received.class)
  profile.guild, profile.noExternal = received.guild, received.noExternal == true
  profile.accountUid = received.accountUid
  profile.signature, profile.updatedAt = received.signature, received.updatedAt
  for clubId in pairs(received.communities) do profile.communities[clubId] = true end
  for skillLine, profession in pairs(received.professions) do
    local clean = { name = profession.name, level = profession.level, maxLevel = profession.maxLevel }
    profile.professions[skillLine] = clean
    if profession.recipes then Profile.setRecipes(profile, skillLine, profession.recipes) end
  end
  if ns.Signature.compute(profile) ~= profile.signature then return nil end
  return profile
end
