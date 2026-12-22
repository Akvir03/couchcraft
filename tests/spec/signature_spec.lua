local load = require("addon")

describe("Signature", function()
  local compute, profile

  before_each(function()
    compute = load("Core/Signature.lua").Signature.compute
    profile = {
      class = "MAGE", guild = 11, communities = { [21] = "A", [3] = "B" }, noExternal = false,
      updatedAt = 1000,
      professions = {
        [171] = { name = "Alchimie", level = 285, maxLevel = 300, recipes = { 10, 20 } },
        [182] = { name = "Herboristerie", level = 100, maxLevel = 150 },
      },
    }
  end)

  it("tient en huit caractères hexadécimaux", function()
    assert.equals(8, #compute(profile))
    assert.equals(compute(profile), compute(profile):match("^%x+$"))
  end)

  it("reste la même quand seuls la date, les noms affichés ou l'ordre changent", function()
    local before = compute(profile)
    profile.updatedAt = 2000
    profile.signature = "ancienne"
    profile.professions[171].name = "Alchemy"
    profile.communities = { [3] = "Autre nom", [21] = "A" }
    profile.professions[171].recipes = { 20, 10 }
    assert.equals(before, compute(profile))
  end)

  it("ne modifie pas la fiche", function()
    profile.professions[171].recipes = { 20, 10 }
    compute(profile)
    assert.same({ 20, 10 }, profile.professions[171].recipes)
  end)

  local changes = {
    ["le niveau"] = function(p) p.professions[171].level = 286 end,
    ["le niveau maximal"] = function(p) p.professions[171].maxLevel = 375 end,
    ["une recette apprise"] = function(p) p.professions[171].recipes = { 10, 20, 30 } end,
    ["une recette oubliée"] = function(p) p.professions[171].recipes = { 10 } end,
    ["un métier oublié"] = function(p) p.professions[182] = nil end,
    ["un métier scanné sans recette"] = function(p) p.professions[182].recipes = {} end,
    ["l'option de retrait"] = function(p) p.noExternal = true end,
    ["l'identifiant de compte"] = function(p) p.accountUid = "abc" end,
    ["la guilde"] = function(p) p.guild = 12 end,
    ["une communauté"] = function(p) p.communities[21] = nil end,
    ["la classe"] = function(p) p.class = "ROGUE" end,
  }
  for name, change in pairs(changes) do
    it("change avec " .. name, function()
      local before = compute(profile)
      change(profile)
      assert.not_equals(before, compute(profile))
    end)
  end

  it("ne confond pas des milliers de fiches proches", function()
    local seen = {}
    for level = 1, 100 do
      for last = 1, 100 do
        profile.professions[171].level = level
        profile.professions[171].recipes = { 10, 20, 1000 + last }
        local signature = compute(profile)
        assert.is_nil(seen[signature])
        seen[signature] = true
      end
    end
  end)
end)
