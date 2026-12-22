-- Fenêtre principale : cadre, onglets, pied de page, position et taille.
local _, ns = ...
local L, Theme = ns.L, ns.Theme

local Window = {}
ns.Window = Window

local MIN_WIDTH, MIN_HEIGHT, MAX_WIDTH, MAX_HEIGHT = 780, 460, 1300, 950

local frame
local tabs = {}  -- dans l'ordre d'affichage
local current    -- onglet affiché

-- tab : key, title(), create(parent), refresh()
function Window.addTab(tab)
  tabs[#tabs + 1] = tab
end

---------------------------------------------------------------------------
-- Position et taille
---------------------------------------------------------------------------
local function savePosition()
  local saved = ns.db.window
  saved.point, saved.relativePoint, saved.x, saved.y = nil, nil, nil, nil
  local point, _, relativePoint, x, y = frame:GetPoint(1)
  saved.point, saved.relativePoint, saved.x, saved.y = point, relativePoint, x, y
  saved.width, saved.height = frame:GetSize()
end

local function restorePosition()
  local saved = ns.db.window
  frame:SetScale(saved.scale)
  frame:SetSize(
    Clamp(saved.width, MIN_WIDTH, MAX_WIDTH),
    Clamp(saved.height, MIN_HEIGHT, MAX_HEIGHT))
  frame:ClearAllPoints()
  if saved.point then
    frame:SetPoint(saved.point, UIParent, saved.relativePoint, saved.x, saved.y)
  else
    frame:SetPoint("CENTER")
  end
end

function Window.resetPosition()
  ns.db.window = ns.Store.defaultWindow()
  ns.db.window.tab = current.key
  restorePosition()
end

function Window.setScale(scale)
  local saved = ns.db.window
  -- Les décalages sont exprimés dans l'échelle du cadre : on les convertit pour qu'il ne bouge pas.
  if saved.point then
    saved.x = saved.x * saved.scale / scale
    saved.y = saved.y * saved.scale / scale
  end
  saved.scale = scale
  restorePosition()
end

---------------------------------------------------------------------------
-- Onglets
---------------------------------------------------------------------------
local function updateTabs()
  for index, tab in ipairs(tabs) do
    local button = frame.Tabs[index]
    local selected = tab == current
    button.label:SetText(tab.title())
    button:SetSize(button.label:GetStringWidth() + 30, selected and 29 or 25)
    button.background:SetStyle(selected and "tabSelected" or "tab")
    if selected then
      button.label:SetTextColor(0.90, 0.87, 0.82)
    else
      button.label:SetTextColor(0.78, 0.63, 0.16)
    end
  end
end

function Window.setFooter(left, right)
  frame.footerLeft:SetText(left or "")
  frame.footerRight:SetText(right or "")
end

function Window.refresh()
  if not frame or not frame:IsShown() then return end
  updateTabs()
  current.refresh()
end

function Window.showTab(key)
  for _, tab in ipairs(tabs) do
    local selected = tab.key == key
    if selected then
      current = tab
      if not tab.content then
        tab.content = CreateFrame("Frame", nil, frame)
        tab.content:SetAllPoints()
        tab.create(tab.content)
      end
    end
    if tab.content then tab.content:SetShown(selected) end
  end
  ns.db.window.tab = key
  Window.refresh()
end

---------------------------------------------------------------------------
-- Création
---------------------------------------------------------------------------
-- Un onglet est un cadre arrondi dont le haut, coupé, se glisse sous la fenêtre.
local function createTabs()
  frame.Tabs = {}
  for index, tab in ipairs(tabs) do
    local button = CreateFrame("Button", nil, frame)
    button:SetClipsChildren(true)
    if index == 1 then
      button:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", 17, 2)
    else
      button:SetPoint("TOPLEFT", frame.Tabs[index - 1], "TOPRIGHT", 2, 0)
    end
    local shape = CreateFrame("Frame", nil, button, "BackdropTemplate")
    shape:SetPoint("TOPLEFT", 0, 12)
    shape:SetPoint("BOTTOMRIGHT")
    Theme.roundedBorder(shape, 12)
    button.background = Theme.box(shape, "tab")
    button.background.fill:ClearAllPoints()
    button.background.fill:SetPoint("TOPLEFT", 2, -2)
    button.background.fill:SetPoint("BOTTOMRIGHT", -2, 2)
    button.label = ns.Widgets.text(shape, "goldSmall", "CENTER")
    button.label:SetPoint("BOTTOM", 0, 9)
    button:SetScript("OnClick", function()
      PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB)
      Window.showTab(tab.key)
    end)
    frame.Tabs[index] = button
  end
end

local function createFrame()
  frame = CreateFrame("Frame", "CouchCraftFrame", UIParent, "BackdropTemplate")
  frame:Hide()
  frame:SetToplevel(true)
  frame:SetClampedToScreen(true)
  Theme.window(frame)

  local medallion = Theme.medallion(frame, "Interface\\Icons\\Trade_Alchemy", 56)
  medallion:SetPoint("CENTER", frame, "TOPLEFT", 12, -8)
  medallion:SetFrameLevel(frame:GetFrameLevel() + 20)

  -- Plaque de titre, à cheval sur la bordure du haut
  local plate = CreateFrame("Frame", nil, frame, "BackdropTemplate")
  plate:SetSize(246, 30)
  plate:SetPoint("CENTER", frame, "TOP", 0, -2)
  plate:SetFrameLevel(frame:GetFrameLevel() + 20)
  Theme.roundedBorder(plate, 12)
  local plateFill = Theme.box(plate, "plate").fill
  plateFill:ClearAllPoints()
  plateFill:SetPoint("TOPLEFT", 2, -2)
  plateFill:SetPoint("BOTTOMRIGHT", -2, 2)
  local title = ns.Widgets.text(plate, "title", "CENTER")
  title:SetPoint("CENTER")
  title:SetText(L.ADDON_NAME)

  local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", -5, -5)
  close:SetScript("OnClick", function() frame:Hide() end)

  frame.footerLeft = ns.Widgets.text(frame, "goldSmall")
  frame.footerLeft:SetPoint("BOTTOMLEFT", 15, 11)
  frame.footerRight = ns.Widgets.text(frame, "greySmall", "RIGHT")
  frame.footerRight:SetPoint("BOTTOMRIGHT", -24, 11)

  frame:EnableMouse(true)
  frame:SetMovable(true)
  frame:RegisterForDrag("LeftButton")
  frame:SetScript("OnDragStart", frame.StartMoving)
  frame:SetScript("OnDragStop", function()
    frame:StopMovingOrSizing()
    frame:SetUserPlaced(false) -- la position est gardée par l'addon, pas par le jeu
    savePosition()
  end)

  frame:SetResizable(true)
  local grip = CreateFrame("Button", nil, frame, "PanelResizeButtonTemplate")
  grip:SetPoint("BOTTOMRIGHT", -4, 4)
  grip:SetFrameLevel(frame:GetFrameLevel() + 20)
  grip:Init(frame, MIN_WIDTH, MIN_HEIGHT, MAX_WIDTH, MAX_HEIGHT)
  grip:SetOnResizeStoppedCallback(function()
    frame:SetUserPlaced(false)
    savePosition()
  end)

  frame:SetScript("OnShow", function() PlaySound(SOUNDKIT.IG_CHARACTER_INFO_OPEN) end)
  frame:SetScript("OnHide", function() PlaySound(SOUNDKIT.IG_CHARACTER_INFO_CLOSE) end)
  tinsert(UISpecialFrames, "CouchCraftFrame") -- fermeture avec Échap

  createTabs()
  restorePosition()
end

function Window.toggle()
  if not frame then createFrame() end
  if frame:IsShown() then
    frame:Hide()
    return
  end
  frame:Show()
  local wanted = tabs[1].key
  for _, tab in ipairs(tabs) do
    if tab.key == ns.db.window.tab then wanted = tab.key end
  end
  Window.showTab(wanted)
end
