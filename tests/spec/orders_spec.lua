local load = require("addon")
local newNetwork = require("network")

local NOW, DAY = 1795213500, 86400
local GUILD, FRIENDS = 11, 22
local ME, ALT, ANA, BO = "Moi Un", "Moi Deux", "Ana Un", "Bo Deux"
local TITANS = 13510

local function always(value) return function() return value end end

local function copy(value)
  if type(value) ~= "table" then return value end
  local result = {}
  for key, item in pairs(value) do result[key] = copy(item) end
  return result
end

describe("Commande", function()
  local ns, db

  local function addCharacter(name, guild, communities)
    local profile = ns.Profile.new("MAGE")
    profile.guild, profile.communities = guild, communities or {}
    profile.signature, profile.updatedAt = ns.Signature.compute(profile), NOW
    db.characters[name] = profile
  end

  local function place(changes, now)
    local fields = { from = ME, to = ANA, recipeID = TITANS, quantity = 5, matsBy = "client" }
    for key, value in pairs(changes or {}) do fields[key] = value end
    return ns.Orders.place(db, fields, now or NOW, always(4821))
  end

  -- Commande passée par quelqu'un d'autre, telle qu'elle arrive par la synchro
  local function arrive(from, to, status)
    local id, order = ns.Orders.new({ from = from, to = to, recipeID = TITANS, quantity = 1, matsBy = "discuss" },
      NOW, always(1000))
    if status then ns.Orders.change(order, status, NOW + 1) end
    db.orders[id] = order
    return id, order
  end

  before_each(function()
    ns = load("Core/Signature.lua", "Core/Profile.lua", "Core/Merge.lua", "Core/Store.lua", "Core/Links.lua",
      "Core/OrderLog.lua", "Core/Orders.lua")
    db = ns.Store.prepare(nil, NOW)
    db.mine[ME], db.mine[ALT] = { scans = {} }, { scans = {} }
    addCharacter(ME, GUILD)
    addCharacter(ALT, GUILD)
    addCharacter(ANA, GUILD, { [FRIENDS] = true })
    addCharacter(BO, nil, { [FRIENDS] = true })
  end)

  describe("passée", function()
    it("est enregistrée avec le client, le crafteur et la date", function()
      local id = place({ note = "Pour vendredi" })
      assert.equals("Moi Un:1795213500:4821", id)
      local order = db.orders[id]
      assert.is_true(ns.Orders.check(id, order, NOW))
      order.signature = nil
      assert.same({
        from = ME, to = ANA, recipeID = TITANS, quantity = 5, note = "Pour vendredi", matsBy = "client",
        status = "new", createdAt = NOW, updatedAt = NOW,
        log = { { t = NOW, who = ME, kind = "status", status = "new" } },
      }, order)
    end)

    it("est refusée avec une quantité impossible", function()
      for _, quantity in ipairs({ 0, -1, 1.5, 1000, "5", 0 / 0 }) do
        local id, reason = place({ quantity = quantity })
        assert.is_nil(id)
        assert.equals("invalid", reason)
      end
      assert.same({}, db.orders)
    end)

    it("est refusée si le crafteur est le client", function()
      assert.is_nil((place({ to = ME })))
    end)

    it("est refusée si le client n'est pas un de mes personnages", function()
      assert.is_nil((place({ from = BO })))
    end)

    it("est refusée sans groupe en commun avec le crafteur : elle ne partirait jamais", function()
      local id, reason = place({ to = BO })
      assert.is_nil(id)
      assert.equals("notShared", reason)
      assert.same({}, db.orders)
    end)
  end)

  describe("note", function()
    it("perd les codes de mise en forme du jeu, pas le texte", function()
      assert.equals("Vite [Épée] merci",
        ns.Orders.cleanNote("  |cffff0000Vite|r |Hitem:12:3|h[Épée]|h\nmerci |TInterface\\Icons\\X:16|t|Aatlas:1:1|a "))
      assert.equals("a b", ns.Orders.cleanNote("a | b"))
    end)

    it("est absente quand il ne reste rien", function()
      assert.is_nil(ns.Orders.cleanNote("  "))
      assert.is_nil(ns.Orders.cleanNote("|cffff0000|r"))
      assert.is_nil(ns.Orders.cleanNote(nil))
    end)

    it("est coupée à 100 caractères sans abîmer un accent", function()
      assert.equals(("é"):rep(100), ns.Orders.cleanNote(("é"):rep(130)))
    end)

    it("ne change plus une fois nettoyée", function()
      for _, text in ipairs({ ("a"):rep(99) .. " bc", "||cffff0000x", "|c|cffff0000ff0000x", "a  b" }) do
        local once = ns.Orders.cleanNote(text)
        assert.equals(once, ns.Orders.cleanNote(once))
        assert.is_nil(once:find("|", 1, true))
      end
    end)
  end)

  describe("statut", function()
    local function allowed(from, to)
      local result = {}
      for _, status in ipairs({ "new", "accepted", "crafted", "delivered", "declined", "cancelled" }) do
        local id = arrive(from, to, status)
        result[status] = {}
        for _, wanted in ipairs({ "new", "accepted", "crafted", "delivered", "declined", "cancelled" }) do
          arrive(from, to, status)
          if ns.Orders.setStatus(db, id, wanted, NOW + 60) then table.insert(result[status], wanted) end
        end
      end
      return result
    end

    it("change selon le rôle du crafteur", function()
      assert.same({ new = { "accepted", "declined" }, accepted = { "crafted", "declined" }, crafted = { "delivered" },
        delivered = {}, declined = {}, cancelled = {} }, allowed(ANA, ME))
    end)

    it("change selon le rôle du client", function()
      assert.same({ new = { "cancelled" }, accepted = { "cancelled" }, crafted = { "delivered" },
        delivered = {}, declined = {}, cancelled = {} }, allowed(ME, ANA))
    end)

    it("ne change pas sur la commande de deux autres joueurs", function()
      assert.same({ new = {}, accepted = {}, crafted = {}, delivered = {}, declined = {}, cancelled = {} },
        allowed(ANA, BO))
      assert.is_false(ns.Orders.setStatus(db, "inconnue", "accepted", NOW))
    end)

    it("donne une nouvelle signature et une date qui avance toujours", function()
      local id = place()
      local before = db.orders[id].signature
      assert.is_true(ns.Orders.setStatus(db, id, "cancelled", NOW - 5))
      assert.equals(NOW + 1, db.orders[id].updatedAt)
      assert.not_equals(before, db.orders[id].signature)
      assert.is_true(ns.Orders.check(id, db.orders[id], NOW))
    end)
  end)

  describe("contrôle", function()
    local id, order
    before_each(function()
      id = place({ note = "Merci" })
      order = db.orders[id]
    end)

    it("refuse un format incorrect", function()
      assert.is_true(ns.Orders.check(id, order, NOW))
      for key, value in pairs({
        from = "A|cff", to = 5, recipeID = "13510", quantity = 0, note = "|cffff0000Merci|r", matsBy = "autre",
        status = "perdue", createdAt = "hier", updatedAt = NOW - 1, signature = "00000000",
      }) do
        local kept = order[key]
        order[key] = value
        if key ~= "signature" then order.signature = ns.Orders.sign(order) end
        if ns.Orders.check(id, order, NOW) then error("accepté : " .. key) end
        order[key], order.signature = kept, nil
        order.signature = ns.Orders.sign(order)
      end
      assert.is_false(ns.Orders.check(id, "texte", NOW))
    end)

    it("refuse un identifiant qui ne correspond pas à la commande", function()
      for _, wrong in ipairs({ "Bo Deux:1795213500:4821", "Moi Un:1795213501:4821", "Moi Un:1795213500:x", 5 }) do
        assert.is_false(ns.Orders.check(wrong, order, NOW))
      end
    end)

    it("refuse une date dans le futur", function()
      assert.is_true(ns.Orders.check(id, order, NOW - 300))
      assert.is_false(ns.Orders.check(id, order, NOW - 301))
    end)

    it("oublie une commande terminée après 14 jours, une autre après 60", function()
      assert.is_true(ns.Orders.check(id, order, NOW + 60 * DAY))
      assert.is_false(ns.Orders.check(id, order, NOW + 60 * DAY + 1))
      ns.Orders.setStatus(db, id, "cancelled", NOW)
      local finishedAt = order.updatedAt
      assert.is_true(ns.Orders.check(id, order, finishedAt + 14 * DAY))
      assert.is_false(ns.Orders.check(id, order, finishedAt + 14 * DAY + 1))
    end)
  end)

  it("vieille ou abîmée, elle disparaît au chargement avec ce que ce PC en savait", function()
    local id = place()
    db.orders["abîmée"] = { from = 5 }
    db.orderStates["abîmée"] = {}
    ns.Store.prepare(db, NOW + DAY)
    assert.is_true(db.orders[id] ~= nil and db.orderStates[id] ~= nil)
    assert.is_nil(db.orders["abîmée"])
    assert.is_nil(db.orderStates["abîmée"])
    ns.Store.prepare(db, NOW + 61 * DAY)
    assert.same({}, db.orders)
    assert.same({}, db.orderStates)
  end)

  describe("à annoncer", function()
    local function news()
      local list = {}
      for _, entry in ipairs(ns.Orders.news(db, NOW + 60)) do list[#list + 1] = entry.role .. " " .. entry.status end
      table.sort(list)
      return list
    end

    it("au crafteur : seulement une nouvelle commande", function()
      for status, expected in pairs({ new = { "crafter new" }, cancelled = {}, delivered = {} }) do
        db.orders = {}
        arrive(ANA, ME, status ~= "new" and status or nil)
        assert.same(expected, news())
      end
    end)

    it("au client : acceptée, refusée, fabriquée ou livrée", function()
      for status, isTold in pairs({ accepted = true, declined = true, crafted = true, delivered = true, cancelled = false }) do
        db.orders = {}
        arrive(ME, ANA, status)
        assert.same(isTold and { "client " .. status } or {}, news())
      end
    end)

    it("rien pour la commande de deux autres joueurs, ni pour ce que j'ai fait moi-même", function()
      arrive(ANA, BO)
      local id = place()
      assert.same({}, news())
      ns.Orders.change(db.orders[id], "crafted", NOW + 5)
      assert.same({ "client crafted" }, news())
      ns.Orders.setStatus(db, id, "delivered", NOW + 6)
      assert.same({}, news())
    end)

    it("une seule fois, puis de nouveau au changement suivant", function()
      local id, order = arrive(ME, ANA, "accepted")
      ns.Orders.markTold(db, id, NOW)
      assert.same({}, news())
      ns.Orders.change(order, "crafted", NOW + 9)
      assert.same({ "client crafted" }, news())
    end)
  end)

  describe("demande ouverte", function()
    local CID = "Cid Trois"

    local function learn(name, recipeID)
      local profile = db.characters[name]
      ns.Profile.setLevels(profile, { { skillLine = 171, name = "Alchimie", level = 300, maxLevel = 300 } }, {}, NOW)
      ns.Profile.setRecipes(profile, 171, { recipeID })
    end
    local function request(from)
      local id, order = ns.Orders.new({ from = from, recipeID = TITANS, quantity = 1, matsBy = "client" }, NOW, always(1000))
      db.orders[id] = order
      return id, order
    end
    -- La prise d'un autre crafteur, qui arrive par la synchro
    local function takenBy(name, id, at)
      local copyOfOrder = ns.Orders.copy(db.orders[id])
      copyOfOrder.log = { copyOfOrder.log[1] }
      ns.Orders.change(copyOfOrder, "accepted", at, name)
      ns.Orders.absorb(db, id, copyOfOrder, NOW + 60)
    end
    local function news(now)
      local list = {}
      for _, entry in ipairs(ns.Orders.news(db, now or NOW + 60)) do list[#list + 1] = entry.role .. " " .. entry.status end
      return list
    end

    before_each(function() addCharacter(CID, GUILD) end)

    it("est refusée sans aucun groupe coché, avec une raison à elle", function()
      addCharacter(ME, nil)
      local id, reason = ns.Orders.place(db, { from = ME, recipeID = TITANS, quantity = 1, matsBy = "client" }, NOW, always(1))
      assert.is_nil(id)
      assert.equals("noGroup", reason)
    end)

    it("se propose à mon personnage qui connaît la recette, le connecté d'abord", function()
      local id, order = request(ANA)
      assert.is_nil(ns.Orders.findCandidate(db, order, ME))
      assert.is_nil(ns.Orders.relation(db, order, NOW))
      learn(ALT, TITANS)
      assert.equals(ALT, ns.Orders.findCandidate(db, order, ME))
      assert.equals("candidate", ns.Orders.relation(db, order, NOW))
      learn(ME, TITANS)
      assert.equals(ME, ns.Orders.findCandidate(db, order, ME))
      assert.equals(ALT, ns.Orders.findCandidate(db, order, ALT))
      learn(ME, 999)
      learn(ALT, 999)
      assert.is_nil(ns.Orders.findCandidate(db, order, ME))
      assert.is_true(id ~= nil)
    end)

    it("ne se propose pas à un personnage sans groupe en commun avec le client", function()
      learn(ME, TITANS)
      local _, order = request(BO) -- Bo n'est que dans la communauté
      assert.is_nil(ns.Orders.relation(db, order, NOW))
    end)

    it("ne se propose pas à celui qui l'a faite, ni une fois expirée ou prise par un autre", function()
      learn(ME, TITANS)
      learn(ALT, TITANS)
      local _, mine = request(ME)
      assert.equals("client", ns.Orders.relation(db, mine, NOW))
      local id, order = request(ANA)
      assert.is_nil(ns.Orders.relation(db, order, NOW + 7 * DAY))
      takenBy(CID, id, NOW + 10)
      assert.is_nil(ns.Orders.relation(db, db.orders[id], NOW + 60))
    end)

    it("s'annonce une seule fois à qui peut la prendre", function()
      learn(ALT, TITANS)
      local id = request(ANA)
      assert.same({ "candidate open" }, news())
      ns.Orders.markTold(db, id, NOW + 60)
      assert.same({}, news())
    end)

    it("prise juste avant par un autre, elle me le dit une seule fois, quoi qu'il en fasse ensuite", function()
      learn(ME, TITANS)
      local id = request(ANA)
      assert.is_true(ns.Orders.claim(db, id, ME, NOW + 20))
      assert.same({}, news())
      takenBy(CID, id, NOW + 19)
      assert.equals(CID, db.orders[id].to)
      assert.equals("late", ns.Orders.relation(db, db.orders[id], NOW + 60))
      assert.same({ "late accepted" }, news())
      ns.Orders.markTold(db, id, NOW + 60)
      ns.Orders.change(db.orders[id], "crafted", NOW + 70)
      assert.same({}, news(NOW + 80))
    end)

    it("prévient le client quand elle expire, une seule fois", function()
      local id = ns.Orders.place(db, { from = ME, recipeID = TITANS, quantity = 1, matsBy = "client" }, NOW, always(1))
      assert.same({}, news(NOW + 7 * DAY - 1))
      assert.same({ "client expired" }, news(NOW + 7 * DAY))
      ns.Orders.markTold(db, id, NOW + 7 * DAY)
      assert.same({}, news(NOW + 8 * DAY))
    end)

    it("abandonnée par son crafteur, elle est refusée chez le client", function()
      learn(ME, TITANS)
      local id = request(ANA)
      ns.Orders.claim(db, id, ME, NOW + 5)
      assert.is_true(ns.Orders.setStatus(db, id, "declined", NOW + 6))
      assert.equals("declined", db.orders[id].status)
      assert.equals(ME, db.orders[id].to)
      assert.is_true(ns.Orders.check(id, db.orders[id], NOW + 60))
    end)
  end)

  describe("entre mes personnages", function()
    it("me laisse les deux rôles, sans rien annoncer ni me laisser refuser", function()
      local id = place({ to = ALT })
      local order = db.ownOrders[id]
      assert.equals("own", ns.Orders.relation(db, order, NOW))
      assert.same({ "accepted", "cancelled" }, ns.Orders.actions(order, "own"))
      ns.Orders.setStatus(db, id, "accepted", NOW + 1)
      assert.same({ "crafted", "cancelled" }, ns.Orders.actions(order, "own"))
      assert.same({}, ns.Orders.news(db, NOW + 60))
    end)
  end)
end)

describe("Liste de courses", function()
  local list = load("Core/OrderLog.lua", "Core/Orders.lua").Orders.shoppingList
  local HERB, VIAL, LOTUS = 501, 502, 503
  local function sold(itemID) return itemID == VIAL end

  it("réunit les composants des commandes données", function()
    local auction, vendor = list({
      { missing = { { itemID = HERB, quantity = 30 }, { itemID = LOTUS, quantity = 1 } } },
      { missing = {} },
      { missing = { { itemID = HERB, quantity = 12 } } },
    }, sold)
    assert.same({ { itemID = HERB, quantity = 42 }, { itemID = LOTUS, quantity = 1 } }, auction)
    assert.same({}, vendor)
  end)

  it("met à part ce qui s'achète chez un marchand", function()
    local auction, vendor = list({
      { missing = { { itemID = VIAL, quantity = 5 }, { itemID = HERB, quantity = 1 } } },
      { missing = { { itemID = VIAL, quantity = 2 } } },
    }, sold)
    assert.same({ { itemID = HERB, quantity = 1 } }, auction)
    assert.same({ { itemID = VIAL, quantity = 7 } }, vendor)
  end)
end)

describe("Voyage des commandes", function()
  local network, ns
  local CID, DAN = "Cid Trois", "Dan Quatre"

  local function now() return math.floor(network.now) end
  local function dbOf(name) return network.players[name].db end
  local function check(name)
    if network.players[name].engine then network.players[name].engine:checkMine() end
  end

  local function place(from, to)
    local id, reason = ns.Orders.place(dbOf(from),
      { from = from, to = to, recipeID = TITANS, quantity = 2, matsBy = "client" }, now(), network.random)
    check(from)
    return id, reason
  end
  local function setStatus(name, id, status)
    assert.is_true(ns.Orders.setStatus(dbOf(name), id, status, now()))
    check(name)
  end
  local function statusAt(name, id)
    local order = dbOf(name).orders[id]
    return order and order.status
  end

  before_each(function()
    network = newNetwork({ seed = 11 })
    ns = network.ns
    network.addGroup(GUILD, true)
    network.addGroup(FRIENDS)
    network.addPlayer(ANA, { GUILD })
    network.addPlayer(BO, { GUILD, FRIENDS })
    network.addPlayer(CID, { FRIENDS })
    network.addPlayer(DAN, { GUILD })
    network.connect(ANA, BO, CID, DAN)
    network.run(400)
  end)

  it("arrive au crafteur, puis chaque statut revient au client", function()
    local id = place(ANA, BO)
    network.run(120)
    assert.equals("new", statusAt(BO, id))
    for _, step in ipairs({ { BO, "accepted" }, { BO, "crafted" }, { ANA, "delivered" } }) do
      setStatus(step[1], id, step[2])
      network.run(120)
      assert.equals(step[2], statusAt(ANA, id))
      assert.equals(step[2], statusAt(BO, id))
    end
    assert.same({}, network.leaks)
  end)

  it("reste dans les groupes communs au client et au crafteur", function()
    local id = place(ANA, BO)
    network.run(300)
    assert.equals("new", statusAt(DAN, id))
    assert.is_nil(statusAt(CID, id))
    network.disconnect(CID)
    network.connect(CID)
    network.run(300)
    assert.is_nil(statusAt(CID, id))
    assert.same({}, network.leaks)
  end)

  -- Cid ne peut pas savoir que Bo a décoché la communauté : rien n'y est plus envoyé.
  it("n'arrive pas par un groupe que le crafteur a décoché", function()
    ns.Store.setShared(dbOf(BO), FRIENDS, false, now())
    network.players[BO].engine:groupsChanged()
    check(BO)
    network.run(200)
    local id = place(CID, BO)
    network.run(300)
    assert.is_nil(statusAt(BO, id))
    assert.same({}, network.leaks)
  end)

  it("attend le crafteur chez un autre joueur, même si le client est parti", function()
    network.disconnect(BO)
    local id = place(ANA, BO)
    network.run(120)
    network.disconnect(ANA)
    network.connect(BO)
    network.run(300)
    assert.equals("new", statusAt(BO, id))
    setStatus(BO, id, "accepted")
    network.run(120)
    network.disconnect(BO)
    network.connect(ANA)
    network.run(300)
    assert.equals("accepted", statusAt(ANA, id))
  end)

  it("n'est pas renvoyée par celui qui la reçoit", function()
    network.resetCounters()
    place(ANA, BO)
    network.run(600)
    assert.equals(2, network.orderTransfers) -- Bo et Dan, une fois chacun
    assert.equals(1, network.sent.CHANGED)
  end)

  it("ne circule plus une fois arrivée partout", function()
    place(ANA, BO)
    network.run(300)
    network.resetCounters()
    network.disconnect(DAN)
    network.connect(DAN)
    network.run(300)
    assert.equals(0, network.orderTransfers)
    assert.is_nil(network.sent.OFFER)
  end)

  it("donne le même résultat partout quand les deux agissent en même temps", function()
    local id = place(ANA, BO)
    network.run(120)
    setStatus(ANA, id, "cancelled")
    network.run(1)
    setStatus(BO, id, "accepted") -- Bo ne sait pas encore qu'elle est annulée
    network.run(400)
    for _, name in ipairs({ ANA, BO, DAN }) do assert.equals("accepted", statusAt(name, id)) end

    id = place(ANA, BO)
    network.run(120)
    setStatus(ANA, id, "cancelled")
    setStatus(BO, id, "declined") -- à la même seconde
    network.run(400)
    local final = statusAt(ANA, id)
    for _, name in ipairs({ BO, DAN }) do assert.equals(final, statusAt(name, id)) end
  end)

  it("arrive aussi quand un message sur cinq se perd", function()
    local ids = {}
    network.loss = 0.2
    for index = 1, 8 do
      ids[index] = place(index % 2 == 0 and ANA or DAN, BO)
      network.run(90)
    end
    network.loss = 0
    for _, name in ipairs({ ANA, BO, DAN }) do
      network.disconnect(name)
      network.connect(name)
      network.run(300)
    end
    for _, id in ipairs(ids) do
      for _, name in ipairs({ ANA, BO, DAN }) do assert.equals("new", statusAt(name, id)) end
    end
  end)

  it("ne gêne pas un joueur dont la version ne connaît pas les commandes", function()
    network.players[DAN].engine.env.kinds.order2 = nil
    local id = place(ANA, BO)
    network.run(120)
    assert.equals("new", statusAt(BO, id))
    assert.is_nil(statusAt(DAN, id))
    network.learn(network.players[DAN], { 7, 8 })
    network.run(300)
    assert.is_true((network.agreed(GUILD)))
    network.resetCounters()
    network.disconnect(ANA)
    network.connect(ANA)
    network.run(300)
    assert.is_nil(network.sent.OFFER)
  end)

  it("circule encore quand la fiche du client a été nettoyée chez l'un des joueurs", function()
    local id = place(ANA, BO)
    network.run(120)
    local dan = dbOf(DAN)
    local profile = dan.characters[ANA]
    dan.forgotten[ANA] = { signature = profile.signature, updatedAt = profile.updatedAt, removedAt = now(),
      guild = profile.guild, communities = profile.communities }
    dan.characters[ANA] = nil
    network.resetCounters()
    network.disconnect(DAN)
    network.connect(DAN)
    network.run(300)
    assert.equals("new", statusAt(DAN, id))
    assert.equals(0, network.orderTransfers)
  end)

  it("garde les lignes que les deux joueurs écrivent en même temps", function()
    local id = place(ANA, BO)
    network.run(120)
    setStatus(BO, id, "accepted")
    network.run(120)
    assert.is_true(ns.Orders.noteParcel(dbOf(ANA), id, "sent", ANA, { [501] = 30 }, now()))
    check(ANA)
    setStatus(BO, id, "crafted")
    network.resetCounters()
    network.run(400)
    for _, name in ipairs({ ANA, BO, DAN }) do
      assert.equals(4, #dbOf(name).orders[id].log)
      assert.equals("crafted", statusAt(name, id))
    end
    -- Un message par changement, puis la version réunie, écrite par le client et le crafteur seulement.
    assert.equals(4, network.sent.CHANGED)
  end)

  it("se complète quand les deux versions se rencontrent chez un autre joueur", function()
    local id = place(ANA, BO)
    network.run(120)
    setStatus(BO, id, "accepted")
    network.run(120)
    network.disconnect(ANA)
    setStatus(BO, id, "crafted")
    network.run(120)
    network.disconnect(BO)
    -- Ana revient d'une partie où personne ne l'a entendue : sa version est plus récente, mais incomplète.
    assert.is_true(ns.Orders.noteParcel(dbOf(ANA), id, "sent", ANA, { [501] = 30 }, now()))
    network.connect(ANA)
    network.run(300)
    for _, name in ipairs({ ANA, DAN }) do
      assert.equals(4, #dbOf(name).orders[id].log)
      assert.equals("crafted", statusAt(name, id))
    end
  end)

  describe("ouvertes", function()
    local function open(from)
      local id = ns.Orders.place(dbOf(from), { from = from, recipeID = TITANS, quantity = 2, matsBy = "client" }, now(), network.random)
      check(from)
      return id
    end
    local function claim(name, id)
      assert.is_true(ns.Orders.claim(dbOf(name), id, name, now()))
      check(name)
    end

    it("vont dans tous les groupes du client, et seulement là", function()
      local id = open(BO)
      network.run(120)
      for _, name in ipairs({ ANA, DAN, CID }) do assert.equals("open", statusAt(name, id)) end
      local guildOnly = open(ANA)
      network.run(120)
      assert.is_nil(statusAt(CID, guildOnly))
      assert.same({}, network.leaks)
    end)

    it("une fois prises, tous les groupes du client le savent", function()
      local id = open(BO)
      network.run(120)
      network.resetCounters()
      claim(CID, id) -- Cid n'est que dans la communauté : c'est Bo qui prévient la guilde.
      network.run(200)
      for _, name in ipairs({ ANA, BO, DAN }) do
        assert.equals("accepted", statusAt(name, id))
        assert.equals(CID, dbOf(name).orders[id].to)
      end
      -- Bo ne renvoie rien dans la communauté : la prise en vient.
      assert.equals(2, network.sent.CHANGED)
      assert.same({}, network.leaks)
    end)

    it("prises par deux crafteurs, elles ont le même partout", function()
      local id = open(BO)
      network.run(120)
      claim(DAN, id)
      network.run(2)
      claim(CID, id)
      network.run(400)
      for _, name in ipairs({ ANA, BO, CID, DAN }) do assert.equals(DAN, dbOf(name).orders[id].to) end
      assert.same({}, network.leaks)
    end)
  end)

  it("entre mes personnages, elle ne sort jamais", function()
    -- Le cas le plus risqué : mon autre personnage est connu de la guilde, et j'ai aussi une vraie commande.
    local alt = "Ana Bis"
    network.addPlayer(alt, { GUILD })
    network.connect(alt)
    network.run(300)
    dbOf(ANA).mine[alt] = { scans = {}, groups = { guild = GUILD, communities = {} } }
    local real = place(ANA, BO)
    network.run(300)
    network.resetCounters()
    local id = place(ANA, alt)
    assert.is_true(dbOf(ANA).ownOrders[id] ~= nil)
    assert.is_true(ns.Orders.setStatus(dbOf(ANA), id, "accepted", now()))
    assert.is_true(ns.Orders.noteParcel(dbOf(ANA), id, "sent", ANA, { [501] = 3 }, now()))
    check(ANA)
    network.run(120)
    network.disconnect(ANA)
    network.connect(ANA)
    network.run(300)
    assert.equals(0, network.orderTransfers)
    assert.is_nil(network.sent.CHANGED)
    assert.is_nil(network.sent.OFFER)
    for _, name in ipairs({ alt, BO, DAN }) do
      assert.is_nil(statusAt(name, id))
      assert.equals("new", statusAt(name, real))
    end
    local kind = network.players[ANA].engine.env.kinds.order2
    assert.is_nil(kind.entries(GUILD)[id])
    assert.is_nil(kind.get(id, GUILD))
    assert.is_nil(kind.mine()[id])
  end)

  it("terminée, elle disparaît partout sans revenir", function()
    local id = place(ANA, BO)
    network.run(120)
    setStatus(BO, id, "declined")
    network.run(120)
    network.disconnect(DAN)
    dbOf(DAN).orders[id] = nil
    network.run(14 * DAY)
    network.connect(DAN)
    network.run(300)
    assert.is_nil(statusAt(DAN, id))
    ns.Store.prepare(dbOf(ANA), now())
    assert.is_nil(statusAt(ANA, id))
  end)

  it("est refusée si elle est abîmée, ou si elle change autre chose que le statut", function()
    local id = place(ANA, BO)
    network.run(120)
    local engine = network.players[BO].engine
    local function send(change)
      local order = copy(dbOf(BO).orders[id])
      ns.Orders.change(order, "accepted", now() + 5)
      change(order)
      engine:receive(ns.Protocol.build("CHANGED", GUILD, { items = { order2 = { [id] = order } } }), DAN)
    end
    send(function(order) order.signature = "00000000" end)
    send(function(order) order.quantity = 900; order.signature = ns.Orders.sign(order) end)
    send(function(order) order.note = "|cffff0000x"; order.signature = ns.Orders.sign(order) end)
    assert.equals(2, dbOf(BO).orders[id].quantity)
    assert.equals("new", statusAt(BO, id))
    send(function(order) order.extra, order.log[2].extra = 1, 1 end)
    assert.equals("accepted", statusAt(BO, id))
    assert.is_nil(dbOf(BO).orders[id].extra)
    assert.is_nil(dbOf(BO).orders[id].log[2].extra)
  end)
end)
