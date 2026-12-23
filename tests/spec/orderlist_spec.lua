local load = require("addon")

local NOW, DAY = 1795213500, 86400
local ME, ALT, ANA, BO = "Moi Un", "Moi Deux", "Ana Un", "Bo Deux"
local POTION, OTHER = 10, 20
local HERB, VIAL = 501, 502

describe("Onglet Commandes", function()
  local ns, db, stock, number

  local function addCharacter(name, recipeID)
    local profile = ns.Profile.new("MAGE")
    profile.guild = 11
    if recipeID then
      ns.Profile.setLevels(profile, { { skillLine = 171, name = "Alchimie", level = 300, maxLevel = 300 } }, {}, NOW)
      ns.Profile.setRecipes(profile, 171, { recipeID })
    end
    profile.signature, profile.updatedAt = ns.Signature.compute(profile), NOW
    db.characters[name] = profile
  end

  -- Commande de 2 fabrications, passée après les précédentes. steps : changements { statut, auteur }
  local function add(from, to, changes, steps)
    number = number + 1
    local fields = { from = from, to = to, recipeID = POTION, quantity = 2, matsBy = "client" }
    for key, value in pairs(changes or {}) do fields[key] = value end
    local id, order = ns.Orders.new(fields, NOW - 1000 + number * 10, function() return 1000 + number end)
    for index, step in ipairs(steps or {}) do ns.Orders.change(order, step[1], order.createdAt + index, step[2]) end
    local isOwn = db.mine[from] and to and db.mine[to]
    db[isOwn and "ownOrders" or "orders"][id] = order
    return id, order
  end
  local function send(order, items, at) ns.Orders.addParcel(order, "sent", order.from, order.to, items, at or NOW - 60) end
  local function receive(order, items, at) ns.Orders.addParcel(order, "received", order.to, nil, items, at or NOW - 30) end

  local function build(now, me)
    return ns.OrderList.build(db, me or ME, now or NOW, function(itemID) return stock[itemID] or 0 end)
  end
  local function only(now, me)
    local rows = build(now, me)
    assert.equals(1, #rows)
    return rows[1]
  end

  before_each(function()
    ns = load("Core/Signature.lua", "Core/Profile.lua", "Core/Merge.lua", "Core/Store.lua", "Core/Links.lua",
      "Core/OrderLog.lua", "Core/Orders.lua", "Core/OrderList.lua")
    db, stock, number = ns.Store.prepare(nil, NOW), {}, 0
    db.mine[ME], db.mine[ALT] = { scans = {} }, { scans = {} }
    addCharacter(ME)
    addCharacter(ALT, POTION)
    addCharacter(ANA, POTION)
    addCharacter(BO, POTION)
    ns.Store.saveRecipe(db, POTION, { itemID = 13510, skillLineID = 171,
      reagents = { { itemID = HERB, quantity = 10 }, { itemID = VIAL, quantity = 1 } } }, "frFR", "Flacon")
  end)

  describe("lignes", function()
    it("range chaque commande à son étape, la plus récente d'abord", function()
      local received = add(ANA, ME)
      local accepted = add(ANA, ALT, nil, { { "accepted" } })
      local placed = add(ME, ANA)
      local own = add(ME, ALT)
      local mine = add(ME, nil)
      local open = add(ANA, nil)
      local finished = add(ANA, ME, nil, { { "declined" } })
      add(ANA, BO) -- celle de deux autres joueurs
      add(ANA, nil, { recipeID = OTHER }) -- personne de chez moi ne la connaît
      local result = {}
      for _, row in ipairs(build()) do result[#result + 1] = { row.id, row.stage, row.role } end
      assert.same({
        { accepted, "todo", "crafter" }, { received, "todo", "crafter" },
        { own, "progress", "own" }, { placed, "progress", "client" },
        { open, "open", "candidate" }, { mine, "open", "client" },
        { finished, "finished", "crafter" },
      }, result)
    end)

    it("range dans Terminées une demande expirée ou prise trop tard", function()
      add(ME, nil)
      local row = only(NOW + 7 * DAY)
      assert.equals("expired", row.status)
      assert.equals("finished", row.stage)
      db.orders = {}
      add(ANA, nil, nil, { { "accepted", BO }, { "accepted", ALT } })
      row = only()
      assert.equals("late", row.role)
      assert.equals("finished", row.stage)
      assert.equals(BO, row.to)
    end)

    it("ne montre plus celles qui sont trop vieilles", function()
      add(ME, ANA, nil, { { "declined" } })
      assert.same({}, build(NOW + 15 * DAY))
    end)

    it("dit d'où vient une commande de test ou entre mes personnages", function()
      add(ME, ALT)
      add(ME, ANA)
      db.isTest = true
      local rows = build()
      assert.is_true(rows[1].isTest)
      assert.is_false(rows[1].isLocal)
      assert.is_true(rows[2].isLocal)
    end)

    it("compte ce qui attend quelque chose de moi", function()
      add(ANA, ME)
      add(ANA, nil)
      add(ME, ANA)
      add(ME, nil)
      add(ANA, ME, nil, { { "declined" } })
      assert.equals(2, ns.OrderList.countWaiting(build()))
    end)
  end)

  describe("filtres", function()
    local function names(filter)
      local result = {}
      for _, row in ipairs(ns.OrderList.filter(build(), filter)) do result[#result + 1] = row.heading or row.role end
      return result
    end

    it("montrent les bonnes commandes, avec les titres utiles", function()
      add(ANA, ME)
      add(ME, ANA)
      add(ME, nil)
      add(ANA, nil)
      add(ME, ALT, nil, { { "accepted" }, { "crafted" }, { "delivered", ALT } })
      add(ANA, nil, nil, { { "accepted", BO }, { "accepted", ALT } })
      assert.same({ "todo", "crafter", "progress", "client", "open", "candidate", "client", "finished", "late", "own" }, names("all"))
      assert.same({ "todo", "crafter" }, names("received"))
      assert.same({ "progress", "client", "open", "client" }, names("placed"))
      assert.same({ "open", "candidate", "client", "finished", "late" }, names("open"))
      assert.same({ "finished", "own" }, names("own"))
    end)

    it("gardent dans Ouvertes ma demande expirée, pas celle qu'un crafteur a prise", function()
      local id = add(ME, nil)
      assert.equals(2, #ns.OrderList.filter(build(NOW + 7 * DAY), "open"))
      ns.Orders.change(db.orders[id], "accepted", NOW, ANA)
      assert.same({}, ns.OrderList.filter(build(), "open"))
      assert.equals(2, #ns.OrderList.filter(build(), "placed"))
    end)
  end)

  describe("composants", function()
    it("donne requis, envoyés, reçus et à acheter", function()
      local _, order = add(ME, ANA, nil, { { "accepted" } })
      send(order, { [HERB] = 8 })
      receive(order, { [HERB] = 5 })
      stock = { [HERB] = 4 }
      local row = only()
      assert.same({
        { itemID = HERB, required = 20, sent = 8, received = 5, missing = 8 },
        { itemID = VIAL, required = 2, sent = 0, received = 0, missing = 2 },
      }, row.reagents)
      assert.same({ { itemID = HERB, quantity = 8 }, { itemID = VIAL, quantity = 2 } }, row.missing)
      assert.is_true(row.showsParcels)
      assert.same({ done = 0, total = 2 }, row.progress)
    end)

    it("compte les composants complets, sauf si rien n'a été envoyé", function()
      local _, order = add(ANA, ME, nil, { { "accepted" } })
      assert.is_nil(only().progress)
      send(order, { [VIAL] = 2 })
      receive(order, { [VIAL] = 2 })
      assert.same({ done = 1, total = 2 }, only().progress)
      ns.Orders.change(order, "crafted", NOW - 10)
      assert.is_nil(only().progress)
    end)

    it("réunit un composant demandé deux fois par la recette", function()
      db.recipes[POTION].reagents = { { itemID = HERB, quantity = 1 }, { itemID = HERB, quantity = 2 } }
      add(ME, ANA)
      assert.same({ { itemID = HERB, required = 6, sent = 0, received = 0, missing = 6 } }, only().reagents)
    end)

    it("n'a rien à acheter pour une commande que je ne fournis pas, ou déjà fabriquée", function()
      for _, case in ipairs({
        { ANA, ME }, { ME, ANA, { matsBy = "crafter" } }, { ANA, nil }, { ME, ANA, nil, { { "accepted" }, { "crafted" } } },
        { ME, ANA, nil, { { "cancelled" } } },
      }) do
        db.orders = {}
        db.orderStates[add(case[1], case[2], case[3], case[4])] = { checked = true }
        local row = only()
        assert.is_false(row.canPrepare)
        assert.is_false(row.checked) -- une ancienne coche ne compte plus
        assert.same({}, row.missing)
        assert.is_nil(row.reagents[1].missing)
      end
    end)

    it("laisse préparer mes commandes, mes demandes ouvertes et celles entre mes personnages", function()
      add(ME, ANA, { matsBy = "discuss" })
      add(ME, ANA, nil, { { "accepted" } })
      add(ME, nil)
      db.orderStates[add(ME, ALT)] = { checked = true }
      local checked = 0
      for _, row in ipairs(build()) do
        assert.is_true(row.canPrepare)
        if row.checked then checked = checked + 1 end
      end
      assert.equals(1, checked)
    end)

    it("ne compte mon stock qu'une fois pour deux commandes", function()
      local first, second = add(ME, ANA), add(ME, ANA)
      stock = { [HERB] = 25, [VIAL] = 50 }
      local missing = {}
      for _, row in ipairs(build()) do missing[row.id] = row.missing end
      assert.same({}, missing[second])
      assert.same({ { itemID = HERB, quantity = 15 } }, missing[first])
    end)

    it("ne prend pas pour moi les composants que j'ai reçus pour une commande", function()
      local _, order = add(ANA, ME, nil, { { "accepted" } })
      send(order, { [HERB] = 20 })
      receive(order, { [HERB] = 20 })
      add(ME, ANA)
      stock = { [HERB] = 23, [VIAL] = 2 }
      local function missing()
        for _, row in ipairs(build()) do
          if row.role == "client" then return row.missing end
        end
      end
      assert.same({ { itemID = HERB, quantity = 17 } }, missing())
      ns.Orders.change(order, "crafted", NOW - 5) -- ils ont servi : mon stock est vraiment à moi
      assert.same({}, missing())
    end)

    it("ne cache les colonnes d'envoi que si elles n'ont pas de sens", function()
      add(ME, ANA)
      assert.is_false(only().showsParcels) -- pas encore acceptée
      db.orders = {}
      add(ME, ANA, { matsBy = "crafter" }, { { "accepted" } })
      assert.is_false(only().showsParcels)
    end)

    it("supporte une recette que ce PC ne connaît pas encore", function()
      add(ME, ANA, { recipeID = 77 }, { { "accepted" } })
      local row = only()
      assert.same({}, row.reagents)
      assert.same({}, row.missing)
      assert.equals("wait_craft", ns.OrderList.history(row, NOW)[3].key)
    end)
  end)

  describe("frise", function()
    local function steps(now)
      local texts = {}
      for index, step in ipairs(ns.OrderList.steps(only(now))) do texts[index] = step.key .. " " .. step.state end
      return table.concat(texts, ", ")
    end

    it("suit la commande du début à la fin", function()
      local _, order = add(ME, ANA)
      assert.equals("asked done, accepted current, reagents todo, crafted todo, delivered todo", steps())
      ns.Orders.change(order, "accepted", NOW - 90)
      assert.equals("asked done, accepted done, reagents current, crafted todo, delivered todo", steps())
      send(order, { [HERB] = 20, [VIAL] = 2 })
      assert.equals("asked done, accepted done, reagents current, crafted todo, delivered todo", steps())
      receive(order, { [HERB] = 20, [VIAL] = 2 })
      assert.equals("asked done, accepted done, reagents done, crafted current, delivered todo", steps())
      ns.Orders.change(order, "crafted", NOW - 20)
      assert.equals("asked done, accepted done, reagents done, crafted done, delivered current", steps())
      ns.Orders.change(order, "delivered", NOW - 10, ME)
      assert.equals("asked done, accepted done, reagents done, crafted done, delivered done", steps())
    end)

    it("n'a pas d'étape Composants si le crafteur les fournit", function()
      add(ME, ANA, { matsBy = "crafter" }, { { "accepted" } })
      assert.equals("asked done, accepted done, crafted current, delivered todo", steps())
    end)

    it("s'arrête où la commande s'est arrêtée", function()
      add(ME, ANA, nil, { { "accepted" }, { "cancelled" } })
      assert.equals("asked done, accepted done, reagents todo, crafted todo, delivered todo", steps())
      db.orders = {}
      add(ME, nil)
      assert.equals("asked done, accepted todo, reagents todo, crafted todo, delivered todo", steps(NOW + 7 * DAY))
    end)
  end)

  describe("suivi", function()
    -- Une ligne par événement : clé, auteur, puis objets
    local function lines(now, me)
      local result = {}
      for _, line in ipairs(ns.OrderList.history(only(now, me), now or NOW)) do
        local text = line.key .. (line.who and " " .. line.who or "")
        for _, item in ipairs(line.items or {}) do text = text .. " " .. item[1] .. "x" .. item[2] end
        result[#result + 1] = text .. (line.isPending and " en route" or "")
      end
      return result
    end

    it("raconte les courriers et dit ce que le client doit encore envoyer", function()
      local _, order = add(ME, ANA, nil, { { "accepted" } })
      send(order, { [HERB] = 5 }, NOW - 100)
      receive(order, { [HERB] = 5 }, NOW - 90)
      send(order, { [HERB] = 5, [VIAL] = 1 }, NOW - 80)
      assert.same({ "new " .. ME, "accepted " .. ANA, "sent " .. ME .. " 501x5", "received " .. ANA .. " 501x5",
        "sent " .. ME .. " 501x5 502x1 en route", "wait_send_me " .. ME .. " 501x10 502x1" }, lines())
    end)

    it("dit au crafteur ce qui manque, puis que tout est là", function()
      local _, order = add(ANA, ME)
      assert.equals("wait_answer_me " .. ME, lines()[2])
      ns.Orders.change(order, "accepted", NOW - 90)
      assert.equals("wait_send " .. ANA .. " 501x20 502x2", lines()[3])
      send(order, { [HERB] = 20, [VIAL] = 2 })
      assert.equals("wait_mail_me " .. ME, lines()[4])
      receive(order, { [HERB] = 20, [VIAL] = 2 })
      assert.equals("wait_craft_me " .. ME, lines()[5])
      ns.Orders.change(order, "crafted", NOW - 9)
      assert.equals("wait_deliver_me " .. ME, lines()[6])
      ns.Orders.change(order, "delivered", NOW - 8, ANA)
      assert.equals("confirmed " .. ANA, lines()[6])
      assert.equals(6, #lines())
    end)

    it("dit au client ce que le crafteur doit faire", function()
      local _, order = add(ME, ANA)
      assert.equals("wait_answer " .. ANA, lines()[2])
      ns.Orders.change(order, "accepted", NOW - 90)
      send(order, { [HERB] = 20, [VIAL] = 2 })
      assert.equals("wait_mail " .. ANA, lines()[4])
      receive(order, { [HERB] = 20, [VIAL] = 2 })
      assert.equals("wait_craft " .. ANA, lines()[5])
      ns.Orders.change(order, "crafted", NOW - 9)
      assert.equals("wait_deliver " .. ANA, lines()[6])
    end)

    it("ne demande rien au client si le crafteur fournit, et rappelle d'en discuter sinon", function()
      add(ME, ANA, { matsBy = "crafter" }, { { "accepted" } })
      assert.equals("wait_craft " .. ANA, lines()[3])
      db.orders = {}
      add(ME, ANA, { matsBy = "discuss" }, { { "accepted" } })
      assert.equals("wait_discuss " .. ANA, lines()[3])
      db.orders = {}
      add(ANA, ME, { matsBy = "discuss" }, { { "accepted" } })
      assert.equals("wait_discuss " .. ANA, lines()[3])
    end)

    it("nomme le bon personnage pour une commande entre les miens", function()
      local _, order = add(ME, ALT)
      assert.equals("wait_answer " .. ALT, lines()[2])
      ns.Orders.change(order, "accepted", NOW - 90)
      assert.equals("wait_send " .. ME .. " 501x20 502x2", lines()[3])
    end)

    it("dit quand une demande ouverte expire, puis qu'elle a expiré", function()
      local _, order = add(ME, nil)
      local history = ns.OrderList.history(only(), NOW)
      assert.same({ key = "wait_taker", at = order.createdAt + 7 * DAY }, history[2])
      assert.same({ "open " .. ME, "expired" }, lines(NOW + 7 * DAY))
      assert.equals(order.createdAt + 7 * DAY, ns.OrderList.history(only(NOW + 8 * DAY), NOW + 8 * DAY)[2].t)
    end)

    it("dit qui a pris une demande, sans la suite pour celui qui arrive trop tard", function()
      local _, order = add(ANA, nil, nil, { { "accepted", BO }, { "accepted", ALT } })
      send(order, { [HERB] = 20 })
      ns.Orders.change(order, "crafted", NOW - 9)
      assert.same({ "open " .. ANA, "claimed " .. BO, "alsoClaimed " .. ALT }, lines())
    end)

    it("cache au crafteur et au client les prises trop tardives, sauf leur ligne", function()
      add(ME, nil, nil, { { "accepted", BO }, { "accepted", ANA }, { "crafted", BO } })
      assert.same({ "open " .. ME, "claimed " .. BO, "alsoClaimed " .. ANA, "crafted " .. BO, "wait_deliver " .. BO }, lines())
    end)

    it("dit un refus, un abandon et une livraison sans auteur connu", function()
      add(ANA, ME, nil, { { "declined" } })
      assert.same({ "new " .. ANA, "declined " .. ME }, lines())
      db.orders = {}
      add(ANA, ME, nil, { { "accepted" }, { "declined" } })
      assert.equals("abandoned " .. ME, lines()[3])
      db.orders = {}
      local _, order = add(ANA, ME)
      ns.Orders.change(order, "delivered", NOW - 5)
      order.log[2].who = nil
      order.signature = ns.Orders.sign(order)
      assert.same({ "new " .. ANA, "delivered" }, lines())
    end)
  end)
end)
