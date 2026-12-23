-- Onglet Catalogue : une ligne par objet fabricable, dépliable pour voir les crafteurs.
local _, ns = ...
local L, Widgets, Text, Items = ns.L, ns.Widgets, ns.Text, ns.Items

local Tab = { key = "catalog" }
ns.CatalogTab = Tab

local ROW_HEIGHT, CRAFTER_HEIGHT, DETAIL_TOP, DETAIL_BOTTOM = 43, 25, 20, 7
local REAGENT_SIZE, MAX_REAGENTS = 22, 8
local ARROW_WIDTH, COST_WIDTH = 32, 104
local REAGENTS_WIDTH = MAX_REAGENTS * (REAGENT_SIZE + 3) + 8
local SIDE_WIDTH = 153

local filters = { text = "", group = false, onlineOnly = false, sortBy = "name", descending = false }
local selectedSkill  -- métier affiché
local expandedRecipe -- recette dépliée
local widgets = {}

function Tab.title()
  return L.TAB_CATALOG
end

---------------------------------------------------------------------------
-- Colonne des métiers
---------------------------------------------------------------------------
local function createProfessionRow(row)
  Widgets.itemBackground(row)
  row.icon = row:CreateTexture(nil, "ARTWORK")
  row.icon:SetSize(20, 20)
  row.icon:SetPoint("LEFT", 5, 0)
  row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  row.count = Widgets.text(row, "greySmall", "RIGHT")
  row.count:SetPoint("RIGHT", -6, 0)
  row.name = Widgets.text(row, "goldSmall")
  row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
  row.name:SetPoint("RIGHT", row.count, "LEFT", -4, 0)
  row:SetScript("OnClick", function(self)
    PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
    selectedSkill = self.data.skillLine
    expandedRecipe = nil
    ns.Window.refresh()
  end)
end

local function updateProfessionRow(row, data)
  row.icon:SetTexture(Items.professionIcon(data.skillLine))
  row.name:SetText(data.name)
  row.count:SetText(data.count)
  Widgets.setItemSelected(row, data.skillLine == selectedSkill)
end

---------------------------------------------------------------------------
-- Lignes de recettes
---------------------------------------------------------------------------
local function rowHeight(data)
  if data.recipeID ~= expandedRecipe then return ROW_HEIGHT end
  return ROW_HEIGHT + DETAIL_TOP + (#data.crafters + 1) * CRAFTER_HEIGHT + DETAIL_BOTTOM -- et « Demander à tous »
end

local function toggleRow(row)
  PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
  local recipeID = row.data.recipeID
  expandedRecipe = expandedRecipe ~= recipeID and recipeID or nil
  ns.Window.refresh()
end

-- index : place sous la recette
local function placeLine(line, index)
  local top = -(ROW_HEIGHT + DETAIL_TOP + (index - 1) * CRAFTER_HEIGHT)
  line:SetPoint("TOPLEFT", 46, top)
  line:SetPoint("TOPRIGHT", -6, top)
end

-- crafter absent : à tous
local function openOrder(data, crafter)
  ns.OrderWindow.open(Tab.content, {
    member = crafter and crafter.member, level = crafter and crafter.level,
    recipeID = data.recipeID, recipe = data.recipe, name = data.name,
  })
end

local function createEveryoneLine(row)
  local line = CreateFrame("Frame", nil, row)
  line:SetHeight(CRAFTER_HEIGHT)
  local text = Widgets.text(line, "greySmall")
  text:SetPoint("LEFT")
  text:SetText(L.EVERYONE_WHO_CAN)
  Widgets.button(line, L.ASK_ALL, 100, function() openOrder(row.data) end):SetPoint("RIGHT")
  return line
end

local function createCrafterLine(row, index)
  local line = CreateFrame("Frame", nil, row)
  line:SetHeight(CRAFTER_HEIGHT)
  placeLine(line, index)
  line.name = Widgets.text(line, "white")
  line.name:SetPoint("LEFT")
  line.name:SetWidth(170)
  line.level = Widgets.text(line, "whiteSmall")
  line.level:SetPoint("LEFT", 178, 0)
  line.level:SetWidth(115)
  line.seen = Widgets.text(line, "whiteSmall")
  line.seen:SetPoint("LEFT", 300, 0)
  line.order = Widgets.button(line, L.ORDER, 80, function() openOrder(row.data, line.crafter) end)
  line.order:SetPoint("RIGHT")
  return line
end

local function createRecipeRow(row)
  Widgets.expandableBackground(row, ROW_HEIGHT)
  row.icon = Widgets.itemIcon(row, 31, true)
  row.icon:SetPoint("TOPLEFT", 6, -6)

  row.arrow = Widgets.expandArrow(row, function() toggleRow(row) end)
  row.arrow:SetPoint("TOPRIGHT", -6, -12)

  row.cost = Widgets.text(row, "white", "RIGHT")
  row.atLeast = Widgets.text(row, "greySmall", "RIGHT")
  row.atLeast:SetPoint("TOPRIGHT", -ARROW_WIDTH - 5, -8)
  row.atLeast:SetText(L.AT_LEAST)

  row.reagents = Widgets.reagentRow(row, REAGENT_SIZE, MAX_REAGENTS)
  row.reagents:SetPoint("TOPLEFT", row, "TOPRIGHT", -(ARROW_WIDTH + COST_WIDTH + REAGENTS_WIDTH - 5), -11)

  row.name = Widgets.text(row, "name")
  row.name:SetPoint("TOPLEFT", 46, -8)
  row.name:SetPoint("TOPRIGHT", -(ARROW_WIDTH + COST_WIDTH + REAGENTS_WIDTH + 8), -8)
  row.subtitle = Widgets.text(row, "greySmall")
  row.subtitle:SetPoint("TOPLEFT", 46, -24)
  row.subtitle:SetPoint("TOPRIGHT", -(ARROW_WIDTH + COST_WIDTH + REAGENTS_WIDTH + 8), -24)

  row.detailTitle = Widgets.text(row, "goldSmall")
  row.detailTitle:SetPoint("TOPLEFT", 46, -(ROW_HEIGHT + 6))
  row.detailTitle:SetText(L.CAN_CRAFT)
  row.lines, row.everyone = {}, createEveryoneLine(row)
  row:SetScript("OnClick", toggleRow)
end

local function describeCrafters(data)
  local text = Text.count(#data.crafters, L.CRAFTERS_ONE, L.CRAFTERS_MANY)
  if data.online == 1 then
    -- Les crafteurs en ligne sont triés en premier.
    return text .. L.SEPARATOR .. L.ONE_ONLINE:format(data.crafters[1].member.name)
  elseif data.online > 1 then
    return text .. L.SEPARATOR .. L.MANY_ONLINE:format(data.online)
  end
  return text
end

local function updateRecipeRow(row, data)
  local expanded = data.recipeID == expandedRecipe
  row.icon:SetRecipe(data.recipe)
  row.icon.tooltipLine = L.TOOLTIP_CRAFTERS:format(Text.count(#data.crafters, L.CRAFTERS_ONE, L.CRAFTERS_MANY))
  row.name:SetText(data.name)
  row.name:SetTextColor(Items.recipeColor(data.recipe))
  row.subtitle:SetText(describeCrafters(data))
  row.reagents:SetReagents(data.recipe.reagents)
  row.cost:SetText(Widgets.money(data.cost))
  row.cost:SetPoint("TOPRIGHT", -ARROW_WIDTH - 5, data.isPartial and -22 or -15)
  row.atLeast:SetShown(data.isPartial)
  row.arrow:SetExpanded(expanded)
  row.selected:SetShown(expanded)
  row.detailTitle:SetShown(expanded)
  row.everyone:SetShown(expanded)
  placeLine(row.everyone, #data.crafters + 1)

  local professionName = Items.professionName(data.recipe.skillLine)
  for index = 1, math.max(#row.lines, expanded and #data.crafters or 0) do
    local crafter = expanded and data.crafters[index]
    local line = row.lines[index]
    if crafter and not line then
      line = createCrafterLine(row, index)
      row.lines[index] = line
    end
    line:SetShown(crafter and true or false)
    if crafter then
      line.crafter = crafter
      local name = Widgets.classColored(crafter.member)
      line.name:SetText(crafter.member.mine and L.YOU:format(name) or name)
      line.level:SetText(L.PROFESSION_LEVEL:format(professionName, crafter.level))
      Widgets.setSeen(line.seen, crafter.member)
      line.order:SetShown(not crafter.member.isMe)
    end
  end
end

---------------------------------------------------------------------------
-- Construction de l'onglet
---------------------------------------------------------------------------
local function sortBy(column)
  if filters.sortBy == column then
    filters.descending = not filters.descending
  else
    filters.sortBy = column
    filters.descending = column == "crafters" -- le plus de crafteurs d'abord
  end
  widgets.sort:GenerateMenu()
  ns.Window.refresh()
end

function Tab.create(parent)
  local onlineOnly = Widgets.checkbox(parent, L.CRAFTER_ONLINE, function(checked)
    filters.onlineOnly = checked
    ns.Window.refresh()
  end)
  onlineOnly:SetPoint("TOPRIGHT", -(onlineOnly.Text:GetStringWidth() + 18), -32)

  widgets.sort = Widgets.dropdown(parent, 100, {
    prefix = L.SORT_PREFIX,
    values = function()
      return {
        { value = "name", text = L.SORT_NAME },
        { value = "cost", text = L.SORT_COST },
        { value = "crafters", text = L.SORT_CRAFTERS },
      }
    end,
    get = function() return filters.sortBy end,
    set = function(value)
      if filters.sortBy ~= value then sortBy(value) end
    end,
  })
  widgets.sort:SetPoint("RIGHT", onlineOnly, "LEFT", -12, 0)

  local group = Widgets.groupDropdown(parent, 115, filters, ns.Window.refresh)
  group:SetPoint("RIGHT", widgets.sort, "LEFT", -10, 0)

  widgets.search = Widgets.searchBox(parent, function(text)
    if text == filters.text then return end
    filters.text = text
    ns.Window.refresh()
  end)
  widgets.search:SetPoint("LEFT", parent, "TOPLEFT", 54, -40)
  widgets.search:SetPoint("RIGHT", group, "LEFT", -14, 0)

  widgets.professions = Widgets.list(parent, {
    height = 26, spacing = 2, create = createProfessionRow, update = updateProfessionRow,
  })
  widgets.professions:SetPoint("TOPLEFT", 12, -58)
  widgets.professions:SetPoint("BOTTOMLEFT", 12, 30)
  widgets.professions:SetWidth(SIDE_WIDTH)

  widgets.recipes = Widgets.list(parent, {
    height = rowHeight, create = createRecipeRow, update = updateRecipeRow,
    columnsLeft = 40, columnsRight = ARROW_WIDTH,
    columns = {
      { text = L.COLUMN_ITEM, onClick = function() sortBy("name") end },
      { text = L.COLUMN_REAGENTS, width = REAGENTS_WIDTH },
      { text = L.COLUMN_COST, width = COST_WIDTH, justify = "RIGHT", onClick = function() sortBy("cost") end },
    },
  })
  widgets.recipes:SetPoint("TOPLEFT", widgets.professions, "TOPRIGHT", 8, 0)
  widgets.recipes:SetPoint("BOTTOMRIGHT", -12, 30)

  widgets.empty = Widgets.text(widgets.recipes, "white", "CENTER")
  widgets.empty:SetPoint("CENTER")
end

function Tab.refresh()
  local rowsBySkill = ns.Catalog.build(ns.data, filters, Items.recipeName)
  local professions = {}
  for skillLine, rows in pairs(rowsBySkill) do
    professions[#professions + 1] =
      { skillLine = skillLine, name = Items.professionName(skillLine), count = #rows }
  end
  table.sort(professions, function(a, b) return Text.normalize(a.name) < Text.normalize(b.name) end)

  -- Le métier choisi n'a plus de résultat : on montre le premier qui en a.
  if not rowsBySkill[selectedSkill] then selectedSkill = professions[1] and professions[1].skillLine end
  local rows = rowsBySkill[selectedSkill] or {}

  widgets.professions:SetRows(professions)
  widgets.recipes:SetRows(rows)
  widgets.empty:SetShown(#rows == 0)
  widgets.empty:SetText(next(ns.data.recipes) and L.CATALOG_EMPTY or L.CATALOG_NO_DATA)

  local left
  if #rows > 0 then
    left = L.CATALOG_FOOTER:format(Items.professionName(selectedSkill),
      Text.count(#rows, L.RECIPES_ONE, L.RECIPES_MANY) .. L.SEPARATOR
      .. Text.count(ns.Catalog.countCrafters(rows), L.CRAFTERS_ONE, L.CRAFTERS_MANY))
  end
  ns.Window.setFooter(left, Widgets.priceDate())
end

-- Ouvre le catalogue depuis un autre onglet, sur un métier ou une recherche.
function Tab.open(skillLine, text)
  if skillLine then selectedSkill = skillLine end
  expandedRecipe = nil
  filters.text = text or ""
  ns.Window.showTab(Tab.key)
  widgets.search:SetText(filters.text)
end

ns.Window.addTab(Tab)
