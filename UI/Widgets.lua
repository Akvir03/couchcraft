-- Petits éléments d'interface partagés par les onglets, bâtis sur les modèles du jeu.
local _, ns = ...
local L = ns.L

local Widgets = {}
ns.Widgets = Widgets

-- Action d'un bouton dont la fonction arrive dans une prochaine étape.
function ns.notAvailable()
  ns.print(L.NOT_AVAILABLE)
end

local SCROLL_BAR_TEMPLATE = "WowTrimScrollBar"
local GOLD = { 1, 0.82, 0 }

---------------------------------------------------------------------------
-- Textes et fonds
---------------------------------------------------------------------------
-- Styles : "gold" (intitulé), "white" (texte), "grey" (secondaire).
local FONTS = {
  gold = "GameFontNormal", goldSmall = "GameFontNormalSmall",
  white = "GameFontHighlight", whiteSmall = "GameFontHighlightSmall",
  greySmall = "GameFontHighlightSmall", title = "GameFontNormalLarge",
}

function Widgets.text(parent, style, justify)
  local text = parent:CreateFontString(nil, "ARTWORK", FONTS[style])
  text:SetJustifyH(justify or "LEFT")
  text:SetWordWrap(false)
  if style == "greySmall" then text:SetTextColor(0.72, 0.72, 0.72) end
  return text
end

function Widgets.inset(parent)
  return CreateFrame("Frame", nil, parent, "InsetFrameTemplate")
end

local function goldLayer(parent, layer, alpha)
  local texture = parent:CreateTexture(nil, layer)
  texture:SetAllPoints()
  texture:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], alpha)
  return texture
end

-- Donne à une ligne son reflet au survol et son fond doré de sélection.
function Widgets.rowBackground(row)
  goldLayer(row, "HIGHLIGHT", 0.07)
  row.selected = goldLayer(row, "BACKGROUND", 0.16)
  row.selected:Hide()
end

function Widgets.classColored(member)
  return C_ClassColor.GetClassColor(member.class):WrapTextInColorCode(member.name)
end

function Widgets.setSeen(text, member)
  if member.online then
    text:SetText(L.ONLINE)
    text:SetTextColor(0.1, 1, 0.1)
  else
    text:SetText(ns.Text.ago(L, GetServerTime(), member.lastSeen))
    text:SetTextColor(0.72, 0.72, 0.72)
  end
end

function Widgets.money(copper)
  return copper and GetMoneyString(copper) or L.UNKNOWN_PRICE
end

---------------------------------------------------------------------------
-- Boutons et contrôles
---------------------------------------------------------------------------
function Widgets.button(parent, text, width, onClick)
  local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  button:SetSize(width, 22)
  button:SetText(text)
  button:SetScript("OnClick", onClick)
  return button
end

function Widgets.checkbox(parent, label, onClick)
  local check = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
  check:SetSize(26, 26)
  check.Text:SetText(label)
  check:SetHitRectInsets(0, -check.Text:GetStringWidth(), 0, 0) -- le texte est cliquable aussi
  check:SetScript("OnClick", function(self)
    PlaySound(self:GetChecked() and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON
      or SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
    onClick(self:GetChecked())
  end)
  return check
end

function Widgets.setCheckboxEnabled(check, enabled)
  check:SetEnabled(enabled)
  if enabled then
    check.Text:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
  else
    check.Text:SetTextColor(0.5, 0.5, 0.5)
  end
end

function Widgets.searchBox(parent, onChanged)
  local box = CreateFrame("EditBox", nil, parent, "SearchBoxTemplate")
  box:SetHeight(20)
  box.Instructions:SetText(L.SEARCH)
  box:HookScript("OnTextChanged", function(self) onChanged(strtrim(self:GetText())) end)
  return box
end

-- options : prefix (facultatif), values() -> { { value =, text = } }, get(), set(value)
function Widgets.dropdown(parent, width, options)
  local dropdown = CreateFrame("DropdownButton", nil, parent, "WowStyle1DropdownTemplate")
  dropdown:SetWidth(width)

  dropdown:SetSelectionText(function()
    for _, entry in ipairs(options.values()) do
      if entry.value == options.get() then
        return options.prefix and options.prefix:format(entry.text) or entry.text
      end
    end
  end)
  dropdown:SetupMenu(function(_, root)
    for _, entry in ipairs(options.values()) do
      root:CreateRadio(entry.text,
        function(value) return options.get() == value end,
        function(value) options.set(value) end,
        entry.value)
    end
  end)
  return dropdown
end

-- Choix du groupe, commun au Catalogue et aux Membres. « false » veut dire tous.
function Widgets.groupDropdown(parent, width, filters, onChange)
  return Widgets.dropdown(parent, width, {
    prefix = L.GROUP_PREFIX,
    values = function()
      local values = { { value = false, text = L.ALL } }
      for _, group in ipairs(ns.data.groups) do
        values[#values + 1] = { value = group.id, text = group.name }
      end
      return values
    end,
    get = function() return filters.group end,
    set = function(value)
      filters.group = value
      onChange()
    end,
  })
end

-- Flèche qui déplie ou replie une ligne.
function Widgets.expandArrow(parent, onClick)
  local arrow = CreateFrame("Button", nil, parent)
  arrow:SetSize(20, 18)
  arrow:SetScript("OnClick", onClick)

  function arrow:SetExpanded(expanded)
    local base = "Interface\\Buttons\\UI-ScrollBar-Scroll" .. (expanded and "Up" or "Down") .. "Button-"
    self:SetNormalTexture(base .. "Up")
    self:SetPushedTexture(base .. "Down")
    self:SetHighlightTexture(base .. "Highlight", "ADD")
    -- Même cadrage que les flèches de Blizzard : l'image a une large marge vide.
    for _, texture in ipairs({ self:GetNormalTexture(), self:GetPushedTexture(), self:GetHighlightTexture() }) do
      texture:SetTexCoord(0.20, 0.80, 0.25, 0.75)
    end
  end
  return arrow
end

---------------------------------------------------------------------------
-- Icône d'objet : infobulle native, qualité, quantité, Maj-clic
---------------------------------------------------------------------------
local function showIconTooltip(icon)
  if not (icon.itemID or icon.spellID) then return end
  GameTooltip:SetOwner(icon, "ANCHOR_RIGHT")
  if icon.itemID then
    GameTooltip:SetItemByID(icon.itemID)
  else
    GameTooltip:SetSpellByID(icon.spellID)
  end
  if icon.tooltipLine then GameTooltip:AddLine(icon.tooltipLine, GOLD[1], GOLD[2], GOLD[3]) end
  GameTooltip:Show()
end

function Widgets.itemIcon(parent, size)
  local icon = CreateFrame("Button", nil, parent)
  icon:SetSize(size, size)

  local black = icon:CreateTexture(nil, "BACKGROUND")
  black:SetPoint("TOPLEFT", -1, 1)
  black:SetPoint("BOTTOMRIGHT", 1, -1)
  black:SetColorTexture(0, 0, 0, 1)

  icon.texture = icon:CreateTexture(nil, "BORDER")
  icon.texture:SetAllPoints()
  icon.texture:SetTexCoord(0.07, 0.93, 0.07, 0.93)

  icon.IconBorder = icon:CreateTexture(nil, "ARTWORK") -- clé attendue par SetItemButtonQuality
  icon.IconBorder:SetAllPoints()

  icon.count = icon:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
  icon.count:SetPoint("BOTTOMRIGHT", 1, 0)

  icon:SetScript("OnEnter", showIconTooltip)
  icon:SetScript("OnLeave", GameTooltip_Hide)
  icon:SetScript("OnClick", function(self)
    if not self.itemID then return end
    local _, link = C_Item.GetItemInfo(self.itemID)
    HandleModifiedItemClick(link)
  end)

  function icon:SetItem(itemID, quantity)
    self.itemID, self.spellID = itemID, nil
    self.texture:SetTexture(C_Item.GetItemIconByID(itemID))
    self.count:SetText(quantity and quantity > 1 and quantity or "")
    SetItemButtonQuality(self, C_Item.GetItemQualityByID(itemID) or Enum.ItemQuality.Common, nil, true)
  end

  function icon:SetRecipe(recipe)
    if recipe.itemID then
      self:SetItem(recipe.itemID)
    else
      self.itemID, self.spellID = nil, recipe.spellID
      self.texture:SetTexture(C_Spell.GetSpellTexture(recipe.spellID))
      self.count:SetText("")
      self.IconBorder:Hide()
    end
  end
  return icon
end

-- Rangée d'icônes de composants, de gauche à droite.
function Widgets.reagentRow(parent, size, maximum)
  local row = { icons = {} }
  for i = 1, maximum do row.icons[i] = Widgets.itemIcon(parent, size) end

  function row:SetPoint(...)
    self.icons[1]:SetPoint(...)
    for i = 2, maximum do self.icons[i]:SetPoint("LEFT", self.icons[i - 1], "RIGHT", 3, 0) end
  end

  function row:SetReagents(reagents)
    for i, icon in ipairs(self.icons) do
      local reagent = reagents[i]
      icon:SetShown(reagent ~= nil)
      if reagent then icon:SetItem(reagent.itemID, reagent.quantity) end
    end
  end
  return row
end

---------------------------------------------------------------------------
-- Listes et en-têtes
---------------------------------------------------------------------------
-- options : height (nombre ou fonction(data)), create(row), update(row, data), hideBar
function Widgets.list(parent, options)
  local inset = Widgets.inset(parent)
  local scrollBox = CreateFrame("Frame", nil, inset, "WowScrollBoxList")
  scrollBox:SetPoint("TOPLEFT", 4, -4)
  scrollBox:SetPoint("BOTTOMRIGHT", options.hideBar and -4 or -27, 4)

  local scrollBar = CreateFrame("EventFrame", nil, inset, SCROLL_BAR_TEMPLATE)
  scrollBar:SetPoint("TOPRIGHT", -1, -3)
  scrollBar:SetPoint("BOTTOMRIGHT", -1, 3)

  local view = CreateScrollBoxListLinearView()
  if type(options.height) == "function" then
    view:SetElementExtentCalculator(function(_, data) return options.height(data) end)
  else
    view:SetElementExtent(options.height)
  end
  view:SetElementInitializer("Button", function(row, data)
    if not row.created then
      row.created = true
      options.create(row)
    end
    row.data = data
    options.update(row, data)
  end)
  ScrollUtil.InitScrollBoxListWithScrollBar(scrollBox, scrollBar, view)
  if options.hideBar then scrollBar:SetHideIfUnscrollable(true) end

  function inset:SetRows(rows)
    scrollBox:SetDataProvider(CreateDataProvider(rows), ScrollBoxConstants.RetainScrollPosition)
  end
  return inset
end

function Widgets.columnHeader(parent, text, onClick)
  local header = CreateFrame("Button", nil, parent, "ColumnDisplayButtonShortTemplate")
  header:SetText(text)
  header:GetFontString():SetTextColor(GOLD[1], GOLD[2], GOLD[3])
  if onClick then
    header:SetScript("OnClick", onClick)
  else
    header:EnableMouse(false)
  end
  return header
end
