-- Relie les commandes au jeu : en passer une, changer un statut, prévenir le joueur.
local _, ns = ...
local L = ns.L

local OrderBook = {}
ns.OrderBook = OrderBook

local LOGIN_DELAY = 8 -- après les messages d'accueil du jeu

-- Le nom de l'objet peut manquer juste après la connexion : celui de la recette est déjà enregistré.
local function describe(order)
  local recipe = ns.db.recipes[order.recipeID]
  local name = recipe and recipe.names[GetLocale()] or C_Spell.GetSpellName(order.recipeID) or L.LOADING
  return L.ORDER_ITEM:format(order.quantity, name)
end

-- fields : to, recipeID, quantity, matsBy, note. Renvoie vrai si la commande est passée.
function OrderBook.place(fields)
  local id, reason = ns.Orders.place(ns.db, {
    from = ns.me, to = fields.to, recipeID = fields.recipeID, quantity = fields.quantity,
    matsBy = fields.matsBy, note = fields.note,
  }, GetServerTime(), math.random)
  if not id then
    ns.print(L["ORDER_RESULT_" .. reason])
    return false
  end
  ns.print(L.ORDER_RESULT_saved:format(fields.to, describe(ns.db.orders[id])))
  ns.dataChanged()
  return true
end

function OrderBook.setStatus(id, status)
  ns.Orders.setStatus(ns.db, id, status, GetServerTime())
  ns.dataChanged()
end

function OrderBook.setChecked(id, checked)
  ns.Orders.setChecked(ns.db, id, checked)
end

-- Sacs et banque du personnage connecté
function OrderBook.countItem(itemID)
  return C_Item.GetItemCount(itemID, true)
end

-- Annonce ce qui a changé sur mes commandes, une seule fois. En combat, ce sera pour après.
function OrderBook.announce()
  if InCombatLockdown() then return end
  local options, hasNewOrder = ns.db.options, false
  for _, entry in ipairs(ns.Orders.news(ns.db, GetServerTime())) do
    local order = entry.order
    if options.notifyChat then
      ns.print(L["ORDER_NEWS_" .. order.status]:format(entry.role == "client" and order.to or order.from, describe(order)))
    end
    hasNewOrder = hasNewOrder or entry.role == "crafter"
    ns.Orders.markTold(ns.db, entry.id)
  end
  if hasNewOrder and options.notifySound then PlaySound(SOUNDKIT.AUCTION_WINDOW_OPEN) end
end

function OrderBook.start()
  local frame = CreateFrame("Frame")
  frame:RegisterEvent("PLAYER_REGEN_ENABLED")
  frame:RegisterEvent("BAG_UPDATE_DELAYED")
  frame:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_REGEN_ENABLED" then
      OrderBook.announce()
    elseif ns.Window.isShown() then
      ns.refreshSoon() -- « Il te manque » dépend des sacs
    end
  end)
  C_Timer.After(LOGIN_DELAY, OrderBook.announce)
end
