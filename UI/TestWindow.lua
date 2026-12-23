-- Fenêtre « Mode test » : personnages fictifs, simulations et journal. Ouverte par /couch test, par le
-- bandeau de la fenêtre principale ou par les options, une fois le mode débloqué.
local _, ns = ...
local L, Widgets, Items, Text, Theme = ns.L, ns.Widgets, ns.Items, ns.Text, ns.Theme
local TestMode = ns.TestMode

local TestWindow = {}
ns.TestWindow = TestWindow

local WIDTH, HEIGHT, LEFT = 500, 572, 18
local CHARACTER_HEIGHT, ACTION_HEIGHT, GAP = 24, 26, 6
local BANNER_TOP, CHARACTERS_TOP, ACTIONS_TOP, JOURNAL_TOP = -36, -98, -208, -364
local WARNING = { 1, 0.45, 0.38 }

-- Couleur des lignes du journal ; les autres sont blanches
local LOG_COLORS = {
  sent = Theme.GOLD, received = Theme.GOLD, race = { 1, 0.55, 0.25 },
  none = { 0.72, 0.72, 0.72 }, hidden = { 0.72, 0.72, 0.72 }, noRecipe = { 0.72, 0.72, 0.72 },
}

local window

---------------------------------------------------------------------------
-- Textes
---------------------------------------------------------------------------
local function describeCharacter(character)
  if not character.skillLine then return L.TEST_CLIENT end
  local count = #character.recipes
  return L.TEST_CRAFTER:format(Items.professionName(character.skillLine), character.level,
    count > 0 and Text.count(count, L.RECIPES_ONE, L.RECIPES_MANY) or L.TEST_NO_RECIPE)
end

local function describeItems(items)
  local ids, texts = {}, {}
  for itemID in pairs(items) do ids[#ids + 1] = itemID end
  table.sort(ids)
  for index, itemID in ipairs(ids) do texts[index] = L.ORDER_ITEM:format(items[itemID], Items.name(itemID)) end
  return table.concat(texts, L.LIST_SEPARATOR)
end

-- Les textes du journal reçoivent toujours : qui, quoi, à qui.
local function describeEntry(entry)
  if entry.key == "none" then return L["TEST_NONE_" .. entry.action] end
  local what = entry.recipeID and ns.OrderBook.describe(entry) or entry.items and describeItems(entry.items) or ""
  return L["TEST_LOG_" .. entry.key]:format(entry.who or "", what, entry.to or "")
end

---------------------------------------------------------------------------
-- Actions
---------------------------------------------------------------------------
-- Sans attendre, pour voir tout de suite l'effet du bouton
local function update()
  ns.OrderBook.announce()
  ns.loadData()
  ns.Window.refresh()
end

local function simulate(action)
  TestMode.simulate(ns.db, action, ns.me, GetServerTime(), math.random)
  update()
end

---------------------------------------------------------------------------
-- Création
---------------------------------------------------------------------------
local function addTitle(text, top)
  local title = Widgets.text(window, "section")
  title:SetPoint("TOPLEFT", LEFT, top)
  title:SetText(text)
end

local function createBanner()
  local banner = CreateFrame("Frame", nil, window)
  banner:SetPoint("TOPLEFT", LEFT, BANNER_TOP)
  banner:SetPoint("TOPRIGHT", -LEFT, BANNER_TOP)
  banner:SetHeight(52)
  Theme.box(banner, "warning")
  local title = Widgets.text(banner, "gold")
  title:SetPoint("TOPLEFT", 9, -6)
  title:SetTextColor(unpack(WARNING))
  title:SetText(L.TEST_BANNER)
  for index, text in ipairs({ L.TEST_LOCAL, L.TEST_MARKED }) do
    local line = Widgets.text(banner, "whiteSmall")
    line:SetPoint("TOPLEFT", 9, -7 - index * 14)
    line:SetText(text)
  end
end

local function createCharacters()
  addTitle(L.TEST_CHARACTERS, CHARACTERS_TOP)
  local panel = Widgets.panel(window)
  panel:SetPoint("TOPLEFT", LEFT, CHARACTERS_TOP - 18)
  panel:SetPoint("TOPRIGHT", -LEFT, CHARACTERS_TOP - 18)
  local characters = TestMode.characters(ns.db)
  panel:SetHeight(#characters * CHARACTER_HEIGHT + 6)
  window.characters = {}
  for index, character in ipairs(characters) do
    local check = Widgets.checkbox(panel, Widgets.classColored(character), function(checked)
      TestMode.setShown(ns.db, character.name, checked)
      update()
    end)
    check:SetPoint("TOPLEFT", 9, -7 - (index - 1) * CHARACTER_HEIGHT)
    check.detail = Widgets.text(panel, "greySmall")
    check.detail:SetPoint("LEFT", check, "LEFT", 150, 0)
    window.characters[index] = check
  end
end

local function createActions()
  addTitle(L.TEST_SIMULATE, ACTIONS_TOP)
  local width = (WIDTH - 2 * LEFT - GAP) / 2
  for index, action in ipairs(TestMode.ACTIONS) do
    local button = Widgets.button(window, L["TEST_ACTION_" .. action], width, function() simulate(action) end)
    local column, line = (index - 1) % 2, math.floor((index - 1) / 2)
    button:SetPoint("TOPLEFT", LEFT + column * (width + GAP), ACTIONS_TOP - 18 - line * ACTION_HEIGHT)
    local text = button:GetFontString()
    text:ClearAllPoints()
    text:SetPoint("LEFT", 9, 0)
  end
end

-- Une longue ligne ne tient pas toujours : on la lit au survol.
local function showEntry(row)
  if not row.text:IsTruncated() then return end
  GameTooltip:SetOwner(row, "ANCHOR_CURSOR")
  GameTooltip:SetText(row.text:GetText(), 1, 1, 1, 1, true)
  GameTooltip:Show()
end

local function createJournal()
  addTitle(L.TEST_JOURNAL, JOURNAL_TOP)
  window.journal = Widgets.list(window, {
    height = 16,
    create = function(row)
      row.time = Widgets.text(row, "greySmall")
      row.time:SetPoint("LEFT", 5, 0)
      row.text = Widgets.text(row, "whiteSmall")
      row.text:SetPoint("LEFT", 46, 0)
      row.text:SetPoint("RIGHT", -4, 0)
      row:SetScript("OnEnter", showEntry)
      row:SetScript("OnLeave", GameTooltip_Hide)
    end,
    update = function(row, entry)
      row.time:SetText(date("%H:%M", entry.t))
      row.text:SetText(describeEntry(entry))
      local color = LOG_COLORS[entry.key]
      if color then row.text:SetTextColor(unpack(color)) else row.text:SetTextColor(1, 1, 1) end
    end,
  })
  window.journal:SetPoint("TOPLEFT", LEFT, JOURNAL_TOP - 18)
  window.journal:SetPoint("BOTTOMRIGHT", -LEFT, 44)
end

local function create()
  window = CreateFrame("Frame", "CouchCraftTestFrame", UIParent)
  window:Hide()
  window:SetSize(WIDTH, HEIGHT)
  window:SetPoint("LEFT", 40, 0)
  window:SetToplevel(true)
  window:SetClampedToScreen(true)
  window:EnableMouse(true)
  window:SetMovable(true)
  window:RegisterForDrag("LeftButton")
  window:SetScript("OnDragStart", window.StartMoving)
  window:SetScript("OnDragStop", function()
    window:StopMovingOrSizing()
    window:SetUserPlaced(false)
  end)
  tinsert(UISpecialFrames, "CouchCraftTestFrame") -- fermeture avec Échap
  Theme.window(window)
  Widgets.titlePlate(window, L.TEST_TITLE, 180)
  Widgets.closeButton(window, function() window:Hide() end)

  createBanner()
  createCharacters()
  createActions()
  createJournal()

  local footer = Widgets.text(window, "greySmall")
  footer:SetPoint("BOTTOMLEFT", LEFT, 19)
  footer:SetText(L.TEST_FOOTER)
  local clear = Widgets.button(window, L.TEST_CLEAR, 170, function()
    TestMode.clear(ns.db)
    update()
  end)
  clear:SetPoint("BOTTOMRIGHT", -LEFT, 14)
end

---------------------------------------------------------------------------
-- Affichage
---------------------------------------------------------------------------
function TestWindow.refresh()
  if not window or not window:IsShown() then return end
  for index, character in ipairs(TestMode.characters(ns.db)) do
    window.characters[index]:SetChecked(character.shown)
    window.characters[index].detail:SetText(describeCharacter(character))
  end
  window.journal:SetRows(ns.db.test.journal)
  window.journal:ScrollToEnd()
end

function TestWindow.open()
  if not window then create() end
  window:Show()
  TestWindow.refresh()
end

-- À appeler après chaque activation ou désactivation
function TestWindow.modeChanged()
  local active = TestMode.isActive(ns.db)
  ns.print(active and L.TEST_ON or L.TEST_OFF)
  if active then
    TestWindow.open()
  elseif window then
    window:Hide()
  end
  update()
end

-- Bandeau de la fenêtre principale, qui ouvre celle-ci. Affiché tant que le mode est activé.
function TestWindow.createReminder(parent)
  local reminder = CreateFrame("Button", nil, parent)
  reminder:SetSize(118, 17)
  Theme.box(reminder, "warning")
  local text = Widgets.text(reminder, "goldSmall", "CENTER")
  text:SetPoint("CENTER")
  text:SetTextColor(unpack(WARNING))
  text:SetText(L.TEST_BANNER)
  reminder:SetScript("OnClick", TestWindow.open)
  return reminder
end
