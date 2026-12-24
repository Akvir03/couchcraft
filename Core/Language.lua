-- Choix de la langue des textes. Module pur, sans API du jeu.
-- ns.L est la même table pour tous les fichiers : elle est remplie une fois le réglage connu,
-- après le chargement. Aucun fichier ne doit donc lire un texte pendant son chargement.
local _, ns = ...

local Language = { AUTO = "auto", FALLBACK = "enUS" }
ns.Language = Language

-- Une clé oubliée s'affiche telle quelle au lieu de provoquer une erreur.
ns.L = setmetatable({}, { __index = function(_, key) return key end })

-- choice : réglage du joueur ; gameLocale : langue du jeu
function Language.resolve(choice, gameLocale)
  if ns.locales[choice] then return choice end
  return ns.locales[gameLocale] and gameLocale or Language.FALLBACK
end

function Language.use(choice, gameLocale)
  Language.current = Language.resolve(choice, gameLocale)
  for key, text in pairs(ns.locales[Language.current]) do ns.L[key] = text end
end
