local load = require("addon")

-- Clés construites dans le code : L["STATUS_" .. x], ou données par leur nom.
local PREFIXES = { "^LANGUAGE_", "^STATUS_%l", "^FILTER_", "^STAGE_", "^ROLE_", "^STEP_", "^PROVIDED_", "^LOG_%l", "^SCAN_RESULT_", "^LINK_RESULT_", "^ORDER_RESULT_", "^ORDER_NEWS_",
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
  local texts, used, code = load("Locales/frFR.lua").locales.frFR, {}, {}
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

describe("Textes anglais", function()
  local french, english = load("Locales/frFR.lua").locales.frFR, load("Locales/enUS.lua").locales.enUS

  -- Mots identiques dans les deux langues
  local SAME = {
    ADDON_NAME = true, ZERO_IS_MANY = true, DEBUG_FORMAT = true, LEVEL_VALUE = true, PROFESSION_LEVEL = true, ORDER_ITEM = true,
    LOG_ITEM = true, UNKNOWN_PRICE = true, SEPARATOR = true, CHAT_SEPARATOR = true, LIST_SEPARATOR = true, UNKNOWN_MARK = true,
    SECTION_NOTIFICATIONS = true, TAB_OPTIONS = true, VERSION = true, TEST_CRAFTER = true, ORDER_CLIENT = true,
    LANGUAGE_frFR = true, LANGUAGE_enUS = true, ORDER_NOTE_LABEL = true,
  }

  local function formats(text)
    local list = {}
    for one in text:gsub("%%%%", ""):gmatch("%%[%d.]*%a") do list[#list + 1] = one end
    return list
  end

  it("a les mêmes clés que le français", function()
    local different = {}
    for key, text in pairs(french) do if type(english[key]) ~= type(text) then different[#different + 1] = key end end
    for key in pairs(english) do if french[key] == nil then different[#different + 1] = key end end
    assert.same({}, different)
  end)

  it("a les mêmes valeurs à remplir, dans le même ordre", function()
    local different = {}
    for key, text in pairs(french) do
      if type(text) == "string" and key ~= "DATE_DAY" then
        local a, b = formats(text), formats(english[key])
        if table.concat(a, " ") ~= table.concat(b, " ") then different[#different + 1] = key end
      end
    end
    assert.same({}, different)
  end)

  it("n'a pas de texte resté en français", function()
    local left = {}
    for key, text in pairs(english) do
      if type(text) == "string" and key ~= "LANGUAGE_frFR" then
        local isFrench = text:find(" [:;!?]") ~= nil
        for _, letter in ipairs({ "é", "è", "ê", "à", "ç", "ù", "û", "ô", "î", "œ", "É", "À", "«", "»" }) do
          isFrench = isFrench or text:find(letter, 1, true) ~= nil
        end
        if isFrench or (text == french[key] and not SAME[key]) then left[#left + 1] = key end
      end
    end
    assert.same({}, left)
  end)

  it("a douze mois dans chaque langue", function()
    assert.same({ 12, 12 }, { #french.MONTHS, #english.MONTHS })
  end)
end)

-- La langue choisie n'est connue qu'après le chargement : un texte lu avant resterait vide.
describe("Chargement des fichiers", function()
  local anything = {}
  setmetatable(anything, {
    __index = function() return anything end, __call = function() return anything end, __newindex = function() end,
    __add = function() return 1 end, __sub = function() return 1 end, __mul = function() return 1 end, __div = function() return 1 end,
    __unm = function() return 1 end, __concat = function() return "" end,
  })

  it("aucun fichier ne lit un texte avant que la langue soit choisie", function()
    local early, current = {}, nil
    local L = setmetatable({}, { __index = function(_, key) early[#early + 1] = current .. " : " .. tostring(key) return "" end })
    local ns = setmetatable({}, { __index = function(_, key) return key == "L" and L or anything end })
    local env = setmetatable({}, { __index = function(_, key) if _G[key] ~= nil then return _G[key] end return anything end })
    for _, path in ipairs(sources()) do
      if path:match("^UI/") or path:match("^Game/") then
        current = path
        setfenv(assert(loadfile(path)), env)("CouchCraft", ns)
      end
    end
    assert.same({}, early)
  end)
end)
