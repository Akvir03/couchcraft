-- Fenêtre principale : cadre, onglets, pied de page, position et taille.
local _, ns = ...
local L = ns.L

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
local function updateTabTitles()
  for index, tab in ipairs(tabs) do
    local button = frame.Tabs[index]
    button:SetText(tab.title())
    PanelTemplates_TabResize(button, 0)
  end
end

function Window.setFooter(left, right)
  frame.footerLeft:SetText(left or "")
  frame.footerRight:SetText(right or "")
end

function Window.refresh()
  if not frame or not frame:IsShown() then return end
  updateTabTitles()
  current.refresh()
end

function Window.showTab(key)
  for index, tab in ipairs(tabs) do
    local selected = tab.key == key
    if selected then
      current = tab
      if not tab.content then
        tab.content = CreateFrame("Frame", nil, frame)
        tab.content:SetAllPoints()
        tab.create(tab.content)
      end
      PanelTemplates_SetTab(frame, index)
    end
    if tab.content then tab.content:SetShown(selected) end
  end
  ns.db.window.tab = key
  Window.refresh()
end

---------------------------------------------------------------------------
-- Création
---------------------------------------------------------------------------
local function createTabs()
  for index, tab in ipairs(tabs) do
    local button = CreateFrame("Button", nil, frame, "PanelTabButtonTemplate") -- s'ajoute à frame.Tabs
    button:SetID(index)
    button:SetText(tab.title())
    button:SetScript("OnClick", function()
      PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB)
      Window.showTab(tab.key)
    end)
    if index == 1 then button:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", 11, 2) end
  end
  PanelTemplates_SetNumTabs(frame, #tabs)
end

local function createFrame()
  frame = CreateFrame("Frame", "CouchCraftFrame", UIParent, "ButtonFrameTemplate")
  frame:Hide()
  frame:SetToplevel(true)
  frame:SetClampedToScreen(true)
  frame:SetPortraitToAsset("Interface\\Icons\\Trade_Alchemy")
  frame.Inset:Hide() -- chaque onglet place ses propres encarts

  -- Plaque de titre, au-dessus de la bordure du cadre
  frame.header = CreateFrame("Frame", nil, frame, "DialogHeaderTemplate")
  frame.header:SetFrameLevel(frame.TitleContainer:GetFrameLevel() + 5)
  frame.header:Setup(L.ADDON_NAME)

  frame.footerLeft = ns.Widgets.text(frame, "goldSmall")
  frame.footerLeft:SetPoint("BOTTOMLEFT", 12, 9)
  frame.footerRight = ns.Widgets.text(frame, "whiteSmall", "RIGHT")
  frame.footerRight:SetPoint("BOTTOMRIGHT", -24, 9)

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
  grip:SetFrameLevel(frame.TitleContainer:GetFrameLevel() + 5)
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
