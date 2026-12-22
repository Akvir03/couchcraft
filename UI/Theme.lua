-- Habillage de la fenêtre : couleurs, polices, panneaux et bordures.
-- Les contrôles restent ceux du jeu ; ce fichier ne fait que les dessiner.
local _, ns = ...

local Theme = {}
ns.Theme = Theme

Theme.GOLD = { 1, 0.82, 0 }
Theme.BORDER = { 0.66, 0.58, 0.42 } -- doré patiné du cadre

local WHITE = "Interface\\Buttons\\WHITE8X8"
local CIRCLE = "Interface\\CharacterFrame\\TempPortraitAlphaMask"

local function color(hex)
  local function channel(from) return tonumber(hex:sub(from, from + 1), 16) / 255 end
  return CreateColor(channel(1), channel(3), channel(5), 1)
end

-- Dégradé vertical (haut, bas) et bordure d'un pixel
local STYLES = {
  panel = { "0c0a08", "0a0806", "2b261a" },
  field = { "000000", "000000", "3d3932" },
  check = { "020200", "020200", "6b6245" },
  header = { "2c271d", "17110d", "393530" },
  item = { "1f1b15", "13100a", "2a261a" },
  itemSelected = { "543f19", "2e220b", "8a7958" },
  row = { "312500", "262004", "6e6334" },
  detail = { "060403", "060403", "4d4629" },
  plate = { "2d2211", "150e0c", "150e0c" },
  tab = { "0f0402", "1e0c02", "1e0c02" },
  tabSelected = { "0e0603", "340f08", "340f08" },
}

---------------------------------------------------------------------------
-- Rectangles dessinés : fond dégradé et fine bordure
---------------------------------------------------------------------------
function Theme.box(parent, style)
  local box = { edges = {} }
  local fill = parent:CreateTexture(nil, "BACKGROUND", nil, 1)
  fill:SetTexture(WHITE)
  fill:SetAllPoints()
  box.fill = fill

  local function edge(first, second, horizontal)
    local line = parent:CreateTexture(nil, "BACKGROUND", nil, 2)
    line:SetTexture(WHITE)
    line:SetPoint(first, fill, first)
    line:SetPoint(second, fill, second)
    if horizontal then line:SetHeight(1) else line:SetWidth(1) end
    box.edges[#box.edges + 1] = line
  end
  edge("TOPLEFT", "TOPRIGHT", true)
  edge("BOTTOMLEFT", "BOTTOMRIGHT", true)
  edge("TOPLEFT", "BOTTOMLEFT", false)
  edge("TOPRIGHT", "BOTTOMRIGHT", false)

  function box:SetStyle(name)
    local top, bottom, border = unpack(STYLES[name])
    self.fill:SetGradient("VERTICAL", color(bottom), color(top))
    local r, g, b = color(border):GetRGB()
    for _, line in ipairs(self.edges) do line:SetVertexColor(r, g, b) end
  end

  function box:SetShown(shown)
    self.fill:SetShown(shown)
    for _, line in ipairs(self.edges) do line:SetShown(shown) end
  end

  box:SetStyle(style)
  return box
end

-- Bordure arrondie du jeu, teintée en doré.
function Theme.roundedBorder(frame, edgeSize, backdrop)
  backdrop = backdrop or {}
  backdrop.edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border"
  backdrop.edgeSize = edgeSize
  frame:SetBackdrop(backdrop)
  frame:SetBackdropBorderColor(Theme.BORDER[1], Theme.BORDER[2], Theme.BORDER[3], 1)
end

-- Cadre principal : fond sombre texturé, bordure dorée et filet intérieur
function Theme.window(frame)
  Theme.roundedBorder(frame, 16, {
    bgFile = "Interface\\FrameGeneral\\UI-Background-Rock",
    tile = true, tileSize = 256, insets = { left = 3, right = 3, top = 3, bottom = 3 },
  })
  frame:SetBackdropColor(0.42, 0.39, 0.36, 1)
end

-- Médaillon rond : anneau doré, fond noir et icône
function Theme.medallion(parent, icon, size)
  local medallion = CreateFrame("Frame", nil, parent)
  medallion:SetSize(size, size)
  local function disc(inset, texture, layer, r, g, b)
    local region = medallion:CreateTexture(nil, "ARTWORK", nil, layer)
    region:SetPoint("TOPLEFT", inset, -inset)
    region:SetPoint("BOTTOMRIGHT", -inset, inset)
    region:SetTexture(texture)
    region:SetVertexColor(r, g, b)
    local mask = medallion:CreateMaskTexture()
    mask:SetTexture(CIRCLE, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    mask:SetAllPoints(region)
    region:AddMaskTexture(mask)
    return region
  end
  disc(0, WHITE, 1, 0, 0, 0)
  disc(1, WHITE, 2, Theme.BORDER[1], Theme.BORDER[2], Theme.BORDER[3])
  disc(4, WHITE, 3, 0, 0, 0)
  disc(5, icon, 4, 1, 1, 1):SetTexCoord(0.07, 0.93, 0.07, 0.93)
  return medallion
end

---------------------------------------------------------------------------
-- Polices : les titres et les noms d'objets sont dans la police à empattements du jeu
---------------------------------------------------------------------------
-- Cette police ne contient que l'alphabet latin.
local NOT_LATIN = { ruRU = true, koKR = true, zhCN = true, zhTW = true }

local function newFont(name, size, r, g, b)
  local font = CreateFont(name)
  local file = NOT_LATIN[GetLocale()] and GameFontNormal:GetFont() or "Fonts\\FRIZQT__.TTF"
  font:SetFont(file, size, "")
  font:SetTextColor(r, g, b)
  font:SetShadowColor(0, 0, 0, 1)
  font:SetShadowOffset(1, -1)
  return font
end

Theme.fonts = {
  title = newFont("CouchCraftTitleFont", 15, 1, 0.82, 0),
  section = newFont("CouchCraftSectionFont", 13, 1, 0.82, 0),
  name = newFont("CouchCraftNameFont", 12, 1, 1, 1),
}

---------------------------------------------------------------------------
-- Petit bouton rouge à flèche dorée
---------------------------------------------------------------------------
local ARROWS = { up = "128-RedButton-ArrowUpGlow", down = "128-RedButton-ArrowDown" }

function Theme.arrowAtlas(direction, state)
  return ARROWS[direction] .. (state or "")
end

-- Remplace le dessin d'une barre de défilement du jeu ; son fonctionnement ne change pas.
function Theme.scrollBar(bar)
  bar.Background:SetAlpha(0)
  bar.Backplate:SetAlpha(0)

  local groove = bar.Track:CreateTexture(nil, "BACKGROUND")
  groove:SetTexture(WHITE)
  groove:SetVertexColor(0.09, 0.07, 0.04)
  groove:SetWidth(7)
  groove:SetPoint("TOP")
  groove:SetPoint("BOTTOM")

  local thumb = bar.Track.Thumb
  for _, key in ipairs({ "Begin", "Middle", "End" }) do thumb[key]:SetAlpha(0) end
  local knob = thumb:CreateTexture(nil, "ARTWORK")
  knob:SetTexture(WHITE)
  knob:SetVertexColor(0.60, 0.52, 0.34)
  knob:SetWidth(5)
  knob:SetPoint("TOP", -2.5, 0)
  knob:SetPoint("BOTTOM", -2.5, 0)

  local function dress(stepper, direction)
    stepper.Texture:SetAlpha(0)
    stepper.Overlay:SetAlpha(0)
    local arrow = stepper:CreateTexture(nil, "ARTWORK")
    arrow:SetSize(16, 16)
    arrow:SetPoint("CENTER")
    local function setState(state)
      return function() arrow:SetAtlas(Theme.arrowAtlas(direction, state)) end
    end
    stepper:HookScript("OnMouseDown", setState("-Pressed"))
    stepper:HookScript("OnMouseUp", setState())
    setState()()
  end
  dress(bar.Back, "up")
  dress(bar.Forward, "down")
end
