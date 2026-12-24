local load = require("addon")
local newGame = require("game")

local LOCALES = { "Locales/frFR.lua", "Locales/enUS.lua", "Core/Language.lua" }

describe("Language", function()
  local ns

  before_each(function()
    ns = load(LOCALES[1], LOCALES[2], LOCALES[3], "Core/Text.lua")
  end)

  it("suit la langue du jeu, et prend l'anglais pour les langues sans traduction", function()
    assert.equals("frFR", ns.Language.resolve("auto", "frFR"))
    assert.equals("enUS", ns.Language.resolve("auto", "enUS"))
    assert.equals("enUS", ns.Language.resolve("auto", "deDE"))
  end)

  it("suit le choix du joueur, sauf s'il est inconnu", function()
    assert.equals("enUS", ns.Language.resolve("enUS", "frFR"))
    assert.equals("frFR", ns.Language.resolve("frFR", "deDE"))
    assert.equals("frFR", ns.Language.resolve("xxXX", "frFR"))
    assert.equals("frFR", ns.Language.resolve(nil, "frFR"))
  end)

  it("remplit la table que les autres fichiers ont déjà gardée", function()
    local L = ns.L
    ns.Language.use("frFR")
    assert.equals("Annuler", L.CANCEL)
    assert.equals("frFR", ns.Language.current)
    ns.Language.use("enUS")
    assert.equals("Cancel", L.CANCEL)
    assert.equals("enUS", ns.Language.current)
    assert.is_true(L == ns.L)
  end)

  it("montre la clé quand un texte manque, au lieu d'une erreur", function()
    ns.Language.use("enUS")
    assert.equals("CLE_OUBLIEE", ns.L.CLE_OUBLIEE)
  end)

  it("écrit le jour avec les mois de l'addon, jamais ceux de Windows", function()
    ns.Language.use("frFR")
    assert.equals("03/08", ns.Text.day(ns.L, { day = 3, month = 8 }))
    ns.Language.use("enUS")
    assert.equals("03 Aug", ns.Text.day(ns.L, { day = 3, month = 8 }))
  end)

  it("accorde zéro selon la langue", function()
    local function count(number) return ns.Text.count(number, ns.L.RECIPES_ONE, ns.L.RECIPES_MANY) end
    ns.Language.use("frFR")
    assert.same({ "0 recette", "1 recette", "2 recettes" }, { count(0), count(1), count(2) })
    ns.Language.use("enUS")
    assert.same({ "0 recipes", "1 recipe", "2 recipes" }, { count(0), count(1), count(2) })
  end)
end)

describe("Langue au démarrage", function()
  local game, ns, chat, linked

  -- saved : données enregistrées ; locale : langue du jeu
  local function start(saved, locale)
    game = newGame()
    GetLocale = function() return locale end
    SlashCmdList, CouchCraftDB = {}, saved
    strtrim = function(text) return (text:gsub("^%s+", ""):gsub("%s+$", "")) end
    ns = load(LOCALES[1], LOCALES[2], LOCALES[3], "Core/Signature.lua", "Core/Profile.lua", "Core/Merge.lua", "Core/Store.lua",
      "Core/OrderLog.lua", "Core/Orders.lua", "Core/Text.lua", "Core/Debug.lua", "Game/Main.lua")
    ns.MinimapButton = { setShown = function() end }
    ns.TestMode = { command = function() end }
    ns.Roster = { view = function() return { groups = {} } end }
    chat, linked = {}, nil
    ns.print = function(text) chat[#chat + 1] = text end
    ns.requestLink = function(code) linked = code end
    game.fire("ADDON_LOADED", "CouchCraft")
  end

  it("applique le réglage enregistré avant tout affichage", function()
    start(nil, "frFR")
    assert.equals("Annuler", ns.L.CANCEL)
    assert.equals("auto", ns.db.options.language)
    start({ options = { language = "enUS" } }, "frFR")
    assert.equals("Cancel", ns.L.CANCEL)
    start({ options = { language = "frFR" } }, "enUS")
    assert.equals("Annuler", ns.L.CANCEL)
  end)

  it("comprend les commandes françaises et anglaises, quelle que soit la langue", function()
    for _, locale in ipairs({ "frFR", "enUS" }) do
      start(nil, locale)
      for _, word in ipairs({ "lier", "link", "LINK" }) do
        linked = nil
        SlashCmdList.COUCHCRAFT(word .. " COUCH-ABC234")
        assert.equals("couch-abc234", linked)
      end
      for _, word in ipairs({ "groupes", "groups" }) do
        chat = {}
        SlashCmdList.COUCHCRAFT(word)
        assert.same({ ns.L.GROUPS_NONE }, chat)
      end
    end
  end)
end)
