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
    ns = load("Core/Signature.lua", "Core/Profile.lua", "Core/Store.lua", "Core/OrderLog.lua", "Core/Orders.lua", "Core/OrderList.lua", "Core/TestMode.lua", "Core/Text.lua",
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
    assert.is_true(data.members[1].isMe)
    assert.is_false(data.members[3].isMe)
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

  it("donne mes commandes, avec ce qu'il me reste à acheter", function()
    local HERB = 501
    ns.Store.saveRecipe(db, 10, { itemID = 13510, skillLineID = ALCHEMY, reagents = { { itemID = HERB, quantity = 10 } } },
      "frFR", "Flacon")
    local id, order = ns.Orders.new({ from = ME, to = OTHER, recipeID = 10, quantity = 2, matsBy = "client" }, NOW - 60,
      function() return 1234 end)
    db.orders[id] = order
    data = ns.LiveData.build(db, ME, { groups = {}, members = {} }, {}, nil, NOW, function() return 5 end)
    assert.equals(1, #data.orders)
    assert.equals(id, data.orders[1].id)
    assert.same({ { itemID = HERB, quantity = 15 } }, data.orders[1].missing)
  end)
end)
