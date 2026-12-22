local load = require("addon")
local newGame = require("game")

local GUILD, FRIENDS, OTHER = 11, 22, 33
local ME = "Moi Un"

describe("Roster", function()
  local game, ns, Roster, ready

  before_each(function()
    game = newGame()
    ns = load("Core/Signature.lua", "Core/Profile.lua", "Core/Merge.lua", "Core/Store.lua", "Core/Orders.lua", "Game/Roster.lua")
    ns.db, ns.me = ns.Store.prepare(nil, game.now), ME
    ns.db.mine[ME] = { scans = {} }
    ns.Store.saveCharacter(ns.db, ME, ns.Profile.new("MAGE"), game.now)
    ready = {}
    ns.dataChanged = function() end
    ns.Sync = { groupReady = function(id) ready[#ready + 1] = id end, checkMine = function() end, me = ME }
    Roster = ns.Roster
    game.guild = GUILD
    game.clubs[GUILD] = { name = "Guilde A", members = {
      { name = ME, classID = 8, isSelf = true }, { name = "Ana Un", classID = 4, presence = 5 },
      { name = "Bo Deux", presence = 3, lastOnlineYear = 0, lastOnlineMonth = 0, lastOnlineDay = 2, lastOnlineHour = 3 },
      { name = "Cy Trois", presence = 2 },
    } }
    game.clubs[FRIENDS] = { name = "Amis", community = true, needsFocus = true,
      members = { { name = ME, isSelf = true }, { name = "Dan Quatre" } } }
    game.clubs[OTHER] = { name = "Autre", community = true, needsFocus = true, members = { { name = ME } } }
  end)

  local function profile() return ns.db.characters[ME] end

  it("lit la guilde et inscrit son numéro dans ma fiche", function()
    Roster.start()
    game.wait(30)
    assert.same({ GUILD }, ready)
    assert.equals(GUILD, profile().guild)
    assert.is_true(Roster.isMember(GUILD, "Ana Un"))
    assert.is_false(Roster.isMember(GUILD, "Inconnu"))
    assert.is_false(Roster.isMember(99, "Ana Un"))
  end)

  it("ne dit en ligne que les joueurs connectés au jeu, sans moi", function()
    Roster.start()
    game.wait(30)
    assert.same({ "Ana Un" }, Roster.online(GUILD))
  end)

  it("ne charge que les communautés cochées", function()
    ns.db.options.shareCommunities[FRIENDS] = true
    Roster.start()
    game.wait(30)
    assert.same({ GUILD, FRIENDS }, ready)
    assert.is_nil(game.focused[OTHER])
    assert.is_true(Roster.isMember(FRIENDS, "Dan Quatre"))
    assert.same({ [FRIENDS] = true }, profile().communities)
    assert.same({ { id = GUILD, isGuild = true }, { id = FRIENDS, isGuild = false } }, Roster.sharedGroups())
  end)

  it("charge une communauté cochée en cours de jeu, et l'oublie une fois décochée", function()
    Roster.start()
    game.wait(30)
    ns.Store.setShared(ns.db, FRIENDS, true, game.now)
    Roster.refresh()
    game.wait(30)
    assert.same({ GUILD, FRIENDS }, ready)
    ns.Store.setShared(ns.db, FRIENDS, false, game.now)
    assert.same({ { id = GUILD, isGuild = true } }, Roster.sharedGroups())
  end)

  it("attend la guilde quand le jeu répond trop tôt, sans modifier ma fiche", function()
    Roster.start()
    game.wait(30)
    local before = profile().updatedAt
    game.guild, game.inGuild = nil, true
    game.fire("CLUB_REMOVED", GUILD)
    game.wait(60)
    assert.equals(GUILD, profile().guild)
    assert.equals(before, profile().updatedAt)
  end)

  it("ne retire une communauté qu'après confirmation", function()
    ns.db.options.shareCommunities[FRIENDS] = true
    Roster.start()
    game.wait(30)
    local club = game.clubs[FRIENDS]
    game.clubs[FRIENDS] = nil
    game.fire("CLUB_REMOVED", FRIENDS)
    game.wait(5)
    game.clubs[FRIENDS] = club
    game.wait(60)
    assert.same({ [FRIENDS] = true }, profile().communities)
    game.clubs[FRIENDS] = nil
    game.fire("CLUB_REMOVED", FRIENDS)
    game.wait(60)
    assert.same({}, profile().communities)
  end)

  it("suit les arrivées en ligne et les nouveaux membres", function()
    Roster.start()
    game.wait(30)
    game.clubs[GUILD].members[3].presence = 1
    game.fire("CLUB_MEMBER_PRESENCE_UPDATED", GUILD, 3, 1)
    game.wait(30)
    assert.same({ "Ana Un", "Bo Deux" }, Roster.online(GUILD))
    table.insert(game.clubs[GUILD].members, { name = "Eve Cinq" })
    game.fire("CLUB_MEMBER_ADDED", GUILD, 5)
    game.wait(30)
    assert.is_true(Roster.isMember(GUILD, "Eve Cinq"))
  end)

  it("ne lit rien pendant un combat", function()
    game.combat = true
    Roster.start()
    game.wait(60)
    assert.same({}, ready)
    game.combat = false
    game.wait(30)
    assert.same({ GUILD }, ready)
  end)

  it("retient quand les autres ont été vus", function()
    for _, name in ipairs({ "Ana Un", "Bo Deux" }) do ns.db.characters[name] = ns.Store.copyCharacter(ns.db, ME) end
    Roster.start()
    game.wait(30)
    assert.is_true(game.now - ns.db.presence["Ana Un"].seen <= 30)
    local elapsed = game.now - ns.db.presence["Bo Deux"].seen
    assert.is_true(elapsed >= 51 * 3600 and elapsed <= 51 * 3600 + 30)
  end)

  it("ne déclare parti qu'un joueur absent d'une liste complète", function()
    Roster.start()
    game.wait(30)
    assert.is_true(Roster.hasLeft("Parti", { guild = GUILD, communities = {} }))
    assert.is_false(Roster.hasLeft("Ana Un", { guild = GUILD, communities = {} }))
    assert.is_false(Roster.hasLeft("Parti", { guild = GUILD, communities = { [FRIENDS] = true } }))
    assert.is_false(Roster.hasLeft("Parti", { guild = 99, communities = {} }))
    assert.is_false(Roster.hasLeft("Parti", { communities = {} }))
    game.clubs[GUILD].members[4].name = nil -- liste incomplète
    game.clubs[GUILD].members[4].unnamed = true
    Roster.refresh()
    game.wait(30)
    assert.is_false(Roster.hasLeft("Parti", { guild = GUILD, communities = {} }))
  end)

  it("présente les groupes et les membres à l'interface", function()
    ns.db.options.shareCommunities[FRIENDS] = true
    Roster.start()
    game.wait(30)
    local view = Roster.view()
    assert.same({
      { id = GUILD, name = "Guilde A", isGuild = true, shared = true },
      { id = FRIENDS, name = "Amis", isGuild = false, shared = true },
      { id = OTHER, name = "Autre", isGuild = false, shared = false },
    }, view.groups)
    assert.same({ GUILD, FRIENDS }, view.members[ME].groups)
    assert.equals("ROGUE", view.members["Ana Un"].class)
  end)
end)
