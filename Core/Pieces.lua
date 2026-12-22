-- Découpe un long texte en morceaux numérotés et le recolle à l'arrivée. Le jeu ne garantit ni
-- l'ordre ni l'arrivée des messages : un morceau manquant est redemandé à celui qui l'a envoyé.
-- Module pur, sans API du jeu.
--   morceau : P + numéro du message + rang + nombre de morceaux (3 chiffres chacun) + texte
--   demande : R + numéro du message + rangs manquants (3 chiffres chacun)
local _, ns = ...

local Pieces = {}
Pieces.__index = Pieces
ns.Pieces = Pieces

local BODY = 240                        -- avec l'en-tête, reste sous les 255 octets du jeu
local MAX_PIECES, MAX_ID = 300, 999
local MAX_ASKED = 60                    -- rangs par demande
local WAIT, MAX_REQUESTS = 5, 3         -- attente d'un morceau, puis demandes avant d'abandonner
local KEEP = 120                        -- durée pendant laquelle un message envoyé peut être redemandé

-- env : now(), after(delay, callback), request(joueur, texte)
function Pieces.new(env)
  return setmetatable({
    env = env, sent = {}, incoming = {},
    nextId = env.now() % MAX_ID + 1, -- après un /reload, ne pas reprendre les mêmes numéros
    counts = { received = 0, disorder = 0, requested = 0, resent = 0, lost = 0 },
  }, Pieces)
end

---------------------------------------------------------------------------
-- Envoi
---------------------------------------------------------------------------
-- recipient : { target = joueur } ou { group = groupe, si tout le groupe reçoit le message }
function Pieces:split(text, recipient)
  local now, expired = self.env.now(), {}
  for id, message in pairs(self.sent) do
    if now - message.at > KEEP then expired[#expired + 1] = id end
  end
  for _, id in ipairs(expired) do self.sent[id] = nil end

  local id, count, pieces = self.nextId, math.max(1, math.ceil(#text / BODY)), {}
  self.nextId = id % MAX_ID + 1
  for index = 1, count do
    pieces[index] = ("P%03d%03d%03d"):format(id, index, count) .. text:sub((index - 1) * BODY + 1, index * BODY)
  end
  self.sent[id] = { at = now, pieces = pieces, target = recipient.target, group = recipient.group }
  return pieces
end

-- Morceaux à renvoyer pour une demande, ou nil si le texte n'est pas une demande.
-- isMember(groupe, joueur) : seuls les destinataires du message peuvent le redemander.
function Pieces:resend(sender, text, isMember)
  local id, ranks = text:match("^R(%d%d%d)([%d]+)$")
  if not id then return nil end
  local message, pieces = self.sent[tonumber(id)], {}
  if not message or self.env.now() - message.at > KEEP then return pieces end
  if message.target ~= sender and (message.target or not isMember(message.group, sender)) then return pieces end
  for rank in ranks:gmatch("%d%d%d") do pieces[#pieces + 1] = message.pieces[tonumber(rank)] end
  self.counts.resent = self.counts.resent + #pieces
  return pieces
end

---------------------------------------------------------------------------
-- Réception
---------------------------------------------------------------------------
local function missingRanks(message)
  local ranks = {}
  for index = 1, message.count do
    if not message.pieces[index] and #ranks < MAX_ASKED then ranks[#ranks + 1] = ("%03d"):format(index) end
  end
  return table.concat(ranks)
end

function Pieces:watch(key, message, sender, id)
  self.env.after(WAIT, function()
    if self.incoming[key] ~= message then return end -- complet, ou remplacé
    if self.env.now() - message.at >= WAIT then
      if message.requests == MAX_REQUESTS then
        self.incoming[key] = nil
        self.counts.lost = self.counts.lost + 1
        return
      end
      message.requests = message.requests + 1
      self.counts.requested = self.counts.requested + 1
      self.env.request(sender, "R" .. id .. missingRanks(message))
    end
    self:watch(key, message, sender, id)
  end)
end

-- Renvoie le texte entier quand il est complet, nil s'il manque des morceaux,
-- nil et "format" si ce n'est pas un morceau.
function Pieces:accept(sender, piece)
  local id, index, count, body = piece:match("^P(%d%d%d)(%d%d%d)(%d%d%d)(.*)$")
  index, count = tonumber(index), tonumber(count)
  if not id or index < 1 or index > count or count > MAX_PIECES then return nil, "format" end
  self.counts.received = self.counts.received + 1
  if count == 1 then return body end

  local key = sender .. ":" .. id
  local message = self.incoming[key]
  if not message or message.count ~= count then
    message = { count = count, pieces = {}, got = 0, highest = 0, requests = 0 }
    self.incoming[key] = message
    self:watch(key, message, sender, id)
  end
  message.at = self.env.now()
  if not message.pieces[index] then
    message.pieces[index], message.got = body, message.got + 1
    -- Un morceau redemandé arrive forcément après les autres : ce n'est pas du désordre.
    if index < message.highest and message.requests == 0 then self.counts.disorder = self.counts.disorder + 1 end
    message.highest = math.max(message.highest, index)
  end
  if message.got < count then return nil end
  self.incoming[key] = nil
  return table.concat(message.pieces)
end
