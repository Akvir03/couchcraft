-- Onglet Mes métiers : niveau, recettes et dernier scan de chacun de mes personnages.
local _, ns = ...
local L, Widgets, Text, Items = ns.L, ns.Widgets, ns.Text, ns.Items

local Tab = { key = "professions" }

local ROW_HEIGHT = 32
local SCAN_WIDTH, RECIPES_WIDTH, LEVEL_WIDTH = 120, 80, 220

local character = false -- false : tous mes personnages
local hideGathering = false
local widgets = {}

function Tab.title()
  return L.TAB_PROFESSIONS
end

local function myCharacters()
  local mine = {}
  for _, member in ipairs(ns.data.members) do
    if member.mine then mine[#mine + 1] = member end
  end
  return mine
end

-- Une même ligne sert de titre (personnage) ou de détail (métier).
local function createRow(row)
  Widgets.rowBackground(row)
  row.title = Widgets.text(row, "white")
  row.title:SetPoint("LEFT", 8, 0)
  row.seen = Widgets.text(row, "whiteSmall", "RIGHT")
  row.seen:SetPoint("RIGHT", -10, 0)

  row.icon = row:CreateTexture(nil, "ARTWORK")
  row.icon:SetSize(22, 22)
  row.icon:SetPoint("LEFT", 24, 0)

  row.scan = Widgets.text(row, "whiteSmall")
  row.scan:SetPoint("LEFT", row, "RIGHT", -SCAN_WIDTH, 0)
  row.recipes = Widgets.text(row, "whiteSmall", "CENTER")
  row.recipes:SetPoint("LEFT", row, "RIGHT", -(SCAN_WIDTH + RECIPES_WIDTH), 0)
  row.recipes:SetWidth(RECIPES_WIDTH - 10)
  row.bar = CreateFrame("Frame", nil, row, "ColoredProgressBarTemplate")
  row.bar:SetSize(LEVEL_WIDTH - 20, 29)
  row.bar:SetPoint("LEFT", row, "RIGHT", -(SCAN_WIDTH + RECIPES_WIDTH + LEVEL_WIDTH), 0)
  row.bar:SetFillTextureByColorType(ColoredProgressBarMixin.ColorType.Blue)
  row.hint = Widgets.text(row, "gold")
  row.hint:SetPoint("LEFT", row.bar, "LEFT", 6, 0)

  row.name = Widgets.text(row, "white")
  row.name:SetPoint("LEFT", row.icon, "RIGHT", 8, 0)
  row.name:SetPoint("RIGHT", row.bar, "LEFT", -8, 0)

  row:SetScript("OnClick", function(self)
    local profession = self.data.profession
    if profession and profession.recipes then ns.CatalogTab.open(profession.skillLine) end
  end)
end

local function updateRow(row, data)
  local profession = data.profession
  local scanned = profession and profession.scannedAt ~= nil
  row.title:SetShown(not profession)
  row.seen:SetShown(not profession)
  row.icon:SetShown(profession ~= nil)
  row.name:SetShown(profession ~= nil)
  row.bar:SetShown(scanned or false)
  row.recipes:SetShown(scanned or false)
  row.scan:SetShown(scanned or false)
  row.hint:SetShown(profession ~= nil and not scanned)

  if not profession then
    row.title:SetText(Widgets.classColored(data.member))
    Widgets.setSeen(row.seen, data.member)
    return
  end
  row.icon:SetTexture(Items.professionIcon(profession.skillLine))
  row.name:SetText(Items.professionName(profession.skillLine))
  if scanned then
    row.bar:SetFillPercent(profession.level / profession.maxLevel)
    row.bar:SetText(L.LEVEL_VALUE:format(profession.level, profession.maxLevel))
    row.recipes:SetText(profession.recipes and #profession.recipes or L.UNKNOWN_PRICE)
    row.scan:SetText(Text.ago(L, GetServerTime(), profession.scannedAt))
    row.name:SetTextColor(1, 1, 1)
  else
    row.hint:SetText(L.NEVER_SCANNED)
    row.name:SetTextColor(0.72, 0.72, 0.72)
  end
end

function Tab.create(parent)
  local selector = Widgets.dropdown(parent, 230, {
    prefix = L.CHARACTER_PREFIX,
    values = function()
      local values = { { value = false, text = L.ALL } }
      for _, member in ipairs(myCharacters()) do
        values[#values + 1] = { value = member.name, text = member.name }
      end
      return values
    end,
    get = function() return character end,
    set = function(value)
      character = value
      ns.Window.refresh()
    end,
  })
  selector:SetPoint("TOPLEFT", 74, -32)

  local gathering = Widgets.checkbox(parent, L.HIDE_GATHERING, function(checked)
    hideGathering = checked
    ns.Window.refresh()
  end)
  gathering:SetPoint("LEFT", selector, "RIGHT", 16, 0)

  widgets.list = Widgets.list(parent, { height = ROW_HEIGHT, create = createRow, update = updateRow })
  widgets.list:SetPoint("TOPLEFT", 8, -84)
  widgets.list:SetPoint("BOTTOMRIGHT", -8, 28)

  local scan = Widgets.columnHeader(parent, L.COLUMN_SCAN)
  scan:SetPoint("BOTTOMRIGHT", widgets.list, "TOPRIGHT", -27, 0)
  scan:SetWidth(SCAN_WIDTH + 4)
  local recipes = Widgets.columnHeader(parent, L.COLUMN_RECIPES)
  recipes:SetPoint("RIGHT", scan, "LEFT")
  recipes:SetWidth(RECIPES_WIDTH)
  local level = Widgets.columnHeader(parent, L.COLUMN_LEVEL)
  level:SetPoint("RIGHT", recipes, "LEFT")
  level:SetWidth(LEVEL_WIDTH)
  local name = Widgets.columnHeader(parent, L.COLUMN_PROFESSION)
  name:SetPoint("BOTTOMLEFT", widgets.list, "TOPLEFT", 4, 0)
  name:SetPoint("RIGHT", level, "LEFT")
end

function Tab.refresh()
  local rows, characters, recipeCount = {}, 0, 0
  for _, member in ipairs(myCharacters()) do
    if not character or member.name == character then
      characters = characters + 1
      rows[#rows + 1] = { member = member }
      for _, profession in ipairs(member.professions) do
        if not (hideGathering and ns.GATHERING[profession.skillLine]) then
          rows[#rows + 1] = { member = member, profession = profession }
          recipeCount = recipeCount + #(profession.recipes or {})
        end
      end
    end
  end
  widgets.list:SetRows(rows)
  ns.Window.setFooter(
    Text.count(characters, L.CHARACTERS_ONE, L.CHARACTERS_MANY) .. L.SEPARATOR
    .. Text.count(recipeCount, L.RECIPES_ONE, L.RECIPES_MANY), L.SCAN_HINT)
end

ns.Window.addTab(Tab)
