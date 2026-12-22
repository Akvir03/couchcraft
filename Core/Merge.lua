-- Choix entre deux versions d'une même fiche. Module pur, sans API du jeu.
local _, ns = ...

local Merge = {}
ns.Merge = Merge

-- Vrai si candidate doit remplacer current. À date égale, la plus grande signature gagne :
-- la règle est arbitraire, mais elle donne le même résultat chez tout le monde.
function Merge.isNewer(candidate, current)
  if not current then return true end
  if candidate.updatedAt ~= current.updatedAt then return candidate.updatedAt > current.updatedAt end
  return candidate.signature > current.signature
end
