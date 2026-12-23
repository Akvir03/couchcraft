-- Relie les commandes au jeu : en passer une, changer un statut, prévenir le joueur.
local _, ns = ...
local L = ns.L

local OrderBook = {}
ns.OrderBook = OrderBook

local LOGIN_DELAY = 8 -- après les messages d'accueil du jeu
local NAME_DELAY, NAME_TRIES = 0.5, 10 -- attente des noms d'objets pas encore chargés

local shoppingRequest -- dernier envoi demandé à Auctionator ; un nouveau clic le remplace

-- « 5 × Flacon des Titans ». Le nom de l'objet peut manquer juste après la connexion : celui de
-- la recette est déjà enregistré.
function OrderBook.describe(order)
  local recipe = ns.db.recipes[order.recipeID]
  local name = recipe and recipe.names[GetLocale()] or C_Spell.GetSpellName(order.recipeID) or L.LOADING
  return L.ORDER_ITEM:format(order.quantity, name)
end

-- fields : to, recipeID, quantity, matsBy, note. Renvoie vrai si la commande est passée.
-- Une commande à un personnage fictif reste dans les données de test : la synchro n'en sait rien.
function OrderBook.place(fields)
  local isTest = ns.TestMode.isActive(ns.db) and ns.TestMode.isTest(fields.to)
  local id, reason = (isTest and ns.TestMode or ns.Orders).place(ns.db, {
    from = ns.me, to = fields.to, recipeID = fields.recipeID, quantity = fields.quantity,
    matsBy = fields.matsBy, note = fields.note,
  }, GetServerTime(), math.random)
  if not id then
    ns.print(L["ORDER_RESULT_" .. reason])
    return false
  end
  ns.print((isTest and L.ORDER_RESULT_test or L.ORDER_RESULT_saved):format(fields.to, OrderBook.describe(fields)))
  if isTest then ns.refreshSoon() else ns.dataChanged() end
  return true
end

function OrderBook.setStatus(id, status)
  if ns.TestMode.isTestOrder(ns.db, id) then
    ns.TestMode.setStatus(ns.db, id, status, GetServerTime())
    ns.refreshSoon()
  else
    ns.Orders.setStatus(ns.db, id, status, GetServerTime())
    ns.dataChanged()
  end
end

function OrderBook.setChecked(id, checked)
  ns.Orders.setChecked(ns.TestMode.source(ns.db, id), id, checked)
end

-- Sacs et banque du personnage connecté
function OrderBook.countItem(itemID)
  return C_Item.GetItemCount(itemID, true)
end

---------------------------------------------------------------------------
-- Liste de courses
---------------------------------------------------------------------------
-- Auctionator cherche par nom : le jeu doit d'abord les avoir tous chargés.
local function loadNames(...)
  local complete = true
  for _, list in ipairs({ ... }) do
    for _, entry in ipairs(list) do
      local name = C_Item.GetItemNameByID(entry.itemID)
      entry.name = name ~= "" and name or nil
      if not entry.name then
        complete = false
        C_Item.RequestLoadItemDataByID(entry.itemID)
      end
    end
  end
  return complete
end

local function createList(auction, vendor)
  local terms, atVendor = {}, {}
  for index, entry in ipairs(auction) do terms[index] = { name = entry.name, quantity = entry.quantity } end
  for index, entry in ipairs(vendor) do atVendor[index] = L.ORDER_ITEM:format(entry.quantity, entry.name) end
  if not ns.AuctionPrices.createList(L.ADDON_NAME, terms) then
    ns.print(L.SHOPPING_FAILED)
    return
  end
  if #terms == 0 then
    ns.print(L.SHOPPING_EMPTY)
  else
    ns.print((#terms > 1 and L.SHOPPING_SENT_MANY or L.SHOPPING_SENT_ONE):format(#terms))
  end
  if #atVendor > 0 then ns.print(L.SHOPPING_VENDOR:format(table.concat(atVendor, L.LIST_SEPARATOR))) end
end

-- placedOrders : commandes passées de LiveData ; seules les cochées comptent
function OrderBook.sendShopping(placedOrders)
  local auction, vendor = ns.Orders.shoppingList(placedOrders, ns.AuctionPrices.isSoldByVendor)
  local request = {}
  shoppingRequest = request
  local function try(left)
    if shoppingRequest ~= request then return end
    if loadNames(auction, vendor) then
      createList(auction, vendor)
    elseif left == 0 then
      ns.print(L.SHOPPING_NO_NAMES)
    else
      C_Timer.After(NAME_DELAY, function() try(left - 1) end)
    end
  end
  try(NAME_TRIES)
end

---------------------------------------------------------------------------
-- Annonces
---------------------------------------------------------------------------
-- Annonce ce qui a changé sur mes commandes, une seule fois. En combat, ce sera pour après.
function OrderBook.announce()
  if InCombatLockdown() then return end
  local options, hasNewOrder = ns.db.options, false
  for _, source in ipairs(ns.TestMode.sources(ns.db)) do
    for _, entry in ipairs(ns.Orders.news(source, GetServerTime())) do
      local order = entry.order
      if options.notifyChat then
        ns.print(L["ORDER_NEWS_" .. order.status]:format(entry.role == "client" and order.to or order.from,
          OrderBook.describe(order)))
      end
      hasNewOrder = hasNewOrder or entry.role == "crafter"
      ns.Orders.markTold(source, entry.id)
    end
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
