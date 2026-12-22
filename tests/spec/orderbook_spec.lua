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
    ns = load("Locales/frFR.lua", "Core/Signature.lua", "Core/Profile.lua", "Core/Merge.lua", "Core/Store.lua",
      "Core/Orders.lua", "Game/OrderBook.lua")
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

  it("suit les sacs seulement quand la fenêtre est ouverte", function()
    shown = false
    game.fire("BAG_UPDATE_DELAYED")
    assert.equals(0, changes)
    shown = true
    game.fire("BAG_UPDATE_DELAYED")
    assert.equals(1, changes)
  end)
end)
