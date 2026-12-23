local load = require("addon")

local ALCHEMY, COOKING, HERBALISM, SMITHING = 171, 185, 182, 164
local NOW = 1795213500
local ME, ALT, OTHER = "Zoé Un", "Bob Deux", "Ana Trois"

describe("LiveData.build", function()
  local ns, db, data

  local function save(name, class, professions)
    local profile = ns.Profile.new(class)
    local levels = {}
    for skillLine in pairs(professions) do
      levels[#levels + 1] = { skillLine = skillLine, name = "Métier", level = 100, maxLevel = 300 }
    end
    ns.Profile.setLevels(profile, levels, {}, NOW)
    for skillLine, recipes in pairs(professions) do
      if recipes then ns.Profile.setRecipes(profile, skillLine, recipes) end
    end
    ns.Store.saveCharacter(db, name, profile, NOW)
  end

  before_each(function()
    ns = load("Core/Signature.lua", "Core/Profile.lua", "Core/Store.lua", "Core/OrderLog.lua", "Core/Orders.lua", "Core/TestMode.lua", "Core/Text.lua",
      "Core/Catalog.lua", "Core/LiveData.lua")
    db = ns.Store.prepare(nil, NOW)
    save(ME, "MAGE", { [ALCHEMY] = { 10 }, [COOKING] = { 20 }, [HERBALISM] = false, [SMITHING] = false })
    save(ALT, "ROGUE", { [ALCHEMY] = { 10 } })
    save(OTHER, "DRUID", { [ALCHEMY] = { 10 } })
    db.mine[ME] = { levelsAt = NOW - 5, scans = { [ALCHEMY] = NOW - 60, [COOKING] = NOW - 90 } }
    db.mine[ALT] = { lastSeen = NOW - 3600, scans = {} }
    ns.Store.saveRecipe(db, 10, { itemID = 13510, skillLineID = ALCHEMY, reagents = {} }, "frFR", "Flacon")
    ns.Store.saveRecipe(db, 20, { skillLineID = COOKING, reagents = {} }, "frFR", "Sans objet")
    data = ns.LiveData.build(db, ME, { groups = {}, members = {} })
  end)

  it("met mon personnage en premier, puis les autres par ordre alphabétique", function()
    assert.same({ ME, OTHER, ALT }, { data.members[1].name, data.members[2].name, data.members[3].name })
  end)

  it("distingue mes personnages de ceux des autres", function()
    assert.is_true(data.members[1].mine)
    assert.is_false(data.members[2].mine)
    assert.is_true(data.members[3].mine)
  end)

  it("ne dit en ligne que mon personnage du moment", function()
    assert.is_true(data.members[1].online)
    assert.is_false(data.members[3].online)
    assert.equals(NOW - 3600, data.members[3].lastSeen)
  end)

  it("ajoute les groupes, la présence et les membres sans l'addon", function()
    db.characters[OTHER].guild = 11
    db.characters[OTHER].communities = { [22] = true, [99] = true }
    db.presence[ALT], db.presence[OTHER] = { seen = NOW - 10 }, { since = NOW }
    local groups = { { id = 11, name = "Guilde" }, { id = 22, name = "Amis" } }
    data = ns.LiveData.build(db, ME, {
      groups = groups,
      members = {
        [OTHER] = { class = "DRUID", online = true, groups = { 11 } },
        ["Sans Addon"] = { class = "ROGUE", online = false, lastSeen = NOW - 7, groups = { 22 } },
      },
    })
    assert.equals(groups, data.groups)
    local byName = {}
    for _, member in ipairs(data.members) do byName[member.name] = member end
    assert.is_true(byName[OTHER].online)
    assert.same({ 11, 22 }, byName[OTHER].groups)
    assert.equals(NOW - 10, byName[ALT].lastSeen)
    assert.is_nil(byName["Sans Addon"].professions)
    assert.same({ 22 }, byName["Sans Addon"].groups)
    assert.equals(NOW - 7, byName["Sans Addon"].lastSeen)
  end)

  it("range les métiers principaux avant les secondaires", function()
    local order = {}
    for _, profession in ipairs(data.members[1].professions) do order[#order + 1] = profession.skillLine end
    assert.same({ SMITHING, ALCHEMY, HERBALISM, COOKING }, order)
  end)

  it("donne la date du scan, ou celle du niveau pour un métier de récolte", function()
    local at = {}
    for _, profession in ipairs(data.members[1].professions) do at[profession.skillLine] = profession.scannedAt or "jamais" end
    assert.same({ [ALCHEMY] = NOW - 60, [COOKING] = NOW - 90, [HERBALISM] = NOW - 5, [SMITHING] = "jamais" }, at)
  end)

  it("remplit le catalogue, y compris une recette sans objet", function()
    assert.equals(13510, data.recipes[10].itemID)
    assert.is_nil(data.recipes[10].spellID)
    assert.equals(20, data.recipes[20].spellID)
    local filters = { text = "", group = false, onlineOnly = false, sortBy = "name", descending = false }
    local rows = ns.Catalog.build(data, filters, function() return "nom" end)
    assert.equals(3, #rows[ALCHEMY][1].crafters)
    assert.is_nil(rows[ALCHEMY][1].cost)
  end)

  it("donne les prix reçus, sans rien enregistrer", function()
    assert.same({}, data.prices)
    data = ns.LiveData.build(db, ME, { groups = {}, members = {} }, { [501] = 20 }, NOW - 30)
    assert.same({ [501] = 20 }, data.prices)
    assert.equals(NOW - 30, data.pricesAt)
  end)

  describe("commandes", function()
    local FIOLE, HERBE = 501, 502
    local number, stock

    local function add(from, to, changes)
      number = number + 1
      local fields = { from = from, to = to, recipeID = 10, quantity = 2, matsBy = "client" }
      for key, value in pairs(changes or {}) do fields[key] = value end
      local id, order = ns.Orders.new(fields, NOW - 1000 + number, function() return 1000 + number end)
      if fields.status then ns.Orders.change(order, fields.status, NOW - 500) end
      db.orders[id] = order
      return id
    end
    local function build()
      data = ns.LiveData.build(db, ME, { groups = {}, members = {} }, {}, nil, NOW,
        function(itemID) return stock[itemID] or 0 end)
    end

    before_each(function()
      number, stock = 0, {}
      ns.Store.saveRecipe(db, 10, { itemID = 13510, skillLineID = ALCHEMY,
        reagents = { { itemID = FIOLE, quantity = 1 }, { itemID = HERBE, quantity = 10 } } }, "frFR", "Flacon")
    end)

    it("range celles de tous mes personnages en passées et reçues", function()
      local placed, byAlt = add(ME, OTHER, { note = "Merci" }), add(ALT, OTHER)
      local received = add(OTHER, ALT, { matsBy = "crafter" })
      add(OTHER, "Quelqu'un")
      build()
      assert.equals(2, #data.placedOrders)
      assert.equals(byAlt, data.placedOrders[1].id)
      local order = data.placedOrders[2]
      order.missing = nil
      assert.same({ id = placed, recipeID = 10, quantity = 2, player = OTHER, reagents = "ME", note = "Merci",
        status = "new", createdAt = NOW - 999, canPrepare = true, checked = false }, order)
      assert.equals(1, #data.receivedOrders)
      assert.equals(received, data.receivedOrders[1].id)
      assert.equals(OTHER, data.receivedOrders[1].player)
      assert.equals("ME", data.receivedOrders[1].reagents)
    end)

    it("met les terminées à la fin et ne montre pas les trop vieilles", function()
      local finished = add(OTHER, ME, { status = "declined" })
      local first, second = add(OTHER, ME), add(OTHER, ME, { status = "accepted" })
      build()
      assert.same({ second, first, finished },
        { data.receivedOrders[1].id, data.receivedOrders[2].id, data.receivedOrders[3].id })
      data = ns.LiveData.build(db, ME, { groups = {}, members = {} }, {}, nil, NOW + 20 * 86400, function() return 0 end)
      assert.equals(2, #data.receivedOrders)
    end)

    it("retient les commandes cochées", function()
      local id = add(ME, OTHER)
      db.orderStates[id] = { checked = true }
      build()
      assert.is_true(data.placedOrders[1].checked)
      ns.Orders.change(db.orders[id], "declined", NOW - 400)
      build()
      assert.is_false(data.placedOrders[1].checked) -- plus rien à préparer
    end)

    it("ne laisse préparer que les commandes dont je peux fournir les composants", function()
      local function canPrepare(matsBy, status)
        db.orders = {}
        db.orderStates[add(ME, OTHER, { matsBy = matsBy, status = status })] = { checked = true }
        build()
        local order = data.placedOrders[1]
        assert.equals(order.canPrepare, order.checked) -- une ancienne coche ne compte plus
        return order.canPrepare
      end
      assert.is_true(canPrepare("client"))
      assert.is_true(canPrepare("client", "accepted"))
      assert.is_true(canPrepare("discuss"))
      assert.is_false(canPrepare("crafter"))
      assert.is_false(canPrepare("crafter", "accepted"))
      assert.is_false(canPrepare("client", "crafted"))
    end)

    it("ne compte mon stock qu'une fois pour deux commandes", function()
      add(ME, OTHER)
      add(ME, OTHER)
      stock = { [FIOLE] = 50, [HERBE] = 25 }
      build()
      assert.same({}, data.placedOrders[1].missing)
      assert.same({ { itemID = HERBE, quantity = 15 } }, data.placedOrders[2].missing)
    end)

    it("n'a rien à acheter si le crafteur fournit, ou une fois l'objet fabriqué", function()
      add(ME, OTHER, { matsBy = "crafter" })
      add(ME, OTHER, { status = "crafted" })
      add(ME, OTHER, { status = "cancelled" })
      build()
      for _, order in ipairs(data.placedOrders) do assert.same({}, order.missing) end
      add(ME, OTHER, { matsBy = "discuss", status = "accepted" })
      build()
      assert.same({ { itemID = FIOLE, quantity = 2 }, { itemID = HERBE, quantity = 20 } }, data.placedOrders[1].missing)
    end)

    it("accepte une recette que ce PC ne connaît pas encore", function()
      add(ME, OTHER, { recipeID = 77 })
      build()
      assert.same({}, data.placedOrders[1].missing)
    end)
  end)
end)
