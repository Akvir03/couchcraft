local load = require("addon")

local ALCHEMY, FIRST_AID, HERBALISM = 171, 129, 182
local NOW = 1795213500

local function level(skillLine, value)
  return { skillLine = skillLine, name = "Métier " .. skillLine, level = value, maxLevel = 300 }
end

describe("Profile", function()
  local Profile, profile, absences

  before_each(function()
    Profile = load("Core/Profile.lua").Profile
    profile = Profile.new("MAGE")
    absences = {}
  end)

  describe("setLevels", function()
    it("ajoute les métiers et leurs niveaux, sans recettes tant qu'ils ne sont pas scannés", function()
      Profile.setLevels(profile, { level(ALCHEMY, 285) }, absences, NOW)
      assert.same({ [ALCHEMY] = { name = "Métier 171", level = 285, maxLevel = 300 } }, profile.professions)
    end)

    it("garde les recettes quand le niveau monte", function()
      Profile.setLevels(profile, { level(ALCHEMY, 285) }, absences, NOW)
      Profile.setRecipes(profile, ALCHEMY, { 5 })
      Profile.setLevels(profile, { level(ALCHEMY, 286) }, absences, NOW)
      assert.equals(286, profile.professions[ALCHEMY].level)
      assert.same({ 5 }, profile.professions[ALCHEMY].recipes)
    end)

    it("ne retire pas un métier absent une seule fois", function()
      Profile.setLevels(profile, { level(ALCHEMY, 285), level(FIRST_AID, 300) }, absences, NOW)
      local waiting = Profile.setLevels(profile, { level(ALCHEMY, 285) }, absences, NOW + 1)
      assert.is_true(waiting)
      assert.is_true(profile.professions[FIRST_AID] ~= nil)
    end)

    it("ne retire pas un métier absent plusieurs fois dans la même seconde", function()
      Profile.setLevels(profile, { level(ALCHEMY, 285) }, absences, NOW)
      for _ = 1, 5 do Profile.setLevels(profile, {}, absences, NOW + 1) end
      assert.is_true(profile.professions[ALCHEMY] ~= nil)
    end)

    it("retire un métier toujours absent après le délai", function()
      Profile.setLevels(profile, { level(ALCHEMY, 285), level(FIRST_AID, 300) }, absences, NOW)
      Profile.setLevels(profile, { level(FIRST_AID, 300) }, absences, NOW + 1)
      local waiting = Profile.setLevels(profile, { level(FIRST_AID, 300) }, absences,
        NOW + 1 + Profile.ABSENCE_DELAY)
      assert.is_false(waiting)
      assert.is_nil(profile.professions[ALCHEMY])
    end)

    it("oublie une absence quand le métier revient", function()
      Profile.setLevels(profile, { level(ALCHEMY, 285) }, absences, NOW)
      Profile.setLevels(profile, {}, absences, NOW + 1)
      Profile.setLevels(profile, { level(ALCHEMY, 285) }, absences, NOW + 2)
      Profile.setLevels(profile, {}, absences, NOW + 100)
      assert.is_true(profile.professions[ALCHEMY] ~= nil)
    end)
  end)

  describe("setRecipes", function()
    before_each(function()
      Profile = load("Core/Profile.lua").Profile
      profile = Profile.new("MAGE")
      Profile.setLevels(profile, { level(ALCHEMY, 285) }, {}, NOW)
    end)

    it("trie les recettes et retire les doublons", function()
      Profile.setRecipes(profile, ALCHEMY, { 30, 10, 20, 10 })
      assert.same({ 10, 20, 30 }, profile.professions[ALCHEMY].recipes)
    end)

    it("remplace la liste, donc une recette oubliée disparaît", function()
      Profile.setRecipes(profile, ALCHEMY, { 10, 20 })
      Profile.setRecipes(profile, ALCHEMY, { 20 })
      assert.same({ 20 }, profile.professions[ALCHEMY].recipes)
    end)

    it("refuse un métier que le personnage n'a pas", function()
      assert.is_false(Profile.setRecipes(profile, HERBALISM, { 10 }))
      assert.is_nil(profile.professions[HERBALISM])
    end)
  end)

  describe("check", function()
    local valid

    before_each(function()
      Profile = load("Core/Profile.lua").Profile
      valid = {
        class = "MAGE", communities = {}, noExternal = false, updatedAt = NOW, signature = "0011aabb",
        professions = { [ALCHEMY] = { name = "Alchimie", level = 285, maxLevel = 300, recipes = { 10 } } },
      }
    end)

    it("accepte une fiche correcte", function()
      assert.is_true(Profile.check(valid, NOW))
    end)

    it("accepte un métier sans recettes", function()
      valid.professions[ALCHEMY].recipes = nil
      assert.is_true(Profile.check(valid, NOW))
    end)

    it("tolère un léger décalage d'horloge, pas une date dans le futur", function()
      valid.updatedAt = NOW + 60
      assert.is_true(Profile.check(valid, NOW))
      valid.updatedAt = NOW + 3600
      assert.is_false(Profile.check(valid, NOW))
    end)

    local mistakes = {
      ["autre chose qu'une table"] = function() return "texte" end,
      ["une classe absente"] = function(p) p.class = nil end,
      ["une date absente"] = function(p) p.updatedAt = nil end,
      ["une signature absente"] = function(p) p.signature = nil end,
      ["des métiers absents"] = function(p) p.professions = nil end,
      ["des communautés absentes"] = function(p) p.communities = nil end,
      ["un métier mal formé"] = function(p) p.professions[ALCHEMY] = 5 end,
      ["un numéro de métier en texte"] = function(p) p.professions["171"] = p.professions[ALCHEMY] end,
      ["un niveau en texte"] = function(p) p.professions[ALCHEMY].level = "285" end,
      ["une recette en texte"] = function(p) p.professions[ALCHEMY].recipes = { "10" } end,
      ["trop de recettes"] = function(p)
        for i = 1, 5000 do p.professions[ALCHEMY].recipes[i] = i end
      end,
      ["trop de métiers"] = function(p)
        for i = 1, 50 do p.professions[i] = p.professions[ALCHEMY] end
      end,
    }
    for name, spoil in pairs(mistakes) do
      it("refuse " .. name, function()
        local other = spoil(valid)
        assert.is_false(Profile.check(other or valid, NOW))
      end)
    end
  end)
end)
