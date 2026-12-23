-- Noms, icônes et qualités des objets, donnés par le jeu dans la langue du joueur.
local _, ns = ...

local Items = {}
ns.Items = Items

local refreshPlanned = false

-- Un objet encore inconnu du client arrive plus tard : l'interface se met alors à jour,
-- une seule fois même si beaucoup d'objets arrivent ensemble.
local frame = CreateFrame("Frame")
frame:RegisterEvent("ITEM_DATA_LOAD_RESULT")
frame:SetScript("OnEvent", function(_, _, itemID, success)
  if not success or not Items.requested[itemID] then return end
  Items.requested[itemID] = nil
  if refreshPlanned then return end
  refreshPlanned = true
  C_Timer.After(0.2, function()
    refreshPlanned = false
    ns.Window.refresh()
    ns.MailPanel.refresh()
  end)
end)

Items.requested = {}

function Items.name(itemID)
  local name = C_Item.GetItemNameByID(itemID)
  if name and name ~= "" then return name end
  if not Items.requested[itemID] then
    Items.requested[itemID] = true
    C_Item.RequestLoadItemDataByID(itemID)
  end
  return ns.L.LOADING
end

function Items.recipeName(recipe)
  if recipe.itemID then return Items.name(recipe.itemID) end
  return C_Spell.GetSpellName(recipe.spellID) or ns.L.LOADING
end

-- Couleur de la qualité ; un enchantement garde la couleur normale du texte.
function Items.recipeColor(recipe)
  local quality = recipe.itemID and C_Item.GetItemQualityByID(recipe.itemID)
  if not quality then return 1, 1, 1 end
  local r, g, b = C_Item.GetItemQualityColor(quality)
  return r, g, b
end

function Items.professionName(skillLine)
  return C_TradeSkillUI.GetTradeSkillDisplayName(skillLine)
end

function Items.professionIcon(skillLine)
  return C_TradeSkillUI.GetTradeSkillTexture(skillLine)
end
