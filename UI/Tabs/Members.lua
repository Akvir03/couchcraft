-- Onglet Membres : joueurs de la guilde et des communautés, avec leurs métiers.
local _, ns = ...
local L, Widgets, Text, Items = ns.L, ns.Widgets, ns.Text, ns.Items

local Tab = { key = "members" }

local ROW_HEIGHT, LINE_HEIGHT = 32, 26
local ARROW_WIDTH, SEEN_WIDTH, GROUP_WIDTH, PROFESSIONS_WIDTH = 32, 95, 165, 230
local MAX_PROFESSIONS = 4

local filters = { text = "", group = false }
local onlineOnly, showWithoutAddon = false, false
local descending = false
local expandedName
local widgets = {}

function Tab.title()
  return L.TAB_MEMBERS
end

local function groupNames(member)
  local names = {}
  for _, group in ipairs(ns.data.groups) do
    if ns.Catalog.inGroup(member, group.id) then names[#names + 1] = group.name end
  end
  return table.concat(names, ", ")
end

local function rowHeight(member)
  if member.name ~= expandedName then return ROW_HEIGHT end
  return ROW_HEIGHT + math.max(2, #member.professions) * LINE_HEIGHT + 8 -- deux boutons à droite
end

local function toggleRow(row)
  if not row.data.professions then return end
  PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
  local name = row.data.name
  expandedName = expandedName ~= name and name or nil
  ns.Window.refresh()
end

local function createRow(row)
  Widgets.rowBackground(row)
  row.arrow = Widgets.expandArrow(row, function() toggleRow(row) end)
  row.arrow:SetPoint("TOPRIGHT", -7, -7)

  row.seen = Widgets.text(row, "whiteSmall")
  row.seen:SetPoint("TOPLEFT", row, "TOPRIGHT", -(ARROW_WIDTH + SEEN_WIDTH), -10)
  row.group = Widgets.text(row, "greySmall")
  row.group:SetPoint("TOPLEFT", row, "TOPRIGHT", -(ARROW_WIDTH + SEEN_WIDTH + GROUP_WIDTH), -10)
  row.group:SetWidth(GROUP_WIDTH - 8)

  local professionsLeft = -(ARROW_WIDTH + SEEN_WIDTH + GROUP_WIDTH + PROFESSIONS_WIDTH)
  row.professions = {}
  for i = 1, MAX_PROFESSIONS do
    local icon = row:CreateTexture(nil, "ARTWORK")
    icon:SetSize(20, 20)
    icon:SetPoint("TOPLEFT", row, "TOPRIGHT", professionsLeft + (i - 1) * 55, -6)
    local level = Widgets.text(row, "whiteSmall")
    level:SetPoint("LEFT", icon, "RIGHT", 4, 0)
    row.professions[i] = { icon = icon, level = level }
  end
  row.noAddon = Widgets.text(row, "greySmall")
  row.noAddon:SetPoint("TOPLEFT", row, "TOPRIGHT", professionsLeft, -10)
  row.noAddon:SetText(L.NO_ADDON)

  row.name = Widgets.text(row, "white")
  row.name:SetPoint("TOPLEFT", 10, -9)
  row.name:SetPoint("TOPRIGHT", professionsLeft - 8, -9)

  row.lines = {}
  row.recipes = Widgets.button(row, L.VIEW_RECIPES, 140, function()
    ns.CatalogTab.open(nil, row.data.name)
  end)
  row.recipes:SetPoint("TOPRIGHT", -8, -(ROW_HEIGHT + 2))
  row.whisper = Widgets.button(row, L.WHISPER, 140, ns.notAvailable)
  row.whisper:SetPoint("TOP", row.recipes, "BOTTOM", 0, -4)
  row:SetScript("OnClick", toggleRow)
end

local function describeProfession(profession)
  local text = L.PROFESSION_LEVEL:format(Items.professionName(profession.skillLine), profession.level)
  if profession.recipes then
    text = text .. L.SEPARATOR .. Text.count(#profession.recipes, L.RECIPES_ONE, L.RECIPES_MANY)
  end
  return text
end

local function updateRow(row, member)
  local professions = member.professions
  local expanded = member.name == expandedName
  row.name:SetText(Widgets.classColored(member))
  row.group:SetText(groupNames(member))
  Widgets.setSeen(row.seen, member)
  row.arrow:SetShown(professions ~= nil)
  row.arrow:SetExpanded(expanded)
  row.noAddon:SetShown(professions == nil)
  row.selected:SetShown(expanded)
  row.recipes:SetShown(expanded)
  row.whisper:SetShown(expanded and not member.mine)

  for i, slot in ipairs(row.professions) do
    local profession = professions and professions[i]
    slot.icon:SetShown(profession ~= nil)
    slot.level:SetShown(profession ~= nil)
    if profession then
      slot.icon:SetTexture(Items.professionIcon(profession.skillLine))
      slot.level:SetText(profession.level)
    end
  end

  for index = 1, math.max(#row.lines, expanded and #professions or 0) do
    local profession = expanded and professions[index]
    local line = row.lines[index]
    if profession and not line then
      line = Widgets.text(row, "whiteSmall")
      line:SetPoint("TOPLEFT", 26, -(ROW_HEIGHT + 6 + (index - 1) * LINE_HEIGHT))
      row.lines[index] = line
    end
    line:SetShown(profession and true or false)
    if profession then line:SetText(describeProfession(profession)) end
  end
end

function Tab.create(parent)
  local withoutAddon = Widgets.checkbox(parent, L.SHOW_WITHOUT_ADDON, function(checked)
    showWithoutAddon = checked
    ns.Window.refresh()
  end)
  withoutAddon:SetPoint("TOPRIGHT", -(withoutAddon.Text:GetStringWidth() + 14), -31)
  local online = Widgets.checkbox(parent, L.ONLINE, function(checked)
    onlineOnly = checked
    ns.Window.refresh()
  end)
  online:SetPoint("RIGHT", withoutAddon, "LEFT", -(online.Text:GetStringWidth() + 10), 0)
  local group = Widgets.groupDropdown(parent, 200, filters, ns.Window.refresh)
  group:SetPoint("RIGHT", online, "LEFT", -12, 0)
  local search = Widgets.searchBox(parent, function(text)
    if text == filters.text then return end
    filters.text = text
    ns.Window.refresh()
  end)
  search:SetPoint("LEFT", parent, "TOPLEFT", 74, -44)
  search:SetPoint("RIGHT", group, "LEFT", -14, 0)

  widgets.list = Widgets.list(parent, { height = rowHeight, create = createRow, update = updateRow })
  widgets.list:SetPoint("TOPLEFT", 8, -84)
  widgets.list:SetPoint("BOTTOMRIGHT", -8, 28)

  local seen = Widgets.columnHeader(parent, L.COLUMN_SEEN)
  seen:SetPoint("BOTTOMRIGHT", widgets.list, "TOPRIGHT", -31, 0)
  seen:SetWidth(ARROW_WIDTH + SEEN_WIDTH)
  local groups = Widgets.columnHeader(parent, L.COLUMN_GROUP)
  groups:SetPoint("RIGHT", seen, "LEFT")
  groups:SetWidth(GROUP_WIDTH)
  local professions = Widgets.columnHeader(parent, L.COLUMN_PROFESSIONS)
  professions:SetPoint("RIGHT", groups, "LEFT")
  professions:SetWidth(PROFESSIONS_WIDTH)
  local name = Widgets.columnHeader(parent, L.COLUMN_NAME, function()
    descending = not descending
    ns.Window.refresh()
  end)
  name:SetPoint("BOTTOMLEFT", widgets.list, "TOPLEFT", 4, 0)
  name:SetPoint("RIGHT", professions, "LEFT")
end

function Tab.refresh()
  local rows, withAddon, online = {}, 0, 0
  for _, member in ipairs(ns.data.members) do
    if member.professions then
      withAddon = withAddon + 1
      if member.online then online = online + 1 end
    end
    if (member.professions or showWithoutAddon)
      and (member.online or not onlineOnly)
      and ns.Catalog.inGroup(member, filters.group)
      and Text.contains(member.name, filters.text) then
      rows[#rows + 1] = member
    end
  end
  table.sort(rows, function(a, b)
    local nameA, nameB = Text.normalize(a.name), Text.normalize(b.name)
    if descending then return nameA > nameB end
    return nameA < nameB
  end)
  widgets.list:SetRows(rows)
  ns.Window.setFooter(
    Text.count(withAddon, L.MEMBERS_ONE, L.MEMBERS_MANY) .. L.SEPARATOR .. L.MANY_ONLINE:format(online),
    L.LAST_SYNC:format(Text.ago(L, GetServerTime(), ns.data.lastSync)))
end

ns.Window.addTab(Tab)
