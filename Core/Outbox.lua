-- File d'envoi : un message à la fois, rien pendant un combat, reprise ensuite.
-- Module pur, sans API du jeu : tout passe par env.
--   env.canSend()                        faux pendant un combat ou une restriction du jeu
--   env.after(delay, callback)
--   env.transmit(message, target, done)  done("sent" | "blocked" | "offline" | "error")
local _, ns = ...

local Outbox = {}
Outbox.__index = Outbox
ns.Outbox = Outbox

local RETRY_DELAY, MAX_ERRORS = 5, 3

function Outbox.new(env)
  return setmetatable({ env = env, entries = {} }, Outbox)
end

-- entry : target (nil pour toute la guilde), key (facultatif), build() qui renvoie le message.
-- Le message est construit au moment de l'envoi, avec les données du moment.
function Outbox:add(entry)
  if entry.key then
    for index, waiting in ipairs(self.entries) do
      if waiting ~= self.current and waiting.key == entry.key and waiting.target == entry.target then
        self.entries[index] = entry
        return
      end
    end
  end
  self.entries[#self.entries + 1] = entry
  self:pump()
end

function Outbox:size()
  return #self.entries
end

function Outbox:removeTarget(target)
  for index = #self.entries, 1, -1 do
    if self.entries[index].target == target then table.remove(self.entries, index) end
  end
end

function Outbox:retryLater()
  if self.waiting then return end
  self.waiting = true
  self.env.after(RETRY_DELAY, function()
    self.waiting = false
    self:pump()
  end)
end

function Outbox:finish(entry, result)
  self.current = nil
  if result == "blocked" then
    self:retryLater()
    return
  end
  if result == "error" then
    entry.errors = (entry.errors or 0) + 1
    if entry.errors < MAX_ERRORS then
      self:retryLater()
      return
    end
  end
  if result == "offline" and entry.target then
    self:removeTarget(entry.target)
  else
    table.remove(self.entries, 1) -- l'entrée en cours est toujours la première
  end
  self:pump()
end

function Outbox:pump()
  while not self.current and not self.waiting and self.entries[1] do
    if not self.env.canSend() then
      self:retryLater()
      return
    end
    local entry = self.entries[1]
    local message = entry.build()
    if message then
      self.current = entry
      self.env.transmit(message, entry.target, function(result) self:finish(entry, result) end)
      return
    end
    table.remove(self.entries, 1)
  end
end
