local load = require("addon")

local ALCHEMY, FORGE = 171, 164
local NOW = 1795213500

describe("Debug.lines", function()
  local ns, db

  local function lines(lastScan)
    return ns.Debug.lines(db, lastScan, function(at) return "t" .. (at - NOW) end)
  end

  before_each(function()
    ns = load("Locales/frFR.lua", "Core/Language.lua", "Core/Signature.lua", "Core/Profile.lua", "Core/Store.lua", "Core/Orders.lua",
      "Core/Text.lua", "Core/Debug.lua")
    ns.Language.use("frFR")
    db = ns.Store.prepare(nil, NOW)
  end)

  it("fonctionne sur une base vide", function()
    assert.same({ "Format 2 · 0 personnage · 0 recette", "Aucun scan depuis la connexion" }, lines())
  end)

  it("montre signature, dates, niveaux et recettes de chaque fiche", function()
    local profile = ns.Profile.new("MAGE")
    ns.Profile.setLevels(profile, {
      { skillLine = ALCHEMY, name = "Alchimie", level = 285, maxLevel = 300 },
      { skillLine = FORGE, name = "Forge", level = 1, maxLevel = 75 },
    }, {}, NOW)
    ns.Profile.setRecipes(profile, ALCHEMY, { 1, 2 })
    ns.Store.saveCharacter(db, "Ana Un", profile, NOW)
    db.mine["Ana Un"] = { scans = { [ALCHEMY] = NOW + 7 } }
    local signature = db.characters["Ana Un"].signature
    assert.same({
      "Format 2 · 1 personnage · 0 recette",
      "Ana Un : signature " .. signature .. ", modifiée le t0",
      "   Forge 1 / 75 : jamais scanné",
      "   Alchimie 285 / 300 : 2 recettes, scan t7",
      "Dernier scan (t7) : aucun changement, connues : 2 sur 5",
    }, lines({ at = NOW + 7, result = "same", skillLine = ALCHEMY, learned = 2, total = 5 }))
  end)

  it("résume la synchronisation externe seulement si elle est activée", function()
    ns.Store.setExternalSync(db, true, NOW, function() return "abc" end)
    db.external.icons[1], db.external.items[5], db.external.items[6] = 134842, { frFR = "Herbe" }, { frFR = "Fiole" }
    assert.equals("Synchro. externe : 1 icône, 2 noms de composants", lines()[2])
  end)

  it("compte les demandes de liaison connues", function()
    db.linkRequests.abc = { code = "ABC234" }
    assert.equals("Demandes de liaison connues : 1", lines()[2])
  end)

  it("donne le numéro de chaque groupe, même très grand", function()
    assert.same({ "Guilde A (guilde) : 123456789012345", "Amis (communauté) : 22" }, ns.Debug.groupLines({
      { id = 123456789012345, name = "Guilde A", isGuild = true }, { id = 22, name = "Amis", isGuild = false },
    }))
    assert.same({ "Aucun groupe trouvé. Réessaie dans quelques secondes." }, ns.Debug.groupLines({}))
  end)

  it("explique un scan sans résultat", function()
    assert.equals("Dernier scan (t0) : métier d'un autre joueur, ignoré",
      lines({ at = NOW, result = "foreign" })[2])
  end)

  it("résume la synchro", function()
    assert.same({
      "Synchro : 3 messages en attente, dernière comparaison t7",
      "Guilde A : 12 membres, 3 en ligne, 2 avec l'addon",
      "Amis : liste des membres pas encore lue",
      "Envoyés : DATA 1, HELLO 2",
      "Reçus : aucun",
      "Ignorés : sender 1",
      "Morceaux : reçus 9, désordre 2, redemandés 1, renvoyés 3, perdus 0",
    }, ns.Debug.syncLines({
      waiting = 3, lastSync = 7, sent = { HELLO = 2, DATA = 1 }, received = {}, ignored = { sender = 1 },
      pieces = { received = 9, disorder = 2, requested = 1, resent = 3, lost = 0 },
      groups = {
        { name = "Guilde A", ready = true, members = 12, online = 3, addon = 2 },
        { name = "Amis", ready = false },
      },
    }, function(at) return "t" .. at end))
  end)
end)
