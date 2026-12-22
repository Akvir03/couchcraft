-- Synchronisation externe : icônes des recettes et noms des composants, demandés au jeu.
-- Rien n'est lu ni enregistré tant que l'option est désactivée.
local _, ns = ...

local ExternalBook = {}
ns.ExternalBook = ExternalBook

local BATCH, BATCH_DELAY, COMBAT_DELAY = 20, 0.1, 5

local asked = { recipe = {}, item = {} } -- déjà demandés depuis la connexion
local queue = {}                         -- { kind, id }…
local running = false
local frame = CreateFrame("Frame")

local function saveItemName(itemID, name)
  local names = ns.db.external.items[itemID] or {}
  names[GetLocale()] = name
  ns.db.external.items[itemID] = names
end

local readers = {}

function readers.recipe(recipeID)
  local info = C_TradeSkillUI.GetRecipeInfo(recipeID)
  ns.db.external.icons[recipeID] = info and info.icon or nil
end

-- Le nom d'un objet jamais vu arrive plus tard, avec ITEM_DATA_LOAD_RESULT.
function readers.item(itemID)
  local name = C_Item.GetItemNameByID(itemID)
  if name then saveItemName(itemID, name) else C_Item.RequestLoadItemDataByID(itemID) end
end

frame:SetScript("OnEvent", function(_, _, itemID, success)
  if not ns.db.external or not success or not asked.item[itemID] then return end
  local name = C_Item.GetItemNameByID(itemID)
  if name then saveItemName(itemID, name) end
end)

local function enqueue(kind, id)
  if asked[kind][id] then return end
  asked[kind][id] = true
  queue[#queue + 1] = { kind = kind, id = id }
end

local function work()
  if #queue > 0 and InCombatLockdown() then
    C_Timer.After(COMBAT_DELAY, work)
    return
  end
  if not ns.db.external then queue = {} end -- option désactivée entre-temps
  for _ = 1, math.min(BATCH, #queue) do
    local entry = table.remove(queue)
    readers[entry.kind](entry.id)
  end
  if #queue > 0 then
    C_Timer.After(BATCH_DELAY, work)
    return
  end
  running = false
  ExternalBook.update() -- recettes arrivées entre-temps
end

-- Complète, par petits lots, ce qui manque pour les recettes connues.
function ExternalBook.update()
  local external = ns.db.external
  if not external then
    asked, queue = { recipe = {}, item = {} }, {}
    frame:UnregisterEvent("ITEM_DATA_LOAD_RESULT")
    return
  end
  if running then return end
  local locale = GetLocale()
  for recipeID, recipe in pairs(ns.db.recipes) do
    if not external.icons[recipeID] then enqueue("recipe", recipeID) end
    for _, reagent in ipairs(recipe.reagents) do
      local names = external.items[reagent.itemID]
      if not (names and names[locale]) then enqueue("item", reagent.itemID) end
    end
  end
  if #queue == 0 then return end
  frame:RegisterEvent("ITEM_DATA_LOAD_RESULT")
  running = true
  C_Timer.After(BATCH_DELAY, work)
end

function ExternalBook.setEnabled(enabled)
  ns.Store.setExternalSync(ns.db, enabled, GetServerTime(), function() return ns.Store.newUid(math.random) end)
  ExternalBook.update()
end

function ExternalBook.start()
  if ns.db.options.externalSync then ExternalBook.setEnabled(true) end
end
