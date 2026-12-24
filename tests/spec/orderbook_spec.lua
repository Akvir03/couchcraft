local load = require("addon")
local newGame = require("game")

local GUILD, TITANS = 11, 13510
local ME, ANA = "Moi Un", "Ana Un"

describe("OrderBook", function()
  local game, ns, chat, sounds, changes, shown

  local function addCharacter(name, guild)
    local profile = ns.Profile.new("MAGE")
    profile.guild = guild
    profile.signature, profile.updatedAt = ns.Signature.compute(profile), game.now
    ns.db.characters[name] = profile
  end

  local function arrive(from, to, status)
    local id, order = ns.Orders.new({ from = from, to = to, recipeID = TITANS, quantity = 5, matsBy = "client" },
      game.now, math.random)
    if status then ns.Orders.change(order, status, game.now) end
    ns.db.orders[id] = order
    return id
  end

  before_each(function()
    game = newGame()
    ns = load("Locales/frFR.lua", "Core/Language.lua", "Core/Signature.lua", "Core/Profile.lua", "Core/Merge.lua", "Core/Store.lua",
      "Core/OrderLog.lua", "Core/Orders.lua", "Core/TestMode.lua", "Game/OrderBook.lua")
    ns.Language.use("frFR")
    ns.db, ns.me = ns.Store.prepare(nil, game.now), ME
    ns.db.mine[ME] = { scans = {} }
    addCharacter(ME, GUILD)
    addCharacter(ANA, GUILD)
    ns.Store.saveRecipe(ns.db, TITANS, { itemID = TITANS, skillLineID = 171, reagents = {} }, "frFR", "Flacon des Titans")
    chat, sounds, changes, shown = {}, {}, 0, true
    ns.print = function(text) chat[#chat + 1] = text end
    ns.dataChanged = function() changes = changes + 1 end
    ns.refreshSoon = function() changes = changes + 1 end
    ns.Window = { isShown = function() return shown end }
    SOUNDKIT = { AUCTION_WINDOW_OPEN = 5274 }
    PlaySound = function(sound) sounds[#sounds + 1] = sound end
    ns.OrderBook.start()
  end)

  it("passe une commande au nom du personnage connecté et le confirme", function()
    assert.is_true(ns.OrderBook.place({ to = ANA, recipeID = TITANS, quantity = 5, matsBy = "client", note = "Merci" }))
    local _, order = next(ns.db.orders)
    assert.equals(ME, order.from)
    assert.equals("Merci", order.note)
    assert.equals(1, changes)
    assert.equals(1, #chat)
    assert.is_true(chat[1]:find("Ana Un : 5 × Flacon des Titans", 1, true) ~= nil)
  end)

  it("explique pourquoi une commande ne peut pas partir", function()
    addCharacter(ANA, nil)
    assert.is_false(ns.OrderBook.place({ to = ANA, recipeID = TITANS, quantity = 5, matsBy = "client" }))
    assert.same({}, ns.db.orders)
    assert.equals(0, changes)
    assert.is_true(chat[1]:find("aucun groupe", 1, true) ~= nil)
  end)

  it("annonce une nouvelle commande au crafteur, avec un son, une seule fois", function()
    arrive(ANA, ME)
    ns.OrderBook.announce()
    ns.OrderBook.announce()
    assert.same({ "Nouvelle commande de Ana Un : 5 × Flacon des Titans" }, chat)
    assert.same({ 5274 }, sounds)
  end)

  it("ne joue le son qu'une fois pour plusieurs commandes", function()
    arrive(ANA, ME)
    arrive("Bo Deux", ME)
    ns.OrderBook.announce()
    assert.equals(2, #chat)
    assert.equals(1, #sounds)
  end)

  it("annonce au client chaque réponse, sans son", function()
    for _, status in ipairs({ "accepted", "declined", "crafted", "delivered" }) do
      arrive(ME, ANA, status)
      ns.OrderBook.announce()
    end
    assert.equals(4, #chat)
    for _, line in ipairs(chat) do assert.is_nil(line:find("ORDER_NEWS", 1, true)) end
    assert.same({}, sounds)
  end)

  it("respecte les options, sans tout annoncer quand on les remet", function()
    ns.db.options.notifyChat, ns.db.options.notifySound = false, false
    arrive(ANA, ME)
    ns.OrderBook.announce()
    ns.db.options.notifyChat, ns.db.options.notifySound = true, true
    ns.OrderBook.announce()
    assert.same({}, chat)
    assert.same({}, sounds)
  end)

  it("attend la fin du combat", function()
    game.combat = true
    arrive(ANA, ME)
    ns.OrderBook.announce()
    assert.same({}, chat)
    game.combat = false
    game.fire("PLAYER_REGEN_ENABLED")
    assert.equals(1, #chat)
  end)

  it("annonce à la connexion ce qui est arrivé juste avant de partir", function()
    arrive(ANA, ME)
    assert.same({}, chat)
    game.wait(10)
    assert.equals(1, #chat)
  end)

  it("nomme une recette que ce PC ne connaît pas encore", function()
    ns.db.recipes = {}
    C_Spell = { GetSpellName = function(id) return "Sort " .. id end }
    arrive(ANA, ME)
    ns.OrderBook.announce()
    assert.is_true(chat[1]:find("Sort 13510", 1, true) ~= nil)
  end)

  it("change un statut permis et refuse les autres", function()
    local id = arrive(ANA, ME)
    ns.OrderBook.setStatus(id, "crafted")
    assert.equals("new", ns.db.orders[id].status)
    ns.OrderBook.setStatus(id, "accepted")
    assert.equals("accepted", ns.db.orders[id].status)
    ns.OrderBook.announce()
    assert.same({}, chat)
  end)

  it("dit qu'une commande à un autre de mes personnages reste sur ce PC", function()
    ns.db.mine["Moi Deux"] = { scans = {} }
    addCharacter("Moi Deux", GUILD)
    assert.is_true(ns.OrderBook.place({ to = "Moi Deux", recipeID = TITANS, quantity = 1, matsBy = "client" }))
    assert.is_true(next(ns.db.ownOrders) ~= nil and next(ns.db.orders) == nil)
    assert.is_true(chat[1]:find("reste sur ce PC", 1, true) ~= nil)
    assert.is_nil(chat[1]:find("synchro", 1, true))
  end)

  describe("demande ouverte", function()
    local BO = "Bo Deux"

    local function learn(name)
      local profile = ns.db.characters[name]
      ns.Profile.setLevels(profile, { { skillLine = 171, name = "Alchimie", level = 300, maxLevel = 300 } }, {}, game.now)
      ns.Profile.setRecipes(profile, 171, { TITANS })
    end
    local function has(text, part) return text:find(part, 1, true) ~= nil end

    it("part à tous et le confirme sans nommer de crafteur", function()
      assert.is_true(ns.OrderBook.place({ recipeID = TITANS, quantity = 5, matsBy = "client" }))
      local _, order = next(ns.db.orders)
      assert.equals("open", order.status)
      assert.equals(1, changes)
      assert.is_true(has(chat[1], "5 × Flacon des Titans"))
      assert.is_nil(chat[1]:find("nil", 1, true))
    end)

    it("explique qu'aucun groupe n'est coché", function()
      addCharacter(ME, nil)
      assert.is_false(ns.OrderBook.place({ recipeID = TITANS, quantity = 5, matsBy = "client" }))
      assert.is_true(has(chat[1], "aucun groupe"))
    end)

    it("s'annonce dans la discussion à qui connaît la recette, sans son", function()
      arrive(ANA, nil)
      ns.OrderBook.announce()
      assert.same({}, chat)
      learn(ME)
      ns.OrderBook.announce()
      ns.OrderBook.announce()
      assert.equals(1, #chat)
      assert.is_true(has(chat[1], "Ana Un") and has(chat[1], "5 × Flacon des Titans"))
      assert.same({}, sounds)
    end)

    it("se prend avec mon personnage qui connaît la recette", function()
      local ALT = "Moi Deux"
      ns.db.mine[ALT] = { scans = {} }
      addCharacter(ALT, GUILD)
      learn(ALT)
      local id = arrive(ANA, nil)
      assert.is_true(ns.OrderBook.claim(id))
      assert.equals(ALT, ns.db.orders[id].to)
      assert.equals(1, changes)
      assert.is_true(has(chat[1], ALT))
      assert.is_false(ns.OrderBook.claim(id))
      assert.is_true(has(chat[2], "plus disponible"))
      assert.equals(2, changes) -- l'affichage doit montrer que la demande est partie
    end)

    it("prévient celui qui l'a prise trop tard, et le client à l'expiration", function()
      learn(ME)
      local id = arrive(ANA, nil)
      local other = ns.Orders.copy(ns.db.orders[id])
      game.wait(20)
      chat = {}
      ns.OrderBook.claim(id)
      ns.Orders.change(other, "accepted", game.now - 5, BO)
      ns.Orders.absorb(ns.db, id, other, game.now)
      ns.OrderBook.announce()
      assert.equals(2, #chat)
      assert.is_true(has(chat[2], BO) and has(chat[2], "avant toi"))
      ns.OrderBook.place({ recipeID = TITANS, quantity = 1, matsBy = "client" })
      game.wait(7 * 86400)
      chat = {}
      ns.OrderBook.announce()
      assert.equals(1, #chat)
      assert.is_true(has(chat[1], "1 × Flacon des Titans"))
      assert.is_nil(chat[1]:find("nil", 1, true))
    end)
  end)

  describe("mode test", function()
    local SMITH, CLIENT = "Test – Forgeron", "Test – Client"
    local refreshes

    before_each(function()
      refreshes = 0
      ns.refreshSoon = function() refreshes = refreshes + 1 end
      ns.db.test = { active = true }
      ns.TestMode.prepare(ns.db)
    end)

    local function order(to)
      return ns.OrderBook.place({ to = to, recipeID = TITANS, quantity = 5, matsBy = "client" })
    end
    local function receive()
      ns.TestMode.simulate(ns.db, "receive", ME, game.now, math.random)
      return (next(ns.db.test.orders))
    end

    it("garde ici une commande passée à un personnage fictif", function()
      assert.is_true(order(SMITH))
      assert.same({}, ns.db.orders)
      assert.is_true(next(ns.db.test.orders) ~= nil)
      assert.is_true(chat[1]:find("reste sur ce PC", 1, true) ~= nil)
      assert.is_nil(chat[1]:find("synchro", 1, true))
      assert.equals(0, changes) -- la synchro n'est pas prévenue
      assert.equals(1, refreshes)
    end)

    it("laisse partir une vraie commande", function()
      assert.is_true(order(ANA))
      assert.is_true(next(ns.db.orders) ~= nil)
      assert.same({}, ns.db.test.orders)
      assert.equals(1, changes)
    end)

    it("garde ici une demande à tous, même en guilde", function()
      assert.is_true(order(nil))
      assert.same({}, ns.db.orders)
      assert.equals("open", select(2, next(ns.db.test.orders)).status)
      assert.equals(0, changes)
      assert.is_true(chat[1]:find("reste sur ce PC", 1, true) ~= nil)
      ns.TestMode.setActive(ns.db, false)
      assert.is_true(order(nil))
      assert.is_true(next(ns.db.orders) ~= nil)
    end)

    it("prend une demande de test sans prévenir la synchro", function()
      ns.db.recipes[TITANS].reagents = { { itemID = 501, quantity = 1 } }
      ns.Profile.setLevels(ns.db.characters[ME], { { skillLine = 171, name = "Alchimie", level = 300, maxLevel = 300 } }, {}, game.now)
      ns.Profile.setRecipes(ns.db.characters[ME], 171, { TITANS })
      ns.TestMode.simulate(ns.db, "open", ME, game.now, math.random)
      local id = next(ns.db.test.orders)
      assert.is_true(ns.OrderBook.claim(id))
      assert.equals(ME, ns.db.test.orders[id].to)
      assert.equals(0, changes)
      assert.equals(1, refreshes)
    end)

    it("refuse un personnage fictif une fois désactivé", function()
      ns.TestMode.setActive(ns.db, false)
      assert.is_false(order(SMITH))
      assert.same({}, ns.db.orders)
      assert.same({}, ns.db.test.orders)
    end)

    it("change le statut et la coche d'une commande de test sans toucher aux vraies", function()
      ns.db.recipes[TITANS].reagents = { { itemID = 501, quantity = 1 } }
      local id = receive()
      ns.OrderBook.setStatus(id, "accepted")
      assert.equals("accepted", ns.db.test.orders[id].status)
      assert.equals(0, changes)
      ns.OrderBook.setChecked(id, true)
      assert.is_true(ns.db.test.states[id].checked)
      assert.same({}, ns.db.orderStates)
    end)

    it("annonce une commande de test comme une vraie, une seule fois", function()
      ns.db.recipes[TITANS].reagents = { { itemID = 501, quantity = 1 } }
      receive()
      ns.OrderBook.announce()
      ns.OrderBook.announce()
      assert.equals(1, #chat)
      assert.is_true(chat[1]:find("Nouvelle commande de " .. CLIENT, 1, true) ~= nil)
      assert.equals(1, #sounds)
    end)

    it("n'annonce rien de ses données une fois désactivé", function()
      ns.db.recipes[TITANS].reagents = { { itemID = 501, quantity = 1 } }
      receive()
      ns.TestMode.setActive(ns.db, false)
      ns.OrderBook.announce()
      assert.same({}, chat)
    end)
  end)

  describe("liste de courses", function()
    local HERB, VIAL = 501, 502
    local lists, accepted

    local function send(...)
      ns.OrderBook.sendShopping({ { missing = { ... } } })
    end

    before_each(function()
      lists, accepted = {}, true
      game.items = { [HERB] = { name = "Lotus noir", loaded = true }, [VIAL] = { name = "Fiole", loaded = true } }
      ns.AuctionPrices = {
        isSoldByVendor = function(itemID) return itemID == VIAL end,
        createList = function(name, terms) lists[#lists + 1] = { name, terms } return accepted end,
      }
    end)

    it("part dans Auctionator, et rappelle ce qui s'achète chez un marchand", function()
      send({ itemID = HERB, quantity = 3 }, { itemID = VIAL, quantity = 5 })
      assert.same({ { "CouchCraft", { { name = "Lotus noir", quantity = 3 } } } }, lists)
      assert.equals(2, #chat)
      assert.is_true(chat[1]:find("1 composant", 1, true) ~= nil)
      assert.equals("À acheter chez un marchand : 5 × Fiole", chat[2])
    end)

    it("attend le nom d'un objet que le jeu n'a pas encore chargé, une seule fois", function()
      game.items[HERB].loaded = false
      send({ itemID = HERB, quantity = 3 })
      send({ itemID = HERB, quantity = 4 }) -- deuxième clic pendant l'attente
      assert.same({}, lists)
      game.wait(3)
      assert.same({ { "CouchCraft", { { name = "Lotus noir", quantity = 4 } } } }, lists)
    end)

    it("prévient si un nom n'arrive jamais, sans toucher à la liste", function()
      game.items[HERB] = { missing = true }
      send({ itemID = HERB, quantity = 3 })
      game.wait(30)
      assert.same({}, lists)
      assert.equals(1, #chat)
    end)

    it("vide l'ancienne liste quand il n'y a plus rien à acheter", function()
      send()
      assert.same({ { "CouchCraft", {} } }, lists)
      assert.is_true(chat[1]:find("Rien à acheter", 1, true) ~= nil)
    end)

    it("prévient si Auctionator refuse la liste", function()
      accepted = false
      send({ itemID = HERB, quantity = 3 })
      assert.equals(1, #chat)
      assert.is_nil(chat[1]:find("mise à jour", 1, true))
    end)
  end)

  it("suit les sacs seulement quand la fenêtre est ouverte", function()
    shown = false
    game.fire("BAG_UPDATE_DELAYED")
    assert.equals(0, changes)
    shown = true
    game.fire("BAG_UPDATE_DELAYED")
    assert.equals(1, changes)
  end)
end)
