local load = require("addon")

-- Clés construites dans le code : L["STATUS_" .. x], ou données par leur nom.
local PREFIXES = { "^STATUS_", "^REAGENTS_", "^SCAN_RESULT_", "^LINK_RESULT_", "^ORDER_RESULT_", "^ORDER_NEWS_",
  "^PROVIDER_" }

local function read(path)
  local file = assert(io.open(path, "rb"))
  local content = file:read("*a")
  file:close()
  return content
end

-- Fichiers chargés par le jeu, d'après le .toc
local function sources()
  local paths = {}
  for line in read("CouchCraft.toc"):gmatch("[^\r\n]+") do
    if line:match("%.lua$") and not line:match("^#") then paths[#paths + 1] = line end
  end
  return paths
end

describe("Textes français", function()
  local texts, used, code = load("Locales/frFR.lua").L, {}, {}
  for _, path in ipairs(sources()) do
    if not path:match("^Locales/") then
      local content = read(path)
      code[#code + 1] = content
      for key in content:gmatch("%f[%w_]L%.([%a_]+)") do used[key] = path end
    end
  end
  code = table.concat(code, "\n")

  it("contient toutes les clés utilisées par le code", function()
    local missing = {}
    for key, path in pairs(used) do
      if rawget(texts, key) == nil then missing[#missing + 1] = key .. " (" .. path .. ")" end
    end
    assert.same({}, missing)
  end)

  it("ne contient pas de clé inutilisée", function()
    local unused = {}
    for key in pairs(texts) do
      local dynamic = code:find('"' .. key .. '"', 1, true) ~= nil
      for _, prefix in ipairs(PREFIXES) do dynamic = dynamic or key:find(prefix) ~= nil end
      if not used[key] and not dynamic then unused[#unused + 1] = key end
    end
    assert.same({}, unused)
  end)

  it("a un texte pour chaque résultat de scan", function()
    for _, result in ipairs({ "changed", "same", "foreign", "unknown", "empty", "notReady" }) do
      assert.is_true(rawget(texts, "SCAN_RESULT_" .. result) ~= nil)
    end
    for _, result in ipairs({ "saved", "same", "invalid", "optedOut", "notShared" }) do
      assert.is_true(rawget(texts, "LINK_RESULT_" .. result) ~= nil)
    end
  end)
end)
