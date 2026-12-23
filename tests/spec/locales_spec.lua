local load = require("addon")

-- Clés construites dans le code : L["STATUS_" .. x], ou données par leur nom.
local PREFIXES = { "^STATUS_%l", "^FILTER_", "^STAGE_", "^ROLE_", "^STEP_", "^PROVIDED_", "^LOG_%l", "^SCAN_RESULT_", "^LINK_RESULT_", "^ORDER_RESULT_", "^ORDER_NEWS_",
  "^PROVIDER_", "^MAIL_TO_", "^MAIL_BODY_%l", "^TEST_ACTION_", "^TEST_LOG_", "^TEST_NONE_" }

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

  it("a un texte pour tout ce que montre l'onglet Commandes", function()
    local wanted = {
      FILTER_ = load("Core/Orders.lua", "Core/OrderList.lua").OrderList.FILTERS,
      STAGE_ = { "todo", "progress", "open", "finished" },
      ROLE_ = { "client", "crafter", "own", "candidate", "late" },
      STEP_ = { "asked", "accepted", "reagents", "crafted", "delivered" },
      PROVIDED_ = { "me", "client", "crafter", "discuss" },
      STATUS_ = { "new", "open", "accepted", "crafted", "delivered", "cancelled", "declined", "expired" },
      ORDER_NEWS_ = { "new", "open", "accepted", "crafted", "delivered", "declined", "expired", "late" },
      ORDER_RESULT_ = { "invalid", "notShared", "noGroup" },
      LOG_ = { "new", "open", "accepted", "claimed", "alsoClaimed", "declined", "abandoned", "cancelled", "crafted",
        "delivered", "deliveredUnknown", "confirmed", "expired", "sent", "sentPending", "received", "wait_answer",
        "wait_answer_me", "wait_send", "wait_send_me", "wait_mail", "wait_mail_me", "wait_discuss", "wait_craft",
        "wait_craft_me", "wait_deliver", "wait_deliver_me", "wait_taker" },
    }
    local missing = {}
    for prefix, keys in pairs(wanted) do
      for _, key in ipairs(keys) do
        if rawget(texts, prefix .. key) == nil then missing[#missing + 1] = prefix .. key end
      end
    end
    assert.same({}, missing)
  end)

  it("a un texte pour chaque simulation et chaque ligne du journal de test", function()
    local TestMode = load("Core/Orders.lua", "Core/TestMode.lua").TestMode
    for _, action in ipairs(TestMode.ACTIONS) do
      assert.is_true(rawget(texts, "TEST_ACTION_" .. action) ~= nil)
    end
    for _, action in ipairs({ "accept", "decline", "craft", "deliver", "components", "partial", "expire" }) do
      assert.is_true(rawget(texts, "TEST_NONE_" .. action) ~= nil)
    end
    for _, key in ipairs({ "new", "open", "accepted", "declined", "crafted", "delivered", "cancelled", "sent", "received",
      "race", "expired", "hidden", "noRecipe" }) do
      assert.is_true(rawget(texts, "TEST_LOG_" .. key) ~= nil)
    end
  end)
end)
