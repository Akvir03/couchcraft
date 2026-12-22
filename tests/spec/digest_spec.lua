local load = require("addon")

describe("Résumé des fiches", function()
  local Digest
  before_each(function() Digest = load("Core/Signature.lua", "Core/Merge.lua", "Core/Digest.lua").Digest end)

  local function entry(signature, updatedAt) return { signature = signature, updatedAt = updatedAt } end

  it("donne la même empreinte pour les mêmes fiches, quelle que soit la date", function()
    assert.equals(Digest.fingerprint({ A = entry("1", 5), B = entry("2", 6) }),
      Digest.fingerprint({ B = entry("2", 9), A = entry("1", 1) }))
  end)

  it("change d'empreinte quand une fiche change ou s'ajoute", function()
    local before = Digest.fingerprint({ A = entry("1", 5) })
    assert.not_equals(before, Digest.fingerprint({ A = entry("2", 5) }))
    assert.not_equals(before, Digest.fingerprint({ A = entry("1", 5), B = entry("1", 5) }))
  end)

  it("sépare ce qu'il faut donner de ce qu'il faut demander", function()
    local give, want = Digest.compare(
      { A = entry("1", 5), B = entry("1", 9), C = entry("1", 1), D = entry("1", 1) },
      { B = entry("2", 8), C = entry("2", 3), D = entry("1", 7), E = entry("1", 1) })
    assert.same({ "A", "B" }, give)
    assert.same({ "C", "E" }, want)
  end)

  it("ne donne ni ne demande une fiche dont il ne reste que la trace", function()
    local trace = { signature = "2", updatedAt = 9, gone = true }
    assert.same({}, (Digest.compare({ A = trace }, {})))
    assert.same({}, (select(2, Digest.compare({}, { A = trace }))))
    assert.same({}, (Digest.compare({ A = entry("2", 9) }, { A = trace })))
  end)

  it("choisit le même gagnant des deux côtés à date égale", function()
    local a, b = { A = entry("1", 5) }, { A = entry("2", 5) }
    assert.same({}, (Digest.compare(a, b)))
    assert.same({ "A" }, (Digest.compare(b, a)))
  end)
end)
