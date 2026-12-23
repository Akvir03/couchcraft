-- Suivi d'une commande : liste datée de ce qui lui est arrivé, dans order.log.
--   { t, who, kind = "status", status }        who est absent si l'auteur n'est pas connu
--   { t, who, kind = "sent", to, items }       items : { { itemID, quantité }… }
--   { t, who, kind = "received", items }
-- Le statut, le crafteur d'une demande ouverte et l'heure de sa prise se déduisent du suivi :
-- réunir deux versions d'une commande revient à réunir leurs suivis, avec le même résultat partout.
-- Module pur, sans API du jeu.
local _, ns = ...

local Log = {}
ns.OrderLog = Log

Log.MAX = 50
local MAX_ITEMS = 12         -- pièces jointes d'un courrier
local MAX_QUANTITY = 1000000
local MAX_ITEM_ID = 2 ^ 31

-- Qui peut donner chaque statut. Une livraison peut être notée par les deux.
local AUTHORS = {
  new = "client", open = "client", cancelled = "client",
  accepted = "crafter", declined = "crafter", crafted = "crafter", delivered = "both",
}

function Log.isWhole(number, low, high)
  return type(number) == "number" and number >= low and number <= high and number % 1 == 0
end

---------------------------------------------------------------------------
-- Ordre des entrées
---------------------------------------------------------------------------
-- Commence par le nom : à la même seconde, l'ordre alphabétique décide.
local function keyOf(entry)
  local parts = { entry.who or "", entry.kind, entry.status or "", entry.to or "" }
  for _, item in ipairs(entry.items or {}) do parts[#parts + 1] = item[1] .. ":" .. item[2] end
  return table.concat(parts, ",")
end

-- Négatif si a passe avant b, 0 si c'est la même entrée
local function compare(a, b)
  if a.t ~= b.t then return a.t - b.t end
  local keyA, keyB = keyOf(a), keyOf(b)
  return keyA == keyB and 0 or keyA < keyB and -1 or 1
end

-- Un suivi trop long perd ses plus vieux courriers, jamais un statut.
local function trim(log)
  local excess, kept = #log - Log.MAX, {}
  if excess <= 0 then return log end
  for _, entry in ipairs(log) do
    if excess > 0 and entry.kind ~= "status" then
      excess = excess - 1
    else
      kept[#kept + 1] = entry
    end
  end
  return kept
end

-- Entrées des deux suivis, sans doublon
function Log.union(a, b)
  local result, i, j = {}, 1, 1
  while a[i] or b[j] do
    local order = not a[i] and 1 or not b[j] and -1 or compare(a[i], b[j])
    result[#result + 1] = order <= 0 and a[i] or b[j]
    if order <= 0 then i = i + 1 end
    if order >= 0 then j = j + 1 end
  end
  return trim(result)
end

---------------------------------------------------------------------------
-- Ajout d'une entrée
---------------------------------------------------------------------------
-- La date avance toujours, sinon le statut précédent pourrait l'emporter.
function Log.addStatus(log, status, who, now)
  local at = now
  for _, entry in ipairs(log) do
    if entry.kind == "status" then at = math.max(at, entry.t + 1) end
  end
  return Log.union(log, { { t = at, who = who, kind = "status", status = status } })
end

-- items : { [itemID] = quantité }
function Log.addParcel(log, kind, who, to, items, now)
  local entry = { t = math.max(now, log[1].t + 1), who = who, kind = kind, to = to, items = {} }
  for itemID, quantity in pairs(items) do entry.items[#entry.items + 1] = { itemID, quantity } end
  table.sort(entry.items, function(a, b) return a[1] < b[1] end)
  for _, other in ipairs(log) do -- deux courriers identiques à la même seconde restent deux courriers
    if compare(other, entry) == 0 then entry.t = entry.t + 1 end
  end
  return Log.union(log, { entry })
end

---------------------------------------------------------------------------
-- Ce que dit le suivi
---------------------------------------------------------------------------
-- Demande ouverte : la plus ancienne prise l'emporte. Mais celui qui a déjà reçu des composants
-- ou fabriqué l'objet garde la commande, même si une prise plus ancienne arrive en retard.
local function findCrafter(order)
  local claims, engaged = {}, {}
  for _, entry in ipairs(order.log) do
    if entry.status == "accepted" then
      claims[#claims + 1] = entry
    elseif entry.status == "crafted" then
      engaged[entry.who] = true
    elseif entry.kind == "sent" and entry.who == order.from then
      engaged[entry.to] = true
    end
  end
  for _, claim in ipairs(claims) do
    if engaged[claim.who] then return claim, true end
  end
  return claims[1], false
end

-- Renvoie le statut, le crafteur et l'heure de la prise (demande ouverte seulement).
function Log.outcome(order)
  local claim, isEngaged
  if order.open then claim, isEngaged = findCrafter(order) end
  local crafter = order.to
  if order.open then crafter = claim and claim.who end
  local status, isCancelled
  for _, entry in ipairs(order.log) do
    if entry.kind == "status" and (entry.who == nil or entry.who == order.from or entry.who == crafter) then
      status = entry.status
      isCancelled = isCancelled or status == "cancelled"
    end
  end
  -- Annulée et prise en même temps : le client n'en veut plus, et rien n'est engagé.
  if order.open and isCancelled and not isEngaged then status = "cancelled" end
  return status, crafter, claim and claim.t
end

function Log.describe(log)
  local parts = {}
  for index, entry in ipairs(log) do parts[index] = entry.t .. "," .. keyOf(entry) end
  return table.concat(parts, "|")
end

---------------------------------------------------------------------------
-- Contrôle
---------------------------------------------------------------------------
local function isItems(items)
  if type(items) ~= "table" or #items == 0 or #items > MAX_ITEMS then return false end
  local previous = 0
  for _, item in ipairs(items) do
    if type(item) ~= "table" or not Log.isWhole(item[1], previous + 1, MAX_ITEM_ID)
      or not Log.isWhole(item[2], 1, MAX_QUANTITY) then
      return false
    end
    previous = item[1]
  end
  return true
end

local function isEntry(entry, earliest, latest)
  if type(entry) ~= "table" or not Log.isWhole(entry.t, earliest, latest)
    or entry.who ~= nil and not ns.Profile.isName(entry.who) then
    return false
  end
  if entry.kind == "status" then
    return AUTHORS[entry.status] ~= nil and (entry.who ~= nil or entry.status == "delivered")
      and entry.to == nil and entry.items == nil
  end
  local isSent = entry.kind == "sent"
  return (isSent or entry.kind == "received") and entry.who ~= nil and entry.status == nil and isItems(entry.items)
    and (isSent and ns.Profile.isName(entry.to) or not isSent and entry.to == nil)
end

-- Chaque entrée vient-elle de quelqu'un que la commande concerne ?
local function hasRightAuthors(order)
  local roles = { [order.from] = "client" }
  if order.open then
    for _, entry in ipairs(order.log) do
      if entry.status == "accepted" and entry.who ~= order.from then roles[entry.who] = "crafter" end
    end
  else
    roles[order.to] = "crafter"
  end
  for _, entry in ipairs(order.log) do
    local role = roles[entry.who or ""]
    if entry.kind == "status" then
      local author = AUTHORS[entry.status]
      if author ~= "both" and role ~= author or entry.who and not role then return false end
    elseif not role or entry.to and (not roles[entry.to] or roles[entry.to] == role) then
      return false
    end
  end
  return true
end

-- Vrai si le suivi est bien formé et en accord avec la commande. latest : date la plus tardive permise.
function Log.check(order, latest)
  local log = order.log
  if type(log) ~= "table" or #log == 0 or #log > Log.MAX then return false end
  for index, entry in ipairs(log) do
    if not isEntry(entry, order.createdAt, latest) then return false end
    local isFirst = entry.status == "new" or entry.status == "open"
    if isFirst ~= (index == 1) or index > 1 and compare(log[index - 1], entry) >= 0 then return false end
  end
  if log[1].t ~= order.createdAt or log[1].status ~= (order.open and "open" or "new") or not hasRightAuthors(order) then
    return false
  end
  local status, crafter, claimedAt = Log.outcome(order)
  return order.status == status and order.to == crafter and order.claimedAt == claimedAt
end

-- Copie réduite aux champs connus
function Log.copy(log)
  local result = {}
  for index, entry in ipairs(log) do
    local items
    if entry.items then
      items = {}
      for position, item in ipairs(entry.items) do items[position] = { item[1], item[2] } end
    end
    result[index] = { t = entry.t, who = entry.who, kind = entry.kind, to = entry.to, status = entry.status, items = items }
  end
  return result
end
