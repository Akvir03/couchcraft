local load = require("addon")
local newGame = require("game")

describe("RecipeBook", function()
  local game, ns, changes
  before_each(function()
    game = newGame()
    ns = load("Core/Signature.lua", "Core/Profile.lua", "Core/Merge.lua", "Core/Store.lua", "Core/Orders.lua", "Game/RecipeBook.lua")
    ns.db, changes = ns.Store.prepare(nil, game.now), 0
    ns.dataChanged = function() changes = changes + 1 end
    game.recipes[171] = {}
    for index = 1, 60 do
      game.recipes[171][index] = { id = index, name = "Potion " .. index, itemID = 1000 + index,
        reagents = { { itemID = 5, quantity = 2 }, { itemID = 6, quantity = 1, optional = true } } }
    end
    local recipes = {}
    for index = 1, 61 do recipes[index] = index end -- la 61e n'existe pas dans ce jeu
    local profile = ns.Profile.new("MAGE")
    profile.professions[171] = { name = "Alchimie", level = 1, maxLevel = 75, recipes = recipes }
    ns.db.characters["Ana Un"] = profile
  end)

  it("décrit les recettes reçues des autres joueurs, sans ouvrir le métier", function()
    ns.RecipeBook.describeMissing()
    game.wait(10)
    assert.same({ itemID = 1007, skillLineID = 171, reagents = { { itemID = 5, quantity = 2 } },
      names = { frFR = "Potion 7" } }, ns.db.recipes[7])
    assert.is_true(ns.db.recipes[60] ~= nil)
    assert.is_nil(ns.db.recipes[61])
    assert.is_true(changes > 0)
  end)

  it("ne redemande pas ce qui est déjà connu, ni ce que le jeu ne connaît pas", function()
    ns.RecipeBook.describeMissing()
    game.wait(10)
    local calls = game.schematicCalls
    ns.RecipeBook.describeMissing()
    game.wait(10)
    assert.equals(calls, game.schematicCalls)
  end)

  it("dit combien d'objets donne une fabrication", function()
    game.recipes[171][1].low, game.recipes[171][1].high = 2, 4
    local low, high = ns.RecipeBook.yield(1)
    assert.same({ 2, 4 }, { low, high })
    low, high = ns.RecipeBook.yield(61) -- inconnue du jeu
    assert.same({ 1, 1 }, { low, high })
  end)

  it("attend la fin du combat", function()
    game.combat = true
    ns.RecipeBook.describeMissing()
    game.wait(20)
    assert.equals(0, game.schematicCalls)
    game.combat = false
    game.wait(20)
    assert.is_true(ns.db.recipes[60] ~= nil)
  end)
end)
