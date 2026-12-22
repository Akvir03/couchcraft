local load = require("addon")
local newGame = require("game")

local ALCHEMY = 171
local HERB, VIAL, LOTUS = 501, 502, 503

describe("Catalog.unitPrice", function()
  local unitPrice = load("Core/Catalog.lua").Catalog.unitPrice

  it("prend le moins cher entre le marchand et l'Hôtel des ventes", function()
    assert.equals(20, unitPrice(20, 50, 0))
    assert.equals(20, unitPrice(50, 20, 0))
  end)

  it("se contente du seul prix connu", function()
    assert.equals(20, unitPrice(20, nil, nil))
    assert.equals(50, unitPrice(nil, 50, 3))
    assert.is_nil(unitPrice(nil, nil, nil))
  end)

  it("ignore un prix de l'Hôtel des ventes de plus de 21 jours ou sans date", function()
    assert.equals(50, unitPrice(nil, 50, 21))
    assert.is_nil(unitPrice(nil, 50, 22))
    assert.is_nil(unitPrice(nil, 50, nil))
    assert.equals(90, unitPrice(90, 50, 22))
  end)
end)

describe("Catalog.cost", function()
  local cost = load("Core/Catalog.lua").Catalog.cost
  local reagents = { { itemID = HERB, quantity = 3 }, { itemID = LOTUS, quantity = 1 } }

  local function result(...)
    local total, isPartial = cost(...)
    return { total or "inconnu", isPartial }
  end

  it("additionne tous les composants", function()
    assert.same({ 560, false }, result(reagents, { [HERB] = 20, [LOTUS] = 500 }))
  end)

  it("est partiel s'il manque un prix", function()
    assert.same({ 60, true }, result(reagents, { [HERB] = 20 }))
  end)

  it("est inconnu sans aucun prix ou sans composant connu", function()
    assert.same({ "inconnu", false }, result(reagents, {}))
    assert.same({ "inconnu", false }, result({}, { [HERB] = 20 }))
  end)

  it("arrondit au cuivre un prix de marchand vendu par lot", function()
    assert.same({ 13, false }, result({ { itemID = VIAL, quantity = 5 } }, { [VIAL] = 2.5 }))
  end)
end)

describe("Tri du catalogue par coût", function()
  local function order(descending)
    local ns = load("Core/Text.lua", "Core/Catalog.lua")
    local data = { recipes = {}, prices = { [HERB] = 10 }, members = { { name = "Ana Un", groups = {}, professions = {
      { skillLine = ALCHEMY, level = 1, recipes = { 1, 2, 3, 4 } },
    } } } }
    local function add(id, ...)
      data.recipes[id] = { skillLine = ALCHEMY, reagents = { ... } }
    end
    add(1, { itemID = LOTUS, quantity = 1 })                                   -- inconnu
    add(2, { itemID = HERB, quantity = 1 }, { itemID = LOTUS, quantity = 1 })  -- au moins 10
    add(3, { itemID = HERB, quantity = 9 })
    add(4, { itemID = HERB, quantity = 5 })
    local filters = { text = "", group = false, onlineOnly = false, sortBy = "cost", descending = descending }
    local ids = {}
    for _, row in ipairs(ns.Catalog.build(data, filters, function() return "nom" end)[ALCHEMY]) do
      ids[#ids + 1] = row.recipeID
    end
    return ids
  end

  it("met les coûts partiels après les coûts complets, et les inconnus à la fin", function()
    assert.same({ 4, 3, 2, 1 }, order(false))
    assert.same({ 3, 4, 2, 1 }, order(true))
  end)
end)

describe("Prix lus dans Auctionator", function()
  local game, ns, refreshes, onUpdate, auctions, vendors, ages, lists

  local function start(withAuctionator)
    Auctionator = withAuctionator and { API = { v1 = {
      GetAuctionPriceByItemID = function(caller, itemID)
        assert.equals("CouchCraft", caller)
        return auctions[itemID]
      end,
      GetAuctionAgeByItemID = function(_, itemID) return ages[itemID] end,
      GetVendorPriceByItemID = function(_, itemID) return vendors[itemID] end,
      RegisterForDBUpdate = function(_, callback) onUpdate = callback end,
      ConvertToSearchString = function(caller, term)
        assert.equals("CouchCraft", caller)
        return ("%s|%s|%d"):format(term.searchString, tostring(term.isExact), term.quantity)
      end,
      CreateShoppingList = function(_, name, terms) lists[name] = terms end,
    } } } or nil
    ns = load("Core/Signature.lua", "Core/Profile.lua", "Core/Store.lua", "Core/Orders.lua", "Core/Catalog.lua", "Game/AuctionPrices.lua")
    ns.db = ns.Store.prepare(nil, game.now)
    ns.db.recipes[10] = { reagents = { { itemID = HERB, quantity = 2 }, { itemID = VIAL, quantity = 1 } } }
    ns.db.recipes[20] = { reagents = { { itemID = HERB, quantity = 1 }, { itemID = LOTUS, quantity = 1 } } }
    function ns.refreshSoon() refreshes = refreshes + 1 end
    ns.AuctionPrices.start()
  end

  before_each(function()
    game = newGame()
    function UnitFactionGroup() return "Alliance", "Alliance" end
    refreshes, onUpdate, lists = 0, nil, {}
    auctions, vendors, ages = { [HERB] = 45, [LOTUS] = 900 }, { [VIAL] = 25 }, { [HERB] = 0, [LOTUS] = 40 }
  end)

  it("donne le prix de chaque composant connu", function()
    start(true)
    assert.same({ [HERB] = 45, [VIAL] = 25 }, ns.AuctionPrices.read())
  end)

  it("ne donne rien et ne gêne pas sans Auctionator", function()
    start(false)
    assert.same({}, ns.AuctionPrices.read())
    assert.is_nil(ns.AuctionPrices.updatedAt())
    game.fire("MERCHANT_CLOSED")
    assert.equals(0, refreshes)
  end)

  it("note l'heure du serveur à chaque mise à jour, et rafraîchit l'affichage", function()
    start(true)
    assert.is_nil(ns.AuctionPrices.updatedAt())
    onUpdate()
    assert.equals(game.now, ns.AuctionPrices.updatedAt())
    assert.equals(1, refreshes)
  end)

  it("garde une date par faction, comme les prix", function()
    start(true)
    onUpdate()
    function UnitFactionGroup() return "Horde", "Horde" end
    assert.is_nil(ns.AuctionPrices.updatedAt())
  end)

  it("rafraîchit après un marchand, sans changer la date", function()
    start(true)
    game.fire("MERCHANT_CLOSED")
    assert.equals(1, refreshes)
    assert.is_nil(ns.AuctionPrices.updatedAt())
  end)

  it("crée une liste de courses avec le nom exact et la quantité", function()
    start(true)
    assert.is_true(ns.AuctionPrices.canCreateList())
    assert.is_true(ns.AuctionPrices.createList("Courses", { { name = "Lotus noir", quantity = 3 } }))
    assert.same({ Courses = { "Lotus noir|true|3" } }, lists)
  end)

  it("sait si un composant se vend chez un marchand", function()
    start(true)
    assert.is_true(ns.AuctionPrices.isSoldByVendor(VIAL))
    assert.is_false(ns.AuctionPrices.isSoldByVendor(HERB))
  end)

  it("ne crée pas de liste sans Auctionator ou s'il a changé", function()
    start(false)
    assert.is_false(ns.AuctionPrices.canCreateList())
    assert.is_false(ns.AuctionPrices.createList("Courses", {}))
    assert.is_false(ns.AuctionPrices.isSoldByVendor(VIAL))
    start(true)
    Auctionator.API.v1.CreateShoppingList = function() error("autre format") end
    assert.is_false(ns.AuctionPrices.createList("Courses", {}))
    Auctionator.API.v1.CreateShoppingList = nil
    assert.is_false(ns.AuctionPrices.canCreateList())
  end)

  it("se passe des prix si Auctionator a changé", function()
    start(true)
    Auctionator.API.v1.GetAuctionAgeByItemID = nil
    assert.same({}, ns.AuctionPrices.read())
    Auctionator.API.v1.RegisterForDBUpdate = nil
    ns.AuctionPrices.start()
  end)
end)
