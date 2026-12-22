-- Bouton de la minicarte : un clic ouvre ou ferme la fenêtre, un glisser le déplace.
local _, ns = ...
local L, Theme = ns.L, ns.Theme

local MinimapButton = {}
ns.MinimapButton = MinimapButton

local button

local function place()
  local angle = math.rad(ns.db.minimap.angle)
  local radius = Minimap:GetWidth() / 2 + 6
  button:ClearAllPoints()
  button:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
end

local function followCursor()
  local centerX, centerY = Minimap:GetCenter()
  local x, y = GetCursorPosition()
  local scale = Minimap:GetEffectiveScale()
  ns.db.minimap.angle = math.deg(math.atan2(y / scale - centerY, x / scale - centerX)) % 360
  place()
end

local function showTooltip(self)
  GameTooltip:SetOwner(self, "ANCHOR_LEFT")
  GameTooltip:AddLine(L.ADDON_NAME, Theme.GOLD[1], Theme.GOLD[2], Theme.GOLD[3])
  GameTooltip:AddLine(L.MINIMAP_CLICK, 1, 1, 1)
  GameTooltip:AddLine(L.MINIMAP_DRAG, 1, 1, 1)
  GameTooltip:Show()
end

local function create()
  button = CreateFrame("Button", "CouchCraftMinimapButton", Minimap)
  button:SetSize(31, 31)
  button:SetFrameStrata("MEDIUM")
  button:SetFrameLevel(8)
  button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight", "ADD")

  local icon = button:CreateTexture(nil, "BACKGROUND")
  icon:SetTexture("Interface\\Icons\\Trade_Alchemy")
  icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  icon:SetSize(19, 19)
  icon:SetPoint("CENTER", 0, 1)
  local border = button:CreateTexture(nil, "OVERLAY")
  border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
  border:SetSize(53, 53)
  border:SetPoint("TOPLEFT")

  button:RegisterForDrag("LeftButton")
  button:SetScript("OnClick", ns.Window.toggle)
  button:SetScript("OnDragStart", function(self)
    GameTooltip:Hide()
    self:SetScript("OnUpdate", followCursor)
  end)
  button:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
  button:SetScript("OnEnter", showTooltip)
  button:SetScript("OnLeave", GameTooltip_Hide)
  place()
end

function MinimapButton.setShown(shown)
  ns.db.minimap.shown = shown
  if shown and not button then create() end
  if button then button:SetShown(shown) end
end
