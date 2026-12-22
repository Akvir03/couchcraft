-- Lecture de mes métiers : niveaux à tout moment, recettes quand la fenêtre d'un métier est ouverte.
-- Rien n'est lu pendant un combat, et une fiche identique n'est pas réécrite.
local _, ns = ...

local Scanner = {}
ns.Scanner = Scanner

local LOGIN_DELAY = 5               -- le jeu ne connaît pas tout de suite les métiers
local GROUP_DELAY = 0.3             -- réunit les événements qui arrivent en rafale
local READY_DELAY, READY_TRIES = 0.25, 40

local absences = {}                 -- métiers absents en attente de confirmation
local described = {}                -- recettes déjà décrites depuis la connexion
local windowOpen = false
local planned = {}                  -- lectures déjà programmées
local postponed = {}                -- lectures à reprendre après le combat
local readLevels, readRecipes

-- Dernier scan, pour /couch debug : at, skillLine, result, learned, total
Scanner.last = nil

-- attempt : numéro de l'essai quand la liste des recettes n'était pas prête
local function plan(kind, delay, attempt)
  if planned[kind] then return end
  planned[kind] = true
  C_Timer.After(delay or GROUP_DELAY, function()
    planned[kind] = nil
    if InCombatLockdown() then
      postponed[kind] = true
    elseif kind == "levels" then
      readLevels()
    elseif windowOpen then
      readRecipes(attempt or 1)
    end
  end)
end

---------------------------------------------------------------------------
-- Fiche du personnage
---------------------------------------------------------------------------
local function myRecord()
  local record = ns.db.mine[ns.me]
  if not record then
    record = {}
    ns.db.mine[ns.me] = record
  end
  record.scans = record.scans or {}
  return record
end

-- GetProfessions laisse des positions vides : on lit toutes les positions, sans s'arrêter à la première.
local function professionLevels()
  local levels = {}
  local function add(...)
    for position = 1, select("#", ...) do
      local index = select(position, ...)
      if index then
        local name, _, level, maxLevel, _, _, skillLine = GetProfessionInfo(index)
        if name and skillLine then
          levels[#levels + 1] = { skillLine = skillLine, name = name, level = level, maxLevel = maxLevel }
        end
      end
    end
  end
  add(GetProfessions())
  return levels
end

-- Copie de ma fiche avec les niveaux du moment
local function currentProfile()
  local now = GetServerTime()
  local profile = ns.Store.copyCharacter(ns.db, ns.me) or ns.Profile.new((UnitClassBase("player")))
  profile.noExternal = ns.db.options.noExternal
  if ns.Profile.setLevels(profile, professionLevels(), absences, now) then
    plan("levels", ns.Profile.ABSENCE_DELAY + 1)
  end
  myRecord().levelsAt = now
  return profile
end

local function save(profile)
  return ns.Store.saveCharacter(ns.db, ns.me, profile, GetServerTime())
end

function readLevels()
  if save(currentProfile()) then ns.dataChanged() end
end

---------------------------------------------------------------------------
-- Recettes
---------------------------------------------------------------------------
local function isMine()
  return not (C_TradeSkillUI.IsTradeSkillLinked() or C_TradeSkillUI.IsTradeSkillGuild()
    or C_TradeSkillUI.IsTradeSkillGuildMember() or C_TradeSkillUI.IsNPCCrafting())
end

local function describeRecipe(recipeID, skillLine, name)
  if described[recipeID] then return false end
  described[recipeID] = true
  local schematic = C_TradeSkillUI.GetRecipeSchematic(recipeID, false)
  local reagents = {}
  for _, slot in ipairs(schematic.reagentSlotSchematics) do
    local reagent = slot.reagents[1]
    if slot.required and reagent and reagent.itemID then
      reagents[#reagents + 1] = { itemID = reagent.itemID, quantity = slot.quantityRequired }
    end
  end
  local recipe = { itemID = schematic.outputItemID, skillLineID = skillLine, reagents = reagents }
  return ns.Store.saveRecipe(ns.db, recipeID, recipe, GetLocale(), name)
end

-- Recettes apprises. Le jeu donne aussi celles que je ne connais pas.
local function learnedRecipes(recipeIDs, profession, skillLine)
  local known = {}
  for _, recipeID in ipairs(profession.recipes or {}) do known[recipeID] = true end
  local learned, dictionaryChanged = {}, false
  for _, recipeID in ipairs(recipeIDs) do
    local info = C_TradeSkillUI.GetRecipeInfo(recipeID)
    if info and info.learned then
      learned[#learned + 1] = recipeID
      if describeRecipe(recipeID, skillLine, info.name) then dictionaryChanged = true end
    elseif not info and known[recipeID] then
      learned[#learned + 1] = recipeID -- pas de réponse cette fois : on ne l'oublie pas
    end
  end
  return learned, dictionaryChanged
end

local function report(result, skillLine, learned, total)
  Scanner.last = {
    at = GetServerTime(), result = result, skillLine = skillLine, learned = learned, total = total,
  }
end

function readRecipes(attempt)
  if not C_TradeSkillUI.IsTradeSkillReady() or C_TradeSkillUI.IsDataSourceChanging() then
    if attempt >= READY_TRIES then
      report("notReady")
      return
    end
    plan("recipes", READY_DELAY, attempt + 1)
    return
  end
  if not isMine() then
    report("foreign")
    return
  end

  local base = C_TradeSkillUI.GetBaseProfessionInfo()
  local skillLine = base and base.professionID
  local profile = currentProfile()
  local profession = profile.professions[skillLine]
  local recipeIDs = C_TradeSkillUI.GetAllRecipeIDs()
  if not profession or #recipeIDs == 0 then
    report(profession and "empty" or "unknown", skillLine)
    return
  end

  local learned, dictionaryChanged = learnedRecipes(recipeIDs, profession, skillLine)
  ns.Profile.setRecipes(profile, skillLine, learned)
  local changed = save(profile)
  myRecord().scans[skillLine] = GetServerTime()
  report(changed and "changed" or "same", skillLine, #learned, #recipeIDs)
  if changed or dictionaryChanged then ns.dataChanged() end
end

---------------------------------------------------------------------------
-- Événements
---------------------------------------------------------------------------
local handlers = {
  SKILL_LINES_CHANGED = function() plan("levels") end,
  TRADE_SKILL_SHOW = function()
    windowOpen = true
    plan("recipes")
  end,
  TRADE_SKILL_LIST_UPDATE = function()
    if windowOpen then plan("recipes") end
  end,
  TRADE_SKILL_CLOSE = function() windowOpen = false end,
  PLAYER_REGEN_ENABLED = function()
    for kind in pairs(postponed) do
      postponed[kind] = nil
      plan(kind)
    end
  end,
  PLAYER_LOGOUT = function() myRecord().lastSeen = GetServerTime() end,
}

function Scanner.start()
  local frame = CreateFrame("Frame")
  for event in pairs(handlers) do frame:RegisterEvent(event) end
  frame:SetScript("OnEvent", function(_, event) handlers[event]() end)
  plan("levels", LOGIN_DELAY)
end
