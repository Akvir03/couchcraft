local load = require("addon")

local NOW, DAY = 1795213500, 86400
local GUILD, FRIENDS, OTHER = 11, 22, 33

describe("Partage des fiches", function()
  local ns, Store, db

  local function received(changes, updatedAt)
    local profile = {
      class = "MAGE", guild = GUILD, communities = {}, noExternal = false,
      professions = { [171] = { name = "Alchimie", level = 10, maxLevel = 75, recipes = { 1, 2 } } },
    }
    for key, value in pairs(changes or {}) do profile[key] = value end
    profile.signature = ns.Signature.compute(profile)
    profile.updatedAt = updatedAt or NOW - 100
    return profile
  end

  local function saveMine(name)
    db.mine[name] = db.mine[name] or { scans = {} }
    Store.saveCharacter(db, name, ns.Profile.new("DRUID"), NOW)
  end

  before_each(function()
    ns = load("Core/Signature.lua", "Core/Profile.lua", "Core/Merge.lua", "Core/Store.lua", "Core/Orders.lua")
    Store = ns.Store
    db = Store.prepare(nil, NOW)
  end)

  describe("mes groupes", function()
    before_each(function()
      saveMine("Moi Un")
      Store.setGroups(db, "Moi Un", { guild = GUILD, communities = { [FRIENDS] = true, [OTHER] = true } }, NOW + 1)
    end)

    it("inscrit la guilde, et aucune communauté tant qu'elle n'est pas cochée", function()
      assert.equals(GUILD, db.characters["Moi Un"].guild)
      assert.same({}, db.characters["Moi Un"].communities)
    end)

    it("n'écrit que le numéro des communautés cochées", function()
      Store.setShared(db, FRIENDS, true, NOW + 2)
      assert.same({ [FRIENDS] = true }, db.characters["Moi Un"].communities)
      Store.setShared(db, FRIENDS, false, NOW + 3)
      assert.same({}, db.characters["Moi Un"].communities)
    end)

    it("retire la guilde quand elle est décochée", function()
      db.options.shareGuild = false
      Store.refreshMine(db, NOW + 2)
      assert.is_nil(db.characters["Moi Un"].guild)
    end)

    it("ne change pas la fiche quand rien n'a bougé", function()
      local before = db.characters["Moi Un"].updatedAt
      Store.setGroups(db, "Moi Un", { guild = GUILD, communities = { [FRIENDS] = true, [OTHER] = true } }, NOW + 50)
      assert.equals(before, db.characters["Moi Un"].updatedAt)
    end)

    it("garde les groupes quand les métiers sont relus", function()
      saveMine("Moi Un")
      assert.equals(GUILD, db.characters["Moi Un"].guild)
    end)
  end)

  describe("identifiant de compte", function()
    local created

    local function setExternal(enabled, now)
      Store.setExternalSync(db, enabled, now, function()
        created = created + 1
        return "abc" .. created
      end)
    end

    before_each(function()
      created = 0
      saveMine("Moi Un")
      Store.receive(db, "Ana Un", received(), "Moi Un", NOW)
    end)

    it("n'existe pas tant que la synchronisation externe est désactivée", function()
      assert.is_nil(db.accountUid)
      assert.is_nil(db.external)
      assert.is_nil(db.characters["Moi Un"].accountUid)
    end)

    it("n'est inscrit que sur mes personnages", function()
      setExternal(true, NOW + 1)
      assert.equals("abc1", db.characters["Moi Un"].accountUid)
      assert.equals(NOW + 1, db.characters["Moi Un"].updatedAt)
      assert.is_nil(db.characters["Ana Un"].accountUid)
    end)

    it("disparaît des fiches à la désactivation, et revient à l'identique", function()
      setExternal(true, NOW + 1)
      setExternal(false, NOW + 2)
      assert.is_nil(db.characters["Moi Un"].accountUid)
      assert.is_nil(db.external)
      setExternal(true, NOW + 3)
      assert.equals("abc1", db.characters["Moi Un"].accountUid)
    end)

    it("n'est pas inscrit si je ne partage rien en dehors du jeu", function()
      setExternal(true, NOW + 1)
      Store.setNoExternal(db, true, NOW + 2)
      assert.is_nil(db.characters["Moi Un"].accountUid)
    end)

    it("disparaît aussi avec les valeurs par défaut", function()
      setExternal(true, NOW + 1)
      Store.resetOptions(db, NOW + 2)
      assert.is_nil(db.characters["Moi Un"].accountUid)
      assert.is_nil(db.external)
    end)

    it("ne change pas la fiche quand on réactive sans raison", function()
      setExternal(true, NOW + 1)
      setExternal(true, NOW + 50)
      assert.equals(NOW + 1, db.characters["Moi Un"].updatedAt)
    end)

    it("est tiré au hasard, sans rien du joueur", function()
      local values = { 0, 65535, 1, 2, 3, 4, 5, 255 }
      local index = 0
      local uid = Store.newUid(function(low, high)
        assert.same({ 0, 65535 }, { low, high })
        index = index + 1
        return values[index]
      end)
      assert.equals("0000ffff000100020003000400" .. "0500ff", uid)
    end)

    it("refuse une fiche reçue avec un identifiant au mauvais format", function()
      for _, uid in ipairs({ "Nom#1234", ("a"):rep(65), "" }) do
        assert.is_false((Store.receive(db, "Bo Deux", received({ accountUid = uid }), "Moi Un", NOW)))
      end
      assert.is_true((Store.receive(db, "Bo Deux", received({ accountUid = "0af3" }), "Moi Un", NOW)))
    end)
  end)

  describe("réception", function()
    it("accepte une fiche nouvelle ou plus récente", function()
      assert.is_true((Store.receive(db, "Ana Un", received(), "Moi Un", NOW)))
      assert.is_true((Store.receive(db, "Ana Un", received({ class = "ROGUE" }, NOW - 50), "Moi Un", NOW)))
      assert.equals("ROGUE", db.characters["Ana Un"].class)
      assert.equals(NOW, db.presence["Ana Un"].since)
      assert.is_nil(db.presence["Ana Un"].seen)
    end)

    it("ignore une fiche plus ancienne ou identique", function()
      Store.receive(db, "Ana Un", received(), "Moi Un", NOW)
      assert.is_false((Store.receive(db, "Ana Un", received({ class = "ROGUE" }, NOW - 500), "Moi Un", NOW)))
      assert.is_false((Store.receive(db, "Ana Un", received(nil, NOW - 1), "Moi Un", NOW)))
      assert.equals(NOW - 100, db.characters["Ana Un"].updatedAt)
    end)

    it("refuse une fiche mal formée, truquée ou venue du futur", function()
      local changed = received()
      changed.class = "ROGUE" -- ne correspond plus à la signature
      local bad = { changed, received(nil, NOW + 3600), received({ class = "|cffff" }), received({ guild = "x" }),
        received({ communities = { x = true } }), received({ professions = { [171] = { level = 1 } } }), {} }
      for _, profile in ipairs(bad) do
        assert.is_false((Store.receive(db, "Ana Un", profile, "Moi Un", NOW)))
      end
      assert.is_false((Store.receive(db, "|cffff0000Ana", received(), "Moi Un", NOW)))
      assert.is_false((Store.receive(db, ("a"):rep(200), received(), "Moi Un", NOW)))
      assert.same({}, db.characters)
    end)

    it("ne garde que les champs connus", function()
      local profile = received()
      profile.battleTag = "secret"
      Store.receive(db, "Ana Un", profile, "Moi Un", NOW)
      assert.is_nil(db.characters["Ana Un"].battleTag)
    end)

    it("garde la fiche du personnage connecté et la redate pour qu'elle l'emporte", function()
      saveMine("Moi Un")
      local signature = db.characters["Moi Un"].signature
      assert.is_false((Store.receive(db, "Moi Un", received(nil, NOW + 20), "Moi Un", NOW)))
      assert.equals(signature, db.characters["Moi Un"].signature)
      assert.equals(NOW + 21, db.characters["Moi Un"].updatedAt)
    end)

    it("met à jour mes autres personnages, modifiés depuis un autre PC", function()
      saveMine("Moi Deux")
      assert.is_true((Store.receive(db, "Moi Deux", received(nil, NOW + 20), "Moi Un", NOW)))
    end)
  end)

  describe("nettoyage", function()
    local function stays() return false end

    it("retire les personnages non vus depuis longtemps, sauf les miens", function()
      saveMine("Moi Deux")
      Store.receive(db, "Ana Un", received(), "Moi Un", NOW)
      Store.receive(db, "Bo Deux", received(), "Moi Un", NOW)
      Store.markSeen(db, "Bo Deux", NOW + 30 * DAY)
      assert.equals(0, Store.clean(db, NOW + 59 * DAY, stays))
      assert.equals(1, Store.clean(db, NOW + 61 * DAY, stays))
      assert.is_nil(db.characters["Ana Un"])
      assert.is_true(db.characters["Bo Deux"] ~= nil)
      assert.is_true(db.characters["Moi Deux"] ~= nil)
    end)

    it("ne reprend pas une fiche retirée, sauf si elle a changé", function()
      Store.receive(db, "Ana Un", received(), "Moi Un", NOW)
      Store.clean(db, NOW + 61 * DAY, stays)
      assert.is_false((Store.receive(db, "Ana Un", received(), "Moi Un", NOW + 61 * DAY)))
      local newer = received({ class = "ROGUE" }, NOW + 61 * DAY)
      assert.is_true((Store.receive(db, "Ana Un", newer, "Moi Un", NOW + 61 * DAY)))
      assert.same({}, db.forgotten)
    end)

    it("oublie les traces après 30 jours", function()
      Store.receive(db, "Ana Un", received(), "Moi Un", NOW)
      Store.clean(db, NOW + 61 * DAY, stays)
      Store.prepare(db, NOW + 92 * DAY)
      assert.same({}, db.forgotten)
    end)

    it("retire ceux qui ont quitté le groupe si l'option est cochée", function()
      Store.receive(db, "Ana Un", received(), "Moi Un", NOW)
      local function left(name) return name == "Ana Un" end
      db.options.removeLeft = false
      assert.equals(0, Store.clean(db, NOW, left))
      db.options.removeLeft = true
      assert.equals(1, Store.clean(db, NOW, left))
      assert.same({}, db.forgotten) -- s'il revient dans le groupe, sa fiche revient aussi
    end)
  end)
end)
