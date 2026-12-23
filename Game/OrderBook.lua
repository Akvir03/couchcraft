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

-- Pour relire les données après un changement. La synchro n'a rien à savoir d'une commande de test.
function OrderBook.changed(isTest)
  if isTest then ns.refreshSoon() else ns.dataChanged() end
end

-- fields : to (absent pour demander à tous), recipeID, quantity, matsBy, note. Renvoie vrai si la
-- commande est passée. En mode test, une commande à un personnage fictif et une demande à tous restent
-- dans les données de test.
function OrderBook.place(fields)
  local isTest = ns.TestMode.isActive(ns.db) and (not fields.to or ns.TestMode.isTest(fields.to))
  local id, reason = (isTest and ns.TestMode or ns.Orders).place(ns.db, {
    from = ns.me, to = fields.to, recipeID = fields.recipeID, quantity = fields.quantity,
    matsBy = fields.matsBy, note = fields.note,
  }, GetServerTime(), math.random)
  if not id then
    ns.print(L["ORDER_RESULT_" .. reason])
    return false
  end
  local item = OrderBook.describe(fields)
  if fields.to then
    local text = isTest and L.ORDER_RESULT_test or ns.db.ownOrders[id] and L.ORDER_RESULT_own or L.ORDER_RESULT_saved
    ns.print(text:format(fields.to, item))
  else
    ns.print((isTest and L.ORDER_RESULT_openTest or L.ORDER_RESULT_open):format(item))
  end
  OrderBook.changed(isTest)
  return true
end

-- Prend une demande ouverte, avec le personnage connecté s'il connaît la recette, sinon un autre des
-- miens. Renvoie vrai si c'est fait.
function OrderBook.claim(id)
  local isTest = ns.TestMode.isTestOrder(ns.db, id)
  local done
  if isTest then
    done = ns.TestMode.claim(ns.db, id, ns.me, GetServerTime())
  else
    local order = ns.db.orders[id]
    local who = order and ns.Orders.findCandidate(ns.db, order, ns.me)
    done = who ~= nil and ns.Orders.claim(ns.db, id, who, GetServerTime())
  end
  if done then
    local order = ns.Orders.find(ns.TestMode.source(ns.db, id), id)
    ns.print(L.ORDER_RESULT_claimed:format(order.to, OrderBook.describe(order)))
  else
    ns.print(L.ORDER_RESULT_gone)
  end
  OrderBook.changed(isTest)
  return done
end

function OrderBook.setStatus(id, status)
  local isTest = ns.TestMode.isTestOrder(ns.db, id)
  local book = isTest and ns.TestMode or ns.Orders
  book.setStatus(ns.db, id, status, GetServerTime())
  OrderBook.changed(isTest)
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

-- orders : commandes de LiveData à préparer. La liste précédente est remplacée.
function OrderBook.sendShopping(orders)
  local auction, vendor = ns.Orders.shoppingList(orders, ns.AuctionPrices.isSoldByVendor)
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
local function describeNews(entry)
  local order, item = entry.order, OrderBook.describe(entry.order)
  if entry.status == "expired" then return L.ORDER_NEWS_expired:format(item) end
  if entry.role == "late" then return L.ORDER_NEWS_late:format(order.to, item) end
  return L["ORDER_NEWS_" .. entry.status]:format(entry.role == "client" and order.to or order.from, item)
end

-- Annonce ce qui a changé sur mes commandes, une seule fois. En combat, ce sera pour après.
function OrderBook.announce()
  if InCombatLockdown() then return end
  local options, hasNewOrder = ns.db.options, false
  for _, source in ipairs(ns.TestMode.sources(ns.db)) do
    for _, entry in ipairs(ns.Orders.news(source, GetServerTime())) do
      if options.notifyChat then ns.print(describeNews(entry)) end
      hasNewOrder = hasNewOrder or entry.role == "crafter"
      ns.Orders.markTold(source, entry.id, GetServerTime())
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
