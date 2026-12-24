-- Contrôle avant publication. Depuis la racine de l'addon : luajit tests/check_release.lua v0.1.0
package.path = "tests/support/?.lua;" .. package.path
local Release = require("release")

local function readFile(path)
  local file = assert(io.open(path, "r"))
  local content = file:read("*a")
  file:close()
  return content
end

local problem = Release.problem(arg[1], readFile("CouchCraft.toc"), readFile("CHANGELOG.md"))
print(problem or "Version " .. arg[1] .. " prête à publier.")
os.exit(problem and 1 or 0)
