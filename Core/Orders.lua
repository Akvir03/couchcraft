-- Commandes entre joueurs, rangées par identifiant dans db.orders :
--   from, to (client et crafteur), recipeID, quantity (nombre de fabrications), note, matsBy,
--   status, log (voir OrderLog.lua), createdAt, updatedAt, signature
--   open = true     née d'une demande ouverte : to est absent tant que personne ne l'a prise
--   claimedAt       heure de la prise d'une demande ouverte
-- Elles circulent entre joueurs comme les fiches. Celles entre mes personnages sont dans
-- db.ownOrders, que ni la synchro ni le relais ne lisent. db.orderStates reste aussi sur ce PC :
--   told     statut déjà annoncé au joueur
--   written  version écrite ici, donc à annoncer aux autres
--   checked  cochée dans l'onglet Commandes
-- Module pur, sans API du jeu.
local _, ns = ...

local Log = ns.OrderLog

local Orders = {}
ns.Orders = Orders

Orders.MAX_QUANTITY, Orders.MAX_NOTE = 999, 100

local DAY = 86400
local FINISHED_LIFETIME, LIFETIME = 14 * DAY, 60 * DAY -- depuis le dernier changement
local OPEN_LIFETIME = 7 * DAY -- une demande ouverte sans preneur expire
local MAX_CLOCK_GAP = 300 -- avance tolérée sur l'heure du serveur, en secondes
local BOOKS = { "orders", "ownOrders" }

local PROVIDERS = { client = true, crafter = true, discuss = true }

-- Ce que chacun peut faire, selon le statut. Une demande ouverte se prend avec Orders.claim.
local ACTIONS = {
  client = { new = { "cancelled" }, open = { "cancelled" }, accepted = { "cancelled" }, crafted = { "delivered" } },
  crafter = { new = { "accepted", "declined" }, accepted = { "crafted", "declined" }, crafted = { "delivered" } },
  own = { new = { "accepted", "cancelled" }, accepted = { "crafted", "cancelled" }, crafted = { "delivered" } },
}
local FINISHED = { delivered = true, declined = true, cancelled = true, expired = true }
-- Celui qui donne un statut, quand il n'y a pas de doute
local AUTHORS = { accepted = "to", declined = "to", crafted = "to", cancelled = "from" }

-- Changements annoncés à chacun. Une prise trop tardive (late) s'annonce toujours, une seule fois.
local NEWS = {
  client = { accepted = true, declined = true, crafted = true, delivered = true, expired = true },
  crafter = { new = true },
  candidate = { open = true },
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
    tostring(order.open), tostring(order.claimedAt), Log.describe(order.log),
  }, "|"))
end

-- À appeler après chaque changement du suivi.
local function settle(order)
  order.status, order.to, order.claimedAt = Log.outcome(order)
  order.signature = Orders.sign(order)
end

local function touch(order, now)
  order.updatedAt = math.max(now, order.updatedAt + 1) -- sinon la version précédente pourrait l'emporter
end

-- fields : from, to (absent pour une demande ouverte), recipeID, quantity, matsBy, note.
-- Renvoie l'identifiant et la commande.
function Orders.new(fields, now, random)
  local isOpen = fields.to == nil or nil
  local order = {
    from = fields.from, to = fields.to, recipeID = fields.recipeID, quantity = fields.quantity,
    matsBy = fields.matsBy, note = Orders.cleanNote(fields.note), open = isOpen,
    createdAt = now, updatedAt = now, log = Log.addStatus({}, isOpen and "open" or "new", fields.from, now),
  }
  settle(order)
  return ("%s:%d:%d"):format(tostring(order.from), now, random(1000, 9999)), order
end

-- who : auteur du changement, à donner pour une prise ou une livraison
function Orders.change(order, status, now, who)
  order.log = Log.addStatus(order.log, status, who or order[AUTHORS[status]], now)
  touch(order, now)
  settle(order)
end

-- kind : "sent" ou "received" (to absent) ; items : { [itemID] = quantité }
function Orders.addParcel(order, kind, who, to, items, now)
  order.log = Log.addParcel(order.log, kind, who, to, items, now)
  touch(order, now)
  settle(order)
end

-- Total des courriers envoyés ou reçus par ce joueur : { [itemID] = quantité }
function Orders.parcels(order, kind, who)
  local total = {}
  for _, entry in ipairs(order.log) do
    if entry.kind == kind and entry.who == who then
      for _, item in ipairs(entry.items) do total[item[1]] = (total[item[1]] or 0) + item[2] end
    end
  end
  return total
end

function Orders.expiresAt(order)
  return order.createdAt + OPEN_LIFETIME
end

-- Statut à cette date. L'expiration se déduit de la date : rien n'est écrit, rien n'a à circuler.
function Orders.statusAt(order, now)
  return order.status == "open" and now >= Orders.expiresAt(order) and "expired" or order.status
end

local function isId(id, order)
  local start = ("%s:%d:"):format(order.from, order.createdAt)
  return type(id) == "string" and id:sub(1, #start) == start and id:find("^%d+$", #start + 1) ~= nil
    and #id <= #start + 6
end

-- Vrai si la commande a le bon format et n'est pas trop vieille.
function Orders.check(id, order, now)
  if type(order) ~= "table" or not ns.Profile.isName(order.from) or order.open ~= nil and order.open ~= true
    or not order.open and not ns.Profile.isName(order.to) or order.from == order.to
    or not Log.isWhole(order.recipeID, 1, 2 ^ 31) or not Log.isWhole(order.quantity, 1, Orders.MAX_QUANTITY)
    or not PROVIDERS[order.matsBy] or order.note ~= Orders.cleanNote(order.note) then
    return false
  end
  local latest = now + MAX_CLOCK_GAP
  if not Log.isWhole(order.createdAt, 0, latest) or not Log.isWhole(order.updatedAt, order.createdAt, latest)
    or not Log.check(order, latest) then
    return false
  end
  local status, since, lifetime = Orders.statusAt(order, now), order.updatedAt, LIFETIME
  if status == "expired" then since = Orders.expiresAt(order) end
  if FINISHED[status] then lifetime = FINISHED_LIFETIME end
  return now - since <= lifetime and isId(id, order) and order.signature == Orders.sign(order)
end

local FIXED_FIELDS = { "from", "recipeID", "quantity", "note", "matsBy", "createdAt", "open" }

-- Une demande ouverte change de crafteur, pas une commande normale.
local function isSameOrder(a, b)
  for _, field in ipairs(FIXED_FIELDS) do
    if a[field] ~= b[field] then return false end
  end
  return a.open == true or a.to == b.to
end

function Orders.copy(order)
  local result = {
    to = order.to, claimedAt = order.claimedAt, status = order.status,
    updatedAt = order.updatedAt, signature = order.signature, log = Log.copy(order.log),
  }
  for _, field in ipairs(FIXED_FIELDS) do result[field] = order[field] end
  return result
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

function Orders.find(db, id)
  return db.orders[id] or db.ownOrders[id]
end

-- Ce qui est annoncé au joueur : le statut, et le crafteur d'une demande ouverte. Pas les courriers.
local function newsKey(order, status)
  return status .. "@" .. (order.to or "")
end

local function isMine(db, name)
  return name ~= nil and db.mine[name] ~= nil
end

-- Mon rôle : "client", "crafter", ou nil si la commande ne me concerne pas.
function Orders.role(db, order)
  return isMine(db, order.from) and "client" or isMine(db, order.to) and "crafter" or nil
end

-- Statuts que je peux donner à cette commande. role : client, crafter ou own (mes deux personnages)
function Orders.actions(order, role)
  return ACTIONS[role] and ACTIONS[role][order.status] or {}
end

-- to absent : il suffit que le client partage un groupe.
local function haveCommonGroup(db, from, to)
  local client, crafter = db.characters[from], to and db.characters[to]
  if not client then return false end
  if not to then return client.guild ~= nil or next(client.communities) ~= nil end
  if not crafter then return false end
  if client.guild and ns.Store.belongs(crafter, client.guild) then return true end
  for clubId in pairs(client.communities) do
    if ns.Store.belongs(crafter, clubId) then return true end
  end
  return false
end

local function knows(profile, recipeID)
  for _, profession in pairs(profile and profile.professions or {}) do
    for _, known in ipairs(profession.recipes or {}) do
      if known == recipeID then return true end
    end
  end
  return false
end

-- Celui de mes personnages qui peut prendre cette demande : le connecté (me) s'il le peut, sinon le
-- premier par ordre alphabétique. nil si aucun.
function Orders.findCandidate(db, order, me)
  local best
  for name in pairs(db.mine) do
    if knows(db.characters[name], order.recipeID) and haveCommonGroup(db, order.from, name) then
      if name == me then return name end
      if not best or name < best then best = name end
    end
  end
  return best
end

-- Un de mes personnages a pris cette demande, mais un autre crafteur l'a eue.
local function hasClaimed(db, order)
  for _, entry in ipairs(order.log) do
    if entry.status == "accepted" and isMine(db, entry.who) then return true end
  end
  return false
end

-- Ce que cette commande est pour moi, ou nil si je n'ai pas à la voir :
--   client, crafter   comme Orders.role
--   own               entre deux de mes personnages
--   candidate         demande ouverte qu'un de mes personnages peut prendre
--   late              demande que j'ai prise trop tard
function Orders.relation(db, order, now)
  local role = Orders.role(db, order)
  if role then return isMine(db, order.from) and isMine(db, order.to) and "own" or role end
  if not order.open then return nil end
  if hasClaimed(db, order) then return "late" end
  return Orders.statusAt(order, now) == "open" and Orders.findCandidate(db, order) and "candidate" or nil
end

-- Cette version vient de ce PC : à annoncer aux autres.
local function wroteHere(db, id, order)
  stateOf(db, id).written = version(order)
end

-- Renvoie l'identifiant, ou nil et la raison : invalid, notShared, ou noGroup pour une demande ouverte.
function Orders.place(db, fields, now, random)
  local id, order = Orders.new(fields, now, random)
  if not Orders.check(id, order, now) or not isMine(db, order.from) then return nil, "invalid" end
  local isOwn = isMine(db, order.to)
  if not isOwn and not haveCommonGroup(db, order.from, order.to) then
    return nil, order.to and "notShared" or "noGroup"
  end
  db[isOwn and "ownOrders" or "orders"][id] = order
  wroteHere(db, id, order)
  Orders.markTold(db, id, now)
  return id
end

-- who : mon personnage qui agit
local function act(db, id, order, status, now, who)
  Orders.change(order, status, now, who)
  wroteHere(db, id, order)
  Orders.markTold(db, id, now)
  return true
end

-- Renvoie vrai si le statut a changé. Entre mes personnages, j'ai les deux rôles.
function Orders.setStatus(db, id, status, now)
  local order = Orders.find(db, id)
  if not order or Orders.statusAt(order, now) ~= order.status then return false end
  local role = Orders.relation(db, order, now)
  for _, allowed in ipairs(Orders.actions(order, role)) do
    if allowed == status then
      return act(db, id, order, status, now, order[AUTHORS[status]] or role == "client" and order.from or order.to)
    end
  end
  return false
end

-- Prend une demande ouverte au nom d'un de mes personnages. Renvoie vrai si c'est fait.
function Orders.claim(db, id, who, now)
  local order = db.orders[id]
  if not order or Orders.statusAt(order, now) ~= "open" or isMine(db, order.from) or not isMine(db, who) then
    return false
  end
  return act(db, id, order, "accepted", now, who)
end

-- Note un courrier envoyé ou reçu par who, un de mes personnages. Renvoie vrai si c'est fait.
function Orders.noteParcel(db, id, kind, who, items, now)
  local order = Orders.find(db, id)
  if not order or not order.to or not isMine(db, who) or who ~= order.from and who ~= order.to or not next(items) then
    return false
  end
  local other = who == order.from and order.to or order.from
  Orders.addParcel(order, kind, who, kind == "sent" and other or nil, items, now)
  wroteHere(db, id, order)
  return true
end

-- Données de la version 1, sans suivi : il est reconstruit à partir des deux dates connues, avec
-- le même résultat sur tous les PC. Une commande abîmée est laissée à Orders.clean.
function Orders.upgrade(db)
  for id, order in pairs(db.orders) do
    if type(order) == "table" and ns.Profile.isName(order.from) and ns.Profile.isName(order.to)
      and type(order.createdAt) == "number" and type(order.updatedAt) == "number" and type(order.signature) == "string" then
      local state, signature, written = db.orderStates[id] or {}, order.signature, version(order)
      order.log = Log.addStatus({}, "new", order.from, order.createdAt)
      if order.status ~= "new" then
        order.log = Log.addStatus(order.log, order.status, order[AUTHORS[order.status]], order.updatedAt)
      end
      settle(order)
      state.told = state.told == signature and newsKey(order, order.status) or nil
      state.written = state.written == written and version(order) or nil
    end
  end
end

-- Retire les commandes abîmées ou trop vieilles, et ce que ce PC en savait.
function Orders.clean(db, now)
  for _, book in ipairs(BOOKS) do
    local gone = {}
    for id, order in pairs(db[book]) do
      if not Orders.check(id, order, now) then gone[#gone + 1] = id end
    end
    for _, id in ipairs(gone) do db[book][id] = nil end
  end
  local orphans = {}
  for id in pairs(db.orderStates) do
    if not Orders.find(db, id) then orphans[#orphans + 1] = id end
  end
  for _, id in ipairs(orphans) do db.orderStates[id] = nil end
end

-- Composants manquants de ces commandes, réunis par objet : { itemID, quantity }…
-- list : commandes de OrderList. Renvoie ce qui s'achète à l'Hôtel des ventes, puis chez un marchand.
function Orders.shoppingList(list, isSoldByVendor)
  local auction, vendor, byItem = {}, {}, {}
  for _, order in ipairs(list) do
    for _, reagent in ipairs(order.missing) do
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
local function toldKey(db, order, now)
  if Orders.relation(db, order, now) == "late" then return "late" end
  return newsKey(order, Orders.statusAt(order, now))
end

-- Changements pas encore annoncés : { id, order, role, status }…, du plus ancien au plus récent
-- role : voir Orders.relation
function Orders.news(db, now)
  local list = {}
  for id, order in pairs(db.orders) do
    local role, status, state = Orders.relation(db, order, now), Orders.statusAt(order, now), db.orderStates[id]
    if role and (role == "late" or NEWS[role] and NEWS[role][status])
      and not (state and state.told == toldKey(db, order, now)) and Orders.check(id, order, now) then
      list[#list + 1] = { id = id, order = order, role = role, status = status }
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

function Orders.markTold(db, id, now)
  stateOf(db, id).told = toldKey(db, Orders.find(db, id), now)
end

---------------------------------------------------------------------------
-- Réunion de deux versions
---------------------------------------------------------------------------
-- Reçoit une version contrôlée d'une commande et la réunit avec celle d'ici. Renvoie vrai si la
-- commande a changé ici, puis vrai si la version d'ici est maintenant inconnue de l'expéditeur.
function Orders.absorb(db, id, order, now)
  local current = db.orders[id]
  if not current then
    db.orders[id] = order
    return true, false
  end
  if current.signature == order.signature or not isSameOrder(current, order) then return false, false end
  local isNewer = ns.Merge.isNewer(order, current)
  local merged = Orders.copy(current)
  merged.log = Log.union(current.log, order.log)
  settle(merged)
  if merged.signature == current.signature then
    if not isNewer then return false, false end
    current.updatedAt = order.updatedAt + 1 -- ma version est plus complète : elle repasse devant
    return false, true
  end
  local isKnown = merged.signature == order.signature
  merged.updatedAt = isKnown and isNewer and order.updatedAt or math.max(current.updatedAt, order.updatedAt) + 1
  if not Orders.check(id, merged, now) then return false, false end
  db.orders[id] = merged
  return true, not isKnown
end

---------------------------------------------------------------------------
-- Commandes vues par le moteur de synchro (mêmes fonctions que CharacterKind)
---------------------------------------------------------------------------
-- Copie d'une commande reçue, réduite aux champs connus. Renvoie nil si elle est invalide.
local function copyValid(id, received, now)
  return Orders.check(id, received, now) and Orders.copy(received) or nil
end

-- characters : la sorte « fiches ». Une commande va seulement là où vont la fiche du client et
-- celle du crafteur. La trace d'une fiche nettoyée suffit : la commande, elle, court toujours.
-- Une demande ouverte va dans tous les groupes du client, et y reste une fois prise :
-- sinon les membres d'un autre groupe la verraient toujours ouverte.
function Orders.newKind(db, env, characters)
  local kind = {}
  local origins = {} -- [identifiant] = { signature, group } : version reçue de ce groupe, qui la connaît donc

  local function concerns(order, members)
    return members[order.from] ~= nil and (order.open or members[order.to] ~= nil)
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

  -- Renvoie vrai si la commande a changé, puis vrai s'il faut répondre avec la version d'ici.
  -- Quand deux versions sont réunies, le client et le crafteur l'annoncent. Les autres se
  -- contentent de répondre : à plusieurs, ils enverraient tous la même chose.
  function kind.receive(id, received, group)
    local order = copyValid(id, received, env.now())
    if not order or not concerns(order, characters.entries(group)) then return false end
    local kept, isIncomplete = Orders.absorb(db, id, order, env.now())
    local current = db.orders[id]
    local role = Orders.role(db, current)
    if isIncomplete and role then
      wroteHere(db, id, current)
      return kept
    end
    if kept and not isIncomplete and current.open and role == "client" then
      -- Celui qui prend ma demande n'est pas forcément dans tous mes groupes : à moi de les prévenir.
      origins[id] = { signature = current.signature, group = group }
      wroteHere(db, id, current)
    end
    return kept, isIncomplete
  end

  function kind.isKnown(id, group)
    local origin, order = origins[id], db.orders[id]
    return origin ~= nil and order ~= nil and origin.group == group and origin.signature == order.signature
  end

  -- Seulement ce qui vient d'ici : une commande reçue n'est pas à annoncer de nouveau.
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
