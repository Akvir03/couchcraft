-- Commandes telles que l'onglet Commandes les montre : rangées par étape, avec leurs composants, leur
-- frise et leur suivi. Module pur, sans API du jeu : les textes sont écrits par l'interface.
local _, ns = ...
local Orders = ns.Orders

local OrderList = {}
ns.OrderList = OrderList

OrderList.FILTERS = { "all", "received", "placed", "open", "own" }

local STAGES = { "todo", "progress", "open", "finished" }
local STAGE_RANK = {}
for rank, stage in ipairs(STAGES) do STAGE_RANK[stage] = rank end

---------------------------------------------------------------------------
-- Composants
---------------------------------------------------------------------------
-- Fournis par le client, et pas encore utilisés
local function needsReagents(row)
  return row.matsBy ~= "crafter" and (row.status == "new" or row.status == "open" or row.status == "accepted")
end

local function hasStatus(row, status)
  for _, entry in ipairs(row.log) do
    if entry.status == status and (entry.who == nil or entry.who == row.from or entry.who == row.to) then return true end
  end
  return false
end

-- { itemID, required, sent, received }… : un composant présent deux fois dans la recette ne fait qu'une ligne.
local function listReagents(order, recipe)
  local list, byItem = {}, {}
  local sent = Orders.parcels(order, "sent", order.from)
  local received = order.to and Orders.parcels(order, "received", order.to) or {}
  for _, reagent in ipairs(recipe and recipe.reagents or {}) do
    local itemID, required = reagent.itemID, reagent.quantity * order.quantity
    if byItem[itemID] then
      byItem[itemID].required = byItem[itemID].required + required
    else
      byItem[itemID] = { itemID = itemID, required = required, sent = sent[itemID] or 0, received = received[itemID] or 0 }
      list[#list + 1] = byItem[itemID]
    end
  end
  return list
end

-- Composants que me ont envoyés mes clients pour des commandes à fabriquer : ils sont dans mes sacs,
-- mais pas à moi. { [itemID] = quantité }
function OrderList.reserved(source, me)
  local reserved = {}
  for _, book in ipairs({ source.orders, source.ownOrders }) do
    for _, order in pairs(book) do
      if order.to == me and order.status == "accepted" then
        for itemID, quantity in pairs(Orders.parcels(order, "received", me)) do
          reserved[itemID] = (reserved[itemID] or 0) + quantity
        end
      end
    end
  end
  return reserved
end

-- Ce qu'il reste à acheter : requis, moins déjà envoyé, moins mes sacs et ma banque. stock est entamé au
-- passage : ce qui sert à une commande ne compte plus pour les suivantes.
local function addMissing(row, stock)
  for _, reagent in ipairs(row.reagents) do
    local needed = math.max(0, reagent.required - reagent.sent)
    local used = math.min(stock[reagent.itemID], needed)
    stock[reagent.itemID] = stock[reagent.itemID] - used
    reagent.missing = needed - used
    if reagent.missing > 0 then
      row.missing[#row.missing + 1] = { itemID = reagent.itemID, quantity = reagent.missing }
    end
  end
end

-- { done, total } : composants arrivés au complet
local function countComplete(row)
  local done = 0
  for _, reagent in ipairs(row.reagents) do
    if reagent.received >= reagent.required then done = done + 1 end
  end
  return { done = done, total = #row.reagents }
end

local function hasParcels(row)
  for _, reagent in ipairs(row.reagents) do
    if reagent.sent > 0 or reagent.received > 0 then return true end
  end
  return false
end

---------------------------------------------------------------------------
-- Lignes
---------------------------------------------------------------------------
local function stageOf(row)
  if Orders.isFinished(row) or row.role == "late" then return "finished" end
  if row.status == "open" then return "open" end
  return row.role == "crafter" and "todo" or "progress"
end

-- Par étape, puis la plus récente
function OrderList.sort(rows)
  table.sort(rows, function(a, b)
    if a.stage ~= b.stage then return STAGE_RANK[a.stage] < STAGE_RANK[b.stage] end
    if a.createdAt ~= b.createdAt then return a.createdAt > b.createdAt end
    return a.id < b.id
  end)
  return rows
end

-- source : une de TestMode.sources ; me : personnage connecté ; countItem(itemID) : ses sacs et sa banque
-- Renvoie une ligne par commande qui me concerne :
--   les champs de la commande, son statut à cette date, et :
--   role          voir Orders.relation
--   stage         une de STAGES
--   isTest        commande de test
--   isLocal       commande entre mes personnages, jamais envoyée
--   reagents      { itemID, required, sent, received, missing }… missing seulement si canPrepare
--   missing       { itemID, quantity }… : ce qu'il faut acheter
--   showsParcels  envoyés et reçus ont un sens
--   progress      { done, total }, seulement quand des composants circulent
--   canPrepare, checked   peut aller dans la liste de courses, et cochée pour ça
function OrderList.build(source, me, now, countItem)
  local rows = {}
  local function add(id, order, isLocal)
    local role = Orders.relation(source, order, now)
    if not role or not Orders.check(id, order, now) then return end
    local state = source.orderStates[id]
    local row = {
      id = id, from = order.from, to = order.to, recipeID = order.recipeID, quantity = order.quantity, note = order.note,
      matsBy = order.matsBy, isOpen = order.open == true, createdAt = order.createdAt, log = order.log,
      status = Orders.statusAt(order, now), role = role, isTest = source.isTest == true, isLocal = isLocal,
      reagents = listReagents(order, source.recipes[order.recipeID]), missing = {},
    }
    row.stage = stageOf(row)
    row.showsParcels = row.matsBy ~= "crafter" and row.role ~= "late" and #row.reagents > 0 and hasStatus(row, "accepted")
    if row.showsParcels and row.status == "accepted" and hasParcels(row) then row.progress = countComplete(row) end
    row.canPrepare = (role == "client" or role == "own") and needsReagents(row)
    row.checked = row.canPrepare and state ~= nil and state.checked == true
    rows[#rows + 1] = row
  end
  for id, order in pairs(source.orders) do add(id, order, false) end
  for id, order in pairs(source.ownOrders) do add(id, order, true) end
  OrderList.sort(rows)

  local reserved = OrderList.reserved(source, me)
  local stock = setmetatable({}, { __index = function(stock, itemID)
    stock[itemID] = math.max(0, countItem(itemID) - (reserved[itemID] or 0))
    return stock[itemID]
  end })
  for _, row in ipairs(rows) do
    if row.canPrepare then addMissing(row, stock) end
  end
  return rows
end

-- Commandes reçues à traiter, et demandes que je peux prendre
function OrderList.countWaiting(rows)
  local count = 0
  for _, row in ipairs(rows) do
    if row.stage == "todo" or row.role == "candidate" then count = count + 1 end
  end
  return count
end

local FILTERS = {
  all = function() return true end,
  received = function(row) return row.role == "crafter" end,
  placed = function(row) return row.role == "client" end,
  open = function(row) return row.isOpen and (row.to == nil or row.role == "late") end,
  own = function(row) return row.role == "own" end,
}

-- filter : un de OrderList.FILTERS. Renvoie les lignes, avec { heading = étape } avant chaque étape.
function OrderList.filter(rows, filter)
  local result, stage = {}, nil
  for _, row in ipairs(rows) do
    if FILTERS[filter](row) then
      if row.stage ~= stage then
        stage = row.stage
        result[#result + 1] = { heading = stage }
      end
      result[#result + 1] = row
    end
  end
  return result
end

---------------------------------------------------------------------------
-- Frise
---------------------------------------------------------------------------
-- { key, state }… key : asked, accepted, reagents, crafted ou delivered ; state : done, current ou todo
function OrderList.steps(row)
  local complete = countComplete(row)
  local isDelivered = row.status == "delivered"
  local isCrafted = isDelivered or row.role ~= "late" and hasStatus(row, "crafted")
  local isFull = row.showsParcels and complete.done == complete.total
  local steps = {
    { key = "asked", done = true },
    { key = "accepted", done = isCrafted or hasStatus(row, "accepted") },
    { key = "reagents", done = isCrafted or isFull },
    { key = "crafted", done = isCrafted },
    { key = "delivered", done = isDelivered },
  }
  if row.matsBy == "crafter" then table.remove(steps, 3) end
  local isWaiting = row.stage ~= "finished"
  for index, step in ipairs(steps) do
    local state = step.done and "done" or isWaiting and "current" or "todo"
    if state == "current" then isWaiting = false end
    steps[index] = { key = step.key, state = state }
  end
  return steps
end

---------------------------------------------------------------------------
-- Suivi
---------------------------------------------------------------------------
-- Repère les courriers pas encore ouverts : ce que le destinataire a reçu couvre d'abord les plus anciens.
local function findPending(row)
  local received, pending = {}, {}
  for _, entry in ipairs(row.log) do
    if entry.kind == "sent" then
      received[entry.to] = received[entry.to] or Orders.parcels(row, "received", entry.to)
      for _, item in ipairs(entry.items) do
        local rest = received[entry.to][item[1]] or 0
        if rest < item[2] then pending[entry] = true end
        received[entry.to][item[1]] = math.max(0, rest - item[2])
      end
    end
  end
  return pending
end

-- Clé du texte d'un statut, ou nil s'il n'est pas à montrer
local function statusKey(row, entry, hasAccepted)
  if entry.status == "accepted" and row.isOpen then
    return entry.who == row.to and "claimed" or "alsoClaimed"
  end
  if entry.who and entry.who ~= row.from and entry.who ~= row.to then return nil end
  if entry.status == "delivered" and entry.who == row.from then return "confirmed" end
  if entry.status == "declined" and hasAccepted then return "abandoned" end
  return entry.status
end

local function remaining(row)
  local items = {}
  for _, reagent in ipairs(row.reagents) do
    if reagent.sent < reagent.required then items[#items + 1] = { reagent.itemID, reagent.required - reagent.sent } end
  end
  return items
end

local function hasPending(pending, to)
  for entry in pairs(pending) do
    if entry.to == to then return true end
  end
  return false
end

-- Ce que la commande attend, ou nil. La clé finit par _me quand c'est à moi d'agir ; entre mes
-- personnages, on nomme toujours celui qui doit agir.
local function waitingLine(row, pending)
  local function line(key, side, items)
    local isMe = row.role == (side == row.from and "client" or "crafter")
    return { key = "wait_" .. key .. (isMe and "_me" or ""), who = side, items = items }
  end
  if row.stage == "finished" then return nil end
  if row.status == "open" then return { key = "wait_taker", at = Orders.expiresAt(row) } end
  if row.status == "new" then return line("answer", row.to) end
  if row.status == "crafted" then return line("deliver", row.to) end
  if hasPending(pending, row.to) then
    local items = row.matsBy == "client" and remaining(row) or {}
    return #items > 0 and line("send", row.from, items) or line("mail", row.to)
  end
  if row.matsBy == "discuss" and #row.reagents > 0 and not hasParcels(row) then
    return { key = "wait_discuss", who = row.role == "crafter" and row.from or row.to }
  end
  local items = row.matsBy == "client" and remaining(row) or {}
  if #items > 0 then return line("send", row.from, items) end
  return line("craft", row.to)
end

-- Lignes du suivi, dans l'ordre : { t, key, who, to, items, isPending }, puis ce que la commande attend,
-- sans date : { key = "wait_…", who, items, at }. items : { { itemID, quantité }… }
function OrderList.history(row)
  local lines, pending, hasAccepted = {}, findPending(row), false
  for index, entry in ipairs(row.log) do
    local key = entry.kind
    if key == "status" then
      key = statusKey(row, entry, hasAccepted)
      hasAccepted = hasAccepted or entry.status == "accepted"
    end
    -- Prise trop tard : la suite ne me regarde plus.
    if key and (row.role ~= "late" or index == 1 or entry.status == "accepted") then
      lines[#lines + 1] = { t = entry.t, key = key, who = entry.who, to = entry.to, items = entry.items,
        isPending = pending[entry] }
    end
  end
  if row.status == "expired" then lines[#lines + 1] = { t = Orders.expiresAt(row), key = "expired" } end
  lines[#lines + 1] = waitingLine(row, pending)
  return lines
end
