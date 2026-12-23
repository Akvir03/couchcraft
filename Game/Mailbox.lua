-- Relie les commandes à la boîte aux lettres : prépare un courrier, note ce qui part et ce qui arrive.
-- L'addon n'envoie jamais rien : il remplit la fenêtre du jeu, le joueur vérifie et clique sur Envoyer.
local _, ns = ...
local L, Parcels = ns.L, ns.Parcels

local Mailbox = {}
ns.Mailbox = Mailbox

local SEND_TAB = 2
local WAIT_STEP, WAIT_TRIES = 0.2, 20 -- réponse du serveur quand une pile bouge
local ARRIVAL_DELAY = 2               -- réunit les objets d'un même courrier en une ligne du suivi
local TAKE_TIMEOUT = 30               -- au-delà, un objet demandé n'arrivera plus

local isOpen = false
local job          -- préparation en cours : { id }
local prepared     -- courrier prêt dans la fenêtre du jeu : { id, items }
local outgoing     -- envoi demandé par le joueur, en attente de réponse : { id, items }
local takes = {}   -- objets demandés à la boîte de réception, en attente de réponse
local arrivals, lastArrival = {}, 0 -- [identifiant] = { [itemID] = quantité }, pas encore notés

local function isSecret(value)
  return issecretvalue ~= nil and issecretvalue(value)
end

local function refresh()
  if isOpen then ns.MailPanel.refresh() end
end

---------------------------------------------------------------------------
-- Textes
---------------------------------------------------------------------------
-- items : { itemID, quantity }…
function Mailbox.describe(items)
  local texts = {}
  for index, item in ipairs(items) do texts[index] = L.ORDER_ITEM:format(item.quantity, ns.Items.name(item.itemID)) end
  return table.concat(texts, L.LIST_SEPARATOR)
end

-- items : { [itemID] = quantité }
local function describeTotal(items)
  local list = {}
  for itemID, quantity in pairs(items) do list[#list + 1] = { itemID = itemID, quantity = quantity } end
  table.sort(list, function(a, b) return a.itemID < b.itemID end)
  return Mailbox.describe(list)
end

-- joined : objets joints, { [itemID] = quantité }
local function writeBody(row, joined)
  local parts, rest = {}, {}
  for _, item in ipairs(row.items) do
    local count = joined[item.itemID] or 0
    if count > 0 then parts[#parts + 1] = { itemID = item.itemID, quantity = count } end
    if count < item.quantity then rest[#rest + 1] = { itemID = item.itemID, quantity = item.quantity - count } end
  end
  local text
  if row.kind == "delivery" then
    text = L.MAIL_BODY_delivery:format(Mailbox.describe(parts))
  else
    text = L.MAIL_BODY_reagents:format(ns.OrderBook.describe(row), Mailbox.describe(parts))
  end
  if #rest > 0 then
    text = text .. L.MAIL_BODY_REST:format(Mailbox.describe(rest))
  elseif row.kind == "reagents" then
    text = text .. L.MAIL_BODY_COMPLETE
  end
  return Parcels.cut(text, Parcels.MAX_BODY)
end

---------------------------------------------------------------------------
-- Sacs
---------------------------------------------------------------------------
-- Renvoie les piles qu'on peut envoyer, et les cases vides où en poser une partie : pas dans un sac
-- spécial ni dans le sac à composants, qui n'acceptent pas tout.
local function readBags()
  local stacks, free = {}, {}
  for bag = BACKPACK_CONTAINER, NUM_TOTAL_EQUIPPED_BAG_SLOTS do
    local _, family = C_Container.GetContainerNumFreeSlots(bag)
    local isOrdinary = bag <= NUM_BAG_SLOTS and (family or 0) == 0
    for slot = 1, C_Container.GetContainerNumSlots(bag) do
      local info = C_Container.GetContainerItemInfo(bag, slot)
      if not info then
        if isOrdinary then free[#free + 1] = { bag = bag, slot = slot } end
      elseif not info.isBound then
        stacks[#stacks + 1] = { bag = bag, slot = slot, itemID = info.itemID, count = info.stackCount, isLocked = info.isLocked }
      end
    end
  end
  return stacks, free
end

-- Ce que le personnage connecté doit envoyer : lignes de Parcels.list, vraies commandes d'abord
function Mailbox.list()
  local counts, rows = {}, {}
  for _, stack in ipairs((readBags())) do counts[stack.itemID] = (counts[stack.itemID] or 0) + stack.count end
  local bags = {
    count = function(itemID) return counts[itemID] or 0 end,
    countAll = ns.OrderBook.countItem,
    yield = function(recipeID) return (ns.RecipeBook.yield(recipeID)) end,
  }
  for _, source in ipairs(ns.TestMode.sources(ns.db)) do
    for _, row in ipairs(Parcels.list(source, ns.me, GetServerTime(), bags)) do rows[#rows + 1] = row end
  end
  return rows
end

local function findRow(id)
  for _, row in ipairs(Mailbox.list()) do
    if row.id == id then return row end
  end
end

---------------------------------------------------------------------------
-- Noter un envoi
---------------------------------------------------------------------------
-- items : { [itemID] = quantité }, vraiment partis
local function noteSent(id, items, isTest)
  local book = isTest and ns.TestMode or ns.Orders
  if not book.noteParcel(ns.db, id, "sent", ns.me, items, GetServerTime()) then return end
  local order = ns.Orders.find(ns.TestMode.source(ns.db, id), id)
  local isDelivery = order.to == ns.me
  ns.print((isTest and L.MAIL_SENT_TEST or L.MAIL_SENT):format(isDelivery and order.from or order.to, describeTotal(items)))
  if isDelivery and order.status == "crafted" and ns.db.options.mailDelivered and not findRow(id) then
    ns.OrderBook.setStatus(id, "delivered") -- tout est parti
  else
    ns.OrderBook.changed(isTest)
  end
end

---------------------------------------------------------------------------
-- Préparer un courrier
---------------------------------------------------------------------------
-- Objets joints au courrier : { [itemID] = quantité }. Illisibles une fois le courrier parti.
local function readAttached()
  local items = {}
  for index = 1, Parcels.MAX_ITEMS do
    if HasSendMailItem(index) then
      local _, itemID, _, count = GetSendMailItem(index)
      if itemID then items[itemID] = (items[itemID] or 0) + count end
    end
  end
  return items
end

local function isSame(a, b)
  for itemID, count in pairs(a) do
    if b[itemID] ~= count then return false end
  end
  for itemID in pairs(b) do
    if not a[itemID] then return false end
  end
  return true
end

local function emptyMail()
  ClearCursor()
  for index = 1, Parcels.MAX_ITEMS do
    if HasSendMailItem(index) then ClickSendMailItemButton(index, true) end -- comme un clic droit : retire l'objet
  end
  SendMailNameEditBox:SetText("")
  SendMailSubjectEditBox:SetText("")
  SendMailBodyEditBox:SetText("")
end

local function giveUp(text)
  emptyMail()
  job = nil
  ns.print(text)
  refresh()
end

-- Appelle onReady dès que isReady répond vrai. Abandonne si la boîte s'est fermée ou si c'est trop long, avec
-- le texte renvoyé par describeFailure s'il y en a un.
local function waitFor(isReady, onReady, describeFailure)
  local current, tries = job, 0
  local function check()
    if job ~= current then return end
    if isReady() then
      onReady()
      return
    end
    tries = tries + 1
    if tries > WAIT_TRIES then
      giveUp(describeFailure and describeFailure() or L.MAIL_PREPARE_FAILED)
    else
      C_Timer.After(WAIT_STEP, check)
    end
  end
  check()
end

-- Pose chaque partie de pile dans une case vide, l'une après l'autre : déposée directement dans le
-- courrier, elle y mettrait toute la pile.
local function separateParts(picks, free, onDone)
  local part
  for _, pick in ipairs(picks) do
    if pick.isPart then part = pick end
  end
  if not part then
    onDone()
    return
  end
  local target = table.remove(free, 1)
  ClearCursor()
  C_Container.SplitContainerItem(part.bag, part.slot, part.count)
  C_Container.PickupContainerItem(target.bag, target.slot)
  waitFor(function()
    local source = C_Container.GetContainerItemInfo(part.bag, part.slot)
    local moved = C_Container.GetContainerItemInfo(target.bag, target.slot)
    return source and not source.isLocked and moved and not moved.isLocked
      and moved.itemID == part.itemID and moved.stackCount == part.count
  end, function()
    part.bag, part.slot, part.isPart = target.bag, target.slot, false
    separateParts(picks, free, onDone)
  end, function()
    return L.MAIL_SPLIT_FAILED:format(Mailbox.describe({ { itemID = part.itemID, quantity = part.count } }))
  end)
end

local function attach(picks)
  for index, pick in ipairs(picks) do
    ClearCursor()
    C_Container.PickupContainerItem(pick.bag, pick.slot)
    ClickSendMailItemButton(index)
  end
  ClearCursor()
end

-- Le destinataire n'est rempli qu'à la fin : un courrier mal préparé ne peut pas partir.
local function fill(row, items)
  SendMailSubjectEditBox:SetText(Parcels.subject(row.id, ns.OrderBook.describe(row)))
  SendMailBodyEditBox:SetText(writeBody(row, items))
  SendMailNameEditBox:SetText(row.to)
  prepared, job = { id = row.id, items = items }, nil
  refresh()
end

-- Le jeu verrouille une pile pendant qu'il la déplace, et la laisse parfois verrouillée ensuite.
-- Renvoie le premier objet dont les piles libres ne suffisent pas, alors que d'autres sont verrouillées.
local function findLocked(row)
  local usable, total = {}, {}
  for _, stack in ipairs((readBags())) do
    total[stack.itemID] = (total[stack.itemID] or 0) + stack.count
    if not stack.isLocked then usable[stack.itemID] = (usable[stack.itemID] or 0) + stack.count end
  end
  for _, item in ipairs(row.items) do
    if (usable[item.itemID] or 0) < math.min(item.quantity, total[item.itemID] or 0) then return item.itemID end
  end
end

local function choosePieces(row)
  local stacks, free = readBags()
  local usable = {}
  for _, stack in ipairs(stacks) do
    if not stack.isLocked then usable[#usable + 1] = stack end
  end
  local picks, needsSlot = Parcels.pick(usable, row.items, #free)
  if #picks == 0 then
    giveUp(needsSlot and L.MAIL_NEEDS_SLOT or L.MAIL_PREPARE_FAILED)
    return
  end
  local wanted = {}
  for _, pick in ipairs(picks) do wanted[pick.itemID] = (wanted[pick.itemID] or 0) + pick.count end
  separateParts(picks, free, function()
    attach(picks)
    waitFor(function() return isSame(readAttached(), wanted) end, function()
      if needsSlot then ns.print(L.MAIL_NEEDS_SLOT) end
      fill(row, wanted)
    end)
  end)
end

-- Remplit la fenêtre du jeu pour cette commande. Pour une commande de test, l'envoi est seulement simulé :
-- le vrai courrier n'est jamais rempli au nom d'un personnage fictif.
function Mailbox.prepare(id)
  if not isOpen or job then return end
  local row = findRow(id)
  if not row then
    refresh()
    return
  end
  if row.isTest then
    local items = {}
    for _, item in ipairs(row.items) do items[item.itemID] = item.quantity end
    noteSent(id, items, true)
    refresh()
    return
  end
  job, prepared = { id = id }, nil
  MailFrameTab_OnClick(nil, SEND_TAB)
  emptyMail()
  refresh()
  local locked
  waitFor(function()
    locked = findLocked(row)
    return not locked
  end, function() choosePieces(row) end, function()
    return L.MAIL_STACK_LOCKED:format(ns.Items.name(locked))
  end)
end

-- "preparing", "prepared" ou nil
function Mailbox.state(id)
  return job and job.id == id and "preparing" or prepared and prepared.id == id and "prepared" or nil
end

function Mailbox.isBusy()
  return job ~= nil
end

function Mailbox.isOpen()
  return isOpen
end

---------------------------------------------------------------------------
-- Envoyer : le joueur a cliqué
---------------------------------------------------------------------------
-- Le jeu peut encore demander une confirmation : rien n'est noté avant le succès.
local function onSend(name, subject)
  outgoing = nil
  if isSecret(name) or isSecret(subject) then return end
  local id = Parcels.find(ns.db, subject, ns.me, name)
  if id then outgoing = { id = id, items = readAttached() } end
end

---------------------------------------------------------------------------
-- Recevoir
---------------------------------------------------------------------------
-- Écrit les arrivages dans le suivi. Renvoie vrai s'il y en avait.
local function writeArrivals()
  local found = false
  for id, items in pairs(arrivals) do
    if ns.Orders.noteParcel(ns.db, id, "received", ns.me, items, GetServerTime()) then
      found = true
      ns.print(L.MAIL_RECEIVED:format(ns.OrderBook.describe(ns.Orders.find(ns.db, id)), describeTotal(items)))
    end
  end
  arrivals = {}
  return found
end

local function flushArrivals()
  if writeArrivals() then ns.OrderBook.changed(false) end
end

local function addArrival(take)
  local items = arrivals[take.id] or {}
  local kinds = 0
  for _ in pairs(items) do kinds = kinds + 1 end
  if kinds == Parcels.MAX_ITEMS and not items[take.itemID] then -- le suivi n'en accepte pas plus par ligne
    flushArrivals()
    items = {}
  end
  items[take.itemID] = (items[take.itemID] or 0) + take.count
  arrivals[take.id] = items
  lastArrival = lastArrival + 1
  local mine = lastArrival
  C_Timer.After(ARRIVAL_DELAY, function()
    if mine == lastArrival then flushArrivals() end
  end)
end

local function readHeader(index)
  local _, _, sender, subject, _, _, _, _, _, wasReturned = GetInboxHeaderInfo(index)
  if isSecret(sender) or isSecret(subject) then return nil end
  return sender, subject, wasReturned
end

-- Le joueur demande un objet : le jeu montre encore de quel courrier il vient.
local function onTake(index, slot)
  local sender, subject, wasReturned = readHeader(index)
  local id = not wasReturned and Parcels.find(ns.db, subject, ns.me, sender)
  local _, itemID, _, count = GetInboxItem(index, slot)
  if not id or not itemID then return end
  takes[index .. ":" .. slot] = {
    id = id, index = index, slot = slot, sender = sender, subject = subject, itemID = itemID, count = count, at = GetServerTime(),
  }
end

local function isStillThere(take)
  local sender, subject = readHeader(take.index)
  if sender ~= take.sender or subject ~= take.subject then return false end
  local _, itemID, _, count = GetInboxItem(take.index, take.slot)
  return itemID == take.itemID and count == take.count
end

-- Le jeu annonce un succès sans dire lequel : un objet est reçu quand il n'est plus dans le courrier.
local function settleTakes()
  local now = GetServerTime()
  for key, take in pairs(takes) do
    if not isStillThere(take) then
      takes[key] = nil
      addArrival(take)
    elseif now - take.at > TAKE_TIMEOUT then
      takes[key] = nil
    end
  end
end

---------------------------------------------------------------------------
-- Événements
---------------------------------------------------------------------------
local handlers = {}

function handlers.MAIL_SHOW()
  isOpen, takes = true, {}
  ns.MailPanel.open()
end

function handlers.MAIL_CLOSED()
  if not isOpen then return end -- le jeu l'annonce parfois deux fois
  settleTakes()
  flushArrivals()
  isOpen, job, prepared = false, nil, nil
  ns.MailPanel.close()
end

function handlers.MAIL_SEND_INFO_UPDATE()
  if prepared and not job and not isSame(readAttached(), prepared.items) then
    prepared = nil -- le joueur a changé le contenu
    refresh()
  end
end

function handlers.MAIL_SEND_SUCCESS()
  local sent = outgoing
  outgoing, prepared = nil, nil
  if sent then noteSent(sent.id, sent.items, false) end
  refresh()
end

function handlers.MAIL_FAILED(itemID)
  outgoing = nil
  for key, take in pairs(takes) do
    if (itemID == nil or itemID == take.itemID) and isStillThere(take) then takes[key] = nil end
  end
end

handlers.MAIL_SUCCESS = settleTakes
handlers.MAIL_INBOX_UPDATE = settleTakes
handlers.BAG_UPDATE_DELAYED = refresh
handlers.PLAYER_LOGOUT = writeArrivals -- dernière chance avant l'enregistrement

function Mailbox.start()
  hooksecurefunc("SendMail", onSend)
  hooksecurefunc("TakeInboxItem", onTake)
  hooksecurefunc("AutoLootMailItem", function(index)
    for slot = 1, ATTACHMENTS_MAX_RECEIVE do onTake(index, slot) end
  end)
  local frame = CreateFrame("Frame")
  for event in pairs(handlers) do frame:RegisterEvent(event) end
  frame:SetScript("OnEvent", function(_, event, ...) handlers[event](...) end)
end
