local load = require("addon")
local newNetwork = require("network")

local NOW, DAY = 1795213500, 86400
local GUILD, FRIENDS = 11, 22
local UID, OTHER_UID = ("ab"):rep(16), ("cd"):rep(16)

describe("Demande de liaison", function()
  local ns, db

  local function enable()
    ns.Store.setExternalSync(db, true, NOW, function() return UID end)
  end
  local function request(text, now) return ns.Links.request(db, text, now or NOW, enable) end

  before_each(function()
    ns = load("Core/Signature.lua", "Core/Profile.lua", "Core/Merge.lua", "Core/Store.lua", "Core/Orders.lua", "Core/Links.lua")
    db = ns.Store.prepare(nil, NOW)
    db.mine["Moi Un"] = { scans = {}, groups = { guild = GUILD, communities = {} } }
    ns.Store.saveCharacter(db, "Moi Un", ns.Profile.new("DRUID"), NOW)
  end)

  it("accepte le code avec ou sans préfixe, en majuscules ou non", function()
    for _, text in ipairs({ "COUCH-ABC234", " couch-abc234 ", "abc234", "Couch ABC234" }) do
      db.linkRequests = {}
      assert.equals("saved", request(text))
      assert.equals("ABC234", db.linkRequests[UID].code)
    end
  end)

  it("refuse un texte qui n'est pas un code, sans rien activer", function()
    for _, text in ipairs({ "", "COUCH-", "ABC23", "ABC2345", "ABC-23é", "COUCH-ABC23|" }) do
      assert.equals("invalid", request(text))
    end
    assert.is_false(db.options.externalSync)
    assert.same({}, db.linkRequests)
  end)

  it("active la synchronisation externe et note l'heure de saisie", function()
    assert.equals("saved", request("ABC234", NOW + 5))
    assert.is_true(db.options.externalSync)
    assert.equals(UID, db.characters["Moi Un"].accountUid)
    assert.equals(NOW + 5, db.linkRequests[UID].updatedAt)
  end)

  it("garde l'heure de la première saisie du même code", function()
    request("ABC234", NOW)
    assert.equals("same", request("ABC234", NOW + 3600))
    assert.equals(NOW, db.linkRequests[UID].updatedAt)
    assert.equals("saved", request("DEF567", NOW + 3600))
    assert.equals("DEF567", db.linkRequests[UID].code)
  end)

  it("respecte le choix de ne rien partager en dehors du jeu", function()
    ns.Store.setNoExternal(db, true, NOW)
    assert.equals("optedOut", request("ABC234"))
    assert.is_false(db.options.externalSync)
    assert.same({}, db.linkRequests)
  end)

  it("prévient quand aucun personnage n'est partagé", function()
    db.options.shareGuild = false
    ns.Store.refreshMine(db, NOW)
    assert.equals("notShared", request("ABC234"))
    assert.equals("ABC234", db.linkRequests[UID].code)
  end)

  it("oublie au chargement les demandes trop vieilles ou abîmées", function()
    request("ABC234")
    db.linkRequests[OTHER_UID] = { code = 5 }
    assert.same({ [UID] = true }, (function()
      local kept = {}
      for uid in pairs(ns.Store.prepare(db, NOW + 6 * DAY).linkRequests) do kept[uid] = true end
      return kept
    end)())
    assert.same({}, ns.Store.prepare(db, NOW + 9 * DAY).linkRequests)
  end)
end)

describe("Voyage des demandes de liaison", function()
  local network, ns

  local function link(name, uid, code)
    local db = network.players[name].db
    local result = ns.Links.request(db, code, network.now, function()
      ns.Store.setExternalSync(db, true, network.now, function() return uid end)
    end)
    if network.players[name].engine then network.players[name].engine:checkMine() end
    return result
  end
  local function codeAt(name, uid)
    local found = network.players[name].db.linkRequests[uid]
    return found and found.code
  end

  before_each(function()
    network = newNetwork({ seed = 7 })
    ns = network.ns
    network.addGroup(GUILD, true)
    network.addGroup(FRIENDS)
    network.addPlayer("Ana Un", { GUILD })
    network.addPlayer("Bo Deux", { GUILD, FRIENDS })
    network.addPlayer("Cid Trois", { FRIENDS })
    network.connect("Ana Un", "Bo Deux", "Cid Trois")
    network.run(300)
  end)

  it("arrive aux joueurs du groupe déjà connectés, et à eux seuls", function()
    assert.equals("saved", link("Ana Un", UID, "ABC234"))
    network.run(120)
    assert.equals("ABC234", codeAt("Bo Deux", UID))
    assert.is_nil(codeAt("Cid Trois", UID))
  end)

  it("passe par un autre joueur quand son auteur est parti", function()
    network.disconnect("Cid Trois")
    link("Bo Deux", UID, "ABC234")
    network.run(120)
    network.addPlayer("Dan Quatre", { GUILD })
    network.disconnect("Bo Deux")
    network.connect("Dan Quatre")
    network.run(300)
    assert.equals("ABC234", codeAt("Dan Quatre", UID))
  end)

  it("ne circule plus une fois arrivée partout", function()
    link("Ana Un", UID, "ABC234")
    network.run(300)
    network.resetCounters()
    network.disconnect("Ana Un")
    network.connect("Ana Un")
    network.run(300)
    assert.is_nil(network.sent.OFFER)
    assert.is_nil(network.sent.DATA)
  end)

  it("ne circule plus après le choix de ne rien partager en dehors du jeu", function()
    link("Ana Un", UID, "ABC234")
    local ana = network.players["Ana Un"]
    ns.Store.setNoExternal(ana.db, true, network.now)
    ana.engine:checkMine()
    network.run(300)
    assert.is_nil(codeAt("Bo Deux", UID))
  end)

  it("ne circule plus au bout de huit jours", function()
    link("Ana Un", UID, "ABC234")
    network.run(120)
    network.run(8 * DAY)
    network.addPlayer("Dan Quatre", { GUILD })
    network.connect("Dan Quatre")
    network.run(300)
    assert.is_nil(codeAt("Dan Quatre", UID))
  end)

  it("est refusée si aucun personnage du groupe ne porte cet identifiant", function()
    local bo = network.players["Bo Deux"]
    local request = ns.Links.new("ABC234", network.now)
    bo.engine:receive(ns.Protocol.build("CHANGED", GUILD, { items = { link = { [UID] = request } } }), "Ana Un")
    assert.is_nil(codeAt("Bo Deux", UID))
  end)

  it("est refusée si elle est mal formée, trop vieille ou dans le futur", function()
    link("Ana Un", UID, "ABC234")
    network.run(120)
    local bo = network.players["Bo Deux"]
    local now = math.floor(network.now)
    for _, item in ipairs({
      { code = "ZZZ999|", updatedAt = now }, { code = "ZZZ999" }, { updatedAt = now },
      ns.Links.new("ZZZ999", now + 4000), ns.Links.new("ZZZ999", now - 9 * DAY),
    }) do
      bo.engine:receive(ns.Protocol.build("CHANGED", GUILD, { items = { link = { [UID] = item } } }), "Ana Un")
    end
    assert.equals("ABC234", codeAt("Bo Deux", UID))
  end)

  it("ne gêne pas un joueur dont la version ne connaît pas les demandes", function()
    network.players["Bo Deux"].engine.env.kinds.link = nil
    link("Ana Un", UID, "ABC234")
    network.run(600)
    assert.is_true((network.agreed(GUILD)))
    assert.is_nil(codeAt("Bo Deux", UID))
  end)
end)
