local load = require("addon")
local newGame = require("game")

local ALCHEMY = 171

describe("Données pour la synchronisation externe", function()
  local game, ns

  local function enable(enabled)
    ns.Store.setExternalSync(ns.db, enabled, game.now, function() return "abc" end)
    ns.ExternalBook.update()
  end

  local function addRecipe(recipeID, icon, reagents)
    table.insert(game.recipes[ALCHEMY], { id = recipeID, name = "Recette " .. recipeID, icon = icon })
    ns.db.recipes[recipeID] = { itemID = recipeID, skillLineID = ALCHEMY, reagents = reagents, names = {} }
  end

  before_each(function()
    game = newGame()
    game.recipes = { [ALCHEMY] = {} }
    game.items = { [501] = { name = "Herbe", loaded = true }, [502] = { name = "Fiole" }, [503] = { missing = true } }
    ns = load("Core/Signature.lua", "Core/Profile.lua", "Core/Store.lua", "Core/Orders.lua", "Game/ExternalBook.lua")
    ns.db, ns.me = ns.Store.prepare(nil, game.now), "Ana Un"
    addRecipe(10, 134842, { { itemID = 501, quantity = 2 }, { itemID = 502, quantity = 1 } })
    addRecipe(20, 134821, { { itemID = 501, quantity = 1 } })
  end)

  it("n'enregistre et ne demande rien quand l'option est désactivée", function()
    ns.ExternalBook.update()
    game.wait(60)
    assert.is_nil(ns.db.external)
    assert.equals(0, game.itemRequests)
  end)

  it("enregistre l'icône des recettes et le nom des composants dans la langue du jeu", function()
    enable(true)
    game.wait(60)
    assert.same({ [10] = 134842, [20] = 134821 }, ns.db.external.icons)
    assert.same({ [501] = { frFR = "Herbe" }, [502] = { frFR = "Fiole" } }, ns.db.external.items)
  end)

  it("garde les noms déjà connus dans une autre langue", function()
    enable(true)
    ns.db.external.items[501] = { enUS = "Herb" }
    game.wait(60)
    assert.same({ enUS = "Herb", frFR = "Herbe" }, ns.db.external.items[501])
  end)

  it("ne redemande pas ce qui est connu, ni un objet introuvable", function()
    addRecipe(30, nil, { { itemID = 503, quantity = 1 } })
    enable(true)
    game.wait(60)
    assert.equals(2, game.itemRequests)
    for _ = 1, 3 do
      ns.ExternalBook.update()
      game.wait(60)
    end
    assert.equals(2, game.itemRequests)
    assert.is_nil(ns.db.external.items[503])
  end)

  it("complète quand de nouvelles recettes arrivent", function()
    enable(true)
    game.wait(60)
    addRecipe(40, 7, {})
    ns.ExternalBook.update()
    game.wait(60)
    assert.equals(7, ns.db.external.icons[40])
  end)

  it("traite aussi un grand nombre de recettes", function()
    for recipeID = 1000, 1500 do addRecipe(recipeID, recipeID, {}) end
    enable(true)
    game.wait(60)
    assert.equals(1500, ns.db.external.icons[1500])
    assert.equals(1000, ns.db.external.icons[1000])
  end)

  it("attend la fin du combat", function()
    game.combat = true
    enable(true)
    game.wait(60)
    assert.same({}, ns.db.external.icons)
    game.combat = false
    game.wait(60)
    assert.equals(134842, ns.db.external.icons[10])
  end)

  it("s'arrête si l'option est désactivée en cours de route", function()
    enable(true)
    enable(false)
    game.wait(60)
    assert.is_nil(ns.db.external)
    enable(true)
    game.wait(60)
    assert.equals(134842, ns.db.external.icons[10])
  end)

  it("supporte les valeurs par défaut pendant une lecture", function()
    enable(true)
    ns.Store.resetOptions(ns.db, game.now)
    game.wait(60)
    assert.is_nil(ns.db.external)
  end)

  it("reprend à la connexion une option déjà cochée", function()
    ns.db.options.externalSync = true
    ns.ExternalBook.start()
    game.wait(60)
    assert.is_true(ns.db.accountUid ~= nil)
    assert.equals(134842, ns.db.external.icons[10])
  end)
end)
