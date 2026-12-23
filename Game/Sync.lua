-- Relie le moteur de synchro au jeu : envoi et réception des messages d'addon.
local _, ns = ...
local Protocol, Codec = ns.Protocol, ns.Codec

local Sync = {}
ns.Sync = Sync

local PREFIX = "CouchCraft"
local CLEAN_DELAY = 120       -- après la connexion, quand les listes de membres sont lues
local NOT_FOUND_DELAY = 15    -- durée pendant laquelle « joueur introuvable » peut venir de nous

local Comm = LibStub("AceComm-3.0"):Embed({})
local engine, outbox, pieces
local counts = { sent = {}, received = {}, ignored = {} }
local whispered = {}          -- [nom] = date du dernier chuchotement d'addon
local wasLocked = false

local function count(list, key)
  list[key] = (list[key] or 0) + 1
end

local function isLocked()
  return C_ChatInfo.InChatMessagingLockdown()
end

---------------------------------------------------------------------------
-- Envoi
---------------------------------------------------------------------------
-- AceComm dit seulement si l'envoi a réussi : la raison d'un refus se déduit de l'état du jeu.
local function failureReason(target)
  if isLocked() then return "blocked" end
  if not target then return "error" end
  ns.Roster.setOnline(target, false)
  return "offline"
end

-- message : message du protocole, ou { raw = morceaux déjà prêts }
local function transmit(message, target, done)
  local list = message.raw
  if not list then
    count(counts.sent, message.type)
    list = pieces:split(Codec.encode(message), target and { target = target } or { group = message.group })
  end
  if target then whispered[target] = GetServerTime() end
  -- AceComm sait découper, mais recolle à l'aveugle : un morceau perdu ou en retard abîme tout.
  -- On lui donne donc des morceaux numérotés, assez courts pour partir tels quels.
  local left, failed = #list, false
  for _, piece in ipairs(list) do
    Comm:SendCommMessage(PREFIX, piece, target and "WHISPER" or "GUILD", target, "BULK",
      function(_, sentBytes, totalBytes, didSend)
        if not didSend then failed = true end
        if sentBytes < totalBytes then return end
        left = left - 1
        if left == 0 then done(failed and failureReason(target) or "sent") end
      end)
  end
end

local function sendRaw(target, list)
  if #list == 0 then return end
  outbox:add({ target = target, build = function() return { raw = list } end })
end

-- Un joueur peut se déconnecter juste avant un envoi : le jeu l'écrirait dans la discussion.
local function hideNotFound(_, _, text)
  if issecretvalue and issecretvalue(text) then return false end
  for name, at in pairs(whispered) do
    if GetServerTime() - at <= NOT_FOUND_DELAY and text == ERR_CHAT_PLAYER_NOT_FOUND_S:format(name) then
      return true
    end
  end
  return false
end

---------------------------------------------------------------------------
-- Réception
---------------------------------------------------------------------------
local function receive(_, piece, _, sender)
  if sender == ns.me then return end -- la guilde renvoie aussi mes propres messages
  local asked = pieces:resend(sender, piece, ns.Roster.isMember)
  if asked then
    sendRaw(sender, asked)
    return
  end
  local text, reason = pieces:accept(sender, piece)
  if not text and not reason then return end -- la suite va arriver
  local message, isValid = text and Codec.decode(text), false
  if text then isValid, reason = Protocol.check(message) end
  if isValid then
    count(counts.received, message.type)
    reason = engine:receive(message, sender)
  end
  if reason then
    count(counts.ignored, reason)
    if reason == "sender" then ns.Roster.refresh() end -- peut-être un nouveau membre
  else
    ns.Roster.setOnline(sender, true)
  end
end

---------------------------------------------------------------------------
-- Appels du reste de l'addon
---------------------------------------------------------------------------
function Sync.checkMine()
  engine:checkMine()
end

function Sync.groupReady(clubId)
  engine:startGroup(clubId)
end

function Sync.now()
  engine:syncAll()
end

-- À appeler après un changement des groupes cochés.
function Sync.sharingChanged()
  engine:checkMine()
  engine:groupsChanged()
  ns.Roster.refresh()
end

function Sync.setGuildShared(shared)
  ns.db.options.shareGuild = shared
  ns.Store.refreshMine(ns.db, GetServerTime())
  Sync.sharingChanged()
end

function Sync.setCommunityShared(clubId, shared)
  ns.Store.setShared(ns.db, clubId, shared, GetServerTime())
  Sync.sharingChanged()
end

-- Renvoie le nombre de fiches retirées.
function Sync.clean()
  local removed = ns.Store.clean(ns.db, GetServerTime(), ns.Roster.hasLeft)
  if removed > 0 then ns.dataChanged() end
  return removed
end

function Sync.report()
  return {
    waiting = outbox:size(), lastSync = ns.db.lastSync, groups = ns.Roster.report(),
    sent = counts.sent, received = counts.received, ignored = counts.ignored, pieces = pieces.counts,
  }
end

---------------------------------------------------------------------------
-- Démarrage
---------------------------------------------------------------------------
-- Des messages ont pu se perdre pendant une restriction : on se compare de nouveau à la fin.
local function checkLock()
  local locked = isLocked()
  if wasLocked and not locked then engine:syncAll() end
  wasLocked = locked
end

function Sync.start()
  local env = {
    me = ns.me, now = GetServerTime, random = math.random, after = C_Timer.After,
    groups = ns.Roster.sharedGroups, isMember = ns.Roster.isMember, online = ns.Roster.online,
    canSend = function() return not InCombatLockdown() and not isLocked() end,
    transmit = transmit,
    onChange = function()
      ns.RecipeBook.describeMissing()
      ns.dataChanged()
    end,
    onSynced = function() ns.db.lastSync = GetServerTime() end,
  }
  outbox = ns.Outbox.new(env)
  function env.request(target, text) sendRaw(target, { text }) end
  pieces = ns.Pieces.new(env)
  function env.post(target, key, build) outbox:add({ target = target, key = key, build = build }) end
  env.kinds = { character = ns.CharacterKind.new(ns.db, env) }
  env.kinds.link = ns.Links.newKind(ns.db, env, env.kinds.character)
  env.kinds.order2 = ns.Orders.newKind(ns.db, env, env.kinds.character)
  engine = ns.SyncEngine.new(env)
  engine:start()

  Comm:RegisterComm(PREFIX, receive)
  ChatFrameUtil.AddMessageEventFilter("CHAT_MSG_SYSTEM", hideNotFound)
  local frame = CreateFrame("Frame")
  frame:RegisterEvent("ADDON_RESTRICTION_STATE_CHANGED")
  frame:SetScript("OnEvent", function() C_Timer.After(1, checkLock) end) -- l'événement précède le changement
  wasLocked = isLocked()
  C_Timer.After(CLEAN_DELAY, Sync.clean)
end
