-- Demandes de liaison : { code, signature, updatedAt = heure de saisie }, rangées par identifiant
-- de compte dans db.linkRequests. Elles circulent entre joueurs comme les fiches.
-- Module pur, sans API du jeu.
local _, ns = ...

local Links = {}
ns.Links = Links

local LIFETIME = 7 * 86400  -- au-delà, la demande n'est plus transmise
local MAX_CLOCK_GAP = 300   -- avance tolérée sur l'heure du serveur, en secondes

local function isCode(code)
  return type(code) == "string" and code:find("^[A-Z0-9][A-Z0-9][A-Z0-9][A-Z0-9][A-Z0-9][A-Z0-9]$") ~= nil
end

-- Code tapé par le joueur, avec ou sans « COUCH- ». Renvoie nil s'il est incorrect.
local function parse(text)
  local code = text:upper():gsub("%s", ""):gsub("^COUCH%-?", "")
  return isCode(code) and code or nil
end

function Links.new(code, now)
  return { code = code, signature = ns.Signature.hash(code), updatedAt = now }
end

function Links.check(request, now)
  return type(request) == "table" and isCode(request.code) and request.signature == ns.Signature.hash(request.code)
    and type(request.updatedAt) == "number" and request.updatedAt <= now + MAX_CLOCK_GAP
    and now - request.updatedAt <= LIFETIME
end

local function isShared(db)
  for name in pairs(db.mine) do
    local profile = db.characters[name]
    if profile and (profile.guild or next(profile.communities)) then return true end
  end
  return false
end

-- enable() active la synchronisation externe, qui crée l'identifiant de compte.
-- Renvoie invalid, optedOut, same, notShared ou saved.
function Links.request(db, text, now, enable)
  local code = parse(text)
  if not code then return "invalid" end
  if db.options.noExternal then return "optedOut" end
  if not db.options.externalSync then enable() end
  local current = db.linkRequests[db.accountUid]
  if current and current.code == code and Links.check(current, now) then return "same" end
  db.linkRequests[db.accountUid] = Links.new(code, now)
  return isShared(db) and "saved" or "notShared"
end

---------------------------------------------------------------------------
-- Demandes vues par le moteur de synchro (mêmes fonctions que CharacterKind)
---------------------------------------------------------------------------
-- characters : la sorte « fiches ». Une demande va là où va une fiche du même compte.
function Links.newKind(db, env, characters)
  local kind = {}

  local function accounts(group)
    local uids = {}
    for name, entry in pairs(characters.entries(group)) do
      local uid = not entry.gone and db.characters[name].accountUid
      if uid then uids[uid] = true end
    end
    return uids
  end

  function kind.entries(group)
    local entries = {}
    for uid in pairs(accounts(group)) do
      local request = db.linkRequests[uid]
      if request and Links.check(request, env.now()) then
        entries[uid] = { signature = request.signature, updatedAt = request.updatedAt }
      end
    end
    return entries
  end

  function kind.get(uid, group)
    return kind.entries(group)[uid] and db.linkRequests[uid] or nil
  end

  function kind.receive(uid, received, group)
    if not Links.check(received, env.now()) or not accounts(group)[uid] then return false end
    local current = db.linkRequests[uid]
    if current and (current.signature == received.signature or not ns.Merge.isNewer(received, current)) then return false end
    db.linkRequests[uid] = Links.new(received.code, received.updatedAt)
    return true
  end

  function kind.mine()
    local request = db.accountUid and db.linkRequests[db.accountUid]
    return request and { [db.accountUid] = request.signature .. "@" .. request.updatedAt } or {}
  end

  return kind
end
