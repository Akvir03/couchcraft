-- Description des recettes : objet, composants et nom, demandés au jeu.
-- Le jeu répond aussi pour les métiers que mon personnage n'a pas : les autres joueurs
-- n'ont donc à transmettre que des numéros de recette.
local _, ns = ...

local RecipeBook = {}
ns.RecipeBook = RecipeBook

local BATCH, BATCH_DELAY, COMBAT_DELAY = 20, 0.1, 5

local asked = {}      -- recettes déjà demandées depuis la connexion
local queue = {}      -- { recipeID, skillLine }…
local running = false

-- Renvoie vrai si le dictionnaire a changé.
function RecipeBook.describe(recipeID, skillLine, name)
  if asked[recipeID] then return false end
  asked[recipeID] = true
  local schematic = C_TradeSkillUI.GetRecipeSchematic(recipeID, false)
  if not schematic then return false end
  local reagents = {}
  for _, slot in ipairs(schematic.reagentSlotSchematics) do
    local reagent = slot.reagents[1]
    if slot.required and reagent and reagent.itemID then
      reagents[#reagents + 1] = { itemID = reagent.itemID, quantity = slot.quantityRequired }
    end
  end
  if not schematic.outputItemID and #reagents == 0 then return false end -- recette inconnue du jeu
  local recipe = { itemID = schematic.outputItemID, skillLineID = skillLine, reagents = reagents }
  return ns.Store.saveRecipe(ns.db, recipeID, recipe, GetLocale(), name)
end

-- Nombre d'objets donnés par une fabrication : minimum et maximum
function RecipeBook.yield(recipeID)
  local schematic = C_TradeSkillUI.GetRecipeSchematic(recipeID, false)
  if not schematic then return 1, 1 end
  return schematic.quantityMin, schematic.quantityMax
end

local function work()
  if InCombatLockdown() then
    C_Timer.After(COMBAT_DELAY, work)
    return
  end
  local changed = false
  for _ = 1, math.min(BATCH, #queue) do
    local entry = table.remove(queue)
    local info = C_TradeSkillUI.GetRecipeInfo(entry.recipeID)
    if info and info.name and RecipeBook.describe(entry.recipeID, entry.skillLine, info.name) then
      changed = true
    end
    asked[entry.recipeID] = true
  end
  if changed then ns.dataChanged() end
  if #queue > 0 then
    C_Timer.After(BATCH_DELAY, work)
    return
  end
  running = false
  RecipeBook.describeMissing() -- fiches arrivées entre-temps
end

-- Décrit, par petits lots, les recettes des fiches reçues.
function RecipeBook.describeMissing()
  if running then return end
  local listed = {}
  for _, profile in pairs(ns.db.characters) do
    for skillLine, profession in pairs(profile.professions) do
      for _, recipeID in ipairs(profession.recipes or {}) do
        if not ns.db.recipes[recipeID] and not asked[recipeID] and not listed[recipeID] then
          listed[recipeID] = true
          queue[#queue + 1] = { recipeID = recipeID, skillLine = skillLine }
        end
      end
    end
  end
  if #queue == 0 then return end
  running = true
  C_Timer.After(BATCH_DELAY, work)
end
