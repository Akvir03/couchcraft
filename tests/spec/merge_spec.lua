local load = require("addon")

describe("Merge.isNewer", function()
  local isNewer
  local function version(updatedAt, signature) return { updatedAt = updatedAt, signature = signature } end

  before_each(function() isNewer = load("Core/Merge.lua").Merge.isNewer end)

  it("accepte une fiche encore inconnue", function()
    assert.is_true(isNewer(version(10, "a"), nil))
  end)

  it("garde la date la plus récente", function()
    assert.is_true(isNewer(version(11, "a"), version(10, "b")))
    assert.is_false(isNewer(version(9, "b"), version(10, "a")))
  end)

  it("ignore une fiche identique", function()
    assert.is_false(isNewer(version(10, "a"), version(10, "a")))
  end)

  it("départage deux fiches de même date de la même façon chez tout le monde", function()
    local a, b = version(10, "a"), version(10, "b")
    assert.is_true(isNewer(b, a))
    assert.is_false(isNewer(a, b))
  end)
end)
