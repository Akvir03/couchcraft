-- Joueurs virtuels reliés par un réseau : chacun a ses données, son moteur et sa file d'envoi.
local loadAddon = require("addon")

local FILES = {
  "Core/Signature.lua", "Core/Profile.lua", "Core/Merge.lua", "Core/Digest.lua", "Core/Store.lua",
  "Core/Protocol.lua", "Core/Outbox.lua", "Core/CharacterKind.lua", "Core/Links.lua", "Core/OrderLog.lua", "Core/Orders.lua",
  "Core/SyncEngine.lua",
}

local function copy(value)
  if type(value) ~= "table" then return value end
  local result = {}
  for key, item in pairs(value) do result[key] = copy(item) end
  return result
end

-- options : loss (part de messages perdus), seed
return function(options)
  local ns = loadAddon(unpack(FILES))
  local network = {
    ns = ns, now = 1795213500, loss = options.loss or 0, players = {}, groups = {},
    sent = {},       -- [type] = nombre de messages envoyés
    transfers = 0,   -- fiches reçues, tous joueurs confondus
    orderTransfers = 0, -- commandes reçues, tous joueurs confondus
    leaks = {},      -- fiches ou messages arrivés là où ils ne devraient pas
    log = {},
  }
  local timers, order = {}, 0
  local seed = options.seed or 1

  -- Hasard reproductible
  function network.random(low, high)
    seed = (seed * 16807) % 2147483647
    return low + seed % (high - low + 1)
  end

  -- Le compteur garde l'ordre des minuteries prévues au même instant.
  local function after(delay, callback)
    order = order + 1
    timers[#timers + 1] = { at = network.now + delay, order = order, callback = callback }
  end

  function network.run(seconds)
    local target = network.now + seconds
    while true do
      local best
      for index, timer in ipairs(timers) do
        local current = timers[best]
        if timer.at <= target and (not best or timer.at < current.at
          or (timer.at == current.at and timer.order < current.order)) then best = index end
      end
      if not best then break end
      local timer = table.remove(timers, best)
      network.now = math.max(network.now, timer.at)
      timer.callback()
    end
    network.now = target
  end

  function network.addGroup(id, isGuild)
    network.groups[id] = { id = id, isGuild = isGuild or false, members = {} }
  end

  local function belongs(profile, group) return profile.guild == group or profile.communities[group] == true end

  local function check(message, receiver)
    if not network.groups[message.group].members[receiver.name] then
      network.leaks[#network.leaks + 1] = receiver.name .. " hors du groupe"
    end
    for id, item in pairs(message.items and message.items.character or {}) do
      network.transfers = network.transfers + 1
      if not belongs(item, message.group) then network.leaks[#network.leaks + 1] = id .. " hors du groupe" end
    end
    for id, order in pairs(message.items and message.items.order2 or {}) do
      network.orderTransfers = network.orderTransfers + 1
      local members = network.groups[message.group].members
      if not members[order.from] or not (order.open or members[order.to]) then network.leaks[#network.leaks + 1] = id .. " hors du groupe" end
    end
    for id in pairs(message.index and message.index.character or {}) do
      if not network.groups[message.group].members[id] then network.leaks[#network.leaks + 1] = id .. " listé" end
    end
  end

  local function deliver(sender, receiver, message)
    if not receiver or not receiver.online or receiver == sender then return end
    if network.random(1, 1000) <= network.loss * 1000 then return end
    local engine, text = receiver.engine, copy(message)
    after(0.2 + network.random(0, 5) / 10, function()
      if not receiver.online or receiver.engine ~= engine then return end
      check(text, receiver)
      if ns.Protocol.check(text) then engine:receive(text, sender.name) end
    end)
  end

  -- shared : { [groupe] = true } ; la guilde est cochée par défaut
  function network.addPlayer(name, groups, recipes)
    local player = { name = name, online = false, db = ns.Store.prepare(nil, network.now) }
    network.players[name] = player
    local facts = { communities = {} }
    for _, id in ipairs(groups) do
      local group = network.groups[id]
      group.members[name] = true
      if group.isGuild then
        facts.guild = id
      else
        facts.communities[id] = true
        player.db.options.shareCommunities[id] = true
      end
    end
    player.db.mine[name] = { scans = {} }
    player.facts = facts
    network.learn(player, recipes or { network.random(1, 9999) })
    return player
  end

  function network.learn(player, recipes)
    local profile = ns.Store.copyCharacter(player.db, player.name) or ns.Profile.new("MAGE")
    ns.Profile.setLevels(profile, { { skillLine = 171, name = "Alchimie", level = 1, maxLevel = 75 } }, {}, network.now)
    ns.Profile.setRecipes(profile, 171, recipes)
    ns.Store.saveCharacter(player.db, player.name, profile, network.now)
    if player.engine then player.engine:checkMine() end
  end

  local function createEngine(player)
    local session = {}
    player.session = session
    local env = {
      me = player.name, random = network.random,
      now = function() return math.floor(network.now) end,
      after = function(delay, callback)
        after(delay, function() if player.session == session then callback() end end)
      end,
      groups = function()
        local active = {}
        for _, group in pairs(network.groups) do
          local shared = group.isGuild and player.db.options.shareGuild
            or player.db.options.shareCommunities[group.id]
          if group.members[player.name] and shared then active[#active + 1] = { id = group.id, isGuild = group.isGuild } end
        end
        table.sort(active, function(a, b) return a.id < b.id end)
        return active
      end,
      isMember = function(group, name) return network.groups[group].members[name] == true end,
      online = function(group)
        local names = {}
        for name in pairs(network.groups[group].members) do
          if network.players[name].online and name ~= player.name then names[#names + 1] = name end
        end
        table.sort(names)
        return names
      end,
      onChange = function() end,
      onSynced = function() player.db.lastSync = math.floor(network.now) end,
    }
    player.outbox = ns.Outbox.new({
      after = env.after,
      canSend = function() return not player.combat end,
      transmit = function(message, target, done)
        network.sent[message.type] = (network.sent[message.type] or 0) + 1
        network.log[#network.log + 1] = { from = player.name, to = target, type = message.type }
        if target then
          deliver(player, network.players[target], message)
        else
          local names = {}
          for name in pairs(network.groups[message.group].members) do names[#names + 1] = name end
          table.sort(names)
          for _, name in ipairs(names) do deliver(player, network.players[name], message) end
        end
        env.after(0.5, function() done("sent") end)
      end,
    })
    env.post = function(target, key, build) player.outbox:add({ target = target, key = key, build = build }) end
    env.kinds = { character = ns.CharacterKind.new(player.db, env) }
    env.kinds.link = ns.Links.newKind(player.db, env, env.kinds.character)
    env.kinds.order2 = ns.Orders.newKind(player.db, env, env.kinds.character)
    return ns.SyncEngine.new(env)
  end

  function network.connect(...)
    for _, name in ipairs({ ... }) do
      local player = network.players[name]
      player.online = true
      player.engine = createEngine(player)
      ns.Store.setGroups(player.db, name, player.facts, math.floor(network.now))
      player.engine:start()
    end
  end

  function network.disconnect(...)
    for _, name in ipairs({ ... }) do
      local player = network.players[name]
      player.online, player.session, player.engine = false, nil, nil
    end
  end

  function network.resetCounters()
    network.sent, network.transfers, network.orderTransfers, network.log = {}, 0, 0, {}
  end

  -- Vrai si tous les joueurs connectés du groupe connaissent la dernière fiche de chacun de ses membres.
  function network.agreed(group)
    for name in pairs(network.groups[group].members) do
      local own = network.players[name].db.characters[name]
      for other in pairs(network.groups[group].members) do
        local known = network.players[other].db.characters[name]
        if network.players[other].online and (not known or known.signature ~= own.signature) then
          return false, other .. " / " .. name
        end
      end
    end
    return true
  end
  return network
end
