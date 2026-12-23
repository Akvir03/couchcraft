local load = require("addon")

local ALCHEMY = 171
local NOW = 1795213500

describe("Store", function()
  local ns, Store, db

  local function profileWith(recipes)
    local profile = ns.Profile.new("MAGE")
    ns.Profile.setLevels(profile, { { skillLine = ALCHEMY, name = "Alchimie", level = 285, maxLevel = 300 } }, {}, NOW)
    ns.Profile.setRecipes(profile, ALCHEMY, recipes)
    return profile
  end

  before_each(function()
    ns = load("Core/Signature.lua", "Core/Profile.lua", "Core/Store.lua", "Core/OrderLog.lua", "Core/Orders.lua")
    Store = ns.Store
    db = Store.prepare(nil, NOW)
  end)

  describe("prepare", function()
    it("crée une base vide et numérotée", function()
      assert.equals(2, db.version)
      assert.same({}, db.ownOrders)
      assert.same({}, db.characters)
      assert.same({}, db.recipes)
      assert.same({}, db.orders)
      assert.same({}, db.linkRequests)
      assert.is_false(db.options.externalSync)
      assert.is_false(db.options.noExternal)
    end)

    it("garde la fenêtre enregistrée par le prototype", function()
      local saved = Store.prepare({ version = 1, window = { width = 900, tab = "members" } }, NOW)
      assert.equals(900, saved.window.width)
      assert.equals("members", saved.window.tab)
      assert.equals(588, saved.window.height)
      assert.same({}, saved.characters)
    end)

    describe("depuis la version 1", function()
      local ANA, BO = "Ana Un", "Bo Deux"
      local ID = ANA .. ":" .. NOW .. ":4821"

      -- Commande telle que la version 1 l'enregistrait
      local function upgrade(status, changes)
        local order = { from = ANA, to = BO, recipeID = 13510, quantity = 5, matsBy = "client", note = "Merci",
          status = status, createdAt = NOW, updatedAt = status == "new" and NOW or NOW + 60 }
        for key, value in pairs(changes or {}) do order[key] = value end
        order.signature = ns.Signature.hash(table.concat({ order.from, order.to, order.recipeID, order.quantity,
          order.matsBy, order.status, order.createdAt, tostring(order.note) }, "|"))
        local states = { [ID] = { told = order.signature, checked = true, written = order.signature .. "@" .. order.updatedAt } }
        local saved = Store.prepare({ version = 1, orders = { [ID] = order }, orderStates = states,
          mine = { [ANA] = { scans = {} } } }, NOW + 3600)
        return saved.orders[ID], saved
      end

      it("reconstruit le suivi de chaque commande", function()
        local authors = { accepted = BO, declined = BO, crafted = BO, cancelled = ANA, delivered = false }
        for status, author in pairs(authors) do
          local order, saved = upgrade(status)
          assert.equals(2, saved.version)
          assert.same({
            { t = NOW, who = ANA, kind = "status", status = "new" },
            { t = NOW + 60, who = author or nil, kind = "status", status = status },
          }, order.log)
          assert.equals(status, order.status)
          assert.equals(NOW + 60, order.updatedAt)
          assert.equals("Merci", order.note)
        end
        assert.same({ { t = NOW, who = ANA, kind = "status", status = "new" } }, (upgrade("new")).log)
      end)

      it("ne refait pas les annonces et garde ce que ce PC savait", function()
        local order, saved = upgrade("accepted")
        assert.same({}, ns.Orders.news(saved, NOW + 3600))
        assert.is_true(saved.orderStates[ID].checked)
        assert.equals(order.signature .. "@" .. order.updatedAt, saved.orderStates[ID].written)
      end)

      it("annonce encore ce qui ne l'avait pas été", function()
        local _, saved = upgrade("accepted")
        saved.orderStates[ID].told = nil
        assert.equals(1, #ns.Orders.news(saved, NOW + 3600))
      end)

      it("retire une commande abîmée sans s'arrêter", function()
        assert.is_nil((upgrade("accepted", { quantity = 0 })))
        local saved = Store.prepare({ version = 1, orders = { a = "texte", b = {}, c = { from = 5, to = {}, status = "new" } } }, NOW)
        assert.same({}, saved.orders)
      end)

      it("ne touche ni aux fiches, ni aux options", function()
        Store.saveCharacter(db, ANA, profileWith({ 1 }), NOW)
        local signature = db.characters[ANA].signature
        db.version, db.ownOrders, db.options.cleanupDays = 1, nil, 15
        local again = Store.prepare(db, NOW)
        assert.equals(signature, again.characters[ANA].signature)
        assert.equals(15, again.options.cleanupDays)
      end)

      it("ne recommence pas au chargement suivant", function()
        local order, saved = upgrade("crafted")
        local signature = order.signature
        assert.equals(signature, Store.prepare(saved, NOW + 3601).orders[ID].signature)
      end)
    end)

    it("garde les options choisies", function()
      db.options.cleanupDays = 15
      db.options.shareCommunities[42] = true
      local again = Store.prepare(db, NOW)
      assert.equals(15, again.options.cleanupDays)
      assert.is_true(again.options.shareCommunities[42])
    end)

    it("retire une fiche abîmée sans toucher aux autres", function()
      Store.saveCharacter(db, "Ana Un", profileWith({ 1 }), NOW)
      db.characters["Bob Deux"] = { class = "ROGUE" }
      local again = Store.prepare(db, NOW)
      assert.is_true(again.characters["Ana Un"] ~= nil)
      assert.is_nil(again.characters["Bob Deux"])
    end)

    it("ne partage pas les réglages par défaut entre deux bases", function()
      db.options.shareCommunities[42] = true
      assert.same({}, Store.prepare(nil, NOW).options.shareCommunities)
    end)
  end)

  describe("saveCharacter", function()
    it("enregistre la fiche avec sa date et sa signature", function()
      assert.is_true(Store.saveCharacter(db, "Ana Un", profileWith({ 1 }), NOW))
      local saved = db.characters["Ana Un"]
      assert.equals(NOW, saved.updatedAt)
      assert.equals(ns.Signature.compute(saved), saved.signature)
      assert.is_true(ns.Profile.check(saved, NOW))
    end)

    it("ne change ni la date ni la fiche quand rien n'a changé", function()
      Store.saveCharacter(db, "Ana Un", profileWith({ 1, 2 }), NOW)
      local before = db.characters["Ana Un"]
      assert.is_false(Store.saveCharacter(db, "Ana Un", profileWith({ 2, 1 }), NOW + 500))
      assert.equals(before, db.characters["Ana Un"])
      assert.equals(NOW, before.updatedAt)
    end)

    it("change la date quand une recette est apprise", function()
      Store.saveCharacter(db, "Ana Un", profileWith({ 1 }), NOW)
      assert.is_true(Store.saveCharacter(db, "Ana Un", profileWith({ 1, 2 }), NOW + 500))
      assert.equals(NOW + 500, db.characters["Ana Un"].updatedAt)
    end)

    it("avance toujours la date, même pour deux changements dans la même seconde", function()
      Store.saveCharacter(db, "Ana Un", profileWith({ 1 }), NOW)
      Store.saveCharacter(db, "Ana Un", profileWith({ 1, 2 }), NOW)
      assert.equals(NOW + 1, db.characters["Ana Un"].updatedAt)
    end)
  end)

  describe("copyCharacter", function()
    it("donne une copie : la modifier ne touche pas à la base", function()
      Store.saveCharacter(db, "Ana Un", profileWith({ 1 }), NOW)
      local copy = Store.copyCharacter(db, "Ana Un")
      copy.professions[ALCHEMY].recipes[1] = 99
      assert.same({ 1 }, db.characters["Ana Un"].professions[ALCHEMY].recipes)
    end)

    it("ne renvoie rien pour un personnage inconnu", function()
      assert.is_nil(Store.copyCharacter(db, "Ana Un"))
    end)
  end)

  describe("saveRecipe", function()
    local flask
    before_each(function()
      flask = { itemID = 13510, skillLineID = ALCHEMY, reagents = { { itemID = 8846, quantity = 30 } } }
    end)

    it("enregistre l'objet, le métier, les composants et le nom dans la langue du client", function()
      assert.is_true(Store.saveRecipe(db, 17635, flask, "frFR", "Flacon des Titans"))
      assert.same({
        itemID = 13510, skillLineID = ALCHEMY, reagents = { { itemID = 8846, quantity = 30 } },
        names = { frFR = "Flacon des Titans" },
      }, db.recipes[17635])
    end)

    it("ajoute une langue sans perdre les autres", function()
      Store.saveRecipe(db, 17635, flask, "frFR", "Flacon des Titans")
      assert.is_true(Store.saveRecipe(db, 17635, flask, "enUS", "Flask of the Titans"))
      assert.same({ frFR = "Flacon des Titans", enUS = "Flask of the Titans" }, db.recipes[17635].names)
    end)

    it("ne signale rien quand la recette est déjà connue à l'identique", function()
      Store.saveRecipe(db, 17635, flask, "frFR", "Flacon des Titans")
      assert.is_false(Store.saveRecipe(db, 17635, flask, "frFR", "Flacon des Titans"))
    end)

    it("met à jour des composants modifiés par le jeu", function()
      Store.saveRecipe(db, 17635, flask, "frFR", "Flacon des Titans")
      local changed = { itemID = 13510, skillLineID = ALCHEMY, reagents = { { itemID = 8846, quantity = 20 } } }
      assert.is_true(Store.saveRecipe(db, 17635, changed, "frFR", "Flacon des Titans"))
      assert.equals(20, db.recipes[17635].reagents[1].quantity)
    end)
  end)

  describe("resetOptions", function()
    it("remet les réglages d'origine et annule le retrait sur mes fiches", function()
      Store.saveCharacter(db, "Ana Un", profileWith({ 1 }), NOW)
      db.mine["Ana Un"] = {}
      Store.setNoExternal(db, true, NOW + 10)
      db.options.cleanupDays = 15
      Store.resetOptions(db, NOW + 20)
      assert.equals(60, db.options.cleanupDays)
      assert.is_false(db.characters["Ana Un"].noExternal)
      assert.equals(NOW + 20, db.characters["Ana Un"].updatedAt)
    end)
  end)

  describe("setNoExternal", function()
    it("s'applique à tous mes personnages, et à eux seuls", function()
      for _, name in ipairs({ "Ana Un", "Bob Deux", "Cid Trois" }) do
        Store.saveCharacter(db, name, profileWith({ 1 }), NOW)
      end
      db.mine["Ana Un"], db.mine["Bob Deux"] = {}, {}
      Store.setNoExternal(db, true, NOW + 10)
      assert.is_true(db.options.noExternal)
      assert.is_true(db.characters["Ana Un"].noExternal)
      assert.equals(NOW + 10, db.characters["Bob Deux"].updatedAt)
      assert.is_false(db.characters["Cid Trois"].noExternal)
      assert.equals(NOW, db.characters["Cid Trois"].updatedAt)
    end)
  end)
end)
