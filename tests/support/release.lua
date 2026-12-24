-- Contrôle fait avant chaque publication : tag, version du .toc et journal doivent concorder.
local Release = {}

function Release.version(toc)
  return toc:match("## Version: ([^\r\n]+)")
end

-- Version la plus récente du journal
function Release.latest(changelog)
  return changelog:match("\n## ([^\r\n]+)")
end

local function isKnownKind(version)
  local kind = version:match("^%d+%.%d+%.%d+(.*)$")
  if not kind then return false end
  return kind == "" or kind:match("^%-alpha%.%d+$") ~= nil or kind:match("^%-beta%.%d+$") ~= nil
end

-- Raison de ne pas publier, ou nil si tout va bien
function Release.problem(tag, toc, changelog)
  local version, latest = Release.version(toc), Release.latest(changelog)
  if tag ~= "v" .. version then
    return ("Le tag %s ne correspond pas à la version %s du .toc."):format(tostring(tag), version)
  end
  if latest ~= version then return ("Le journal commence par %s, pas par %s."):format(tostring(latest), version) end
  if not isKnownKind(version) then return ("Version non reconnue : %s."):format(version) end
  if not toc:match("## X%-Curse%-Project%-ID: %d+") then return "Le numéro du projet CurseForge manque dans le .toc." end
end

return Release
