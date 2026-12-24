local load = require("addon")
local newGame = require("game")
local newMailbox = require("mailbox")

local ME, ALT, ANA = "Moi Un", "Reroll Un", "Ana Un"
local CLIENT, SMITH = "Test – Client", "Test – Forgeron"
local FLASK, TITANS, HERB, VIAL = 17635, 13510, 501, 502

describe("Boîte aux lettres", function()
  local game, mail, ns, chat, panel, real, seed

  local function arrive(from, to, ...)
    seed = seed + 1
    local fields = { from = from, to = to, recipeID = FLASK, quantity = 2, matsBy = "client" }
    local id, order = ns.Orders.new(fields, game.now - 1000 + seed, function() return 4000 + seed end)
    for index, status in ipairs({ ... }) do ns.Orders.change(order, status, order.createdAt + index) end
    ns.db[ns.db.mine[from] and ns.db.mine[to] and "ownOrders" or "orders"][id] = order
    return id, order
  end

  local function attached()
    local items = {}
    for index = 1, 12 do
      local _, itemID, _, count = GetSendMailItem(index)
      if itemID then items[#items + 1] = { itemID, count } end
    end
    return items
  end
  local function fields()
    return { SendMailNameEditBox:GetText(), SendMailSubjectEditBox:GetText(), SendMailBodyEditBox:GetText() }
  end
  local function prepare(id)
    ns.Mailbox.prepare(id)
    game.wait(5)
  end
  local function send()
    mail.clickSend()
    game.wait(1)
  end
  local function said(text) return #chat > 0 and chat[#chat]:find(text, 1, true) ~= nil end
  local function parcels(order, kind, who) return ns.Orders.parcels(order, kind, who) end
  -- Un courrier arrivé d'un autre joueur
  local function receive(id, sender, items, changes)
    local one = { sender = sender, subject = ns.Parcels.subject(id, "2 × Flacon des Titans"), items = {} }
    for slot, item in pairs(items) do one.items[slot] = { itemID = item[1], count = item[2] } end
    for key, value in pairs(changes or {}) do one[key] = value end
    mail.inbox[#mail.inbox + 1] = one
    return #mail.inbox
  end

  before_each(function()
    game = newGame()
    mail = newMailbox(game)
    ns = load("Locales/frFR.lua", "Core/Language.lua", "Core/Text.lua", "Core/Signature.lua", "Core/Profile.lua", "Core/Merge.lua", "Core/Store.lua",
      "Core/OrderLog.lua", "Core/Orders.lua", "Core/OrderList.lua", "Core/Parcels.lua", "Core/TestMode.lua",
      "Game/OrderBook.lua", "Game/Mailbox.lua")
    ns.Language.use("frFR")
    ns.db, ns.me, seed = ns.Store.prepare(nil, game.now), ME, 0
    ns.db.mine[ME], ns.db.mine[ALT] = { scans = {} }, { scans = {} }
    ns.Store.saveRecipe(ns.db, FLASK, { itemID = TITANS, skillLineID = 171,
      reagents = { { itemID = HERB, quantity = 30 }, { itemID = VIAL, quantity = 1 } } }, "frFR", "Flacon des Titans")
    chat, panel, real = {}, {}, 0
    ns.print = function(text) chat[#chat + 1] = text end
    ns.dataChanged = function() real = real + 1 end
    ns.refreshSoon = function() end
    ns.Window = { isShown = function() return false end }
    ns.MailPanel = {
      open = function() panel[#panel + 1] = "open" end, close = function() panel[#panel + 1] = "close" end,
      refresh = function() panel.refreshed = (panel.refreshed or 0) + 1 end,
    }
    ns.Items = { name = function(itemID) return ({ [HERB] = "Sansam", [VIAL] = "Fiole", [TITANS] = "Flacon" })[itemID] end }
    ns.RecipeBook = { yield = function() return 1, 1 end }
    C_Item.GetItemCount = function(itemID, withBank) return mail.count(itemID, withBank) end
    ns.Mailbox.start()
    mail.open()
  end)

  describe("préparer", function()
    it("remplit le destinataire, l'objet, le message et joint les piles entières", function()
      local id = arrive(ME, ANA, "accepted")
      mail.put(1, HERB, 40)
      mail.put(2, VIAL, 2)
      mail.put(3, HERB, 20)
      prepare(id)
      assert.same({ { HERB, 40 }, { HERB, 20 }, { VIAL, 2 } }, attached())
      assert.same({ ANA, "CouchCraft : 2 × Flacon des Titans #4001",
        "Composants pour ma commande de 2 × Flacon des Titans : 60 × Sansam, 2 × Fiole. Il ne manque plus rien !" }, fields())
      assert.equals(2, mail.tab)
      assert.equals("prepared", ns.Mailbox.state(id))
      assert.same({}, mail.sent) -- c'est le joueur qui envoie
    end)

    it("joint la quantité exacte d'une pile trop grosse, par une case vide", function()
      local id = arrive(ME, ANA, "accepted")
      mail.put(1, HERB, 200)
      mail.put(2, VIAL, 20)
      prepare(id)
      assert.same({ { HERB, 60 }, { VIAL, 2 } }, attached())
      assert.equals(200, mail.count(HERB))
      assert.equals("prepared", ns.Mailbox.state(id))
    end)

    it("joint ce qu'il y a et annonce la suite dans le message", function()
      local id = arrive(ME, ANA, "accepted")
      mail.put(1, HERB, 48)
      prepare(id)
      assert.same({ { HERB, 48 } }, attached())
      assert.equals("Composants pour ma commande de 2 × Flacon des Titans : 48 × Sansam. Le reste suivra : 12 × Sansam, 2 × Fiole.",
        fields()[3])
    end)

    it("si le jeu ne sépare pas la pile, dit quoi faire à la main, puis joint la pile séparée", function()
      local id = arrive(ANA, ME, "accepted", "crafted")
      mail.refuseSplit = true
      mail.put(3, TITANS, 5)
      prepare(id)
      assert.is_nil(ns.Mailbox.state(id))
      assert.is_false(ns.Mailbox.isBusy())
      assert.same({ "", "", "" }, fields())
      assert.is_true(said("prends 2 × Flacon"))
      mail.put(3, TITANS, 3)
      mail.put(4, TITANS, 2)
      prepare(id)
      assert.equals("prepared", ns.Mailbox.state(id))
      assert.same({ { TITANS, 2 } }, attached())
    end)

    it("attend une pile verrouillée un instant", function()
      local id = arrive(ANA, ME, "accepted", "crafted")
      local stack = mail.put(3, TITANS, 10, { isLocked = true })
      ns.Mailbox.prepare(id)
      game.wait(1)
      assert.equals("preparing", ns.Mailbox.state(id))
      stack.isLocked = false
      game.wait(5)
      assert.equals("prepared", ns.Mailbox.state(id))
      assert.same({ { TITANS, 2 } }, attached())
    end)

    it("si le jeu garde la pile verrouillée, dit laquelle et quoi faire", function()
      local id = arrive(ANA, ME, "accepted", "crafted")
      mail.put(3, TITANS, 10, { isLocked = true })
      prepare(id)
      assert.is_nil(ns.Mailbox.state(id))
      assert.is_false(ns.Mailbox.isBusy())
      assert.same({ "", "", "" }, fields())
      assert.is_true(said("verrouillée : Flacon"))
      assert.is_true(said("/reload"))
    end)

    it("se passe d'une pile verrouillée si les autres suffisent", function()
      local id = arrive(ANA, ME, "accepted", "crafted")
      mail.put(3, TITANS, 2, { isLocked = true }) -- tombe juste, mais inutilisable
      mail.put(4, TITANS, 10)
      prepare(id)
      assert.equals("prepared", ns.Mailbox.state(id))
      assert.same({ { TITANS, 2 } }, attached())
      assert.equals(8, mail.bags[0][4].count)
    end)

    it("ne joint pas une partie des composants quand le reste est verrouillé", function()
      local id = arrive(ME, ANA, "accepted")
      mail.put(1, HERB, 60)
      mail.put(2, VIAL, 2, { isLocked = true })
      prepare(id)
      assert.is_nil(ns.Mailbox.state(id))
      assert.same({}, attached())
      assert.is_true(said("verrouillée : Fiole"))
    end)

    it("sans case vide, joint les piles entières et prévient", function()
      local id = arrive(ME, ANA, "accepted")
      mail.sizes[0] = 2
      mail.put(1, HERB, 60)
      mail.put(2, VIAL, 20)
      prepare(id)
      assert.same({ { HERB, 60 } }, attached())
      assert.is_true(said("Libère une case"))
      assert.equals("prepared", ns.Mailbox.state(id))
    end)

    it("sans case vide et sans pile qui tombe juste, ne remplit rien", function()
      local id = arrive(ME, ANA, "accepted")
      mail.sizes[0] = 1
      mail.put(1, HERB, 200)
      prepare(id)
      assert.same({}, attached())
      assert.same({ "", "", "" }, fields())
      assert.is_true(said("Libère une case"))
      assert.is_nil(ns.Mailbox.state(id))
    end)

    it("ne pose rien dans un sac spécial ou le sac à composants", function()
      local id = arrive(ME, ANA, "accepted")
      mail.sizes = { [0] = 2, [1] = 10, [5] = 10 }
      mail.families[1] = 64
      mail.put(1, HERB, 200)
      mail.put(2, VIAL, 2)
      prepare(id)
      assert.same({ { VIAL, 2 } }, attached())
      assert.is_nil(mail.bags[1])
      assert.is_nil(mail.bags[5])
    end)

    it("prend dans tous les sacs, jamais un objet lié", function()
      local id = arrive(ANA, ME, "accepted", "crafted")
      mail.sizes = { [0] = 16, [5] = 10 }
      mail.put(1, TITANS, 1, { isBound = true })
      mail.put(4, TITANS, 1, { bag = 5 })
      assert.equals(1, ns.Mailbox.list()[1].missing[1].quantity)
      prepare(id)
      assert.same({ { TITANS, 1 } }, attached())
      assert.equals("Voici ta commande : 1 × Flacon. Le reste suivra : 1 × Flacon.", fields()[3])
    end)

    it("remplace le courrier déjà préparé pour une autre commande", function()
      local first, second = arrive(ME, ANA, "accepted"), (arrive(ME, ALT, "accepted"))
      mail.put(1, HERB, 60)
      mail.put(2, VIAL, 2)
      prepare(first)
      prepare(second)
      assert.same({ { HERB, 60 }, { VIAL, 2 } }, attached())
      assert.equals(ALT, fields()[1])
      assert.is_nil(ns.Mailbox.state(first))
      assert.equals("prepared", ns.Mailbox.state(second))
    end)

    it("ne remplit pas le destinataire si le jeu n'a pas joint ce qu'il faut", function()
      local id = arrive(ME, ANA, "accepted")
      mail.put(1, HERB, 60)
      mail.ignoreAttach = true
      ns.Mailbox.prepare(id)
      assert.equals("preparing", ns.Mailbox.state(id))
      game.wait(10)
      assert.same({ "", "", "" }, fields())
      assert.is_nil(ns.Mailbox.state(id))
      assert.is_true(said("Réessaie"))
      mail.ignoreAttach = false
      prepare(id)
      assert.equals("prepared", ns.Mailbox.state(id))
    end)

    it("s'arrête si la boîte aux lettres se ferme", function()
      local id = arrive(ME, ANA, "accepted")
      mail.put(1, HERB, 200)
      ns.Mailbox.prepare(id)
      mail.close()
      game.wait(10)
      assert.same({}, attached())
      assert.same({ "", "", "" }, fields())
      assert.is_nil(ns.Mailbox.state(id))
    end)

    it("un seul courrier à la fois, et rien pour une commande qui n'attend plus d'envoi", function()
      local id, other = arrive(ME, ANA, "accepted"), (arrive(ME, ALT, "accepted"))
      mail.put(1, HERB, 200)
      ns.Mailbox.prepare(id)
      ns.Mailbox.prepare(other)
      game.wait(5)
      assert.equals(ANA, fields()[1])
      ns.Orders.setStatus(ns.db, other, "cancelled", game.now)
      prepare(other)
      assert.is_nil(ns.Mailbox.state(other))
      assert.equals(ANA, fields()[1])
    end)

    it("n'est plus marqué préparé si le joueur retire un objet", function()
      local id = arrive(ME, ANA, "accepted")
      mail.put(1, HERB, 60)
      mail.put(2, VIAL, 2)
      prepare(id)
      ClickSendMailItemButton(1, true)
      assert.is_nil(ns.Mailbox.state(id))
    end)
  end)

  describe("envoyer", function()
    it("note ce qui est vraiment parti, une fois l'envoi réussi", function()
      local id, order = arrive(ME, ANA, "accepted")
      mail.put(1, HERB, 60)
      mail.put(2, VIAL, 2)
      prepare(id)
      ClickSendMailItemButton(2, true) -- le joueur retire les fioles
      mail.clickSend()
      assert.same({}, parcels(order, "sent", ME)) -- pas encore parti
      game.wait(1)
      assert.same({ [HERB] = 60 }, parcels(order, "sent", ME))
      assert.equals(ANA, order.log[3].to)
      assert.equals("accepted", order.status)
      assert.equals(1, real)
      assert.is_true(said("60 × Sansam"))
      assert.is_true(ns.Orders.check(id, order, math.ceil(game.now)))
      assert.same({ { itemID = VIAL, quantity = 2, available = 2 } }, ns.Mailbox.list()[1].items)
    end)

    it("plus de 12 piles : un courrier par clic, jusqu'au dernier", function()
      local id, order = arrive(ME, ANA, "accepted")
      for slot = 1, 15 do mail.put(slot, HERB, 4) end
      mail.put(16, VIAL, 2)
      prepare(id)
      assert.equals(12, #attached())
      send()
      assert.same({ [HERB] = 48 }, parcels(order, "sent", ME))
      prepare(id)
      send()
      assert.same({ [HERB] = 60, [VIAL] = 2 }, parcels(order, "sent", ME))
      assert.same({}, ns.Mailbox.list())
      assert.equals(2, #mail.sent)
    end)

    it("ne note rien si le jeu refuse l'envoi", function()
      local id, order = arrive(ME, ANA, "accepted")
      mail.put(1, HERB, 60)
      prepare(id)
      mail.refuseSend = true
      send()
      game.fire("MAIL_SEND_SUCCESS") -- le succès d'un autre courrier
      assert.same({}, parcels(order, "sent", ME))
      mail.refuseSend = false
      send()
      assert.same({ [HERB] = 60 }, parcels(order, "sent", ME))
    end)

    it("ne note rien pour un courrier écrit à la main, ou envoyé à quelqu'un d'autre", function()
      local id, order = arrive(ME, ANA, "accepted")
      mail.put(1, HERB, 60)
      prepare(id)
      SendMailNameEditBox:SetText("Bo Deux")
      send()
      assert.same({}, parcels(order, "sent", ME))
      mail.put(1, HERB, 60)
      prepare(id)
      SendMailSubjectEditBox:SetText("Bonjour")
      send()
      assert.same({}, parcels(order, "sent", ME))
      assert.equals(0, real)
    end)

    it("marque la commande livrée après l'envoi de la livraison complète", function()
      local id, order = arrive(ANA, ME, "accepted", "crafted")
      mail.put(1, TITANS, 1)
      prepare(id)
      send()
      assert.equals("crafted", order.status) -- il en manque un
      mail.put(1, TITANS, 1)
      prepare(id)
      send()
      assert.equals("delivered", order.status)
      assert.equals(ME, order.log[#order.log].who)
      assert.same({ [TITANS] = 2 }, parcels(order, "sent", ME))
      assert.is_true(ns.Orders.check(id, order, math.ceil(game.now)))
    end)

    it("ne la marque pas livrée si la case est décochée", function()
      ns.db.options.mailDelivered = false
      local id, order = arrive(ANA, ME, "accepted", "crafted")
      mail.put(1, TITANS, 2)
      prepare(id)
      send()
      assert.equals("crafted", order.status)
      assert.same({}, ns.Mailbox.list())
    end)

    it("entre deux de mes personnages, note celui qui envoie", function()
      local id, order = arrive(ALT, ME, "accepted", "crafted")
      mail.put(1, TITANS, 2)
      prepare(id)
      send()
      assert.same({ [TITANS] = 2 }, parcels(order, "sent", ME))
      assert.equals("delivered", order.status)
      assert.equals(ME, order.log[#order.log].who)
    end)
  end)

  describe("recevoir", function()
    it("note les objets pris un par un, en une seule ligne", function()
      local id, order = arrive(ANA, ME, "accepted")
      receive(id, ANA, { { HERB, 40 }, { HERB, 20 }, { VIAL, 2 } })
      for slot = 1, 3 do
        TakeInboxItem(1, slot)
        game.wait(0.6)
      end
      assert.same({}, parcels(order, "received", ME)) -- on attend la fin
      game.wait(3)
      assert.same({ [HERB] = 60, [VIAL] = 2 }, parcels(order, "received", ME))
      assert.equals(3, #order.log)
      assert.equals(1, real)
      assert.is_true(said("60 × Sansam"))
      assert.is_true(ns.Orders.check(id, order, math.ceil(game.now)))
    end)

    it("note les objets pris d'un coup avec Maj-clic", function()
      local id, order = arrive(ANA, ME, "accepted")
      receive(id, ANA, { { HERB, 60 }, { VIAL, 2 } })
      AutoLootMailItem(1)
      game.wait(5)
      assert.same({ [HERB] = 60, [VIAL] = 2 }, parcels(order, "received", ME))
    end)

    it("note aussi quand le courrier vidé disparaît de la boîte", function()
      local id, order = arrive(ANA, ME, "accepted")
      receive(id, ANA, { { HERB, 60 } }, { vanishes = true })
      receive(id, ANA, { [2] = { VIAL, 2 } }, { vanishes = true })
      TakeInboxItem(1, 1)
      game.wait(1)
      TakeInboxItem(1, 2)
      game.wait(5)
      assert.same({ [HERB] = 60, [VIAL] = 2 }, parcels(order, "received", ME))
    end)

    it("ne note pas ce que le jeu a refusé, ni deux fois un double clic", function()
      local id, order = arrive(ANA, ME, "accepted")
      receive(id, ANA, { { HERB, 60 }, { VIAL, 2 } })
      mail.failNextTake = true -- sacs pleins
      TakeInboxItem(1, 1)
      game.wait(5)
      assert.same({}, parcels(order, "received", ME))
      TakeInboxItem(1, 2)
      TakeInboxItem(1, 2)
      game.wait(5)
      assert.same({ [VIAL] = 2 }, parcels(order, "received", ME))
      assert.equals(3, #order.log)
    end)

    it("oublie une prise restée sans réponse", function()
      local id, order = arrive(ANA, ME, "accepted")
      receive(id, ANA, { { HERB, 60 } })
      local original = C_Timer.After
      C_Timer.After = function() end -- le serveur ne répond pas
      TakeInboxItem(1, 1)
      C_Timer.After = original
      game.wait(60)
      game.fire("MAIL_INBOX_UPDATE")
      mail.inbox = {} -- renvoyé ou supprimé plus tard
      game.fire("MAIL_INBOX_UPDATE")
      game.wait(5)
      assert.same({}, parcels(order, "received", ME))
    end)

    it("ignore un courrier ordinaire, un autre expéditeur et un courrier renvoyé", function()
      local id, order = arrive(ANA, ME, "accepted")
      receive(id, "Bo Deux", { { HERB, 60 } })
      receive(id, ANA, { { HERB, 60 } }, { returned = true })
      receive(id, ANA, { { HERB, 60 } }, { subject = "Bonjour" })
      for index = 1, 3 do
        TakeInboxItem(index, 1)
        game.wait(3)
      end
      assert.same({}, parcels(order, "received", ME))
      assert.equals(0, real)
    end)

    it("n'attend pas si la boîte se ferme ou si le joueur se déconnecte", function()
      local id, order = arrive(ANA, ME, "accepted")
      receive(id, ANA, { { HERB, 60 }, { VIAL, 2 } })
      TakeInboxItem(1, 1)
      game.wait(0.6)
      mail.close()
      assert.same({ [HERB] = 60 }, parcels(order, "received", ME))
      mail.open()
      TakeInboxItem(1, 2)
      game.wait(0.6)
      game.fire("PLAYER_LOGOUT")
      assert.same({ [HERB] = 60, [VIAL] = 2 }, parcels(order, "received", ME))
    end)

    it("note la livraison d'une commande déjà livrée", function()
      local id, order = arrive(ME, ANA, "accepted", "crafted", "delivered")
      receive(id, ANA, { { TITANS, 2 } })
      TakeInboxItem(1, 1)
      game.wait(5)
      assert.same({ [TITANS] = 2 }, parcels(order, "received", ME))
      assert.equals("delivered", order.status)
    end)
  end)

  describe("mode test", function()
    local function testOrder(from, to, ...)
      local view = ns.TestMode.view(ns.db)
      local id, order = ns.Orders.new({ from = from, to = to, recipeID = FLASK, quantity = 2, matsBy = "client" },
        game.now - 100, math.random)
      for index, status in ipairs({ ... }) do ns.Orders.change(order, status, order.createdAt + index) end
      view.orders[id] = order
      return id
    end
    local function orderOf(id) return ns.TestMode.view(ns.db).orders[id] end

    before_each(function()
      ns.db.test = { active = true, orders = {}, states = {}, hidden = {}, journal = {} }
    end)

    it("simule l'envoi sans toucher au vrai courrier ni aux sacs", function()
      local id = testOrder(ME, SMITH, "accepted")
      SendMailNameEditBox:SetText("Quelqu'un")
      ns.Mailbox.prepare(id)
      assert.same({ [HERB] = 60, [VIAL] = 2 }, parcels(orderOf(id), "sent", ME))
      assert.same({ "Quelqu'un", "", "" }, fields())
      assert.equals(1, mail.tab)
      assert.equals(0, real) -- la synchro n'en sait rien
      assert.is_true(said("Envoi simulé"))
      assert.same({}, ns.Mailbox.list())
      game.wait(5)
      assert.same({}, mail.sent)
      assert.same({}, ns.db.orders)
    end)

    it("simule aussi la livraison, marquée livrée", function()
      local id = testOrder(CLIENT, ME, "accepted", "crafted")
      ns.Mailbox.prepare(id)
      assert.same({ [TITANS] = 2 }, parcels(orderOf(id), "sent", ME))
      assert.equals("delivered", orderOf(id).status)
    end)
  end)

  describe("panneau", function()
    it("s'ouvre et se ferme avec la boîte", function()
      mail.close()
      assert.same({ "open", "close" }, { panel[1], panel[2] })
      assert.is_false(ns.Mailbox.isOpen())
    end)

    it("suit les sacs seulement quand la boîte est ouverte", function()
      local before = panel.refreshed or 0
      game.fire("BAG_UPDATE_DELAYED")
      assert.equals(before + 1, panel.refreshed)
      mail.close()
      before = panel.refreshed
      game.fire("BAG_UPDATE_DELAYED")
      assert.equals(before, panel.refreshed)
    end)
  end)
end)
