-- Mode test : personnages fictifs et simulations, pour essayer les commandes sans autre joueur.
-- Tout est rangé dans db.test, qui n'existe qu'après le déblocage :
--   active    le mode est activé
--   hidden    [nom] = vrai : personnage fictif décoché
--   orders    commandes de test, au même format que db.orders
--   states    ce que ce PC en sait, comme db.orderStates
--   journal   { t, key, who, to, recipeID, quantity, items }…
-- Ni la synchro ni le relais ne lisent db.test. Les simulations passent par les mêmes règles que
-- les vraies commandes : un personnage fictif agit sur sa copie, qui « arrive » ensuite ici.
-- Module pur, sans API du jeu.
local _, ns = ...
local Orders = ns.Orders

local TestMode = {}
ns.TestMode = TestMode

-- Empreinte de la phrase de déblocage. Sans empreinte, le mode ne peut pas être débloqué.
TestMode.DIGEST = "b809b551d5686d28e69707758f56c22b1f1f3bab2174ead988cf334031c7f804"
TestMode.SALT, TestMode.ROUNDS = "CouchCraft test 1:", 2000

TestMode.ACTIONS = {
  "receive", "accept", "components", "partial", "craft", "deliver", "race", "expire", "open", "decline",
}

local CLIENT = "Test – Client"
local CHARACTERS = {
  { name = "Test – Alchimiste", class = "MAGE", skillLine = 171 },
  { name = "Test – Forgeron", class = "WARRIOR", skillLine = 164 },
  { name = CLIENT, class = "DRUID" },
}
local LEVEL = 300
local GROUP = 1 -- groupe imaginaire, commun à mes personnages et aux fictifs
local MAX_JOURNAL = 100
local WEEK, MINUTE = 7 * 86400, 60

---------------------------------------------------------------------------
-- Déblocage
---------------------------------------------------------------------------
-- Le calcul est répété pour ralentir une recherche au hasard.
function TestMode.digest(phrase)
  local value = phrase
  for _ = 1, TestMode.ROUNDS do value = ns.Sha256.hash(TestMode.SALT .. value) end
  return value
end

-- Complète les données de test, et oublie les commandes abîmées ou trop vieilles.
function TestMode.prepare(db, now)
  if type(db.test) ~= "table" then
    db.test = nil
    return
  end
  for _, key in ipairs({ "hidden", "orders", "states", "journal" }) do
    if type(db.test[key]) ~= "table" then db.test[key] = {} end
  end
  if now then Orders.clean(TestMode.view(db), now) end
end

-- Renvoie vrai si la phrase est la bonne : le mode est alors débloqué et activé.
function TestMode.unlock(db, phrase)
  if not TestMode.DIGEST or TestMode.digest(phrase) ~= TestMode.DIGEST then return false end
  db.test = db.test or {}
  TestMode.prepare(db)
  db.test.active = true
  return true
end

function TestMode.isUnlocked(db)
  return db.test ~= nil
end

function TestMode.isActive(db)
  return db.test ~= nil and db.test.active == true
end

function TestMode.setActive(db, active)
  if db.test then db.test.active = active end
end

-- /couch test <text>. Renvoie faux si l'aide habituelle doit répondre : rien ne trahit le mode.
function TestMode.command(db, text)
  if text ~= "" then return TestMode.unlock(db, text) end
  if not TestMode.isUnlocked(db) then return false end
  TestMode.setActive(db, not TestMode.isActive(db))
  return true
end

function TestMode.clear(db)
  db.test.orders, db.test.states, db.test.journal = {}, {}, {}
end

---------------------------------------------------------------------------
-- Personnages fictifs
---------------------------------------------------------------------------
function TestMode.isTest(name)
  for _, character in ipairs(CHARACTERS) do
    if character.name == name then return true end
  end
  return false
end

function TestMode.setShown(db, name, shown)
  db.test.hidden[name] = not shown or nil
end

-- Recettes déjà connues sur ce PC pour ce métier, ou pour tous si skillLine est absent
local function recipesOf(db, skillLine)
  local ids = {}
  for recipeID, recipe in pairs(db.recipes) do
    if not skillLine or recipe.skillLineID == skillLine then ids[#ids + 1] = recipeID end
  end
  table.sort(ids)
  return ids
end

-- Tous les personnages fictifs : { name, class, skillLine, level, recipes, shown }
function TestMode.characters(db)
  local list = {}
  for index, character in ipairs(CHARACTERS) do
    list[index] = {
      name = character.name, class = character.class, skillLine = character.skillLine, level = LEVEL,
      recipes = character.skillLine and recipesOf(db, character.skillLine) or {}, shown = not db.test.hidden[character.name],
    }
  end
  return list
end

-- Personnages cochés, au format des membres de LiveData. groups : groupes du joueur, pour les filtres
function TestMode.members(db, groups)
  local members = {}
  for _, character in ipairs(TestMode.characters(db)) do
    if character.shown then
      local member = { name = character.name, class = character.class, isTest = true, mine = false, online = true,
        groups = {}, professions = {} }
      for index, group in ipairs(groups) do member.groups[index] = group.id end
      if character.skillLine then
        member.professions[1] = { skillLine = character.skillLine, level = LEVEL, maxLevel = LEVEL, recipes = character.recipes }
      end
      members[#members + 1] = member
    end
  end
  return members
end

---------------------------------------------------------------------------
-- Données de test, vues comme les vraies
---------------------------------------------------------------------------
-- Même forme que db, pour les fonctions de Orders : seules les commandes et ce que ce PC en sait
-- sont enregistrés, dans db.test.
function TestMode.view(db)
  local characters = {}
  local function add(name)
    local profile = db.characters[name]
    characters[name] = { guild = GROUP, communities = {}, professions = profile and profile.professions }
  end
  for name in pairs(db.mine) do add(name) end
  for _, character in ipairs(CHARACTERS) do add(character.name) end
  return {
    isTest = true, mine = db.mine, characters = characters, recipes = db.recipes,
    orders = db.test.orders, ownOrders = {}, orderStates = db.test.states,
  }
end

function TestMode.isTestOrder(db, id)
  return db.test ~= nil and db.test.orders[id] ~= nil
end

-- Données où se trouve cette commande : celles de test, ou les vraies
function TestMode.source(db, id)
  return TestMode.isTestOrder(db, id) and TestMode.view(db) or db
end

-- Données à montrer : les vraies, et celles de test si le mode est activé
function TestMode.sources(db)
  return { db, TestMode.isActive(db) and TestMode.view(db) or nil }
end

---------------------------------------------------------------------------
-- Journal
---------------------------------------------------------------------------
-- key : texte à afficher ; order (facultatif) donne la recette et la quantité
function TestMode.note(db, now, key, fields, order)
  local entry = { t = now, key = key }
  for field, value in pairs(fields or {}) do entry[field] = value end
  if order then entry.recipeID, entry.quantity = order.recipeID, order.quantity end
  local journal = db.test.journal
  journal[#journal + 1] = entry
  while #journal > MAX_JOURNAL do table.remove(journal, 1) end
end

---------------------------------------------------------------------------
-- Ce que le joueur fait lui-même sur une commande de test, noté au journal
---------------------------------------------------------------------------
-- Mêmes paramètres et mêmes résultats que Orders.place et Orders.setStatus
function TestMode.place(db, fields, now, random)
  local id, reason = Orders.place(TestMode.view(db), fields, now, random)
  if id then TestMode.note(db, now, fields.to and "new" or "open", { who = fields.from, to = fields.to }, fields) end
  return id, reason
end

-- me : personnage connecté, qui passe avant mes autres personnages. Renvoie vrai si la demande est prise.
function TestMode.claim(db, id, me, now)
  local view = TestMode.view(db)
  local order = view.orders[id]
  local who = order and Orders.findCandidate(view, order, me)
  if not who or not Orders.claim(view, id, who, now) then return false end
  TestMode.note(db, now, "accepted", { who = who }, order)
  return true
end

function TestMode.setStatus(db, id, status, now)
  local view = TestMode.view(db)
  if not Orders.setStatus(view, id, status, now) then return false end
  local order = view.orders[id]
  local isClient = Orders.role(view, order) == "client"
  TestMode.note(db, now, status, { who = isClient and order.from or order.to }, order)
  return true
end

-- Un courrier de who, un de mes personnages : simulé, rien ne passe par la boîte aux lettres du jeu.
function TestMode.noteParcel(db, id, kind, who, items, now)
  local view = TestMode.view(db)
  if not Orders.noteParcel(view, id, kind, who, items, now) then return false end
  local order = view.orders[id]
  local to = kind == "sent" and (who == order.from and order.to or order.from) or nil
  TestMode.note(db, now, kind, { who = who, to = to, items = items })
  return true
end

---------------------------------------------------------------------------
-- Outils des simulations
---------------------------------------------------------------------------
-- Un autre joueur modifie sa copie de la commande, qui arrive ensuite ici.
local function arrive(run, id, change)
  local order = Orders.copy(run.source.orders[id])
  change(order)
  Orders.absorb(run.source, id, order, run.now)
  return run.source.orders[id]
end

-- La plus récente des commandes qui conviennent. Renvoie son identifiant et la commande, ou nil.
local function findLatest(run, matches)
  local bestId, best
  for id, order in pairs(run.source.orders) do
    if matches(order) and (not best or order.createdAt > best.createdAt
      or order.createdAt == best.createdAt and id > bestId) then
      bestId, best = id, order
    end
  end
  return bestId, best
end

local function findByRole(run, role, status)
  return findLatest(run, function(order)
    return Orders.role(run.source, order) == role and Orders.statusAt(order, run.now) == status
  end)
end

local function knows(character, recipeID)
  for _, known in ipairs(character.recipes) do
    if known == recipeID then return true end
  end
  return false
end

-- Artisan fictif coché, de préférence un qui connaît la recette
local function findCrafter(run, recipeID)
  local first
  for _, character in ipairs(TestMode.characters(run.db)) do
    if character.shown and character.skillLine then
      if knows(character, recipeID) then return character.name end
      first = first or character.name
    end
  end
  return first
end

local function isClientShown(run)
  return not run.db.test.hidden[CLIENT]
end

-- Une recette avec des composants : de mon personnage si possible, sinon d'un autre des miens, sinon
-- (sauf si onlyMine) une de celles que ce PC connaît. Renvoie nil s'il n'y en a pas.
local function chooseRecipe(run, onlyMine)
  local known = {}
  for name in pairs(run.db.mine) do
    local profile = run.db.characters[name]
    for _, profession in pairs(profile and profile.professions or {}) do
      for _, recipeID in ipairs(profession.recipes or {}) do
        known[recipeID] = known[recipeID] == run.me and run.me or name
      end
    end
  end
  local byMe, byOthers, all = {}, {}, {}
  for _, recipeID in ipairs(recipesOf(run.db)) do
    if #run.db.recipes[recipeID].reagents > 0 then
      all[#all + 1] = recipeID
      if known[recipeID] == run.me then
        byMe[#byMe + 1] = recipeID
      elseif known[recipeID] then
        byOthers[#byOthers + 1] = recipeID
      end
    end
  end
  local list = #byMe > 0 and byMe or #byOthers > 0 and byOthers or onlyMine and {} or all
  return list[1] and list[run.random(1, #list)]
end

-- Commande du client fictif. to absent : demande ouverte, pour une recette que je connais, sinon je ne
-- la verrais pas. Renvoie l'identifiant et la commande, ou nil.
local function receiveOrder(run, to, createdAt)
  local recipeID = chooseRecipe(run, to == nil)
  if not recipeID then
    TestMode.note(run.db, run.now, "noRecipe")
    return nil
  end
  local id, order = Orders.new({ from = CLIENT, to = to, recipeID = recipeID, quantity = run.random(1, 5), matsBy = "client" },
    createdAt, run.random)
  Orders.absorb(run.source, id, order, run.now)
  return id, order
end

---------------------------------------------------------------------------
-- Composants
---------------------------------------------------------------------------
-- needed moins done, sans les objets complets : { [itemID] = quantité }
local function subtract(needed, done)
  local rest = {}
  for itemID, quantity in pairs(needed) do
    if quantity > (done[itemID] or 0) then rest[itemID] = quantity - (done[itemID] or 0) end
  end
  return rest
end

-- Renvoie ce que le client doit encore envoyer, et ce qui est en route.
local function remainingReagents(run, order)
  local needed, recipe = {}, run.db.recipes[order.recipeID]
  for _, reagent in ipairs(recipe and recipe.reagents or {}) do
    needed[reagent.itemID] = (needed[reagent.itemID] or 0) + reagent.quantity * order.quantity
  end
  local sent = Orders.parcels(order, "sent", order.from)
  return subtract(needed, sent), subtract(sent, Orders.parcels(order, "received", order.to))
end

local function findWaiting(run, isWaiting)
  return findLatest(run, function(order)
    return Orders.role(run.source, order) == "crafter" and order.status == "accepted" and order.matsBy ~= "crafter"
      and isWaiting(remainingReagents(run, order))
  end)
end

local function send(run, id, items)
  local order = arrive(run, id, function(order) Orders.addParcel(order, "sent", order.from, order.to, items, run.now) end)
  TestMode.note(run.db, run.now, "sent", { who = order.from, to = order.to, items = items })
end

local function take(run, id, items)
  local order = run.source.orders[id]
  local who = Orders.role(run.source, order) == "client" and order.from or order.to
  Orders.noteParcel(run.source, id, "received", who, items, run.now + 1) -- après l'envoi, même simulé à la même seconde
  TestMode.note(run.db, run.now, "received", { who = who, items = items })
end

---------------------------------------------------------------------------
-- Simulations : chacune renvoie vrai, faux si rien ne s'y prête, ou nil si la raison est déjà notée
---------------------------------------------------------------------------
local actions = {}

function actions.receive(run)
  local id, order = receiveOrder(run, run.me, run.now)
  if id then TestMode.note(run.db, run.now, "new", { who = CLIENT, to = run.me }, order) end
  return id and true
end

function actions.open(run)
  -- Passée il y a une minute : quelqu'un d'autre a pu la prendre avant moi.
  local id, order = receiveOrder(run, nil, run.now - MINUTE)
  if id then TestMode.note(run.db, run.now, "open", { who = CLIENT }, order) end
  return id and true
end

function actions.accept(run)
  local id, order = findLatest(run, function(order)
    local status = Orders.statusAt(order, run.now)
    return Orders.role(run.source, order) == "client" and (status == "new" or status == "open")
  end)
  local crafter = order and (order.to or findCrafter(run, order.recipeID))
  if not crafter then return false end
  order = arrive(run, id, function(copy) Orders.change(copy, "accepted", run.now, crafter) end)
  TestMode.note(run.db, run.now, "accepted", { who = crafter }, order)
  return true
end

-- Étape suivante d'une commande passée à un personnage fictif
local function advance(run, from, to)
  local id = findByRole(run, "client", from)
  if not id then return false end
  local order = arrive(run, id, function(order) Orders.change(order, to, run.now, order.to) end)
  TestMode.note(run.db, run.now, to, { who = order.to }, order)
  return true
end

function actions.decline(run) return advance(run, "new", "declined") end

-- Le crafteur prend d'abord mon courrier de composants, s'il y en a un en route.
function actions.craft(run)
  local id, order = findByRole(run, "client", "accepted")
  if not id then return false end
  local _, onTheWay = remainingReagents(run, order)
  if next(onTheWay) then
    arrive(run, id, function(copy) Orders.addParcel(copy, "received", copy.to, nil, onTheWay, run.now) end)
    TestMode.note(run.db, run.now, "received", { who = order.to, items = onTheWay })
  end
  return advance(run, "accepted", "crafted")
end

function actions.deliver(run)
  local id, order = findByRole(run, "client", "crafted")
  if not id then return false end
  local recipe = run.db.recipes[order.recipeID]
  local items = recipe and recipe.itemID and { [recipe.itemID] = order.quantity } -- un enchantement ne s'envoie pas
  if items then
    arrive(run, id, function(copy) Orders.addParcel(copy, "sent", copy.to, copy.from, items, run.now) end)
    TestMode.note(run.db, run.now, "sent", { who = order.to, to = order.from, items = items })
  end
  advance(run, "crafted", "delivered")
  if items then take(run, id, items) end
  return true
end

-- Le client envoie la moitié de ce qui manque : le courrier est en route.
function actions.partial(run)
  local id, order = findWaiting(run, function(rest) return next(rest) ~= nil end)
  if not id then return false end
  local items = {}
  for itemID, quantity in pairs((remainingReagents(run, order))) do items[itemID] = math.ceil(quantity / 2) end
  send(run, id, items)
  return true
end

-- Je reçois le courrier en route ou, s'il n'y en a pas, tout ce qui manque.
function actions.components(run)
  local id, order = findWaiting(run, function(rest, onTheWay) return next(rest) ~= nil or next(onTheWay) ~= nil end)
  if not id then return false end
  local rest, items = remainingReagents(run, order)
  if not next(items) then
    items = rest
    send(run, id, items)
  end
  take(run, id, items)
  return true
end

-- Je prends une demande, mais un autre crafteur l'a prise juste avant : sa version arrive après.
function actions.race(run)
  local rival = findCrafter(run)
  if not rival then
    TestMode.note(run.db, run.now, "hidden", { who = CHARACTERS[1].name })
    return nil
  end
  local id, order = findLatest(run, function(order)
    local status = Orders.statusAt(order, run.now)
    return order.open and order.from == CLIENT and (status == "open"
      or status == "accepted" and Orders.role(run.source, order) == "crafter" and not next(Orders.parcels(order, "sent", CLIENT)))
  end)
  if not id then id, order = receiveOrder(run, nil, run.now - MINUTE) end
  if not id then return nil end
  rival = findCrafter(run, order.recipeID)

  if order.status == "open" then
    Orders.claim(run.source, id, Orders.findCandidate(run.source, order, run.me) or run.me, run.now)
  end
  local mine = order.to
  local other = Orders.copy(order)
  other.log = { other.log[1] } -- pour lui, la demande est encore ouverte
  Orders.change(other, "accepted", order.claimedAt - 1, rival)
  Orders.absorb(run.source, id, other, run.now)
  TestMode.note(run.db, run.now, "race", { who = rival, to = mine }, order)
  return true
end

-- Avance de 7 jours : on recule les dates de la demande. Son identifiant contient sa date : il change aussi.
function actions.expire(run)
  local function isOpen(order) return Orders.statusAt(order, run.now) == "open" end
  local id, order = findLatest(run, function(one) return isOpen(one) and Orders.role(run.source, one) == "client" end)
  if not id then id, order = findLatest(run, isOpen) end
  if not id then return false end
  local older = Orders.copy(order)
  older.createdAt, older.updatedAt = older.createdAt - WEEK, older.updatedAt - WEEK
  for _, entry in ipairs(older.log) do entry.t = entry.t - WEEK end
  older.signature = Orders.sign(older)
  local source = run.source
  local newId = ("%s:%d:%s"):format(older.from, older.createdAt, id:match("%d+$"))
  source.orders[id], source.orders[newId] = nil, older
  source.orderStates[id], source.orderStates[newId] = nil, source.orderStates[id]
  TestMode.note(run.db, run.now, "expired", { who = older.from }, older)
  return true
end

local NEEDS_CLIENT = { receive = true, open = true, race = true }

-- action : une de TestMode.ACTIONS ; me : personnage connecté. Renvoie vrai si la simulation a eu lieu ;
-- sinon, le journal dit pourquoi.
function TestMode.simulate(db, action, me, now, random)
  if not TestMode.isActive(db) then return false end
  local run = { db = db, source = TestMode.view(db), me = me, now = now, random = random }
  if NEEDS_CLIENT[action] and not isClientShown(run) then
    TestMode.note(db, now, "hidden", { who = CLIENT })
    return false
  end
  local done = actions[action](run)
  if done == false then TestMode.note(db, now, "none", { action = action }) end
  return done == true
end
