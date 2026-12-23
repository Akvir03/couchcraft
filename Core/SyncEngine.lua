-- Moteur de synchro : décide quoi demander et quoi envoyer. Module pur, sans API du jeu.
--
-- Déroulement dans un groupe :
--   1. À la connexion, un HELLO avec l'empreinte de mes données. Mêmes données : personne ne répond.
--   2. Ceux qui ont autre chose répondent OFFER. Je les range par empreinte : même empreinte,
--      mêmes données. Un seul représentant par empreinte suffit.
--   3. Je lui envoie mon INDEX. Il me répond WANT (ce qui lui manque) puis DATA (ce qui me manque).
--   4. Ce qui lui manque part à tous ceux qui avaient la même empreinte que lui.
--
-- env :
--   me, now(), random(min, max), after(delay, callback)
--   groups()               groupes partagés et prêts : { { id, isGuild }… }
--   isMember(group, name)
--   online(group)          noms des membres en ligne, sans moi
--   post(target, key, build)  met un message en file ; target nil : toute la guilde
--   kinds                  { character = { entries, get, receive, mine } }
--                          receive(id, item, groupe) : vrai si gardé, puis vrai s'il faut répondre
--                          isKnown(id, groupe), facultatif : vrai s'il est inutile de l'y annoncer
--   onChange()             des données reçues ont été gardées
--   onSynced()             mes données ont été comparées à celles d'un autre joueur
local _, ns = ...
local Digest, Protocol = ns.Digest, ns.Protocol

local Engine = {}
Engine.__index = Engine
ns.SyncEngine = Engine

local START_MIN, START_MAX = 10, 20     -- attente après la connexion
local OFFER_MIN, OFFER_MAX = 1, 5       -- pour que les réponses n'arrivent pas toutes ensemble
local CHOOSE_DELAY = 5                  -- attente des autres OFFER après la première
local QUIET_DELAY = 20                  -- sans réponse après ce délai, tout est à jour
local EXCHANGE_TIMEOUT = 90             -- sans nouvelle du partenaire
local RETRY_DELAY, MAX_RETRIES = 60, 3
local FOLLOW_UP_DELAY, MAX_FOLLOW_UPS = 10, 2
local PROBE_GAP = 2                     -- entre deux joueurs dont on ne sait pas s'ils ont l'addon
local CHANGE_DELAY, CHANGE_GAP = 5, 60  -- attente avant d'annoncer un changement, puis écart minimal
local BATCH = 3                         -- fiches par message

function Engine.new(env)
  return setmetatable({
    env = env,
    states = {},     -- [groupe] = { offers, exchange, rounds, late, retries, followUps }
    heard = {},      -- [groupe][nom] = vrai : a l'addon, entendu depuis la connexion
    probed = {},     -- [groupe][nom] = vrai : déjà contacté sans savoir s'il a l'addon
    waiting = {},    -- [cible][groupe:sorte:identifiant] = vrai : fiche déjà en file
    announced = {},  -- [sorte][identifiant] = version déjà connue des autres
    pending = {},    -- [sorte][identifiant] = vrai : changement à annoncer
  }, Engine)
end

---------------------------------------------------------------------------
-- Aides
---------------------------------------------------------------------------
local function sub(map, key)
  local value = map[key] or {}
  map[key] = value
  return value
end

local function sortedKeys(source)
  local keys = {}
  for key in pairs(source) do keys[#keys + 1] = key end
  table.sort(keys)
  return keys
end

function Engine:group(id)
  for _, group in ipairs(self.env.groups()) do
    if group.id == id then return group end
  end
end

function Engine:state(id)
  local state = self.states[id]
  if not state then
    state = { offers = {}, rounds = 0, retries = 0, followUps = 0 }
    self.states[id] = state
  end
  return state
end

function Engine:prints(id)
  local prints = {}
  for name, kind in pairs(self.env.kinds) do prints[name] = Digest.fingerprint(kind.entries(id)) end
  return prints
end

-- Seules les sortes connues des deux côtés sont comparées.
local function differs(prints, others)
  for kind, print in pairs(prints) do
    if others[kind] and others[kind] ~= print then return true end
  end
  return false
end

-- Membres d'une communauté en ligne, selon qu'on sait ou non qu'ils ont l'addon.
function Engine:peers(id)
  local entries = self.env.kinds.character.entries(id)
  local known, unknown = {}, {}
  for _, name in ipairs(self.env.online(id)) do
    local list = (entries[name] or sub(self.heard, id)[name]) and known or unknown
    list[#list + 1] = name
  end
  return known, unknown
end

function Engine:post(target, key, kind, id, build)
  self.env.post(target, key and key .. ":" .. id, function()
    if not self:group(id) then return nil end -- décoché entre-temps
    local fields = build()
    return fields and Protocol.build(kind, id, fields)
  end)
end

-- À tout le groupe : un message de guilde, ou un chuchotement à chaque membre qui a l'addon.
function Engine:targets(id)
  if self:group(id).isGuild then return { false } end
  return (self:peers(id))
end

---------------------------------------------------------------------------
-- Envoi de fiches
---------------------------------------------------------------------------
-- ids : { [sorte] = { identifiants } } ; target faux : toute la guilde
function Engine:sendItems(target, messageType, id, ids)
  local waiting = sub(self.waiting, target or "")
  for _, kind in ipairs(sortedKeys(ids)) do
    local batch = {}
    local function flush()
      if #batch == 0 then return end
      local names = batch
      batch = {}
      self:post(target or nil, nil, messageType, id, function()
        local items = {}
        for _, name in ipairs(names) do
          waiting[id .. ":" .. kind .. ":" .. name] = nil
          items[name] = self.env.kinds[kind].get(name, id)
        end
        return next(items) and { items = { [kind] = items } }
      end)
    end
    for _, name in ipairs(self.env.kinds[kind] and ids[kind] or {}) do
      local key = id .. ":" .. kind .. ":" .. name
      if not waiting[key] then
        waiting[key] = true
        batch[#batch + 1] = name
        if #batch == BATCH then flush() end
      end
    end
    flush()
  end
end

---------------------------------------------------------------------------
-- Demande de synchro
---------------------------------------------------------------------------
function Engine:hello(id)
  local group = self:group(id)
  if not group then return end
  local state = self:state(id)
  state.rounds, state.late = 0, false
  local function build() return { prints = self:prints(id) } end
  local known, unknown = self:peers(id)

  if group.isGuild then
    self:post(nil, "hello", "HELLO", id, build)
  else
    for _, name in ipairs(known) do self:post(name, "hello", "HELLO", id, build) end
    local probed, rank = sub(self.probed, id), 0
    for _, name in ipairs(unknown) do
      if not probed[name] then
        probed[name] = true
        self.env.after(rank * PROBE_GAP, function() self:post(name, "hello", "HELLO", id, build) end)
        rank = rank + 1
      end
    end
  end

  self.env.after(QUIET_DELAY, function()
    if #known > 0 and not state.exchange and not next(state.offers) then self.env.onSynced() end
  end)
end

function Engine:syncAll()
  for _, group in ipairs(self.env.groups()) do self:hello(group.id) end
end

-- Pour un groupe qui vient d'être prêt ou coché. Sans effet s'il a déjà été salué.
function Engine:startGroup(id)
  if self.states[id] then return end
  self:state(id)
  self.env.after(self.env.random(START_MIN, START_MAX), function() self:hello(id) end)
end

-- À appeler quand les groupes cochés ont changé.
function Engine:groupsChanged()
  for _, id in ipairs(sortedKeys(self.states)) do
    if not self:group(id) then self.states[id] = nil end
  end
  for _, group in ipairs(self.env.groups()) do self:startGroup(group.id) end
end

function Engine:start()
  for name, kind in pairs(self.env.kinds) do self.announced[name] = kind.mine() end
  for _, group in ipairs(self.env.groups()) do self:startGroup(group.id) end
end

---------------------------------------------------------------------------
-- Échange avec un partenaire
---------------------------------------------------------------------------
local function printKey(prints)
  local parts = {}
  for index, kind in ipairs(sortedKeys(prints)) do parts[index] = kind .. "=" .. prints[kind] end
  return table.concat(parts, "|")
end

function Engine:planChoice(id)
  local state = self:state(id)
  if state.choosing or state.exchange then return end
  state.choosing = true
  self.env.after(CHOOSE_DELAY, function()
    state.choosing = false
    self:choose(id)
  end)
end

-- Prend l'empreinte la plus répandue parmi celles qui diffèrent de la mienne.
function Engine:choose(id)
  if not self:group(id) then return end
  local state = self:state(id)
  if state.exchange then return end
  local mine, byPrint, best = self:prints(id), {}, nil
  for _, name in ipairs(sortedKeys(state.offers)) do
    if differs(mine, state.offers[name]) then
      local list = sub(byPrint, printKey(state.offers[name]))
      list[#list + 1] = name
      if not best or #list > #best then best = list end
    else
      state.offers[name] = nil
    end
  end
  if not best then
    self:finishRounds(id)
    return
  end

  local bestPrints = state.offers[best[1]]
  for _, name in ipairs(best) do state.offers[name] = nil end
  local partner = best[self.env.random(1, #best)]
  state.exchange = { partner = partner, peers = best, prints = bestPrints, received = 0 }
  self:post(partner, "index", "INDEX", id, function()
    local index = {}
    for name, kind in pairs(self.env.kinds) do index[name] = kind.entries(id) end
    return { index = index }
  end)
  self:watch(id, state.exchange)
end

-- Abandonne l'échange si le partenaire ne donne plus de nouvelles.
function Engine:watch(id, exchange)
  exchange.step = (exchange.step or 0) + 1
  local step = exchange.step
  self.env.after(EXCHANGE_TIMEOUT, function()
    local state = self.states[id]
    if not state or state.exchange ~= exchange or exchange.step ~= step then return end
    state.exchange, state.failed = nil, true
    self:choose(id)
  end)
end

function Engine:finishExchange(id)
  local state = self:state(id)
  state.exchange = nil
  state.rounds = state.rounds + 1
  self.env.onSynced()
  self:choose(id)
end

-- WANT annonce le nombre de fiches ; il peut arriver après elles.
function Engine:checkExchange(id)
  local exchange = self:state(id).exchange
  if exchange.expected and exchange.received >= exchange.expected then
    self:finishExchange(id)
  else
    self:watch(id, exchange)
  end
end

function Engine:finishRounds(id)
  local state = self:state(id)
  if state.failed then
    state.failed = false
    if state.retries < MAX_RETRIES then
      state.retries = state.retries + 1
      self.env.after(RETRY_DELAY, function() self:hello(id) end)
    end
  elseif state.late and state.followUps < MAX_FOLLOW_UPS then
    -- Mes premiers partenaires n'ont pas ce que j'ai reçu des suivants : nouveau tour.
    state.followUps = state.followUps + 1
    self.env.after(FOLLOW_UP_DELAY, function() self:hello(id) end)
  end
end

---------------------------------------------------------------------------
-- Messages reçus
---------------------------------------------------------------------------
local receivers = {}

function receivers.HELLO(self, message, sender, id)
  if not differs(self:prints(id), message.prints) then
    self.env.onSynced()
    return
  end
  self.env.after(self.env.random(OFFER_MIN, OFFER_MAX), function()
    self:post(sender, "offer", "OFFER", id, function()
      local prints = self:prints(id)
      return differs(prints, message.prints) and { prints = prints }
    end)
  end)
end

function receivers.OFFER(self, message, sender, id)
  self:state(id).offers[sender] = message.prints
  self:planChoice(id)
end

function receivers.INDEX(self, message, sender, id)
  local giving, give, want = 0, {}, {}
  for name, kind in pairs(self.env.kinds) do
    if message.index[name] then
      give[name], want[name] = Digest.compare(kind.entries(id), message.index[name])
      giving = giving + #give[name]
    end
  end
  local prints = self:prints(id)
  self:post(sender, "want", "WANT", id, function() return { ids = want, giving = giving, prints = prints } end)
  self:sendItems(sender, "DATA", id, give)
  self.env.onSynced()
end

function receivers.WANT(self, message, sender, id)
  local exchange = self:state(id).exchange
  local isPartner = exchange and exchange.partner == sender
  local targets = isPartner and exchange.peers or { sender }
  if isPartner and printKey(message.prints) ~= printKey(exchange.prints) then
    -- Ses données ont changé depuis son OFFER : sa réponse ne vaut plus pour les autres.
    targets = { sender }
    for _, name in ipairs(exchange.peers) do
      if name ~= sender then self:state(id).offers[name] = exchange.prints end
    end
  end
  if #targets > 1 and self:group(id).isGuild then targets = { false } end
  for _, target in ipairs(targets) do self:sendItems(target, "DATA", id, message.ids) end
  if not isPartner then return end
  exchange.expected = message.giving
  self:checkExchange(id)
end

local function receiveItems(self, message, id)
  local total, kept, incomplete = 0, 0, {}
  for name, items in pairs(message.items) do
    local kind = self.env.kinds[name]
    for itemId, item in pairs(kind and items or {}) do
      total = total + 1
      local isKept, isIncomplete = kind.receive(itemId, item, id)
      if isKept then kept = kept + 1 end
      if isIncomplete then table.insert(sub(incomplete, name), itemId) end
    end
  end
  if kept > 0 then self.env.onChange() end
  self:checkMine() -- une ancienne version de ma fiche circule peut-être encore
  return total, kept, incomplete
end

function receivers.DATA(self, message, sender, id)
  local total, kept, incomplete = receiveItems(self, message, id)
  self:sendItems(sender, "CHANGED", id, incomplete)
  local state = self:state(id)
  local exchange = state.exchange
  if not exchange or exchange.partner ~= sender then return end
  if kept > 0 and state.rounds > 0 then state.late = true end
  exchange.received = exchange.received + total
  self:checkExchange(id)
end

function receivers.CHANGED(self, message, _, id)
  receiveItems(self, message, id)
end

-- message : déjà contrôlé par Protocol.check. Renvoie la raison d'un refus, sinon nil.
function Engine:receive(message, sender)
  local id = message.group
  if sender == self.env.me then return "self" end
  if not self:group(id) then return "group" end
  if not self.env.isMember(id, sender) then return "sender" end
  sub(self.heard, id)[sender] = true
  receivers[message.type](self, message, sender, id)
end

---------------------------------------------------------------------------
-- Mes changements
---------------------------------------------------------------------------
-- À appeler quand mes données ont pu changer : n'annonce que ce qui a vraiment changé.
function Engine:checkMine()
  local changed = false
  for name, kind in pairs(self.env.kinds) do
    local announced = sub(self.announced, name)
    for id, version in pairs(kind.mine()) do
      if announced[id] ~= version then
        announced[id] = version
        sub(self.pending, name)[id] = true
        changed = true
      end
    end
  end
  if not changed or self.announcing then return end
  self.announcing = true
  local earliest = (self.lastAnnounce or -CHANGE_GAP) + CHANGE_GAP
  self.env.after(math.max(CHANGE_DELAY, earliest - self.env.now()), function()
    self.announcing, self.lastAnnounce = false, self.env.now()
    self:announce()
  end)
end

function Engine:announce()
  local pending = self.pending
  self.pending = {}
  for _, group in ipairs(self.env.groups()) do
    local ids = {}
    for name, set in pairs(pending) do
      ids[name] = {}
      for _, id in ipairs(sortedKeys(set)) do
        local kind = self.env.kinds[name]
        if kind.get(id, group.id) and not (kind.isKnown and kind.isKnown(id, group.id)) then
          ids[name][#ids[name] + 1] = id
        end
      end
    end
    for _, target in ipairs(self:targets(group.id)) do self:sendItems(target, "CHANGED", group.id, ids) end
  end
end
