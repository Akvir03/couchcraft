local newNetwork = require("network")

local GUILD, FRIENDS = 11, 22

-- Une action au hasard sur les commandes : passer, demander à tous, prendre, avancer, envoyer.
-- Peu de commandes et beaucoup d'actions : les joueurs doivent se gêner.
local function playOrders(network, player, names)
  local Orders, db, now, random = network.ns.Orders, player.db, math.floor(network.now), network.random
  local ids = {}
  for id in pairs(db.orders) do ids[#ids + 1] = id end
  table.sort(ids)
  local id, choice = ids[random(math.max(1, #ids - 3), math.max(1, #ids))], random(1, 12)
  if choice <= 2 or not id then
    local to = choice == 1 and names[random(1, #names)] or nil
    Orders.place(db, { from = player.name, to = to, recipeID = 13510, quantity = 1, matsBy = "client" }, now, random)
  elseif choice <= 6 then
    Orders.claim(db, id, player.name, now)
  elseif choice <= 9 then
    Orders.noteParcel(db, id, "sent", player.name, { [501] = random(1, 9) }, now)
  else
    local actions = Orders.actions(db.orders[id], Orders.role(db, db.orders[id]))
    if #actions > 0 then Orders.setStatus(db, id, actions[random(1, #actions)], now) end
  end
  for orderId, order in pairs(db.orders) do
    for _, entry in ipairs(order.log) do
      if entry.who == player.name then network.written[orderId .. " " .. network.ns.OrderLog.describe({ entry })] = orderId end
    end
  end
  player.engine:checkMine()
end

-- Vrai si chaque membre des groupes d'une commande en connaît la même version.
local function sameOrders(network)
  for _, group in pairs(network.groups) do
    local known = {}
    for name in pairs(group.members) do
      for id, entry in pairs(network.players[name].engine.env.kinds.order2.entries(group.id)) do
        known[id] = known[id] or entry.signature
      end
    end
    for name in pairs(group.members) do
      local entries = network.players[name].engine.env.kinds.order2.entries(group.id)
      for id, signature in pairs(known) do
        if not entries[id] or entries[id].signature ~= signature then return false, name .. " / " .. id end
      end
    end
  end
  -- Rien de ce qu'un joueur a noté n'est perdu.
  for line, id in pairs(network.written) do
    for _, player in pairs(network.players) do
      local order = player.db.orders[id]
      if order then
        local lines = "|" .. network.ns.OrderLog.describe(order.log) .. "|"
        if not lines:find("|" .. line:sub(#id + 2) .. "|", 1, true) then return false, player.name .. " / " .. line end
      end
    end
  end
  return true
end

-- Vie d'une guilde et d'une communauté : connexions décalées, métiers appris, messages perdus.
local function simulate(count, loss, seed, withOrders)
  local network = newNetwork({ loss = loss, seed = seed })
  network.written = {}
  network.addGroup(GUILD, true)
  network.addGroup(FRIENDS)
  local names = {}
  for index = 1, count do
    local name = ("Joueur %02d"):format(index)
    names[index] = name
    -- Un tiers seulement en guilde, un tiers dans les deux, un tiers en communauté seulement
    local groups = index % 3 == 1 and { GUILD } or index % 3 == 2 and { GUILD, FRIENDS } or { FRIENDS }
    network.addPlayer(name, count == 2 and { GUILD, FRIENDS } or groups)
  end

  for _ = 1, count * 6 do
    local player = network.players[names[network.random(1, count)]]
    if not player.online then
      network.connect(player.name)
    elseif network.random(1, 3) == 1 then
      network.disconnect(player.name)
    elseif withOrders and network.random(1, 6) > 1 then
      for _, name in ipairs(names) do -- tous ceux qui sont connectés jouent en même temps
        if network.players[name].online then playOrders(network, network.players[name], names) end
      end
    else
      network.learn(player, { network.random(1, 9999), network.random(10000, 19999) })
    end
    network.run(network.random(5, 200))
  end

  -- Fin de soirée : tout le monde se retrouve, sans perte.
  network.loss = 0
  for _, name in ipairs(names) do
    if network.players[name].online then network.disconnect(name) end
  end
  for _, name in ipairs(names) do
    network.connect(name)
    network.run(network.random(1, 60))
  end
  network.run(1800)
  return network, names
end

local function checkEnd(network, names)
  assert.same({}, network.leaks)
  for _, group in ipairs({ GUILD, FRIENDS }) do
    local agreed, missing = network.agreed(group)
    if not agreed then error("pas d'accord : " .. missing) end
  end
  -- Tout le monde se reconnecte sans rien de nouveau : aucune fiche ne circule.
  local agreed, missing = sameOrders(network)
  if not agreed then error("pas d'accord : " .. missing) end
  network.resetCounters()
  for _, name in ipairs(names) do network.disconnect(name) end
  for _, name in ipairs(names) do
    network.connect(name)
    network.run(network.random(1, 30))
  end
  network.run(900)
  assert.equals(0, network.transfers)
  assert.equals(0, network.orderTransfers)
  assert.is_nil(network.sent.OFFER)
  assert.is_nil(network.sent.INDEX)
end

describe("Simulation", function()
  for _, count in ipairs({ 2, 5, 12, 30 }) do
    for _, loss in ipairs({ 0, 0.2 }) do
      it(("%d joueurs, %d %% de messages perdus"):format(count, loss * 100), function()
        for seed = 1, count == 30 and 2 or 5 do
          checkEnd(simulate(count, loss, seed * 7919))
        end
      end)
      if count < 30 then
        it(("%d joueurs et leurs commandes, %d %% de messages perdus"):format(count, loss * 100), function()
          for seed = 1, 8 do
            local network, names = simulate(count, loss, seed * 7919, true)
            local orders = 0
            for _ in pairs(network.players[names[1]].db.orders) do orders = orders + 1 end
            assert.is_true(orders > 0)
            checkEnd(network, names)
          end
        end)
      end
    end
  end
end)
