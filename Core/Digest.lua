-- Résumé d'un ensemble de fiches : { [identifiant] = { signature, updatedAt, gone } }.
-- gone : fiche retirée par le nettoyage, dont il ne reste que la trace.
-- Module pur, sans API du jeu.
local _, ns = ...

local Digest = {}
ns.Digest = Digest

local function sortedIds(entries)
  local ids = {}
  for id in pairs(entries) do ids[#ids + 1] = id end
  table.sort(ids)
  return ids
end

-- Empreinte unique de l'ensemble. Sans les dates : deux fiches identiques n'ont pas à circuler.
function Digest.fingerprint(entries)
  local parts = {}
  for index, id in ipairs(sortedIds(entries)) do parts[index] = id .. "=" .. entries[id].signature end
  return ns.Signature.hash(table.concat(parts, "|"))
end

-- give : ce que l'autre n'a pas ou a en plus ancien ; want : l'inverse
function Digest.compare(mine, theirs)
  local give, want = {}, {}
  for _, id in ipairs(sortedIds(mine)) do
    local other = theirs[id]
    if mine[id].gone then
      -- plus rien à donner
    elseif not other or (other.signature ~= mine[id].signature and ns.Merge.isNewer(mine[id], other)) then
      give[#give + 1] = id
    end
  end
  for _, id in ipairs(sortedIds(theirs)) do
    local own = mine[id]
    if theirs[id].gone then
      -- plus rien à recevoir
    elseif not own or (own.signature ~= theirs[id].signature and ns.Merge.isNewer(theirs[id], own)) then
      want[#want + 1] = id
    end
  end
  return give, want
end
