-- Contenu du catalogue : filtres, tri et coût. Module pur, sans API du jeu.
local _, ns = ...

local Catalog = {}
ns.Catalog = Catalog

-- Herboristerie, minage, dépeçage et pêche
ns.GATHERING = { [182] = true, [186] = true, [393] = true, [356] = true }

local MAX_PRICE_AGE = 21 -- jours

-- Prix d'un composant : le moins cher entre le marchand et l'Hôtel des ventes, ou nil.
-- age : jours depuis que l'objet a été vu à l'Hôtel des ventes. Trop ancien, son prix ne veut plus rien dire.
function Catalog.unitPrice(vendor, auction, age)
  if not age or age > MAX_PRICE_AGE then auction = nil end
  if vendor and auction then return math.min(vendor, auction) end
  return vendor or auction
end

-- Coût des composants en cuivre, ou nil si aucun prix n'est connu.
-- Deuxième résultat : vrai s'il manque des prix, le coût est alors un minimum.
function Catalog.cost(reagents, prices)
  local total, missing = 0, 0
  for _, reagent in ipairs(reagents) do
    local price = prices[reagent.itemID]
    if price then total = total + price * reagent.quantity else missing = missing + 1 end
  end
  if missing == #reagents then return nil, false end
  return math.ceil(total), missing > 0 -- un marchand vend parfois par lot : 2,5 cuivres l'unité
end

function Catalog.inGroup(member, group)
  if not group then return true end
  for _, id in ipairs(member.groups) do
    if id == group then return true end
  end
  return false
end

-- En ligne d'abord, puis le meilleur niveau, puis l'ordre alphabétique.
local function compareCrafters(a, b)
  if a.member.online ~= b.member.online then return a.member.online end
  if a.level ~= b.level then return a.level > b.level end
  return a.member.name < b.member.name
end

local function findCrafters(members, group)
  local byRecipe = {}
  for _, member in ipairs(members) do
    if Catalog.inGroup(member, group) then
      for _, profession in ipairs(member.professions or {}) do
        for _, recipeID in ipairs(profession.recipes or {}) do
          local list = byRecipe[recipeID] or {}
          byRecipe[recipeID] = list
          list[#list + 1] = { member = member, level = profession.level }
        end
      end
    end
  end
  return byRecipe
end

local function matches(row, search)
  if ns.Text.contains(row.name, search) then return true end
  for _, crafter in ipairs(row.crafters) do
    if ns.Text.contains(crafter.member.name, search) then return true end
  end
  return false
end

local SORT_VALUES = {
  cost = function(row) return row.cost end,
  crafters = function(row) return #row.crafters end,
}

-- Coûts complets, puis partiels, puis inconnus
local function costRank(row)
  return row.cost and (row.isPartial and 2 or 1) or 3
end

-- Un coût partiel ou inconnu reste en fin de liste, quel que soit le sens.
local function sortRows(rows, sortBy, descending)
  local getValue = SORT_VALUES[sortBy]
  table.sort(rows, function(a, b)
    if sortBy == "cost" and costRank(a) ~= costRank(b) then return costRank(a) < costRank(b) end
    if getValue then
      local valueA, valueB = getValue(a), getValue(b)
      if valueA ~= valueB then
        if descending then return valueA > valueB end
        return valueA < valueB
      end
    elseif descending and a.sortName ~= b.sortName then
      return a.sortName > b.sortName
    end
    if a.sortName ~= b.sortName then return a.sortName < b.sortName end
    return a.recipeID < b.recipeID
  end)
end

-- filters : text, group, onlineOnly, sortBy, descending
-- getName(recipe) : nom affiché de l'objet fabriqué
-- Renvoie { [skillLine] = lignes triées }
function Catalog.build(data, filters, getName)
  local result = {}
  local crafters = findCrafters(data.members, filters.group)
  local search = filters.text ~= "" and filters.text or nil

  for recipeID, list in pairs(crafters) do
    local recipe = data.recipes[recipeID]
    if recipe then
      table.sort(list, compareCrafters)
      local online = 0
      for _, crafter in ipairs(list) do
        if crafter.member.online then online = online + 1 end
      end
      local name = getName(recipe)
      local row = {
        recipeID = recipeID, recipe = recipe, crafters = list, online = online,
        name = name, sortName = ns.Text.normalize(name),
      }
      row.cost, row.isPartial = Catalog.cost(recipe.reagents, data.prices)
      if (online > 0 or not filters.onlineOnly) and (not search or matches(row, search)) then
        local rows = result[recipe.skillLine] or {}
        result[recipe.skillLine] = rows
        rows[#rows + 1] = row
      end
    end
  end

  for _, rows in pairs(result) do sortRows(rows, filters.sortBy, filters.descending) end
  return result
end

-- Nombre de joueurs différents capables de fabriquer au moins une des lignes.
function Catalog.countCrafters(rows)
  local seen, total = {}, 0
  for _, row in ipairs(rows) do
    for _, crafter in ipairs(row.crafters) do
      if not seen[crafter.member] then
        seen[crafter.member] = true
        total = total + 1
      end
    end
  end
  return total
end
