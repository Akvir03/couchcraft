local load = require("addon")

local NOW, DAY = 1795213500, 86400
local ME, ANA = "Moi Un", "Ana Un"
local ALCHEMIST, SMITH, CLIENT = "Test – Alchimiste", "Test – Forgeron", "Test – Client"
local FLASK, BAR, ENCHANT = 17635, 16639, 20034
local HERB, VIAL, LOTUS = 501, 502, 503
local PHRASE = "phrase inventée pour les tests" -- celle de l'addon n'est écrite nulle part

local function copy(value)
  if type(value) ~= "table" then return value end
  local result = {}
  for key, item in pairs(value) do result[key] = copy(item) end
  return result
end

describe("Mode test", function()
  local ns, TestMode, db, now, seed

  local function random(low, high)
    seed = (seed * 16807) % 2147483647
    return low + seed % (high - low + 1)
  end

  local function simulate(action)
    now = now + 10
    return TestMode.simulate(db, action, ME, now, random)
  end
  local function last() return db.test.journal[#db.test.journal] end
  local function only()
    local id, order = next(db.test.orders)
    assert.is_nil((next(db.test.orders, id)))
    return order, id
  end
  local function source() return TestMode.view(db) end

  -- Ma commande à un personnage fictif, passée depuis le Catalogue
  local function place(to, changes)
    local fields = { from = ME, to = to, recipeID = FLASK, quantity = 2, matsBy = "client" }
    for key, value in pairs(changes or {}) do fields[key] = value end
    now = now + 10
    return ns.Orders.place(source(), fields, now, random)
  end

  before_each(function()
    ns = load("Core/Text.lua", "Core/Signature.lua", "Core/Profile.lua", "Core/Merge.lua", "Core/Store.lua", "Core/Links.lua",
      "Core/OrderLog.lua", "Core/Orders.lua", "Core/Sha256.lua", "Core/OrderList.lua", "Core/TestMode.lua", "Core/Catalog.lua", "Core/LiveData.lua")
    TestMode, now, seed = ns.TestMode, NOW, 7
    TestMode.ROUNDS = 3
    db = ns.Store.prepare(nil, NOW)
    db.mine[ME] = { scans = {} }
    local profile = ns.Profile.new("PRIEST")
    ns.Profile.setLevels(profile, { { skillLine = 171, name = "Alchimie", level = 280, maxLevel = 300 } }, {}, NOW)
    ns.Profile.setRecipes(profile, 171, { FLASK })
    ns.Store.saveCharacter(db, ME, profile, NOW)
    ns.Store.saveRecipe(db, FLASK, { itemID = 13510, skillLineID = 171,
      reagents = { { itemID = HERB, quantity = 30 }, { itemID = VIAL, quantity = 1 } } }, "frFR", "Flacon")
    ns.Store.saveRecipe(db, BAR, { itemID = 12360, skillLineID = 164, reagents = { { itemID = LOTUS, quantity = 1 } } }, "frFR", "Barre")
    ns.Store.saveRecipe(db, ENCHANT, { skillLineID = 333, reagents = { { itemID = LOTUS, quantity = 1 } } }, "frFR", "Enchantement")
  end)

  describe("déblocage", function()
    it("est impossible tant que l'addon n'a pas d'empreinte", function()
      TestMode.DIGEST = nil
      assert.is_false(TestMode.unlock(db, ""))
      assert.is_false(TestMode.unlock(db, "nil"))
      assert.is_nil(db.test)
    end)

    it("demande la phrase exacte, sans laisser de trace en cas d'erreur", function()
      TestMode.DIGEST = TestMode.digest(PHRASE)
      for _, wrong in ipairs({ "", "Phrase inventée pour les tests", "phrase  inventée pour les tests", TestMode.DIGEST }) do
        assert.is_false(TestMode.unlock(db, wrong))
      end
      assert.is_nil(db.test)
      assert.is_false(TestMode.isUnlocked(db))
      assert.is_false(TestMode.isActive(db))
      assert.is_true(TestMode.unlock(db, PHRASE))
      assert.is_true(TestMode.isUnlocked(db))
      assert.is_true(TestMode.isActive(db))
    end)

    it("n'enregistre jamais la phrase", function()
      TestMode.DIGEST = TestMode.digest(PHRASE)
      TestMode.unlock(db, PHRASE)
      local function search(value)
        if type(value) == "table" then
          for key, item in pairs(value) do search(key) search(item) end
        elseif type(value) == "string" then
          assert.is_nil(value:find("inventée", 1, true))
        end
      end
      search(db)
    end)

    it("répète le calcul, avec un sel", function()
      TestMode.SALT, TestMode.ROUNDS = "sel", 2
      local hash = ns.Sha256.hash
      assert.equals(hash("sel" .. hash("sel" .. "abc")), TestMode.digest("abc"))
    end)

    it("suit /couch test, sans rien trahir avant le déblocage", function()
      TestMode.DIGEST = TestMode.digest(PHRASE)
      assert.is_false(TestMode.command(db, ""))
      assert.is_false(TestMode.command(db, "autre phrase"))
      assert.is_nil(db.test)
      assert.is_true(TestMode.command(db, PHRASE))
      assert.is_true(TestMode.isActive(db))
      assert.is_true(TestMode.command(db, ""))
      assert.is_false(TestMode.isActive(db))
      assert.is_false(TestMode.command(db, "autre phrase"))
      assert.is_false(TestMode.isActive(db))
      assert.is_true(TestMode.command(db, ""))
      assert.is_true(TestMode.isActive(db))
    end)

    it("ne s'active pas sans déblocage", function()
      TestMode.setActive(db, true)
      assert.is_false(TestMode.isActive(db))
      assert.is_nil(db.test)
    end)

    it("reste après l'effacement et au chargement suivant", function()
      TestMode.DIGEST = TestMode.digest(PHRASE)
      TestMode.unlock(db, PHRASE)
      simulate("receive")
      TestMode.setActive(db, false)
      TestMode.clear(db)
      db = ns.Store.prepare(db, now)
      assert.is_true(TestMode.isUnlocked(db))
      assert.is_false(TestMode.isActive(db))
      assert.same({}, db.test.orders)
      assert.same({}, db.test.journal)
    end)
  end)

  describe("débloqué", function()
    before_each(function()
      TestMode.DIGEST = TestMode.digest(PHRASE)
      TestMode.unlock(db, PHRASE)
    end)

    it("n'écrit rien en dehors de ses propres données", function()
      local before = copy(db)
      before.test = nil
      for _, action in ipairs(TestMode.ACTIONS) do simulate(action) end
      local id = place(ALCHEMIST)
      for _, action in ipairs(TestMode.ACTIONS) do simulate(action) end
      ns.Orders.setChecked(source(), id, true)
      ns.Orders.clean(source(), now)
      assert.is_true(next(db.test.orders) ~= nil)
      local after = copy(db)
      after.test = nil
      assert.same(before, after)
    end)

    it("reste invisible pour la synchro, même si tout le monde était dans la guilde", function()
      for _, action in ipairs(TestMode.ACTIONS) do simulate(action) end
      place(ALCHEMIST)
      local id, real = ns.Orders.new({ from = ME, to = ANA, recipeID = FLASK, quantity = 1, matsBy = "client" }, now, random)
      db.orders[id] = real
      local everyone = { entries = function() return setmetatable({}, { __index = function() return {} end }) end }
      local kind = ns.Orders.newKind(db, { now = function() return now end }, everyone)
      assert.same({ [id] = { signature = real.signature, updatedAt = real.updatedAt } }, kind.entries(11))
      assert.same({}, kind.mine())
      for testId in pairs(db.test.orders) do assert.is_nil(kind.get(testId, 11)) end
    end)

    it("donne des métiers aux personnages fictifs, avec les recettes déjà connues", function()
      local members = TestMode.members(db, { { id = 11 }, { id = 22 } })
      assert.equals(3, #members)
      assert.same({ name = ALCHEMIST, class = "MAGE", isTest = true, mine = false, online = true, groups = { 11, 22 },
        professions = { { skillLine = 171, level = 300, maxLevel = 300, recipes = { FLASK } } } }, members[1])
      assert.same({ BAR }, members[2].professions[1].recipes)
      assert.equals(CLIENT, members[3].name)
      assert.same({}, members[3].professions)
    end)

    it("ne montre que les personnages cochés", function()
      TestMode.setShown(db, SMITH, false)
      assert.equals(2, #TestMode.members(db, {}))
      TestMode.setShown(db, SMITH, true)
      assert.equals(3, #TestMode.members(db, {}))
    end)

    it("ajoute ses personnages et ses commandes à l'affichage, seulement s'il est actif", function()
      simulate("receive")
      place(ALCHEMIST)
      local function build() return ns.LiveData.build(db, ME, { groups = {}, members = {} }, {}, nil, now, function() return 0 end) end
      local data = build()
      assert.equals(4, #data.members)
      assert.equals(2, #data.orders)
      assert.equals(CLIENT, data.orders[1].from)
      assert.is_true(data.orders[1].isTest)
      assert.equals(ALCHEMIST, data.orders[2].to)
      assert.equals(60, data.orders[2].missing[1].quantity)
      TestMode.setActive(db, false)
      data = build()
      assert.equals(1, #data.members)
      assert.same({}, data.orders)
      TestMode.setActive(db, true)
      assert.equals(2, #build().orders)
    end)

    it("retrouve les données d'une commande par son numéro", function()
      local id = place(ALCHEMIST)
      assert.equals(db.test.orders, TestMode.source(db, id).orders)
      assert.equals(db, TestMode.source(db, "autre"))
      assert.is_true(TestMode.isTest(ALCHEMIST))
      assert.is_false(TestMode.isTest(ANA))
    end)

    it("refuse un personnage fictif dans les vraies commandes", function()
      assert.is_nil((ns.Orders.place(db, { from = ME, to = ALCHEMIST, recipeID = FLASK, quantity = 1, matsBy = "client" }, now, random)))
      assert.same({}, db.orders)
    end)

    it("note aussi au journal ce que je fais moi-même", function()
      local id = TestMode.place(db, { from = ME, to = SMITH, recipeID = BAR, quantity = 3, matsBy = "client" }, now, random)
      assert.is_true(db.test.orders[id] ~= nil)
      assert.same({ t = now, key = "new", who = ME, to = SMITH, recipeID = BAR, quantity = 3 }, last())
      TestMode.setStatus(db, id, "cancelled", now)
      assert.equals("cancelled", db.test.orders[id].status)
      assert.same({ t = now, key = "cancelled", who = ME, recipeID = BAR, quantity = 3 }, last())
      TestMode.setStatus(db, id, "accepted", now) -- impossible : rien à noter
      assert.equals(2, #db.test.journal)

      simulate("receive")
      local received = db.test.journal[3]
      for testId, order in pairs(db.test.orders) do
        if order.from == CLIENT then TestMode.setStatus(db, testId, "accepted", now) end
      end
      assert.same({ t = now, key = "accepted", who = ME, recipeID = FLASK, quantity = received.quantity }, last())
    end)

    it("garde ici ma demande ouverte et la note comme telle", function()
      local id = TestMode.place(db, { from = ME, recipeID = BAR, quantity = 3, matsBy = "client" }, now, random)
      assert.equals("open", db.test.orders[id].status)
      assert.same({}, db.orders)
      assert.same({ t = now, key = "open", who = ME, recipeID = BAR, quantity = 3 }, last())
    end)

    it("me laisse prendre une demande, avec celui de mes personnages qui connaît la recette", function()
      local ALT = "Moi Deux"
      db.mine[ALT] = { scans = {} }
      ns.Store.saveCharacter(db, ALT, ns.Profile.new("MAGE"), NOW)
      simulate("open")
      local order, id = only()
      assert.is_true(TestMode.claim(db, id, ALT, now))
      assert.equals(ME, db.test.orders[id].to)
      assert.same({ t = now, key = "accepted", who = ME, recipeID = FLASK, quantity = order.quantity }, last())
      assert.is_false(TestMode.claim(db, id, ME, now)) -- déjà prise : rien à noter
      assert.equals(2, #db.test.journal)
    end)

    it("refuse de passer une commande impossible, sans la noter", function()
      local id, reason = TestMode.place(db, { from = ME, to = SMITH, recipeID = BAR, quantity = 0, matsBy = "client" }, now, random)
      assert.is_nil(id)
      assert.equals("invalid", reason)
      assert.same({}, db.test.journal)
    end)

    it("oublie les vieilles commandes et supporte des données abîmées", function()
      simulate("receive")
      db.test.orders.abîmée = "texte"
      db.test.journal, db.test.hidden = nil, 5
      db = ns.Store.prepare(db, now)
      assert.is_true(only() ~= nil)
      assert.same({}, db.test.journal)
      assert.same({}, db.test.hidden)
      assert.same({}, ns.Store.prepare(db, now + 61 * DAY).test.orders)
      db.test = "texte"
      assert.is_nil(ns.Store.prepare(db, now).test)
    end)

    it("garde les 100 dernières lignes du journal", function()
      for _ = 1, 130 do simulate("craft") end
      assert.equals(100, #db.test.journal)
    end)

    ---------------------------------------------------------------------------
    describe("simule", function()
      it("une commande reçue", function()
        assert.is_true(simulate("receive"))
        local order, id = only()
        assert.is_true(ns.Orders.check(id, order, now))
        assert.equals(CLIENT, order.from)
        assert.equals(ME, order.to)
        assert.equals(FLASK, order.recipeID) -- une recette que je connais
        assert.equals("client", order.matsBy)
        assert.equals(1, #ns.Orders.news(source(), now))
        assert.same({ t = now, key = "new", who = CLIENT, to = ME, recipeID = FLASK, quantity = order.quantity }, last())
      end)

      it("une commande reçue même si je n'ai pas de métier", function()
        db.characters[ME] = nil
        assert.is_true(simulate("receive"))
      end)

      it("mes commandes acceptées, fabriquées puis livrées", function()
        place(SMITH, { recipeID = BAR })
        assert.is_true(simulate("accept"))
        local order, id = only()
        assert.equals("accepted", order.status)
        assert.equals(SMITH, last().who)
        assert.is_true(simulate("craft"))
        assert.is_true(simulate("deliver"))
        order = only()
        assert.equals("delivered", order.status)
        assert.same({ 12360, 2 }, order.log[4].items[1])
        assert.same({ "status", "status", "status", "sent", "status", "received" },
          { order.log[1].kind, order.log[2].kind, order.log[3].kind, order.log[4].kind, order.log[5].kind, order.log[6].kind })
        assert.equals(ME, order.log[6].who)
        assert.is_true(ns.Orders.check(id, order, now))
      end)

      it("mon courrier de composants, que le crafteur reçoit avant de fabriquer", function()
        place(SMITH, { recipeID = BAR })
        simulate("accept")
        local _, id = only()
        assert.is_true(TestMode.noteParcel(db, id, "sent", ME, { [LOTUS] = 2 }, now + 1))
        assert.same({ t = now + 1, key = "sent", who = ME, to = SMITH, items = { [LOTUS] = 2 } }, last())
        assert.is_true(simulate("craft"))
        local order = only()
        assert.same({ "sent", "received", "status" }, { order.log[3].kind, order.log[4].kind, order.log[5].kind })
        assert.equals(SMITH, order.log[4].who)
        assert.same({ { LOTUS, 2 } }, order.log[4].items)
        assert.equals("crafted", order.status)
        assert.is_true(ns.Orders.check(id, order, now))
        assert.same({}, db.orders)
      end)

      it("ma livraison à un client fictif", function()
        simulate("receive")
        local order, id = only()
        ns.Orders.setStatus(source(), id, "accepted", now)
        ns.Orders.setStatus(source(), id, "crafted", now)
        assert.is_true(TestMode.noteParcel(db, id, "sent", ME, { [13510] = order.quantity }, now + 5))
        assert.same({ [13510] = order.quantity }, ns.Orders.parcels(only(), "sent", ME))
        assert.is_false(TestMode.noteParcel(db, "inconnue", "sent", ME, { [13510] = 1 }, now))
      end)

      it("la livraison d'un enchantement, sans courrier", function()
        place(ALCHEMIST, { recipeID = ENCHANT })
        for _, action in ipairs({ "accept", "craft", "deliver" }) do assert.is_true(simulate(action)) end
        assert.equals("delivered", only().status)
        assert.equals(4, #only().log)
      end)

      it("un refus", function()
        place(ALCHEMIST)
        assert.is_true(simulate("decline"))
        assert.equals("declined", only().status)
        assert.is_false(simulate("accept"))
      end)

      it("les composants envoyés en deux fois", function()
        simulate("receive")
        local _, id = only()
        assert.is_false(simulate("partial")) -- pas encore acceptée
        ns.Orders.setStatus(source(), id, "accepted", now)
        local count = only().quantity
        local function total(kind, who) return ns.Orders.parcels(only(), kind, who) end

        assert.is_true(simulate("partial"))
        local half = { [HERB] = 15 * count, [VIAL] = math.ceil(count / 2) }
        assert.same(half, total("sent", CLIENT))
        assert.same({}, total("received", ME))
        assert.is_true(simulate("components")) -- le courrier en route
        assert.same(half, total("received", ME))
        assert.is_true(simulate("components")) -- le reste
        local all = { [HERB] = 30 * count, [VIAL] = count }
        assert.same(all, total("sent", CLIENT))
        assert.same(all, total("received", ME))
        assert.is_false(simulate("components"))
        assert.is_false(simulate("partial"))
        assert.is_true(ns.Orders.check(id, only(), now))
      end)

      it("rien à envoyer si je fournis les composants", function()
        local id, order = ns.Orders.new({ from = CLIENT, to = ME, recipeID = FLASK, quantity = 1, matsBy = "crafter" }, now, random)
        ns.Orders.change(order, "accepted", now)
        db.test.orders[id] = order
        assert.is_false(simulate("components"))
      end)

      it("une demande ouverte reçue, puis expirée", function()
        assert.is_true(simulate("open"))
        local order, id = only()
        assert.equals("open", ns.Orders.statusAt(order, now))
        assert.is_true(ns.Orders.check(id, order, now))
        assert.is_true(simulate("expire"))
        order, id = only()
        assert.equals("expired", ns.Orders.statusAt(order, now))
        assert.is_true(ns.Orders.check(id, order, now))
        assert.is_false(simulate("expire"))
      end)

      it("une demande ouverte seulement pour une recette que je connais", function()
        ns.Store.saveRecipe(db, 1, { itemID = 9, skillLineID = 171, reagents = { { itemID = HERB, quantity = 1 } } }, "frFR", "Autre")
        for _ = 1, 20 do simulate("open") end
        for _, order in pairs(db.test.orders) do assert.equals(FLASK, order.recipeID) end
        local ALT = "Moi Deux"
        db.mine[ALT] = { scans = {} }
        ns.Store.saveCharacter(db, ALT, ns.Profile.new("MAGE"), NOW)
        TestMode.clear(db)
        now = now + 10
        assert.is_true(TestMode.simulate(db, "open", ALT, now, random)) -- mon autre personnage la connaît
        assert.equals(FLASK, only().recipeID)
        db.characters[ME].professions = {}
        for _, action in ipairs({ "open", "race" }) do
          TestMode.clear(db)
          assert.is_false(simulate(action))
          assert.same({ t = now, key = "noRecipe" }, last())
        end
      end)

      it("l'expiration de ma demande avant celle du client fictif", function()
        local mine = place(nil)
        simulate("open")
        assert.is_true(simulate("expire"))
        assert.is_nil(db.test.orders[mine])
        assert.equals(ME, last().who)
      end)

      it("deux crafteurs sur la même demande : je la perds", function()
        assert.is_true(simulate("race"))
        local order, id = only()
        assert.equals(ALCHEMIST, order.to)
        assert.equals(3, #order.log) -- ma prise reste dans le suivi
        assert.equals("late", ns.Orders.relation(source(), order, now))
        assert.is_true(ns.Orders.check(id, order, now))
        assert.equals("race", last().key)
        assert.equals(ALCHEMIST, last().who)
        assert.equals(ME, last().to)
      end)

      it("deux crafteurs, sur la demande que je viens de prendre", function()
        simulate("open")
        local _, id = only()
        assert.is_true(ns.Orders.claim(source(), id, ME, now))
        assert.is_true(simulate("race"))
        assert.equals(ALCHEMIST, only().to)
      end)

      it("deux crafteurs, sur une nouvelle demande si la mienne est déjà fabriquée", function()
        simulate("open")
        local _, id = only()
        ns.Orders.claim(source(), id, ME, now)
        ns.Orders.setStatus(source(), id, "crafted", now)
        assert.is_true(simulate("race"))
        assert.equals(ME, db.test.orders[id].to)
      end)

      it("une demande que j'ai ouverte, prise par un crafteur", function()
        place(nil, { recipeID = BAR })
        assert.is_true(simulate("accept"))
        assert.equals(SMITH, only().to) -- celui qui connaît la recette
      end)
    end)

    it("explique ce qui manque au lieu de ne rien faire", function()
      for _, action in ipairs({ "accept", "decline", "craft", "deliver", "components", "partial", "expire" }) do
        assert.is_false(simulate(action))
        assert.same({ t = now, key = "none", action = action }, last())
      end
      assert.same({}, db.test.orders)
      TestMode.setShown(db, CLIENT, false)
      assert.is_false(simulate("receive"))
      assert.same({ t = now, key = "hidden", who = CLIENT }, last())
      TestMode.setShown(db, CLIENT, true)
      TestMode.setShown(db, ALCHEMIST, false)
      TestMode.setShown(db, SMITH, false)
      assert.is_false(simulate("race"))
      assert.same({ t = now, key = "hidden", who = ALCHEMIST }, last())
      db.recipes = {}
      assert.is_false(simulate("receive"))
      assert.same({ t = now, key = "noRecipe" }, last())
    end)

    it("ne simule rien quand il est désactivé", function()
      TestMode.setActive(db, false)
      assert.is_false(simulate("receive"))
      assert.same({}, db.test.orders)
      assert.same({}, db.test.journal)
    end)
  end)
end)
