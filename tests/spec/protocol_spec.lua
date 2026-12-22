local load = require("addon")

describe("Messages", function()
  local Protocol
  before_each(function() Protocol = load("Core/Protocol.lua").Protocol end)

  it("accepte un message complet", function()
    local message = Protocol.build("HELLO", 12, { prints = { character = "abc" } })
    assert.equals(1, message.v)
    assert.is_true((Protocol.check(message)))
  end)

  it("ignore une version ou un type inconnu", function()
    local message = Protocol.build("HELLO", 12, { prints = {} })
    message.v = 2
    assert.same({ false, "version" }, { Protocol.check(message) })
    assert.same({ false, "type" }, { Protocol.check(Protocol.build("DANSE", 12, {})) })
  end)

  it("refuse un contenu au mauvais format", function()
    for _, message in ipairs({
      Protocol.build("HELLO", nil, { prints = {} }), Protocol.build("HELLO", 12, {}),
      Protocol.build("INDEX", 12, { index = { character = { A = 5 } } }),
      Protocol.build("INDEX", 12, { index = { character = { A = { signature = 5, updatedAt = 1 } } } }),
      Protocol.build("WANT", 12, { ids = { character = { 5 } }, giving = 0, prints = {} }),
      Protocol.build("WANT", 12, { ids = {}, prints = {} }), Protocol.build("WANT", 12, { ids = {}, giving = 0 }), Protocol.build("DATA", 12, { items = 5 }),
      Protocol.build("DATA", 12, { items = { character = 5 } }),
    }) do
      assert.same({ false, "format" }, { Protocol.check(message) })
    end
    assert.same({ false, "format" }, { Protocol.check("texte") })
  end)
end)

describe("Compression", function()
  local Codec
  before_each(function()
    Codec = load("Libs/LibStub/LibStub.lua", "Libs/LibSerialize/LibSerialize.lua",
      "Libs/LibDeflate/LibDeflate.lua", "Core/Codec.lua").Codec
  end)

  it("rend le message identique", function()
    local message = { v = 1, group = 4503599627370497, items = { character = {
      ["Élan Vif"] = { updatedAt = 1795213500, noExternal = false, professions = { [171] = { recipes = { 3, 17635 } } } },
    } } }
    local text = Codec.encode(message)
    assert.is_nil(text:find("\0", 1, true))
    assert.same(message, Codec.decode(text))
  end)

  it("renvoie nil pour un texte abîmé", function()
    local text = Codec.encode({ v = 1, names = { "Alpha", "Bravo", "Charlie" } })
    assert.is_nil(Codec.decode(text:sub(1, -6)))
    assert.is_nil(Codec.decode("n'importe quoi"))
    assert.is_nil(Codec.decode(""))
  end)
end)
