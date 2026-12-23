local load = require("addon")

local NOW = 1795213500
local ME, ALT, ANA, BO = "Moi Un", "Reroll Un", "Ana Un", "Bo Deux"
local FLASK, ARROWS, ENCHANT = 17635, 3275, 20034 -- recettes
local TITANS, ARROW = 13510, 3030                 -- objets fabriqués
local HERB, VIAL = 501, 502

describe("Courriers à préparer", function()
  local ns, Parcels, db, bags, bank, yields, seed

  -- Une commande déjà arrivée ici. steps : statuts et courriers, dans l'ordre
  local function arrive(from, to, changes, ...)
    seed = seed + 1
    local fields = { from = from, to = to, recipeID = FLASK, quantity = 2, matsBy = "client" }
    for key, value in pairs(changes or {}) do fields[key] = value end
    local id, order = ns.Orders.new(fields, NOW - 1000 + seed, function() return 4000 + seed end)
    for index, step in ipairs({ ... }) do
      if type(step) == "string" then
        ns.Orders.change(order, step, order.createdAt + index)
      else
        ns.Orders.addParcel(order, "sent", step.who, step.to, step.items, order.createdAt + index)
      end
    end
    local isOwn = db.mine[from] and db.mine[to]
    db[isOwn and "ownOrders" or "orders"][id] = order
    return id, order
  end

  local function list(me)
    return Parcels.list(db, me or ME, NOW, {
      count = function(itemID) return bags[itemID] or 0 end,
      countAll = function(itemID) return (bags[itemID] or 0) + (bank[itemID] or 0) end,
      yield = function(recipeID) return yields[recipeID] or 1 end,
    })
  end

  before_each(function()
    ns = load("Core/Signature.lua", "Core/Profile.lua", "Core/Merge.lua", "Core/Store.lua", "Core/OrderLog.lua",
      "Core/Orders.lua", "Core/OrderList.lua", "Core/Parcels.lua")
    Parcels = ns.Parcels
    db, bags, bank, yields, seed = ns.Store.prepare(nil, NOW), {}, {}, {}, 0
    db.mine[ME], db.mine[ALT] = { scans = {} }, { scans = {} }
    ns.Store.saveRecipe(db, FLASK, { itemID = TITANS, skillLineID = 171,
      reagents = { { itemID = HERB, quantity = 30 }, { itemID = VIAL, quantity = 1 } } }, "frFR", "Flacon")
    ns.Store.saveRecipe(db, ARROWS, { itemID = ARROW, skillLineID = 164, reagents = {} }, "frFR", "Flèches")
    ns.Store.saveRecipe(db, ENCHANT, { skillLineID = 333, reagents = { { itemID = VIAL, quantity = 1 } } }, "frFR", "Enchantement")
  end)

  describe("ce qu'il reste à envoyer", function()
    it("le client envoie les composants d'une commande acceptée", function()
      bags = { [HERB] = 200, [VIAL] = 200 }
      local id = arrive(ME, ANA, nil, "accepted")
      local rows = list()
      assert.equals(1, #rows)
      assert.equals(id, rows[1].id)
      assert.equals("reagents", rows[1].kind)
      assert.equals(ANA, rows[1].to)
      assert.equals(FLASK, rows[1].recipeID)
      assert.equals(2, rows[1].quantity)
      assert.same({ { itemID = HERB, quantity = 60, available = 60 }, { itemID = VIAL, quantity = 2, available = 2 } }, rows[1].items)
      assert.same({}, rows[1].missing)
      assert.is_true(rows[1].canPrepare)
      assert.is_false(rows[1].isRest)
    end)

    it("rien avant l'acceptation, ni quand le crafteur fournit", function()
      arrive(ME, ANA)
      arrive(ME, ANA, { matsBy = "crafter" }, "accepted")
      assert.same({}, list())
    end)

    it("à voir ensemble : proposé, mais signalé", function()
      arrive(ME, ANA, { matsBy = "discuss" }, "accepted")
      assert.is_true(list()[1].isDiscussed)
    end)

    it("le crafteur livre l'objet fabriqué", function()
      bags = { [TITANS] = 2 }
      arrive(ANA, ME, nil, "accepted", "crafted")
      local rows = list()
      assert.equals("delivery", rows[1].kind)
      assert.equals(ANA, rows[1].to)
      assert.same({ { itemID = TITANS, quantity = 2, available = 2 } }, rows[1].items)
    end)

    it("la quantité compte les fabrications : une recette peut donner plusieurs objets", function()
      yields[ARROWS] = 200
      arrive(ANA, ME, { recipeID = ARROWS, quantity = 3 }, "accepted", "crafted")
      assert.equals(600, list()[1].items[1].quantity)
    end)

    it("un enchantement ne s'envoie pas, ses composants si", function()
      arrive(ANA, ME, { recipeID = ENCHANT }, "accepted", "crafted")
      assert.same({}, list())
      arrive(ME, ANA, { recipeID = ENCHANT }, "accepted")
      assert.equals("reagents", list()[1].kind)
    end)

    it("rien pour une recette inconnue de ce PC, ni pour une commande terminée", function()
      arrive(ME, ANA, { recipeID = 999 }, "accepted")
      arrive(ANA, ME, { recipeID = 999 }, "accepted", "crafted")
      arrive(ANA, ME, nil, "accepted", "crafted", "delivered")
      arrive(ME, ANA, nil, "accepted", "cancelled")
      assert.same({}, list())
    end)

    it("seulement ce que le personnage connecté doit envoyer", function()
      arrive(ALT, ANA, nil, "accepted")
      arrive(ME, ALT, nil, "accepted")
      arrive(BO, ANA, nil, "accepted")
      assert.equals(1, #list(ME))
      assert.equals(ALT, list(ME)[1].to)
      assert.equals(1, #list(ALT))
      assert.equals(ANA, list(ALT)[1].to)
    end)

    it("ce qui est déjà parti ne compte plus", function()
      bags = { [HERB] = 200 }
      arrive(ME, ANA, nil, "accepted", { who = ME, to = ANA, items = { [HERB] = 40, [VIAL] = 2 } })
      local row = list()[1]
      assert.same({ { itemID = HERB, quantity = 20, available = 20 } }, row.items)
      assert.is_true(row.isRest)
      arrive(ANA, ME, nil, "accepted", "crafted", { who = ME, to = ANA, items = { [TITANS] = 2 } })
      assert.equals(1, #list())
    end)

    it("la commande la plus ancienne d'abord", function()
      local first = arrive(ME, ANA, nil, "accepted")
      local second = arrive(BO, ME, nil, "accepted", "crafted")
      local rows = list()
      assert.equals(first, rows[1].id)
      assert.equals(second, rows[2].id)
    end)
  end)

  describe("ce qu'il y a dans les sacs", function()
    it("dit ce qui manque, et laisse préparer le reste", function()
      bags = { [HERB] = 48, [VIAL] = 5 }
      arrive(ME, ANA, nil, "accepted")
      local row = list()[1]
      assert.equals(48, row.items[1].available)
      assert.same({ { itemID = HERB, quantity = 12 } }, row.missing)
      assert.is_true(row.canPrepare)
      assert.is_true(row.isRest)
    end)

    it("rien dans les sacs : rien à préparer, même si la banque est pleine", function()
      bank = { [HERB] = 200, [VIAL] = 200 }
      arrive(ME, ANA, nil, "accepted")
      local row = list()[1]
      assert.is_false(row.canPrepare)
      assert.is_false(row.isRest)
      assert.equals(2, #row.missing)
    end)

    it("les composants reçus d'un client ne sont pas à moi", function()
      bags = { [HERB] = 60, [VIAL] = 2 }
      local _, received = arrive(BO, ME, nil, "accepted")
      ns.Orders.addParcel(received, "received", ME, nil, { [HERB] = 60 }, NOW - 5)
      arrive(ME, ANA, nil, "accepted")
      local row = list()[1]
      assert.equals(0, row.items[1].available)
      assert.equals(2, row.items[2].available)
      bank = { [HERB] = 60 } -- ceux du client peuvent être en banque
      assert.equals(60, list()[1].items[1].available)
    end)
  end)

  describe("numéro et objet du courrier", function()
    it("porte la commande et son numéro", function()
      local id = arrive(ME, ANA, nil, "accepted")
      assert.equals("CouchCraft : 2 × Flacon des Titans #4001", Parcels.subject(id, "2 × Flacon des Titans"))
    end)

    it("tient dans la limite du jeu sans perdre le numéro ni couper une lettre", function()
      local id = arrive(ME, ANA, nil, "accepted")
      for length = 30, 60 do
        local subject = Parcels.subject(id, ("é"):rep(length))
        assert.is_true(#subject <= 64)
        assert.is_true(subject:find("#4001$") ~= nil)
        assert.is_nil(subject:find("\195…", 1, true))
      end
    end)

    it("retrouve la commande par son numéro et ses deux joueurs", function()
      local id = arrive(ANA, ME, nil, "accepted")
      local own = arrive(ME, ALT, nil, "accepted")
      assert.equals(id, (Parcels.find(db, Parcels.subject(id, "2 × Flacon"), ME, ANA)))
      assert.equals(own, (Parcels.find(db, Parcels.subject(own, "2 × Flacon"), ALT, ME)))
      assert.equals(own, (Parcels.find(db, Parcels.subject(own, "2 × Flacon"), ME, ALT)))
    end)

    it("ne reconnaît ni un autre joueur, ni un autre numéro, ni un courrier ordinaire", function()
      local id = arrive(ANA, ME, nil, "accepted")
      assert.is_nil(Parcels.find(db, Parcels.subject(id, "2 × Flacon"), ME, BO))
      assert.is_nil(Parcels.find(db, Parcels.subject(id, "2 × Flacon"), ALT, ANA))
      assert.is_nil(Parcels.find(db, "CouchCraft : 2 × Flacon #9999", ME, ANA))
      assert.is_nil(Parcels.find(db, "Bonjour #4001", ME, ANA))
      assert.is_nil(Parcels.find(db, "CouchCraft", ME, ANA))
      assert.is_nil(Parcels.find(db, nil, ME, ANA))
    end)

    it("même numéro deux fois entre les mêmes joueurs : la plus récente", function()
      arrive(ANA, ME, nil, "accepted")
      seed = seed + 9999
      local id, order = ns.Orders.new({ from = ANA, to = ME, recipeID = FLASK, quantity = 1, matsBy = "client" }, NOW - 5,
        function() return 4001 end)
      db.orders[id] = order
      assert.equals(id, (Parcels.find(db, "CouchCraft : x #4001", ME, ANA)))
    end)

    it("coupe un texte trop long sans casser une lettre", function()
      assert.equals("abc", Parcels.cut("abc", 3))
      assert.equals("a…", Parcels.cut("abcdef", 4))
      assert.equals("é…", Parcels.cut("ééééé", 6))
    end)
  end)

  describe("choix des piles", function()
    -- Chaque pile : { itemID, quantité }, rangée dans la case du même rang
    local function pick(stacks, items, freeSlots)
      local all = {}
      for slot, stack in ipairs(stacks) do all[slot] = { bag = 0, slot = slot, itemID = stack[1], count = stack[2] } end
      local picks, needsSlot = Parcels.pick(all, items, freeSlots or 5)
      local short = {}
      for index, one in ipairs(picks) do short[index] = { one.slot, one.count, one.isPart or nil } end
      return short, needsSlot, picks
    end
    local function want(...)
      local items = {}
      for index, item in ipairs({ ... }) do items[index] = { itemID = item[1], quantity = item[2] } end
      return items
    end

    it("prend les piles entières qui tombent juste", function()
      local picks, needsSlot = pick({ { HERB, 10 }, { HERB, 20 }, { VIAL, 5 }, { HERB, 20 } }, want({ HERB, 50 }, { VIAL, 5 }))
      assert.same({ { 2, 20 }, { 4, 20 }, { 1, 10 }, { 3, 5 } }, picks)
      assert.is_false(needsSlot)
    end)

    it("complète avec une partie de la plus petite pile qui suffit", function()
      assert.same({ { 1, 20 }, { 3, 5, true } }, (pick({ { HERB, 20 }, { HERB, 18 }, { HERB, 12 } }, want({ HERB, 25 }))))
    end)

    it("ne prend jamais plus que demandé, ni un autre objet", function()
      assert.same({ { 1, 3, true } }, (pick({ { HERB, 20 }, { VIAL, 3 } }, want({ HERB, 3 }))))
    end)

    it("prend ce qu'il y a s'il n'y a pas assez", function()
      assert.same({ { 1, 4 } }, (pick({ { HERB, 4 } }, want({ HERB, 30 }, { VIAL, 1 }))))
      assert.same({}, (pick({}, want({ HERB, 30 }))))
    end)

    it("sans case vide, laisse la partie de pile et le dit", function()
      local picks, needsSlot = pick({ { HERB, 20 }, { HERB, 20 } }, want({ HERB, 25 }), 0)
      assert.same({ { 1, 20 } }, picks)
      assert.is_true(needsSlot)
    end)

    it("une case vide par partie de pile", function()
      local picks, needsSlot = pick({ { HERB, 20 }, { VIAL, 20 } }, want({ HERB, 5 }, { VIAL, 5 }), 1)
      assert.same({ { 1, 5, true } }, picks)
      assert.is_true(needsSlot)
    end)

    it("12 pièces au plus par courrier : la suite sera pour le prochain", function()
      local stacks = {}
      for slot = 1, 15 do stacks[slot] = { HERB, 20 } end
      local picks, needsSlot = pick(stacks, want({ HERB, 290 }))
      assert.equals(12, #picks)
      assert.is_false(needsSlot)
    end)
  end)
end)
