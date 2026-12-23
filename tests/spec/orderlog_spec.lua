local load = require("addon")

local NOW, DAY = 1795213500, 86400
local GUILD, FRIENDS = 11, 22
local ME, ALT, ANA, BO, CID = "Moi Un", "Moi Deux", "Ana Un", "Bo Deux", "Cid Trois"
local TITANS, HERB, VIAL = 13510, 501, 502

local function always(value) return function() return value end end

local function copy(value)
  if type(value) ~= "table" then return value end
  local result = {}
  for key, item in pairs(value) do result[key] = copy(item) end
  return result
end

describe("Suivi d'une commande", function()
  local ns, db

  local function addCharacter(name, guild, communities)
    local profile = ns.Profile.new("MAGE")
    profile.guild, profile.communities = guild, communities or {}
    profile.signature, profile.updatedAt = ns.Signature.compute(profile), NOW
    db.characters[name] = profile
  end

  -- to absent : demande ouverte
  local function place(from, to)
    return ns.Orders.place(db, { from = from, to = to, recipeID = TITANS, quantity = 5, matsBy = "client" }, NOW, always(4821))
  end

  -- Commande passée par quelqu'un d'autre, telle qu'elle arrive par la synchro
  local function arrive(from, to)
    local id, order = ns.Orders.new({ from = from, to = to, recipeID = TITANS, quantity = 5, matsBy = "client" },
      NOW, always(1000))
    db.orders[id] = order
    return id, order
  end

  before_each(function()
    ns = load("Core/Signature.lua", "Core/Profile.lua", "Core/Merge.lua", "Core/Store.lua", "Core/Links.lua",
      "Core/OrderLog.lua", "Core/Orders.lua")
    db = ns.Store.prepare(nil, NOW)
    db.mine[ME], db.mine[ALT] = { scans = {} }, { scans = {} }
    for _, name in ipairs({ ME, ALT, ANA }) do addCharacter(name, GUILD) end
    addCharacter(BO, nil, { [FRIENDS] = true })
  end)

  describe("statuts", function()
    it("commence quand la commande est passée", function()
      local order = db.orders[place(ME, ANA)]
      assert.same({ { t = NOW, who = ME, kind = "status", status = "new" } }, order.log)
    end)

    it("note chaque changement avec sa date et son auteur", function()
      local id, order = arrive(ANA, ME)
      ns.Orders.setStatus(db, id, "accepted", NOW + 10)
      ns.Orders.setStatus(db, id, "crafted", NOW + 20)
      ns.Orders.setStatus(db, id, "delivered", NOW + 30)
      assert.same({
        { t = NOW, who = ANA, kind = "status", status = "new" },
        { t = NOW + 10, who = ME, kind = "status", status = "accepted" },
        { t = NOW + 20, who = ME, kind = "status", status = "crafted" },
        { t = NOW + 30, who = ME, kind = "status", status = "delivered" },
      }, order.log)
      assert.is_true(ns.Orders.check(id, order, NOW + 30))
    end)
  end)

  describe("courriers", function()
    it("note ce qui est parti, avec le destinataire et les objets", function()
      local id = place(ME, ANA)
      local before = db.orders[id].signature
      assert.is_true(ns.Orders.noteParcel(db, id, "sent", ME, { [VIAL] = 5, [HERB] = 30 }, NOW + 60))
      local order = db.orders[id]
      assert.same({ t = NOW + 60, who = ME, kind = "sent", to = ANA, items = { { HERB, 30 }, { VIAL, 5 } } }, order.log[2])
      assert.equals("new", order.status)
      assert.not_equals(before, order.signature)
      assert.is_true(ns.Orders.check(id, order, NOW + 60))
    end)

    it("note ce qui est arrivé, même une fois la commande livrée", function()
      local id, order = arrive(ME, ANA)
      for step, status in ipairs({ "accepted", "crafted", "delivered" }) do ns.Orders.change(order, status, NOW + step) end
      assert.is_true(ns.Orders.noteParcel(db, id, "received", ME, { [TITANS] = 5 }, NOW + 60))
      assert.same({ t = NOW + 60, who = ME, kind = "received", items = { { TITANS, 5 } } }, order.log[5])
      assert.equals("delivered", order.status)
      assert.is_true(ns.Orders.check(id, order, NOW + 60))
    end)

    it("garde deux courriers identiques partis à la même seconde", function()
      local id = place(ME, ANA)
      ns.Orders.noteParcel(db, id, "sent", ME, { [HERB] = 30 }, NOW + 60)
      ns.Orders.noteParcel(db, id, "sent", ME, { [HERB] = 30 }, NOW + 60)
      assert.equals(3, #db.orders[id].log)
    end)

    it("refuse la commande des autres, une commande inconnue et un courrier vide", function()
      assert.is_false(ns.Orders.noteParcel(db, (arrive(ANA, BO)), "sent", ME, { [HERB] = 1 }, NOW))
      assert.is_false(ns.Orders.noteParcel(db, "inconnue", "sent", ME, { [HERB] = 1 }, NOW))
      local id = place(ME, ANA)
      assert.is_false(ns.Orders.noteParcel(db, id, "sent", ME, {}, NOW))
      assert.equals(1, #db.orders[id].log)
    end)

    it("entre deux de mes personnages, note celui qui agit", function()
      db.mine[BO] = { scans = {} }
      local id = ns.Orders.place(db, { from = ME, to = BO, recipeID = TITANS, quantity = 1, matsBy = "client" }, NOW, math.random)
      assert.is_true(ns.Orders.noteParcel(db, id, "sent", ME, { [HERB] = 30 }, NOW + 10))
      assert.is_true(ns.Orders.noteParcel(db, id, "received", BO, { [HERB] = 30 }, NOW + 20))
      assert.is_true(ns.Orders.noteParcel(db, id, "sent", BO, { [TITANS] = 1 }, NOW + 30))
      local order = db.ownOrders[id]
      assert.same({ t = NOW + 10, who = ME, kind = "sent", to = BO, items = { { HERB, 30 } } }, order.log[2])
      assert.same({ t = NOW + 20, who = BO, kind = "received", items = { { HERB, 30 } } }, order.log[3])
      assert.same({ t = NOW + 30, who = BO, kind = "sent", to = ME, items = { { TITANS, 1 } } }, order.log[4])
      assert.is_true(ns.Orders.check(id, order, NOW + 60))
    end)

    it("refuse d'écrire au nom d'un autre joueur, ou d'un personnage que la commande ne concerne pas", function()
      local id = place(ME, ANA)
      db.mine[BO] = { scans = {} }
      assert.is_false(ns.Orders.noteParcel(db, id, "sent", ANA, { [HERB] = 1 }, NOW))
      assert.is_false(ns.Orders.noteParcel(db, id, "sent", BO, { [HERB] = 1 }, NOW))
      assert.equals(1, #db.orders[id].log)
    end)

    it("n'annonce pas une deuxième fois le même statut", function()
      local id, order = arrive(ME, ANA)
      ns.Orders.change(order, "accepted", NOW + 1)
      ns.Orders.markTold(db, id, NOW)
      ns.Orders.noteParcel(db, id, "sent", ME, { [HERB] = 1 }, NOW + 2)
      assert.same({}, ns.Orders.news(db, NOW + 60))
      ns.Orders.change(order, "crafted", NOW + 3)
      assert.equals(1, #ns.Orders.news(db, NOW + 60))
    end)

    it("ne cache pas une nouvelle pas encore annoncée", function()
      local id, order = arrive(ME, ANA)
      ns.Orders.change(order, "accepted", NOW + 1)
      ns.Orders.noteParcel(db, id, "sent", ME, { [HERB] = 1 }, NOW + 2)
      assert.equals(1, #ns.Orders.news(db, NOW + 60))
    end)
  end)

  it("garde les 50 dernières entrées, et toujours les statuts", function()
    local id, order = arrive(ANA, ME)
    ns.Orders.setStatus(db, id, "accepted", NOW + 1)
    for count = 1, 60 do ns.Orders.noteParcel(db, id, "received", ME, { [HERB] = count }, NOW + 10 + count) end
    assert.equals(50, #order.log)
    assert.equals("new", order.log[1].status)
    assert.equals("accepted", order.log[2].status)
    assert.equals(13, order.log[3].items[1][2])
    assert.equals(60, order.log[50].items[1][2])
    assert.is_true(ns.Orders.check(id, order, NOW + 100))
  end)

  describe("contrôle", function()
    local id, order

    -- Vrai si la commande est encore acceptée après cette modification, bien signée
    local function accepts(change)
      local altered = copy(order)
      change(altered)
      local isSigned, signature = pcall(ns.Orders.sign, altered) -- un suivi illisible ne se signe pas
      if isSigned then altered.signature = signature end
      return ns.Orders.check(id, altered, NOW + 60)
    end

    before_each(function()
      id, order = arrive(ANA, ME)
      ns.Orders.setStatus(db, id, "accepted", NOW + 10)
      ns.Orders.change(order, "crafted", NOW + 20)
      order.log[#order.log + 1] = { t = NOW + 30, who = ANA, kind = "sent", to = ME, items = { { HERB, 5 } } }
      assert.is_true(accepts(function() end))
    end)

    it("refuse un suivi abîmé", function()
      local changes = {
        absent = function(one) one.log = nil end,
        vide = function(one) one.log = {} end,
        texte = function(one) one.log[2] = "accepted" end,
        genre = function(one) one.log[2].kind = "autre" end,
        statut = function(one) one.log[2].status = "perdue" end,
        ["date future"] = function(one) one.log[4].t = NOW + 60 + 301 end,
        ["date trop ancienne"] = function(one) one.log[4].t = NOW - 1 end,
        ordre = function(one) one.log[2], one.log[3] = one.log[3], one.log[2] end,
        double = function(one) table.insert(one.log, copy(one.log[4])) end,
        ["autre joueur"] = function(one) one.log[4].who = BO end,
        ["autre destinataire"] = function(one) one.log[4].to = BO end,
        ["accepté par le client"] = function(one) one.log[2].who = ANA end,
        ["sans objet"] = function(one) one.log[4].items = {} end,
        quantité = function(one) one.log[4].items[1][2] = 0 end,
        objet = function(one) one.log[4].items[1][1] = "Herbe" end,
        ["objets en double"] = function(one) one.log[4].items[2] = { HERB, 5 } end,
        ["trop d'objets"] = function(one) for index = 1, 13 do one.log[4].items[index] = { index, 1 } end end,
        ["trop long"] = function(one)
          for index = 1, 60 do one.log[index + 4] = { t = NOW + 30 + index, who = ANA, kind = "sent", to = ME, items = { { HERB, 5 } } } end
        end,
      }
      for name, change in pairs(changes) do
        if accepts(change) then error("accepté : " .. name) end
      end
    end)

    it("refuse un statut qui ne vient pas du suivi", function()
      assert.is_false(accepts(function(one) one.status = "delivered" end))
      assert.is_false(accepts(function(one) one.claimedAt = NOW end))
      assert.is_false(accepts(function(one) one.open = true end))
    end)

    it("la signature couvre le suivi", function()
      order.log[4].items[1][2] = 6
      assert.is_false(ns.Orders.check(id, order, NOW + 60))
    end)
  end)

  describe("demande ouverte", function()
    it("part sans crafteur", function()
      local id = place(ME, nil)
      local order = db.orders[id]
      assert.is_true(ns.Orders.check(id, order, NOW))
      assert.is_nil(order.to)
      assert.equals("open", order.status)
      assert.is_true(order.open)
      assert.same({ { t = NOW, who = ME, kind = "status", status = "open" } }, order.log)
    end)

    it("est refusée si mon personnage ne partage rien", function()
      addCharacter(ME, nil)
      local id, reason = place(ME, nil)
      assert.is_nil(id)
      assert.equals("noGroup", reason)
    end)

    it("devient la commande de celui qui la prend", function()
      local id, order = arrive(ANA, nil)
      assert.is_nil(ns.Orders.role(db, order))
      assert.is_true(ns.Orders.claim(db, id, ME, NOW + 60))
      assert.equals("accepted", order.status)
      assert.equals(ME, order.to)
      assert.equals(NOW + 60, order.claimedAt)
      assert.is_true(order.open)
      assert.equals("crafter", ns.Orders.role(db, order))
      assert.is_true(ns.Orders.check(id, order, NOW + 60))
      assert.is_true(ns.Orders.setStatus(db, id, "crafted", NOW + 70))
    end)

    it("ne peut pas être prise deux fois, ni par son client, ni par un autre que moi", function()
      local id = arrive(ANA, nil)
      assert.is_false(ns.Orders.claim(db, id, BO, NOW + 60))
      assert.is_true(ns.Orders.claim(db, id, ME, NOW + 60))
      assert.is_false(ns.Orders.claim(db, id, ALT, NOW + 61))
      assert.is_false(ns.Orders.claim(db, (place(ME, nil)), ALT, NOW + 60))
      assert.is_false(ns.Orders.claim(db, (arrive(BO, ANA)), ME, NOW + 60))
      assert.is_false(ns.Orders.claim(db, "inconnue", ME, NOW + 60))
    end)

    it("peut être annulée par le client tant qu'elle est ouverte", function()
      local id = place(ME, nil)
      assert.is_true(ns.Orders.setStatus(db, id, "cancelled", NOW + 60))
      assert.equals("cancelled", db.orders[id].status)
      assert.is_true(ns.Orders.check(id, db.orders[id], NOW + 60))
    end)

    it("expire après 7 jours, puis disparaît 14 jours plus tard", function()
      local id = place(ME, nil)
      local order = db.orders[id]
      assert.equals("open", ns.Orders.statusAt(order, NOW + 7 * DAY - 1))
      assert.equals("expired", ns.Orders.statusAt(order, NOW + 7 * DAY))
      assert.equals("open", order.status) -- rien n'est écrit : rien n'est à diffuser
      assert.is_false(ns.Orders.setStatus(db, id, "cancelled", NOW + 7 * DAY))
      assert.is_true(ns.Orders.check(id, order, NOW + 21 * DAY))
      assert.is_false(ns.Orders.check(id, order, NOW + 21 * DAY + 1))
    end)

    it("ne se prend plus une fois expirée, mais une prise faite avant reste valable", function()
      local id, order = arrive(ANA, nil)
      assert.is_false(ns.Orders.claim(db, id, ME, NOW + 7 * DAY))
      assert.is_true(ns.Orders.claim(db, id, ME, NOW + 7 * DAY - 1))
      assert.equals("accepted", ns.Orders.statusAt(order, NOW + 8 * DAY))
    end)
  end)

  describe("commande entre mes personnages", function()
    it("est rangée à part", function()
      local id = place(ME, ALT)
      assert.same({}, db.orders)
      assert.is_true(ns.Orders.check(id, db.ownOrders[id], NOW))
      assert.equals(db.ownOrders[id], ns.Orders.find(db, id))
    end)

    it("se passe de groupe en commun", function()
      addCharacter(ALT, nil)
      assert.is_true(place(ME, ALT) ~= nil)
    end)

    it("me laisse les deux rôles, chacun au nom du bon personnage", function()
      local id = place(ME, ALT)
      for step, status in ipairs({ "accepted", "crafted", "delivered" }) do
        assert.is_true(ns.Orders.setStatus(db, id, status, NOW + step))
        assert.equals(ALT, db.ownOrders[id].log[step + 1].who)
      end
      local other = ns.Orders.place(db, { from = ME, to = ALT, recipeID = TITANS, quantity = 1, matsBy = "client" },
        NOW, always(5000))
      assert.is_true(ns.Orders.setStatus(db, other, "cancelled", NOW + 1))
      assert.equals(ME, db.ownOrders[other].log[2].who)
    end)

    it("disparaît aussi quand elle est trop vieille", function()
      local id = place(ME, ALT)
      ns.Store.prepare(db, NOW + DAY)
      assert.is_true(db.ownOrders[id] ~= nil and db.orderStates[id] ~= nil)
      ns.Store.prepare(db, NOW + 61 * DAY)
      assert.same({}, db.ownOrders)
      assert.same({}, db.orderStates)
    end)
  end)
end)

describe("Réunion de deux versions", function()
  local ns = load("Core/Signature.lua", "Core/Profile.lua", "Core/Merge.lua", "Core/Store.lua", "Core/Links.lua",
    "Core/OrderLog.lua", "Core/Orders.lua")
  local id, base

  -- Une version de la commande après ces changements : { statut ou objets, date, auteur }…
  local function version(...)
    local order = copy(base)
    for _, step in ipairs({ ... }) do
      if type(step[1]) == "table" then
        ns.Orders.addParcel(order, "sent", step[3], step[4], step[1], NOW + step[2])
      else
        ns.Orders.change(order, step[1], NOW + step[2], step[3])
      end
    end
    return order
  end

  -- Reçoit les versions l'une après l'autre et rend la commande obtenue.
  local function receive(...)
    local db = ns.Store.prepare(nil, NOW)
    for _, order in ipairs({ ... }) do ns.Orders.absorb(db, id, copy(order), NOW + DAY) end
    return db.orders[id]
  end

  -- Même résultat dans les deux sens, et toujours valide
  local function both(a, b)
    local first, second = receive(a, b), receive(b, a)
    assert.equals(first.signature, second.signature)
    assert.is_true(ns.Orders.check(id, first, NOW + DAY))
    return first
  end

  local function start(to)
    id, base = ns.Orders.new({ from = ANA, to = to, recipeID = TITANS, quantity = 5, matsBy = "client" }, NOW, always(1000))
  end

  before_each(function() start(BO) end)

  it("garde les lignes écrites en même temps par les deux joueurs", function()
    local accepted = { "accepted", 5 }
    local order = both(version(accepted, { { [HERB] = 30 }, 60, ANA, BO }), version(accepted, { "crafted", 61 }))
    assert.equals(4, #order.log)
    assert.equals("crafted", order.status)
  end)

  it("retient le statut le plus récent", function()
    assert.equals("accepted", both(version({ "cancelled", 10 }), version({ "accepted", 20 })).status)
    assert.equals("cancelled", both(version({ "cancelled", 20 }), version({ "accepted", 10 })).status)
  end)

  it("donne une date plus récente que les deux versions réunies", function()
    local a, b = version({ "cancelled", 10 }), version({ "accepted", 20 })
    assert.is_true(both(a, b).updatedAt > math.max(a.updatedAt, b.updatedAt))
  end)

  it("ne change rien quand la version reçue n'apporte rien", function()
    local complete = version({ "accepted", 10 }, { "crafted", 20 })
    local db = ns.Store.prepare(nil, NOW)
    assert.is_true((ns.Orders.absorb(db, id, copy(complete), NOW + DAY)))
    local kept, reply = ns.Orders.absorb(db, id, version({ "accepted", 10 }), NOW + DAY)
    assert.is_false(kept)
    assert.is_false(reply)
    assert.same(complete, db.orders[id])
  end)

  it("repasse devant une version incomplète qui paraît plus récente", function()
    local complete, partial = version({ "accepted", 10 }, { "crafted", 20 }), version({ "accepted", 10 })
    partial.updatedAt = NOW + 90
    local db = ns.Store.prepare(nil, NOW)
    ns.Orders.absorb(db, id, copy(complete), NOW + DAY)
    local kept, reply = ns.Orders.absorb(db, id, partial, NOW + DAY)
    assert.is_false(kept)
    assert.is_true(reply)
    assert.equals(NOW + 91, db.orders[id].updatedAt)
    assert.equals(complete.signature, db.orders[id].signature)
  end)

  it("refuse une version qui change autre chose que le suivi", function()
    local other = version({ "accepted", 10 })
    other.quantity = 6
    other.signature = ns.Orders.sign(other)
    assert.equals(base.signature, receive(base, other).signature)
  end)

  describe("d'une demande ouverte", function()
    before_each(function() start(nil) end)

    it("donne la commande à la première prise, même arrivée en dernier", function()
      local order = both(version({ "accepted", 20, BO }), version({ "accepted", 10, CID }))
      assert.equals(CID, order.to)
      assert.equals(NOW + 10, order.claimedAt)
      assert.equals("accepted", order.status)
    end)

    it("à la même seconde, suit l'ordre alphabétique", function()
      assert.equals(BO, both(version({ "accepted", 10, CID }), version({ "accepted", 10, BO })).to)
    end)

    it("laisse la commande à celui qui a déjà reçu des composants", function()
      local order = both(version({ "accepted", 20, BO }, { { [HERB] = 30 }, 60, ANA, BO }), version({ "accepted", 10, CID }))
      assert.equals(BO, order.to)
      assert.equals(NOW + 20, order.claimedAt)
    end)

    it("laisse la commande à celui qui l'a déjà fabriquée", function()
      local order = both(version({ "accepted", 20, BO }, { "crafted", 60, BO }), version({ "accepted", 10, CID }))
      assert.equals(BO, order.to)
      assert.equals("crafted", order.status)
    end)

    it("ignore ce que fait ensuite celui qui a perdu", function()
      local order = both(version({ "accepted", 20, BO }, { "crafted", 60, BO }), version({ "accepted", 10, CID }, { "crafted", 70, CID }))
      assert.equals(CID, order.to)
      assert.equals("crafted", order.status)
    end)

    it("annulée et prise en même temps, elle est annulée", function()
      assert.equals("cancelled", both(version({ "cancelled", 10 }), version({ "accepted", 11, BO })).status)
      assert.equals("cancelled", both(version({ "cancelled", 11 }), version({ "accepted", 10, BO })).status)
    end)

    it("annulée trop tard, l'objet déjà fabriqué, elle continue", function()
      local order = both(version({ "cancelled", 10 }), version({ "accepted", 11, BO }, { "crafted", 60, BO }))
      assert.equals("crafted", order.status)
      assert.equals(BO, order.to)
    end)
  end)

  -- Des versions prises au hasard, réunies dans des ordres différents
  it("donne toujours le même résultat, quel que soit l'ordre d'arrivée", function()
    local seed = 7
    local function random(low, high)
      seed = (seed * 16807) % 2147483647
      return low + seed % (high - low + 1)
    end
    for round = 1, 200 do
      start(round % 2 == 0 and BO or nil)
      local versions = { base }
      for index = 2, 8 do
        -- Chaque version part d'une version déjà connue, comme chez de vrais joueurs.
        local order = copy(versions[random(1, #versions)])
        local crafter = order.to or (random(1, 2) == 1 and BO or CID)
        local at, choice = NOW + random(1, 40), random(1, 5)
        if choice == 1 then
          ns.Orders.change(order, "cancelled", at)
        elseif choice == 2 and order.to then
          ns.Orders.addParcel(order, "sent", ANA, order.to, { [HERB] = random(1, 3) }, at)
        elseif choice == 3 and order.to then
          ns.Orders.change(order, "crafted", at, order.to)
        else
          ns.Orders.change(order, "accepted", at, crafter)
        end
        versions[index] = order
      end
      local expected
      for _ = 1, 6 do
        for index = #versions, 2, -1 do
          local other = random(1, index)
          versions[index], versions[other] = versions[other], versions[index]
        end
        local result = receive(unpack(versions))
        assert.is_true(ns.Orders.check(id, result, NOW + DAY))
        expected = expected or result.signature
        assert.equals(expected, result.signature)
      end
    end
  end)
end)
