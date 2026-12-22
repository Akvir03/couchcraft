local newNetwork = require("network")

local GUILD, FRIENDS = 11, 22

-- Vie d'une guilde et d'une communauté : connexions décalées, métiers appris, messages perdus.
local function simulate(count, loss, seed)
  local network = newNetwork({ loss = loss, seed = seed })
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
  network.resetCounters()
  for _, name in ipairs(names) do network.disconnect(name) end
  for _, name in ipairs(names) do
    network.connect(name)
    network.run(network.random(1, 30))
  end
  network.run(900)
  assert.equals(0, network.transfers)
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
    end
  end
end)
