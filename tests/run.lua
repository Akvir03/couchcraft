-- Lanceur de tests minimal, avec la syntaxe de busted (describe, it, before_each, assert.*).
-- Depuis la racine de l'addon : luajit tests/run.lua
package.path = "tests/support/?.lua;" .. package.path

local SPECS = {
  "signature", "profile", "merge", "store", "digest", "protocol", "outbox", "pieces", "sharing", "sync", "links", "orders", "orderlist", "orderlog", "parcels", "sha256", "testmode", "simulation", "livedata",
  "debug", "roster", "recipebook", "transport",
  "scanner", "external", "prices", "orderbook", "mailbox", "locales", "language", "media", "release",
}

local passed, failures = 0, {}
local names, setups = {}, {}

local function show(value, depth)
  if type(value) ~= "table" then return type(value) == "string" and ("%q"):format(value) or tostring(value) end
  if (depth or 0) > 4 then return "{…}" end
  local parts = {}
  for key, item in pairs(value) do parts[#parts + 1] = show(key) .. " = " .. show(item, (depth or 0) + 1) end
  table.sort(parts)
  return "{ " .. table.concat(parts, ", ") .. " }"
end

local function same(a, b)
  if type(a) ~= "table" or type(b) ~= "table" then return a == b end
  for key, value in pairs(a) do if not same(value, b[key]) then return false end end
  for key in pairs(b) do if a[key] == nil then return false end end
  return true
end

local function check(condition, message)
  if not condition then error(message, 3) end
end

assert = setmetatable({
  equals = function(expected, actual)
    check(expected == actual, "attendu " .. show(expected) .. ", obtenu " .. show(actual))
  end,
  same = function(expected, actual)
    check(same(expected, actual), "attendu " .. show(expected) .. ", obtenu " .. show(actual))
  end,
  not_equals = function(other, actual)
    check(other ~= actual, "valeur inattendue : " .. show(actual))
  end,
  is_true = function(value) check(value == true, "attendu true, obtenu " .. show(value)) end,
  is_false = function(value) check(value == false, "attendu false, obtenu " .. show(value)) end,
  is_nil = function(value) check(value == nil, "attendu nil, obtenu " .. show(value)) end,
}, { __call = function(_, value, message, ...)
  if not value then error(message or "assertion failed!", 2) end
  return value, message, ...
end })

function describe(name, body)
  names[#names + 1] = name
  setups[#setups + 1] = false
  body()
  names[#names], setups[#setups] = nil, nil
end

function before_each(body)
  setups[#setups] = body
end

function it(name, body)
  local ok, message = xpcall(function()
    for _, setup in ipairs(setups) do if setup then setup() end end
    body()
  end, function(message) return type(message) == "string" and message or show(message) end)
  if ok then
    passed = passed + 1
  else
    failures[#failures + 1] = table.concat(names, " > ") .. " > " .. name .. "\n    " .. message
  end
end

local wanted = arg[1]
for _, spec in ipairs(SPECS) do
  if not wanted or wanted == spec then
    local chunk, message = loadfile("tests/spec/" .. spec .. "_spec.lua")
    if chunk then
      local ok, err = pcall(chunk)
      if not ok then failures[#failures + 1] = spec .. " : " .. tostring(err) end
    else
      failures[#failures + 1] = message
    end
  end
end

for _, failure in ipairs(failures) do print("ÉCHEC " .. failure) end
print(("%d réussis, %d échecs"):format(passed, #failures))
os.exit(#failures == 0 and 0 or 1)
