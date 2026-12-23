-- Courriers à préparer : ce que le personnage connecté doit envoyer, le choix des piles, et l'objet du
-- courrier, qui porte le numéro de la commande. Module pur, sans API du jeu.
local _, ns = ...
local Orders = ns.Orders

local Parcels = {}
ns.Parcels = Parcels

Parcels.MAX_ITEMS = 12 -- pièces jointes d'un courrier
Parcels.MAX_BODY = 500
local MAX_SUBJECT = 64 -- limite du jeu, comptée ici en octets pour ne jamais la dépasser
local CUT = "…"

---------------------------------------------------------------------------
-- Objet du courrier
---------------------------------------------------------------------------
-- Coupe un texte à max octets, sans casser une lettre accentuée.
function Parcels.cut(text, max)
  if #text <= max then return text end
  local last = max - #CUT
  while last > 0 and text:byte(last + 1) >= 128 and text:byte(last + 1) < 192 do last = last - 1 end
  return text:sub(1, last) .. CUT
end

-- Les derniers chiffres de l'identifiant : deux commandes du même objet entre les mêmes joueurs se distinguent.
local function numberOf(id)
  return id:match("%d+$")
end

-- « CouchCraft : 5 × Flacon des Titans #4821 ». Le début et le numéro sont les mêmes dans toutes les
-- langues : c'est ce que l'addon du destinataire reconnaît.
function Parcels.subject(id, item)
  local start, finish = "CouchCraft : ", " #" .. numberOf(id)
  return start .. Parcels.cut(item, MAX_SUBJECT - #start - #finish) .. finish
end

-- Commande dont parle ce courrier entre mon personnage (me) et un autre joueur : identifiant et commande, ou nil.
function Parcels.find(db, subject, me, other)
  local number = type(subject) == "string" and subject:match("^CouchCraft.*#(%d+)%s*$")
  if not number then return nil end
  local bestId, best
  for _, book in ipairs({ db.orders, db.ownOrders }) do
    for id, order in pairs(book) do
      local isBetweenUs = order.from == me and order.to == other or order.to == me and order.from == other
      if isBetweenUs and numberOf(id) == number and (not best or order.createdAt > best.createdAt) then
        bestId, best = id, order
      end
    end
  end
  return bestId, best
end

---------------------------------------------------------------------------
-- Ce qu'il reste à envoyer
---------------------------------------------------------------------------
-- needed : { itemID, quantity }… ; sent : { [itemID] = quantité }. Renvoie ce qui reste, sans les objets complets.
local function subtract(needed, sent)
  local rest, byItem = {}, {}
  for _, item in ipairs(needed) do
    if not byItem[item.itemID] then
      byItem[item.itemID] = { itemID = item.itemID, quantity = -(sent[item.itemID] or 0) }
      rest[#rest + 1] = byItem[item.itemID]
    end
    byItem[item.itemID].quantity = byItem[item.itemID].quantity + item.quantity
  end
  for index = #rest, 1, -1 do
    if rest[index].quantity <= 0 then table.remove(rest, index) end
  end
  return rest
end

-- Renvoie la sorte d'envoi, le destinataire et tous les objets de la commande, ou nil si ce n'est pas à me d'envoyer.
local function describe(order, recipe, me, yield)
  if not recipe then return nil end
  if order.from == me and order.status == "accepted" and order.matsBy ~= "crafter" then
    local needed = {}
    for index, reagent in ipairs(recipe.reagents) do
      needed[index] = { itemID = reagent.itemID, quantity = reagent.quantity * order.quantity }
    end
    return "reagents", order.to, needed
  end
  if order.to == me and order.status == "crafted" and recipe.itemID then -- un enchantement ne s'envoie pas
    return "delivery", order.from, { { itemID = recipe.itemID, quantity = order.quantity * yield(order.recipeID) } }
  end
end

-- Ce qui est dans les sacs et à moi : les composants reçus de mes clients n'y comptent pas.
local function addStock(row, bags, reserved)
  local isMissing = false
  for _, item in ipairs(row.items) do
    local mine = math.max(0, bags.countAll(item.itemID) - (row.kind == "reagents" and reserved[item.itemID] or 0))
    item.available = math.min(item.quantity, bags.count(item.itemID), mine)
    row.canPrepare = row.canPrepare or item.available > 0
    if item.available < item.quantity then
      isMissing = true
      row.missing[#row.missing + 1] = { itemID = item.itemID, quantity = item.quantity - item.available }
    end
  end
  row.isRest = row.hasSent or isMissing and row.canPrepare
end

-- source : une de TestMode.sources ; me : personnage connecté
-- bags : count(itemID) dans les sacs, countAll(itemID) avec la banque, yield(recipeID) objets par fabrication
-- Renvoie une ligne par commande qui attend un envoi de me, la plus ancienne d'abord :
--   id, to, recipeID, quantity, createdAt, isTest
--   kind          reagents (composants) ou delivery (livraison)
--   items         { itemID, quantity, available }… : reste à envoyer, et ce qu'on peut joindre maintenant
--   missing       { itemID, quantity }… : ce qui manque dans les sacs
--   canPrepare    il y a quelque chose à joindre
--   isRest        une partie est déjà partie, ou partira plus tard
--   isDiscussed   les joueurs devaient décider ensemble qui fournit
function Parcels.list(source, me, now, bags)
  local rows, reserved = {}, ns.OrderList.reserved(source, me)
  for _, book in ipairs({ source.orders, source.ownOrders }) do
    for id, order in pairs(book) do
      local kind, to, needed = describe(order, source.recipes[order.recipeID], me, bags.yield)
      if kind and Orders.check(id, order, now) then
        local sent = Orders.parcels(order, "sent", me)
        local row = {
          id = id, kind = kind, to = to, recipeID = order.recipeID, quantity = order.quantity, createdAt = order.createdAt,
          isTest = source.isTest == true, isDiscussed = kind == "reagents" and order.matsBy == "discuss",
          items = subtract(needed, sent), missing = {}, canPrepare = false, hasSent = next(sent) ~= nil,
        }
        addStock(row, bags, reserved)
        if #row.items > 0 then rows[#rows + 1] = row end
      end
    end
  end
  table.sort(rows, function(a, b)
    if a.createdAt ~= b.createdAt then return a.createdAt < b.createdAt end
    return a.id < b.id
  end)
  return rows
end

---------------------------------------------------------------------------
-- Choix des piles
---------------------------------------------------------------------------
-- Les piles de cet objet, la plus grosse d'abord
local function stacksOf(stacks, itemID)
  local list = {}
  for _, stack in ipairs(stacks) do
    if stack.itemID == itemID then list[#list + 1] = stack end
  end
  table.sort(list, function(a, b)
    if a.count ~= b.count then return a.count > b.count end
    if a.bag ~= b.bag then return a.bag < b.bag end
    return a.slot < b.slot
  end)
  return list
end

-- stacks : { bag, slot, itemID, count }… ; items : { itemID, quantity }… ; freeSlots : cases vides des sacs
-- Renvoie les pièces à joindre, 12 au plus : { bag, slot, itemID, count, isPart }… isPart : une partie de la
-- pile, à poser d'abord dans une case vide, sinon le jeu joint toute la pile. Deuxième valeur : vrai si une
-- partie n'a pas pu être prise, faute de case vide.
function Parcels.pick(stacks, items, freeSlots)
  local picks, needsSlot = {}, false
  local function add(stack, count, isPart)
    picks[#picks + 1] = { bag = stack.bag, slot = stack.slot, itemID = stack.itemID, count = count, isPart = isPart }
  end
  for _, item in ipairs(items) do
    local left, larger = item.quantity, nil
    for _, stack in ipairs(stacksOf(stacks, item.itemID)) do
      if #picks == Parcels.MAX_ITEMS then return picks, needsSlot end
      if stack.count <= left then
        add(stack, stack.count, false)
        left = left - stack.count
      else
        larger = stack -- à la fin, la plus petite des piles trop grosses
      end
    end
    if left > 0 and larger then
      if #picks == Parcels.MAX_ITEMS then return picks, needsSlot end
      if freeSlots > 0 then
        freeSlots = freeSlots - 1
        add(larger, left, true)
      else
        needsSlot = true
      end
    end
  end
  return picks, needsSlot
end
