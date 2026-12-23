-- Petits éléments d'interface partagés par les onglets, bâtis sur les modèles du jeu.
local _, ns = ...
local L, Theme = ns.L, ns.Theme

local Widgets = {}
ns.Widgets = Widgets

-- Réponse d'un bouton qui ne peut rien faire sur les données fictives de /couch demo
function ns.refuseInDemo()
  ns.print(L.DEMO_ACTION)
end

local GOLD = Theme.GOLD
local HEADER_HEIGHT = 20

---------------------------------------------------------------------------
-- Textes et fonds
---------------------------------------------------------------------------
-- Styles : "gold" (intitulé), "white" (texte), "grey" (secondaire), "title", "section" et "name".
function Widgets.text(parent, style, justify)
  local text = parent:CreateFontString(nil, "ARTWORK")
  text:SetFontObject(Theme.fonts[style])
  text:SetJustifyH(justify or "LEFT")
  text:SetWordWrap(false)
  return text
end

function Widgets.panel(parent)
  local panel = CreateFrame("Frame", nil, parent)
  Theme.box(panel, "panel")
  return panel
end

local function addHover(row)
  local hover = row:CreateTexture(nil, "HIGHLIGHT")
  hover:SetAllPoints()
  hover:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.06)
end

-- Ligne de liste : reflet au survol et cadre doré quand elle est choisie.
function Widgets.rowBackground(row)
  addHover(row)
  row.selected = Theme.box(row, "row")
  row.selected:SetShown(false)
end

-- Ligne dépliable : le titre devient doré, le détail reste sur fond noir.
function Widgets.expandableBackground(row, titleHeight)
  addHover(row)
  local detail, title = Theme.box(row, "detail"), Theme.box(row, "row")
  title.fill:ClearAllPoints()
  title.fill:SetPoint("TOPLEFT")
  title.fill:SetPoint("TOPRIGHT")
  title.fill:SetHeight(titleHeight)
  detail.fill:ClearAllPoints()
  detail.fill:SetPoint("TOPLEFT", 0, 1 - titleHeight)
  detail.fill:SetPoint("BOTTOMRIGHT")
  row.selected = {
    SetShown = function(_, shown)
      detail:SetShown(shown)
      title:SetShown(shown)
    end,
  }
  row.selected:SetShown(false)
end

-- Ligne en forme de bouton : liste des métiers, rubriques des options, titres de groupe.
function Widgets.itemBackground(row)
  addHover(row)
  row.background = Theme.box(row, "item")
end

function Widgets.setItemSelected(row, selected)
  row.background:SetStyle(selected and "itemSelected" or "item")
  if selected then
    row.name:SetTextColor(1, 1, 1)
  else
    row.name:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
  end
end

function Widgets.classColored(member)
  return C_ClassColor.GetClassColor(member.class):WrapTextInColorCode(member.name)
end

-- Ouvre la discussion avec ce joueur : il reste à écrire le message.
function Widgets.whisper(name)
  if ns.isDemo() then ns.refuseInDemo() else ChatFrameUtil.SendTell(name) end
end

-- Un texte coupé se lit en entier au survol. text : le texte d'un cadre ou d'une ligne
function Widgets.showIfCut(frame, text)
  frame:SetScript("OnEnter", function()
    if not text:IsTruncated() then return end
    GameTooltip:SetOwner(frame, "ANCHOR_CURSOR")
    GameTooltip:SetText(text:GetText(), 1, 1, 1, 1, true)
    GameTooltip:Show()
  end)
  frame:SetScript("OnLeave", GameTooltip_Hide)
end

function Widgets.setSeen(text, member)
  if member.online then
    text:SetText(L.ONLINE)
    text:SetTextColor(0.1, 1, 0.1)
  else
    text:SetText(ns.Text.ago(L, GetServerTime(), member.lastSeen))
    text:SetTextColor(0.62, 0.60, 0.56)
  end
end

-- Date des prix de l'Hôtel des ventes, pour le pied de la fenêtre
function Widgets.priceDate()
  if not next(ns.data.prices) then return L.PRICE_NONE end
  if not ns.data.pricesAt then return L.PRICE_NO_DATE end
  return ns.Text.priceDate(L, date("*t", ns.data.pricesAt))
end

function Widgets.money(copper)
  return copper and GetMoneyString(copper) or L.UNKNOWN_PRICE
end

-- Coût des composants, « au moins » s'il manque des prix
function Widgets.cost(copper, isPartial)
  local money = Widgets.money(copper)
  return isPartial and L.AT_LEAST_PRICE:format(money) or money
end

-- Plaque de titre, à cheval sur la bordure du haut. Renvoie son texte.
function Widgets.titlePlate(frame, title, width)
  local plate = CreateFrame("Frame", nil, frame)
  plate:SetSize(width, 30)
  plate:SetPoint("CENTER", frame, "TOP", 0, -2)
  plate:SetFrameLevel(frame:GetFrameLevel() + 20)
  Theme.box(plate, "plate", 1)
  Theme.border(plate, 2, "9d8f73")
  local text = Widgets.text(plate, "title", "CENTER")
  text:SetPoint("CENTER")
  text:SetText(title)
  return text
end

---------------------------------------------------------------------------
-- Boutons et contrôles
---------------------------------------------------------------------------
-- Croix rouge en haut à droite d'une fenêtre
function Widgets.closeButton(frame, onClick)
  local close = CreateFrame("Button", nil, frame)
  close:SetSize(21, 21)
  close:SetPoint("TOPRIGHT", -8, -8)
  Theme.red(close, true)
  close:SetNormalFontObject(Theme.fonts.title)
  close:SetHighlightFontObject(Theme.fonts.title)
  close:SetText("×")
  close:SetScript("OnClick", onClick)
end

function Widgets.button(parent, text, width, onClick)
  local button = CreateFrame("Button", nil, parent)
  Theme.red(button, true)
  button:SetNormalFontObject(Theme.fonts.goldSmall)
  button:SetHighlightFontObject(Theme.fonts.whiteSmall)
  button:SetDisabledFontObject(Theme.fonts.offSmall)
  button:SetPushedTextOffset(1, -1)
  button:SetSize(width, 21)
  button:SetText(text)
  button:SetScript("OnClick", function(self)
    PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
    onClick(self)
  end)
  return button
end

-- Largeur du bouton d'après son texte
function Widgets.fitButton(button, text)
  button:SetText(text)
  button:SetWidth(math.max(80, button:GetFontString():GetStringWidth() + 24))
end

-- Rangée de petits boutons dont un seul est choisi. entries : { value, text }… ; get(), set(value)
function Widgets.filterBar(parent, entries, get, set)
  local bar = CreateFrame("Frame", nil, parent)
  bar:SetHeight(21)
  local buttons, right = {}, 0
  for index, entry in ipairs(entries) do
    local button = CreateFrame("Button", nil, bar)
    Widgets.itemBackground(button)
    button.name = Widgets.text(button, "goldSmall", "CENTER")
    button.name:SetPoint("CENTER")
    button.name:SetText(entry.text)
    local width = button.name:GetStringWidth() + 14
    button:SetSize(width, 21)
    button:SetPoint("LEFT", right, 0)
    right = right + width + 3
    button:SetScript("OnClick", function()
      PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
      set(entry.value)
    end)
    buttons[index] = button
  end
  bar:SetWidth(right)

  function bar:Update()
    for index, entry in ipairs(entries) do Widgets.setItemSelected(buttons[index], entry.value == get()) end
  end
  return bar
end

function Widgets.setCheckboxText(check, label)
  check.Text:SetText(label)
  check:SetHitRectInsets(0, -check.Text:GetStringWidth() - 6, 0, 0) -- le texte est cliquable aussi
end

function Widgets.checkbox(parent, label, onClick)
  local check = CreateFrame("CheckButton", nil, parent)
  check:SetSize(15, 15)
  Theme.box(check, "check")
  check:SetCheckedTexture("Interface\\Buttons\\UI-CheckBox-Check")
  local mark = check:GetCheckedTexture()
  mark:ClearAllPoints()
  mark:SetPoint("CENTER", 1, 1)
  mark:SetSize(22, 22)
  check.Text = Widgets.text(check, "goldSmall")
  check.Text:SetPoint("LEFT", check, "RIGHT", 6, 0)
  Widgets.setCheckboxText(check, label)
  check:SetScript("OnClick", function(self)
    PlaySound(self:GetChecked() and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON
      or SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
    onClick(self:GetChecked())
  end)
  return check
end

-- Bouton rond du jeu. C'est à onClick de décocher les autres choix.
function Widgets.radio(parent, label, onClick)
  local radio = CreateFrame("CheckButton", nil, parent, "UIRadioButtonTemplate")
  radio.text:SetFontObject(Theme.fonts.whiteSmall)
  radio.text:SetText(label)
  radio:SetHitRectInsets(0, -radio.text:GetStringWidth() - 6, 0, 0) -- le texte est cliquable aussi
  radio:SetScript("OnClick", function()
    PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
    onClick()
  end)
  return radio
end

function Widgets.setCheckboxEnabled(check, enabled)
  check:SetEnabled(enabled)
  check:SetAlpha(enabled and 1 or 0.6)
  if enabled then
    check.Text:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
  else
    check.Text:SetTextColor(0.5, 0.5, 0.5)
  end
end

-- Champ de saisie noir à fine bordure, à la place du dessin d'origine.
function Widgets.dressEditBox(box)
  for _, key in ipairs({ "Left", "Middle", "Right" }) do
    if box[key] then box[key]:SetAlpha(0) end
  end
  local background = Theme.box(box, "field")
  background.fill:ClearAllPoints()
  background.fill:SetPoint("TOPLEFT", -5, 1)
  background.fill:SetPoint("BOTTOMRIGHT", 2, -1)
end

function Widgets.searchBox(parent, onChanged)
  local box = CreateFrame("EditBox", nil, parent, "SearchBoxTemplate")
  box:SetHeight(20)
  Widgets.dressEditBox(box)
  box:SetFontObject(Theme.fonts.whiteSmall)
  box.Instructions:SetFontObject(Theme.fonts.greySmall)
  box.Instructions:SetTextColor(0.5, 0.48, 0.45)
  box.Instructions:SetText(L.SEARCH)
  box:HookScript("OnTextChanged", function(self) onChanged(strtrim(self:GetText())) end)
  return box
end

-- options : prefix (facultatif), values() -> { { value =, text = } }, get(), set(value)
function Widgets.dropdown(parent, width, options)
  local dropdown = CreateFrame("DropdownButton", nil, parent, "WowStyle1DropdownTemplate")
  dropdown:SetSize(width, 21)

  -- Fond noir et flèche rouge à la place du dessin d'origine
  dropdown.Background:SetAlpha(0)
  dropdown.Arrow:SetAlpha(0)
  Theme.box(dropdown, "field")
  local arrow = Theme.redSquare(dropdown, 18, "down")
  arrow:SetPoint("RIGHT", -2, 0)
  dropdown.Text:SetFontObject(Theme.fonts.whiteSmall)
  dropdown.Text:ClearAllPoints()
  dropdown.Text:SetPoint("LEFT", 9, 0)
  dropdown.Text:SetPoint("RIGHT", arrow, "LEFT", -3, 0)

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
        if group.shared then values[#values + 1] = { value = group.id, text = group.name } end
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
  arrow:SetSize(20, 20)
  arrow:SetScript("OnClick", onClick)
  Theme.red(arrow, true)
  local point = Theme.triangle(arrow, 8, 5)

  function arrow:SetExpanded(expanded)
    point(expanded and "up" or "down")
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

-- glow : contour et halo à la couleur de qualité (grandes icônes)
function Widgets.itemIcon(parent, size, glow)
  local icon = CreateFrame("Button", nil, parent)
  icon:SetSize(size, size)

  local black = icon:CreateTexture(nil, "BACKGROUND")
  black:SetPoint("TOPLEFT", -1, 1)
  black:SetPoint("BOTTOMRIGHT", 1, -1)
  black:SetColorTexture(0, 0, 0, 1)

  icon.texture = icon:CreateTexture(nil, "BORDER")
  icon.texture:SetAllPoints()
  icon.texture:SetTexCoord(0.07, 0.93, 0.07, 0.93)

  local setGlow = glow and Theme.glow(icon) or nop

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
    local quality = C_Item.GetItemQualityByID(itemID) or Enum.ItemQuality.Common
    local r, g, b = C_Item.GetItemQualityColor(quality)
    setGlow(r, g, b)
  end

  function icon:SetRecipe(recipe)
    if recipe.itemID then
      self:SetItem(recipe.itemID)
    else
      self.itemID, self.spellID = nil, recipe.spellID
      self.texture:SetTexture(C_Spell.GetSpellTexture(recipe.spellID))
      self.count:SetText("")
      setGlow()
    end
  end
  return icon
end

-- Rangée d'icônes de composants, de gauche à droite. Un « ? » marque un prix inconnu,
-- sauf si aucun prix n'est disponible : il serait alors partout.
function Widgets.reagentRow(parent, size, maximum)
  local row = { icons = {} }
  for i = 1, maximum do
    local icon = Widgets.itemIcon(parent, size)
    icon.unknown = icon:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    icon.unknown:SetPoint("TOPLEFT", 1, 0)
    icon.unknown:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
    icon.unknown:SetText(L.UNKNOWN_MARK)
    row.icons[i] = icon
  end

  function row:SetPoint(...)
    self.icons[1]:SetPoint(...)
    for i = 2, maximum do self.icons[i]:SetPoint("LEFT", self.icons[i - 1], "RIGHT", 3, 0) end
  end

  function row:SetReagents(reagents)
    for i, icon in ipairs(self.icons) do
      local reagent = reagents[i]
      icon:SetShown(reagent ~= nil)
      if reagent then
        icon:SetItem(reagent.itemID, reagent.quantity)
        icon.unknown:SetShown(next(ns.data.prices) ~= nil and not ns.data.prices[reagent.itemID])
      end
    end
  end
  return row
end

---------------------------------------------------------------------------
-- Listes avec en-têtes de colonnes
---------------------------------------------------------------------------
local function createHeader(parent, column)
  local header = CreateFrame("Button", nil, parent)
  header:SetHeight(HEADER_HEIGHT - 2)
  Theme.box(header, "header")
  local text = Widgets.text(header, "goldSmall", column.justify)
  text:SetPoint("LEFT", 6, 0)
  text:SetPoint("RIGHT", -6, 0)
  text:SetText(column.text)
  if column.onClick then
    addHover(header)
    header:SetScript("OnClick", function()
      PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
      column.onClick()
    end)
  end
  return header
end

-- options : height (nombre ou fonction(data)), create(row), update(row, data),
--   spacing (écart entre les lignes), columns (en-têtes de gauche à droite : text, width,
--   justify, onClick ; la première colonne prend la place restante),
--   columnsLeft et columnsRight (marges laissées libres de chaque côté des en-têtes),
--   plain (vrai : sans fond, pour une liste posée sur un panneau)
function Widgets.list(parent, options)
  local panel = options.plain and CreateFrame("Frame", nil, parent) or Widgets.panel(parent)
  local top = options.columns and -(HEADER_HEIGHT + 5) or -4
  local scrollBox = CreateFrame("Frame", nil, panel, "WowScrollBoxList")
  local scrollBar = CreateFrame("EventFrame", nil, panel, "WowTrimScrollBar")
  scrollBar:SetPoint("TOPRIGHT", 1, top + 2)
  scrollBar:SetPoint("BOTTOMRIGHT", 1, 1)
  Theme.scrollBar(scrollBar)

  local view = CreateScrollBoxListLinearView(0, 0, 0, 0, options.spacing or 0)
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
  -- Sans rien à faire défiler, la barre disparaît et les lignes prennent toute la largeur.
  local topLeft = CreateAnchor("TOPLEFT", panel, "TOPLEFT", 4, top)
  ScrollUtil.AddManagedScrollBarVisibilityBehavior(scrollBox, scrollBar,
    { topLeft, CreateAnchor("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -24, 4) },
    { topLeft, CreateAnchor("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -4, 4) })

  -- En-têtes calés sur la zone de défilement, donc toujours alignés avec les lignes
  local headers = {}
  for index, column in ipairs(options.columns or {}) do headers[index] = createHeader(panel, column) end

  -- isShown(index) : colonnes à montrer. La première l'est toujours.
  function panel:ShowColumns(isShown)
    local right = -(options.columnsRight or 0)
    for index = #headers, 1, -1 do
      local header, shown = headers[index], index == 1 or isShown(index)
      header:SetShown(shown)
      if shown then
        header:ClearAllPoints()
        header:SetPoint("BOTTOMRIGHT", scrollBox, "TOPRIGHT", right, 3)
        if index == 1 then
          header:SetPoint("BOTTOMLEFT", scrollBox, "TOPLEFT", options.columnsLeft or 0, 3)
        else
          header:SetWidth(options.columns[index].width - 2)
          right = right - options.columns[index].width
        end
      end
    end
  end
  panel:ShowColumns(function() return true end)

  function panel:SetRows(rows)
    scrollBox:SetDataProvider(CreateDataProvider(rows), ScrollBoxConstants.RetainScrollPosition)
  end

  function panel:ScrollToEnd()
    scrollBox:ScrollToEnd(ScrollBoxConstants.NoScrollInterpolation)
  end
  return panel
end
