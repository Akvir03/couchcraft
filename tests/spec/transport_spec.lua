local load = require("addon")
local newGame = require("game")

local GUILD = 11
local ME, ANA = "Moi Un", "Ana Un"

describe("Envoi réel", function()
  local game, ns, sent, receive, result

  before_each(function()
    game = newGame()
    ns = load("Libs/LibStub/LibStub.lua", "Libs/LibSerialize/LibSerialize.lua", "Libs/LibDeflate/LibDeflate.lua")
    sent, result = {}, true
    -- Remplace AceComm : retient les envois au lieu de les confier au jeu.
    local comm = LibStub:NewLibrary("AceComm-3.0", 1) or LibStub("AceComm-3.0")
    function comm:Embed(target)
      function target:RegisterComm(prefix, handler) receive = function(...) handler(prefix, ...) end end
      function target:SendCommMessage(prefix, text, channel, name, priority, callback, argument)
        sent[#sent + 1] = { prefix = prefix, text = text, channel = channel, target = name, priority = priority }
        callback(argument, 100, #text, result)
        callback(argument, #text, #text, result)
      end
      return target
    end
    local filters = {}
    ChatFrameUtil = { AddMessageEventFilter = function(event, callback) filters[event] = callback end }
    ERR_CHAT_PLAYER_NOT_FOUND_S = "Aucun joueur du nom de « %s » n'est connecté."
    game.filter = function(text) return filters.CHAT_MSG_SYSTEM(nil, "CHAT_MSG_SYSTEM", text) and true or false end

    for _, path in ipairs({ "Core/Signature.lua", "Core/Profile.lua", "Core/Merge.lua", "Core/Digest.lua",
      "Core/Store.lua", "Core/Protocol.lua", "Core/Codec.lua", "Core/Outbox.lua", "Core/CharacterKind.lua",
      "Core/SyncEngine.lua", "Game/Roster.lua", "Game/Sync.lua" }) do
      assert(loadfile(path))("CouchCraft", ns)
    end
    ns.db, ns.me = ns.Store.prepare(nil, game.now), ME
    ns.db.mine[ME] = { scans = {} }
    ns.Store.saveCharacter(ns.db, ME, ns.Profile.new("MAGE"), game.now)
    ns.dataChanged = function() end
    ns.RecipeBook = { describeMissing = function() end }
    game.guild = GUILD
    game.clubs[GUILD] = { name = "Guilde A", members = { { name = ME }, { name = ANA } } }
    ns.Sync.start()
    ns.Roster.start()
  end)

  local function decode(entry) return ns.Codec.decode(entry.text) end
  local function types()
    local list = {}
    for index, entry in ipairs(sent) do list[index] = decode(entry).type end
    return list
  end
  local function from(name, type, fields)
    receive(ns.Codec.encode(ns.Protocol.build(type, GUILD, fields)), "WHISPER", name)
  end

  it("salue la guilde une seule fois après la connexion", function()
    game.wait(120)
    assert.same({ "CHANGED", "HELLO" }, types()) -- CHANGED : ma fiche vient de recevoir sa guilde
    assert.equals("CouchCraft", sent[1].prefix)
    assert.equals("GUILD", sent[1].channel)
    assert.is_nil(sent[1].target)
    assert.is_nil(sent[1].text:find("Guilde A", 1, true))
  end)

  it("répond en chuchotant à celui qui a d'autres données", function()
    game.wait(120)
    sent = {}
    from(ANA, "HELLO", { prints = { character = "autre" } })
    game.wait(10)
    assert.same({ "OFFER" }, types())
    assert.equals("WHISPER", sent[1].channel)
    assert.equals(ANA, sent[1].target)
  end)

  it("ignore un texte illisible, une autre version et un inconnu, et les compte", function()
    game.wait(120)
    sent = {}
    receive("n'importe quoi", "WHISPER", ANA)
    local message = ns.Protocol.build("HELLO", GUILD, { prints = {} })
    message.v = 9
    receive(ns.Codec.encode(message), "WHISPER", ANA)
    from("Inconnu", "HELLO", { prints = { character = "autre" } })
    game.wait(20)
    assert.same({}, sent)
    assert.same({ format = 1, version = 1, sender = 1 }, ns.Sync.report().ignored)
  end)

  it("n'envoie rien en combat ni pendant une restriction du jeu", function()
    game.wait(120)
    sent = {}
    game.combat = true
    ns.Sync.now()
    game.wait(30)
    assert.same({}, sent)
    game.combat, game.chatLocked = false, true
    game.wait(30)
    assert.same({}, sent)
    game.chatLocked = false
    game.wait(30)
    assert.same({ "HELLO" }, types())
  end)

  it("reprend un message refusé par une restriction", function()
    game.wait(120)
    sent, result = {}, false
    local locked = false
    C_ChatInfo.InChatMessagingLockdown = function()
      locked = not locked
      return not locked -- libre au moment d'envoyer, bloqué juste après
    end
    ns.Sync.now()
    result = true
    C_ChatInfo.InChatMessagingLockdown = function() return false end
    game.wait(30)
    assert.same({ "HELLO", "HELLO" }, types())
  end)

  it("se compare de nouveau à la sortie d'une restriction", function()
    game.wait(120)
    sent = {}
    game.chatLocked = true
    game.fire("ADDON_RESTRICTION_STATE_CHANGED", 5, 1)
    game.wait(60)
    game.chatLocked = false
    game.fire("ADDON_RESTRICTION_STATE_CHANGED", 5, 0)
    game.wait(60)
    assert.same({ "HELLO" }, types())
  end)

  it("cache le message « joueur introuvable » seulement après un envoi de l'addon", function()
    game.wait(120)
    local text = ERR_CHAT_PLAYER_NOT_FOUND_S:format(ANA)
    assert.is_false(game.filter(text))
    from(ANA, "HELLO", { prints = { character = "autre" } })
    game.wait(10)
    assert.is_true(game.filter(text))
    assert.is_false(game.filter("Autre message"))
    game.wait(60)
    assert.is_false(game.filter(text))
  end)

  it("salue de nouveau un groupe recoché", function()
    game.wait(120)
    sent = {}
    ns.Sync.setGuildShared(false)
    game.wait(60)
    assert.same({}, sent)
    ns.Sync.setGuildShared(true)
    game.wait(60)
    local list = types()
    table.sort(list)
    assert.same({ "CHANGED", "HELLO" }, list)
  end)
end)
