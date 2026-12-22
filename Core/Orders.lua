-- Commandes entre joueurs, rangées par identifiant dans db.orders :
--   from, to (client et crafteur), recipeID, quantity (nombre de fabrications), note, matsBy,
--   status, createdAt, updatedAt, signature
-- Elles circulent entre joueurs comme les fiches. db.orderStates reste sur ce PC :
--   told     signature déjà annoncée au joueur
--   written  version écrite ici, donc à annoncer aux autres
--   checked  cochée dans l'onglet Commandes
-- Module pur, sans API du jeu.
local _, ns = ...

local Orders = {}
ns.Orders = Orders

Orders.MAX_QUANTITY, Orders.MAX_NOTE = 999, 100

local DAY = 86400
local FINISHED_LIFETIME, LIFETIME = 14 * DAY, 60 * DAY -- depuis le dernier changement
local MAX_CLOCK_GAP = 300 -- avance tolérée sur l'heure du serveur, en secondes

local PROVIDERS = { client = true, crafter = true, discuss = true }

-- Ce que chacun peut faire, selon le statut
local ACTIONS = {
  client = { new = { "cancelled" }, accepted = { "cancelled" }, crafted = { "delivered" } },
  crafter = { new = { "accepted", "declined" }, accepted = { "crafted" }, crafted = { "delivered" } },
}
local STATUSES = { new = true, accepted = true, crafted = true, delivered = true, declined = true, cancelled = true }
local FINISHED = { delivered = true, declined = true, cancelled = true }

-- Changements annoncés à chacun
local NEWS = {
  client = { accepted = true, declined = true, crafted = true, delivered = true },
  crafter = { new = true },
}

function Orders.isFinished(order)
  return FINISHED[order.status] == true
end

---------------------------------------------------------------------------
-- Note
---------------------------------------------------------------------------
-- Codes de mise en forme du jeu : couleurs, liens, images et noms protégés
local CODES = {
  { "|cn[%w_]+:", "" }, { "|c%x%x%x%x%x%x%x%x", "" }, { "|H.-|h(.-)|h", "%1" },
  { "|T.-|t", "" }, { "|A.-|a", "" }, { "|K.-|k", "" }, { "|n", " " }, { "|r", "" }, { "|", "" },
}

-- Texte affichable sans risque, ou nil s'il ne reste rien.
function Orders.cleanNote(text)
  if type(text) ~= "string" then return nil end
  for _, code in ipairs(CODES) do text = text:gsub(code[1], code[2]) end
  text = text:gsub("%c", " "):gsub(" +", " "):gsub("^ ", "")
  local letters = {}
  for letter in text:gmatch("[^\128-\191][\128-\191]*") do
    letters[#letters + 1] = letter
    if #letters == Orders.MAX_NOTE then break end
  end
  text = table.concat(letters):gsub(" $", "")
  return text ~= "" and text or nil
end

---------------------------------------------------------------------------
-- Une commande
---------------------------------------------------------------------------
-- La date du changement n'y est pas : elle ne doit pas faire croire à un changement.
function Orders.sign(order)
  return ns.Signature.hash(table.concat({
    tostring(order.from), tostring(order.to), tostring(order.recipeID), tostring(order.quantity),
    tostring(order.matsBy), tostring(order.status), tostring(order.createdAt), tostring(order.note),
  }, "|"))
end

-- fields : from, to, recipeID, quantity, matsBy, note. Renvoie l'identifiant et la commande.
function Orders.new(fields, now, random)
  local order = {
    from = fields.from, to = fields.to, recipeID = fields.recipeID, quantity = fields.quantity,
    matsBy = fields.matsBy, note = Orders.cleanNote(fields.note),
    status = "new", createdAt = now, updatedAt = now,
  }
  order.signature = Orders.sign(order)
  return ("%s:%d:%d"):format(tostring(order.from), now, random(1000, 9999)), order
end

function Orders.change(order, status, now)
  order.status = status
  order.updatedAt = math.max(now, order.updatedAt + 1) -- sinon la version précédente pourrait l'emporter
  order.signature = Orders.sign(order)
end

local function isWhole(number, low, high)
  return type(number) == "number" and number >= low and number <= high and number % 1 == 0
end

local function isId(id, order)
  local start = ("%s:%d:"):format(order.from, order.createdAt)
  return type(id) == "string" and id:sub(1, #start) == start and id:find("^%d+$", #start + 1) ~= nil
    and #id <= #start + 6
end

-- Vrai si la commande a le bon format et n'est pas trop vieille.
function Orders.check(id, order, now)
  if type(order) ~= "table" or not ns.Profile.isName(order.from) or not ns.Profile.isName(order.to)
    or order.from == order.to or not isWhole(order.recipeID, 1, 2 ^ 31)
    or not isWhole(order.quantity, 1, Orders.MAX_QUANTITY) or not PROVIDERS[order.matsBy]
    or not STATUSES[order.status] or order.note ~= Orders.cleanNote(order.note) then
    return false
  end
  if not isWhole(order.createdAt, 0, now + MAX_CLOCK_GAP)
    or not isWhole(order.updatedAt, order.createdAt, now + MAX_CLOCK_GAP) then
    return false
  end
  local lifetime = Orders.isFinished(order) and FINISHED_LIFETIME or LIFETIME
  return now - order.updatedAt <= lifetime and isId(id, order) and order.signature == Orders.sign(order)
end

---------------------------------------------------------------------------
-- Mes commandes
---------------------------------------------------------------------------
local function version(order)
  return order.signature .. "@" .. order.updatedAt
end

local function stateOf(db, id)
  local state = db.orderStates[id] or {}
  db.orderStates[id] = state
  return state
end

-- Mon rôle : "client", "crafter", ou nil si la commande ne me concerne pas.
function Orders.role(db, order)
  return db.mine[order.from] and "client" or db.mine[order.to] and "crafter" or nil
end

-- Statuts que je peux donner à cette commande
function Orders.actions(order, role)
  return ACTIONS[role] and ACTIONS[role][order.status] or {}
end

local function haveCommonGroup(db, from, to)
  local client, crafter = db.characters[from], db.characters[to]
  if not client or not crafter then return false end
  if client.guild and ns.Store.belongs(crafter, client.guild) then return true end
  for clubId in pairs(client.communities) do
    if ns.Store.belongs(crafter, clubId) then return true end
  end
  return false
end

local function wroteHere(db, id, order)
  local state = stateOf(db, id)
  state.written, state.told = version(order), order.signature
end

-- Renvoie l'identifiant, ou nil et la raison : invalid ou notShared.
function Orders.place(db, fields, now, random)
  local id, order = Orders.new(fields, now, random)
  if not Orders.check(id, order, now) or not db.mine[order.from] or db.mine[order.to] then return nil, "invalid" end
  if not haveCommonGroup(db, order.from, order.to) then return nil, "notShared" end
  db.orders[id] = order
  wroteHere(db, id, order)
  return id
end

-- Renvoie vrai si le statut a changé.
function Orders.setStatus(db, id, status, now)
  local order = db.orders[id]
  if not order then return false end
  for _, allowed in ipairs(Orders.actions(order, Orders.role(db, order))) do
    if allowed == status then
      Orders.change(order, status, now)
      wroteHere(db, id, order)
      return true
    end
  end
  return false
end

-- Retire les commandes abîmées ou trop vieilles, et ce que ce PC en savait.
function Orders.clean(db, now)
  local gone = {}
  for id, order in pairs(db.orders) do
    if not Orders.check(id, order, now) then gone[#gone + 1] = id end
  end
  for _, id in ipairs(gone) do db.orders[id] = nil end
  local orphans = {}
  for id in pairs(db.orderStates) do
    if not db.orders[id] then orphans[#orphans + 1] = id end
  end
  for _, id in ipairs(orphans) do db.orderStates[id] = nil end
end

-- Composants manquants des commandes cochées, réunis par objet : { itemID, quantity }…
-- list : commandes passées de LiveData. Renvoie ce qui s'achète à l'Hôtel des ventes, puis chez un marchand.
function Orders.shoppingList(list, isSoldByVendor)
  local auction, vendor, byItem = {}, {}, {}
  for _, order in ipairs(list) do
    for _, reagent in ipairs(order.checked and order.missing or {}) do
      local entry = byItem[reagent.itemID]
      if entry then
        entry.quantity = entry.quantity + reagent.quantity
      else
        entry = { itemID = reagent.itemID, quantity = reagent.quantity }
        byItem[reagent.itemID] = entry
        local target = isSoldByVendor(reagent.itemID) and vendor or auction
        target[#target + 1] = entry
      end
    end
  end
  return auction, vendor
end

---------------------------------------------------------------------------
-- Annonces au joueur
---------------------------------------------------------------------------
-- Changements pas encore annoncés : { id, order, role }…, du plus ancien au plus récent
function Orders.news(db, now)
  local list = {}
  for id, order in pairs(db.orders) do
    local role, state = Orders.role(db, order), db.orderStates[id]
    if role and NEWS[role][order.status] and not (state and state.told == order.signature)
      and Orders.check(id, order, now) then
      list[#list + 1] = { id = id, order = order, role = role }
    end
  end
  table.sort(list, function(a, b)
    if a.order.updatedAt ~= b.order.updatedAt then return a.order.updatedAt < b.order.updatedAt end
    return a.id < b.id
  end)
  return list
end

function Orders.setChecked(db, id, checked)
  stateOf(db, id).checked = checked or nil
end

function Orders.markTold(db, id)
  stateOf(db, id).told = db.orders[id].signature
end

---------------------------------------------------------------------------
-- Commandes vues par le moteur de synchro (mêmes fonctions que CharacterKind)
---------------------------------------------------------------------------
local FIXED_FIELDS = { "from", "to", "recipeID", "quantity", "note", "matsBy", "createdAt" }

-- Copie d'une commande reçue, réduite aux champs connus. Renvoie nil si elle est invalide.
local function copyValid(id, received, now)
  if not Orders.check(id, received, now) then return nil end
  local order = { status = received.status, updatedAt = received.updatedAt, signature = received.signature }
  for _, field in ipairs(FIXED_FIELDS) do order[field] = received[field] end
  return order
end

local function isSameOrder(a, b)
  for _, field in ipairs(FIXED_FIELDS) do
    if a[field] ~= b[field] then return false end
  end
  return true
end

-- characters : la sorte « fiches ». Une commande va seulement là où vont la fiche du client et
-- celle du crafteur. La trace d'une fiche nettoyée suffit : la commande, elle, court toujours.
function Orders.newKind(db, env, characters)
  local kind = {}

  local function concerns(order, members)
    return members[order.from] ~= nil and members[order.to] ~= nil
  end

  function kind.entries(group)
    local entries = {}
    if not next(db.orders) then return entries end
    local members, now = characters.entries(group), env.now()
    for id, order in pairs(db.orders) do
      if concerns(order, members) and Orders.check(id, order, now) then
        entries[id] = { signature = order.signature, updatedAt = order.updatedAt }
      end
    end
    return entries
  end

  function kind.get(id, group)
    local order = db.orders[id]
    if not order or not concerns(order, characters.entries(group)) then return nil end
    return Orders.check(id, order, env.now()) and order or nil
  end

  function kind.receive(id, received, group)
    local order = copyValid(id, received, env.now())
    if not order or not concerns(order, characters.entries(group)) then return false end
    local current = db.orders[id]
    if current and (current.signature == order.signature or not isSameOrder(current, order)
      or not ns.Merge.isNewer(order, current)) then
      return false
    end
    db.orders[id] = order
    return true
  end

  -- Seulement ce qui a été écrit ici : une commande reçue n'est pas à annoncer de nouveau.
  function kind.mine()
    local versions = {}
    for id, state in pairs(db.orderStates) do
      local order = db.orders[id]
      if order and state.written == version(order) then versions[id] = state.written end
    end
    return versions
  end

  return kind
end
