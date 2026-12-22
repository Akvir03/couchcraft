local load = require("addon")
local newGame = require("game")

local ALCHEMY, FIRST_AID = 171, 129
local ME = "Ana Un"

describe("Scanner", function()
  local game, ns, changes

  local function mine() return ns.db.characters[ME] end
  local function recipes(skillLine) return mine().professions[skillLine].recipes end

  before_each(function()
    game = newGame()
    game.professions = {
      [1] = { skillLine = ALCHEMY, name = "Alchimie", level = 285, maxLevel = 300 },
      [3] = { skillLine = FIRST_AID, name = "Secourisme", level = 300, maxLevel = 300 },
    }
    game.recipes = {
      [ALCHEMY] = {
        { id = 30, name = "Flacon", learned = true, itemID = 13510,
          reagents = { { itemID = 8846, quantity = 30 }, { itemID = 1, quantity = 1, optional = true } } },
        { id = 10, name = "Élixir", learned = true, itemID = 13452, reagents = { { itemID = 13465, quantity = 2 } } },
        { id = 20, name = "Inconnue", learned = false, itemID = 5 },
      },
      [FIRST_AID] = { { id = 40, name = "Bandage", learned = true, itemID = 14530 } },
    }
    ns = load("Core/Signature.lua", "Core/Profile.lua", "Core/Store.lua", "Core/Orders.lua", "Game/RecipeBook.lua", "Game/Scanner.lua")
    ns.db, ns.me = ns.Store.prepare(nil, game.now), ME
    changes = 0
    ns.dataChanged = function() changes = changes + 1 end
    ns.Scanner.start()
    game.wait(30)
  end)

  it("lit tous les métiers à la connexion, y compris après une position vide", function()
    assert.equals(285, mine().professions[ALCHEMY].level)
    assert.equals(300, mine().professions[FIRST_AID].level)
    assert.is_nil(recipes(ALCHEMY))
  end)

  it("enregistre les recettes apprises, triées", function()
    game.open(ALCHEMY)
    assert.same({ 10, 30 }, recipes(ALCHEMY))
  end)

  it("décrit chaque recette, sans les composants facultatifs", function()
    game.open(ALCHEMY)
    assert.same({
      itemID = 13510, skillLineID = ALCHEMY, reagents = { { itemID = 8846, quantity = 30 } },
      names = { frFR = "Flacon" },
    }, ns.db.recipes[30])
    assert.is_nil(ns.db.recipes[20])
  end)

  it("ne change rien quand on rouvre les métiers, Secourisme compris", function()
    game.open(ALCHEMY); game.close(); game.open(FIRST_AID); game.close()
    local profile, updatedAt, before = mine(), mine().updatedAt, changes
    for _ = 1, 3 do
      game.wait(60)
      game.fire("SKILL_LINES_CHANGED")
      game.open(FIRST_AID); game.close(); game.open(ALCHEMY); game.close()
    end
    assert.equals(profile, mine())
    assert.equals(updatedAt, mine().updatedAt)
    assert.equals(before, changes)
  end)

  it("note la date du dernier scan sans toucher à la fiche", function()
    game.open(ALCHEMY); game.close()
    local first = ns.db.mine[ME].scans[ALCHEMY]
    game.wait(600)
    game.open(ALCHEMY)
    assert.is_true(ns.db.mine[ME].scans[ALCHEMY] >= first + 600)
  end)

  it("change la fiche quand une recette est apprise", function()
    game.open(ALCHEMY)
    local updatedAt = mine().updatedAt
    game.wait(60)
    game.recipes[ALCHEMY][3].learned = true
    game.fire("TRADE_SKILL_LIST_UPDATE")
    game.wait(2)
    assert.same({ 10, 20, 30 }, recipes(ALCHEMY))
    assert.is_true(mine().updatedAt >= updatedAt + 60)
  end)

  it("suit les niveaux gagnés sans ouvrir le métier", function()
    game.open(ALCHEMY); game.close()
    game.professions[1].level = 286
    game.fire("SKILL_LINES_CHANGED")
    game.wait(5)
    assert.equals(286, mine().professions[ALCHEMY].level)
    assert.same({ 10, 30 }, recipes(ALCHEMY))
  end)

  it("ne perd rien quand le jeu ne donne brièvement aucun métier", function()
    game.open(ALCHEMY); game.close()
    local profile, professions = mine(), game.professions
    game.professions = {}
    game.fire("SKILL_LINES_CHANGED")
    game.wait(3)
    game.professions = professions
    game.wait(60)
    assert.equals(profile, mine())
  end)

  it("retire un métier vraiment oublié", function()
    game.professions[1] = nil
    game.fire("SKILL_LINES_CHANGED")
    game.wait(60)
    assert.is_nil(mine().professions[ALCHEMY])
    assert.is_true(mine().professions[FIRST_AID] ~= nil)
  end)

  for _, owner in ipairs({ "linked", "guild", "guildMember", "npc" }) do
    it("ignore un métier qui n'est pas le mien (" .. owner .. ")", function()
      game.owner = owner
      game.open(ALCHEMY)
      assert.is_nil(recipes(ALCHEMY))
      assert.same({}, ns.db.recipes)
    end)
  end

  it("attend que la liste soit prête", function()
    game.ready = false
    game.open(ALCHEMY)
    assert.is_nil(recipes(ALCHEMY))
    game.ready = true
    game.wait(2)
    assert.same({ 10, 30 }, recipes(ALCHEMY))
  end)

  it("ignore une liste vide au lieu d'effacer les recettes", function()
    game.open(ALCHEMY); game.close()
    game.recipes[ALCHEMY] = {}
    game.open(ALCHEMY)
    assert.same({ 10, 30 }, recipes(ALCHEMY))
  end)

  it("garde une recette connue que le jeu ne décrit pas cette fois", function()
    game.open(ALCHEMY); game.close()
    game.recipes[ALCHEMY][1].unavailable = true
    game.open(ALCHEMY)
    assert.same({ 10, 30 }, recipes(ALCHEMY))
  end)

  it("attend la fin du combat", function()
    game.combat = true
    game.open(ALCHEMY)
    assert.is_nil(recipes(ALCHEMY))
    game.combat = false
    game.fire("PLAYER_REGEN_ENABLED")
    game.wait(2)
    assert.same({ 10, 30 }, recipes(ALCHEMY))
  end)

  it("ne scanne pas un métier refermé pendant le combat", function()
    game.combat = true
    game.open(ALCHEMY); game.close()
    game.combat = false
    game.fire("PLAYER_REGEN_ENABLED")
    game.wait(2)
    assert.is_nil(recipes(ALCHEMY))
  end)

  it("scanne le nouveau métier quand la fenêtre en change sans se fermer", function()
    game.open(ALCHEMY)
    game.window = FIRST_AID
    game.fire("TRADE_SKILL_LIST_UPDATE")
    game.wait(2)
    assert.same({ 40 }, recipes(FIRST_AID))
    assert.same({ 10, 30 }, recipes(ALCHEMY))
  end)

  it("ne relit pas les composants à chaque scan", function()
    game.open(ALCHEMY); game.close()
    local calls = game.schematicCalls
    game.open(ALCHEMY)
    assert.equals(calls, game.schematicCalls)
  end)

  it("applique l'option de retrait aux fiches créées ensuite", function()
    ns.db.characters, ns.db.options.noExternal = {}, true
    game.open(ALCHEMY)
    assert.is_true(mine().noExternal)
  end)

  it("note mon passage à la déconnexion", function()
    game.fire("PLAYER_LOGOUT")
    assert.equals(GetServerTime(), ns.db.mine[ME].lastSeen)
  end)
end)
