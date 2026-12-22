local newNetwork = require("network")

local GUILD, FRIENDS = 11, 22

describe("Synchro", function()
  local network

  local function setup(options)
    network = newNetwork(options or {})
    network.addGroup(GUILD, true)
    network.addGroup(FRIENDS)
  end
  before_each(function() setup() end)

  local function recipesOf(player, name)
    local profile = network.players[player].db.characters[name]
    return profile and profile.professions[171].recipes
  end

  it("échange les fiches de deux joueurs", function()
    network.addPlayer("Ana", { GUILD }, { 1 })
    network.addPlayer("Bo", { GUILD }, { 2 })
    network.connect("Ana", "Bo")
    network.run(120)
    assert.same({ 2 }, recipesOf("Ana", "Bo"))
    assert.same({ 1 }, recipesOf("Bo", "Ana"))
  end)

  it("reste silencieuse à la reconnexion quand rien n'a changé", function()
    network.addPlayer("Ana", { GUILD })
    network.addPlayer("Bo", { GUILD })
    network.connect("Ana", "Bo")
    network.run(120)
    network.disconnect("Ana")
    network.resetCounters()
    network.connect("Ana")
    network.run(600)
    assert.same({ HELLO = 1 }, network.sent)
    assert.equals(0, network.transfers)
  end)

  it("transmet la fiche d'un joueur absent", function()
    network.addPlayer("Ana", { GUILD }, { 1 })
    network.addPlayer("Bo", { GUILD })
    network.addPlayer("Cy", { GUILD })
    network.connect("Ana", "Bo")
    network.run(120)
    network.disconnect("Ana")
    network.connect("Cy")
    network.run(120)
    assert.same({ 1 }, recipesOf("Cy", "Ana"))
  end)

  it("annonce un vrai changement une seule fois à la guilde", function()
    for _, name in ipairs({ "Ana", "Bo", "Cy" }) do network.addPlayer(name, { GUILD }) end
    network.connect("Ana", "Bo", "Cy")
    network.run(300)
    network.resetCounters()
    network.learn(network.players.Ana, { 7, 8 })
    network.run(300)
    assert.same({ CHANGED = 1 }, network.sent)
    assert.same({ 7, 8 }, recipesOf("Cy", "Ana"))
  end)

  it("regroupe les changements : un envoi par minute au plus", function()
    network.addPlayer("Ana", { GUILD })
    network.addPlayer("Bo", { GUILD })
    network.connect("Ana", "Bo")
    network.run(300)
    network.resetCounters()
    for index = 1, 60 do
      network.learn(network.players.Ana, { 1000 + index })
      network.run(2)
    end
    network.run(120)
    assert.is_true(network.sent.CHANGED <= 4)
    assert.same({ 1060 }, recipesOf("Bo", "Ana"))
  end)

  it("passe par des chuchotements dans une communauté, sans déranger deux fois ceux qui n'ont pas l'addon", function()
    network.addPlayer("Ana", { FRIENDS }, { 1 })
    network.addPlayer("Bo", { FRIENDS }, { 2 })
    network.addPlayer("Sans", { FRIENDS })
    network.players.Sans.online = true
    function network.players.Sans.silent() end
    network.players.Sans.engine = { receive = function() end }
    network.connect("Bo")
    network.run(60)
    network.connect("Ana")
    network.run(120)
    assert.same({ 2 }, recipesOf("Ana", "Bo"))
    network.players.Ana.engine:syncAll()
    network.run(120)
    network.learn(network.players.Ana, { 5 })
    network.run(120)
    assert.same({ 5 }, recipesOf("Bo", "Ana"))
    local count = 0
    for _, entry in ipairs(network.log) do
      assert.is_true(entry.to ~= nil)
      if entry.from == "Ana" and entry.to == "Sans" then count = count + 1 end
    end
    assert.equals(1, count)
  end)

  it("ne fait pas sortir une fiche de son groupe", function()
    network.addPlayer("Ana", { GUILD }, { 1 })
    network.addPlayer("Pont", { GUILD, FRIENDS }, { 2 })
    network.addPlayer("Cy", { FRIENDS }, { 3 })
    network.connect("Ana", "Pont", "Cy")
    network.run(300)
    assert.same({ 1 }, recipesOf("Pont", "Ana"))
    assert.same({ 3 }, recipesOf("Pont", "Cy"))
    assert.is_nil(recipesOf("Cy", "Ana"))
    assert.is_nil(recipesOf("Ana", "Cy"))
    assert.same({}, network.leaks)
  end)

  it("n'envoie rien à une communauté décochée", function()
    network.addPlayer("Ana", { FRIENDS })
    network.addPlayer("Bo", { FRIENDS })
    network.ns.Store.setShared(network.players.Ana.db, FRIENDS, false, network.now)
    network.connect("Ana", "Bo")
    network.run(300)
    for _, entry in ipairs(network.log) do assert.equals("Bo", entry.from) end
    assert.is_nil(recipesOf("Bo", "Ana"))
  end)

  it("ignore un joueur qui n'est pas dans le groupe", function()
    network.addPlayer("Ana", { GUILD })
    network.addPlayer("Intrus", { FRIENDS })
    network.connect("Ana")
    network.run(60)
    network.resetCounters()
    local message = network.ns.Protocol.build("INDEX", GUILD, { index = { character = {} } })
    assert.equals("sender", network.players.Ana.engine:receive(message, "Intrus"))
    message.group = 99
    assert.equals("group", network.players.Ana.engine:receive(message, "Intrus"))
    network.run(60)
    assert.same({}, network.sent)
  end)

  it("ne remet pas en circulation la fiche d'un joueur parti de la guilde", function()
    network.addPlayer("Ana", { GUILD })
    network.addPlayer("Bo", { GUILD })
    network.addPlayer("Cy", { GUILD })
    network.connect("Ana", "Bo")
    network.run(120)
    network.disconnect("Ana")
    network.groups[GUILD].members.Ana = nil
    network.connect("Cy")
    network.run(120)
    assert.is_nil(recipesOf("Cy", "Ana"))
    assert.same({}, network.leaks)
  end)

  it("n'envoie rien pendant un combat, puis reprend", function()
    network.addPlayer("Ana", { GUILD }, { 1 })
    network.addPlayer("Bo", { GUILD })
    network.connect("Bo")
    network.run(60)
    network.resetCounters()
    network.players.Ana.combat = true
    network.connect("Ana")
    network.run(200)
    for _, entry in ipairs(network.log) do assert.not_equals("Ana", entry.from) end
    network.players.Ana.combat = false
    network.run(120)
    assert.same({ 1 }, recipesOf("Bo", "Ana"))
  end)

  it("informe tous les joueurs connectés d'une fiche apportée par un arrivant", function()
    for _, name in ipairs({ "Absent", "Ana", "Bo", "Cy", "Dan", "Eve" }) do network.addPlayer(name, { GUILD }) end
    network.connect("Bo", "Cy", "Dan", "Eve")
    network.run(300)
    network.disconnect("Bo", "Cy", "Dan", "Eve")
    network.connect("Absent", "Ana")
    network.run(120)
    network.disconnect("Absent", "Ana")
    network.connect("Bo", "Cy", "Dan", "Eve")
    network.run(120)
    network.connect("Ana")
    network.run(300)
    assert.is_true((network.agreed(GUILD)))
  end)

  it("rattrape tout le monde quand les joueurs connectés ne sont pas d'accord entre eux", function()
    for _, name in ipairs({ "Ana", "Bo", "Cy", "Dan" }) do network.addPlayer(name, { GUILD }) end
    network.loss = 1 -- leurs premiers messages se perdent
    network.connect("Bo", "Cy", "Dan")
    network.run(300)
    network.loss = 0
    network.connect("Ana")
    network.run(600)
    assert.is_true((network.agreed(GUILD)))
  end)

  it("recommence quand le partenaire se déconnecte pendant l'échange", function()
    network.addPlayer("Ana", { GUILD })
    network.addPlayer("Bo", { GUILD }, { 2 })
    network.addPlayer("Cy", { GUILD })
    network.connect("Bo", "Cy")
    network.run(200)
    network.disconnect("Cy")
    network.connect("Ana")
    repeat network.run(0.1) until network.sent.INDEX and network.players.Ana.engine.states[GUILD].exchange
    network.disconnect("Bo")
    network.connect("Cy")
    network.run(400)
    assert.same({ 2 }, recipesOf("Ana", "Bo"))
  end)

  it("termine l'échange même si les fiches arrivent avant l'annonce de leur nombre", function()
    network.addPlayer("Ana", { GUILD })
    network.addPlayer("Bo", { GUILD }, { 2 })
    network.connect("Bo")
    network.run(60)
    network.connect("Ana")
    local engine = network.players.Ana.engine
    local receive, held = engine.receive, nil
    function engine:receive(message, sender)
      if message.type == "WANT" and not held then
        held = message
        return
      end
      receive(self, message, sender)
      if message.type == "DATA" and held then receive(self, held, sender) end
    end
    network.run(60)
    assert.is_true(held ~= nil)
    assert.same({ 2 }, recipesOf("Ana", "Bo"))
    assert.is_nil(engine.states[GUILD].exchange)
  end)

  it("prévient toute la guilde même si le partenaire a déjà tout reçu par la communauté", function()
    for seed = 1, 30 do
      setup({ seed = seed * 7919 })
      network.addPlayer("Ana", { GUILD, FRIENDS })
      network.addPlayer("Bo", { GUILD, FRIENDS })
      network.addPlayer("Cy", { GUILD })
      network.addPlayer("Dan", { GUILD })
      network.connect("Bo", "Cy", "Dan")
      network.run(300)
      network.connect("Ana")
      network.run(600)
      assert.is_true((network.agreed(GUILD)))
    end
  end)

  it("sait quand la dernière synchro a eu lieu", function()
    network.addPlayer("Ana", { GUILD })
    network.addPlayer("Bo", { GUILD })
    network.connect("Ana")
    network.run(60)
    assert.is_nil(network.players.Ana.db.lastSync)
    network.connect("Bo")
    network.run(120)
    assert.is_true(network.players.Ana.db.lastSync ~= nil)
    assert.is_true(network.players.Bo.db.lastSync ~= nil)
  end)
end)
