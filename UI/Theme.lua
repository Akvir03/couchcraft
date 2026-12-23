-- Habillage de la fenêtre : couleurs, polices, panneaux, bordures et boutons rouges.
-- Les contrôles gardent le fonctionnement de ceux du jeu ; ce fichier ne fait que les dessiner.
local _, ns = ...

local Theme = {}
ns.Theme = Theme

Theme.GOLD = { 1, 0.82, 0 }
Theme.BORDER = "a3956f" -- doré patiné du cadre

local WHITE = "Interface\\Buttons\\WHITE8X8"
local CIRCLE = "Interface\\CharacterFrame\\TempPortraitAlphaMask"

-- Le jeu affiche les teintes très sombres plus foncées qu'on ne les demande :
-- on les éclaircit un peu, de moins en moins jusqu'à 90 sur 255. Le noir pur reste noir.
local function lift(value)
  if value > 3 and value < 90 then return value + 14 * (1 - value / 90) end
  return value
end

local function color(hex)
  local function channel(from) return lift(tonumber(hex:sub(from, from + 1), 16)) / 255 end
  return CreateColor(channel(1), channel(3), channel(5), 1)
end

-- Dégradé (haut puis bas, ou gauche puis droite si horizontal) et bordure d'un pixel
local STYLES = {
  window = { "17130e", "15110c", "2b2519" },
  panel = { "0d0b09", "0b0907", "2b261c" },
  field = { "000000", "000000", "3d3932" },
  check = { "020200", "020200", "6b6245" },
  header = { "2c271d", "17110d", "393530" },
  item = { "211d17", "13100a", "2a261c" },
  itemSelected = { "543f19", "2e220b", "8a7958" },
  row = { "352d08", "120f09", "4f4731", horizontal = true },
  detail = { "060403", "060403", "4d4629" },
  plate = { "2d2211", "150e0c", "150e0c" },
  tab = { "0f0402", "1c0a04", "0f0402" },
  tabSelected = { "0e0603", "36110a", "0e0603" },
  warning = { "5c100b", "300604", "b02a22" },
  red = { "9e1f18", "5e1206", "2a0402" },
  redHover = { "c02a20", "7c1a0c", "2a0402" },
  redPushed = { "5e1206", "7e160f", "2a0402" },
  redOff = { "33302c", "1f1d1a", "0f0d0b" },
}

---------------------------------------------------------------------------
-- Rectangles et bordures
---------------------------------------------------------------------------
local function solid(parent, layer, sublevel)
  local texture = parent:CreateTexture(nil, layer, nil, sublevel)
  texture:SetTexture(WHITE)
  return texture
end

-- Fond dégradé entouré d'un filet d'un pixel ; inset : marge laissée autour.
function Theme.box(parent, style, inset)
  inset = inset or 0
  local box = { edges = {} }
  local fill = solid(parent, "BACKGROUND", 1)
  fill:SetPoint("TOPLEFT", inset, -inset)
  fill:SetPoint("BOTTOMRIGHT", -inset, inset)
  box.fill = fill

  local function edge(first, second, horizontal)
    local line = solid(parent, "BACKGROUND", 2)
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
    local colors = STYLES[name]
    local first, last, border = unpack(colors)
    if colors.horizontal then
      self.fill:SetGradient("HORIZONTAL", color(first), color(last))
    else
      self.fill:SetGradient("VERTICAL", color(last), color(first))
    end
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

-- Bordure pleine aux coins adoucis : les côtés s'arrêtent avant le coin, un petit carré les relie.
function Theme.border(frame, thickness, hex)
  local r, g, b = color(hex):GetRGB()
  local function piece()
    local texture = solid(frame, "BORDER", 1)
    texture:SetVertexColor(r, g, b)
    return texture
  end
  local function side(first, second, x, y)
    local line = piece()
    line:SetPoint(first, x * thickness, y * thickness)
    line:SetPoint(second, (x == 0 and 0 or -x) * thickness, (y == 0 and 0 or -y) * thickness)
    if y == 0 then line:SetHeight(thickness) else line:SetWidth(thickness) end
  end
  side("TOPLEFT", "TOPRIGHT", 1, 0)
  side("BOTTOMLEFT", "BOTTOMRIGHT", 1, 0)
  side("TOPLEFT", "BOTTOMLEFT", 0, -1)
  side("TOPRIGHT", "BOTTOMRIGHT", 0, -1)

  if thickness < 2 then return end
  for _, corner in ipairs({ { "TOPLEFT", 1, -1 }, { "TOPRIGHT", -1, -1 },
    { "BOTTOMLEFT", 1, 1 }, { "BOTTOMRIGHT", -1, 1 } }) do
    local square = piece()
    square:SetSize(thickness - 1, thickness - 1)
    square:SetPoint(corner[1], corner[2], corner[3])
  end
end

-- Contour carré d'un pixel entouré d'un léger halo, pour les icônes d'objet.
-- Renvoie la fonction qui le colore ; sans couleur, il est masqué.
function Theme.glow(frame)
  local lines = {}
  local function ring(offset, alpha)
    local function line(first, x1, y1, second, x2, y2, horizontal)
      local texture = solid(frame, "OVERLAY", 0)
      texture:SetPoint(first, x1 * offset, y1 * offset)
      texture:SetPoint(second, x2 * offset, y2 * offset)
      if horizontal then texture:SetHeight(1) else texture:SetWidth(1) end
      lines[#lines + 1] = { texture = texture, alpha = alpha }
    end
    line("TOPLEFT", -1, 1, "TOPRIGHT", 1, 1, true)
    line("BOTTOMLEFT", -1, -1, "BOTTOMRIGHT", 1, -1, true)
    line("TOPLEFT", -1, 1, "BOTTOMLEFT", -1, -1, false)
    line("TOPRIGHT", 1, 1, "BOTTOMRIGHT", 1, -1, false)
  end
  ring(0, 0.55)
  ring(1, 0.22)
  ring(2, 0.12)
  ring(3, 0.05)

  return function(r, g, b)
    for _, line in ipairs(lines) do
      line.texture:SetShown(r ~= nil)
      if r then line.texture:SetVertexColor(r, g, b, line.alpha) end
    end
  end
end

-- Cadre principal : fond brun très sombre au grain de pierre, filet intérieur, bordure dorée
function Theme.window(frame)
  Theme.box(frame, "window", 2)
  local grain = frame:CreateTexture(nil, "BACKGROUND", nil, 3)
  grain:SetTexture("Interface\\FrameGeneral\\UI-Background-Rock", "REPEAT", "REPEAT")
  grain:SetHorizTile(true)
  grain:SetVertTile(true)
  grain:SetPoint("TOPLEFT", 4, -4)
  grain:SetPoint("BOTTOMRIGHT", -4, 4)
  grain:SetAlpha(0.12)
  Theme.border(frame, 3, Theme.BORDER)
end

-- Texture découpée en rond, à cette distance du bord du cadre
local function disc(frame, inset, texture, sublevel, hex)
  local region = frame:CreateTexture(nil, "ARTWORK", nil, sublevel)
  region:SetPoint("TOPLEFT", inset, -inset)
  region:SetPoint("BOTTOMRIGHT", -inset, inset)
  region:SetTexture(texture)
  if hex then region:SetVertexColor(color(hex):GetRGB()) end
  local mask = frame:CreateMaskTexture()
  mask:SetTexture(CIRCLE, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
  mask:SetAllPoints(region)
  region:AddMaskTexture(mask)
  return region
end

-- Médaillon rond : anneau doré, fond noir et icône
function Theme.medallion(parent, icon, size)
  local medallion = CreateFrame("Frame", nil, parent)
  medallion:SetSize(size, size)
  disc(medallion, 0, WHITE, 1, "000000")
  disc(medallion, 1, WHITE, 2, Theme.BORDER)
  disc(medallion, 4, WHITE, 3, "000000")
  disc(medallion, 5, icon, 4):SetTexCoord(0.07, 0.93, 0.07, 0.93)
  return medallion
end

local STEP_ON, STEP_OFF = "ffd100", "4a4438"

-- Étape de la frise d'une commande : rond doré coché (done), cerclé d'or (current) ou de gris (todo),
-- et trait vers l'étape suivante, à placer par l'onglet.
function Theme.step(parent)
  local step = CreateFrame("Frame", nil, parent)
  step:SetSize(16, 16)
  local ring, fill = disc(step, 0, WHITE, 1), disc(step, 2, WHITE, 2)
  local mark = step:CreateTexture(nil, "ARTWORK", nil, 3)
  mark:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
  mark:SetPoint("CENTER", 1, 1)
  mark:SetSize(18, 18)
  mark:SetDesaturated(true)
  mark:SetVertexColor(0.1, 0.08, 0)
  step.line = solid(parent, "ARTWORK", 1)
  step.line:SetHeight(2)

  function step:SetState(state, isLinked)
    ring:SetVertexColor(color(state == "todo" and STEP_OFF or STEP_ON):GetRGB())
    fill:SetVertexColor(color(state == "done" and STEP_ON or "000000"):GetRGB())
    mark:SetShown(state == "done")
    self.line:SetVertexColor(color(isLinked and STEP_ON or STEP_OFF):GetRGB())
  end
  return step
end

---------------------------------------------------------------------------
-- Polices du jeu, indépendantes de celles que d'autres addons imposent à l'interface
---------------------------------------------------------------------------
local TITLE_FILE, TEXT_FILE = "Fonts\\FRIZQT__.TTF", "Fonts\\ARIALN.TTF"
-- Ces deux fichiers sont faits pour l'alphabet latin.
local NOT_LATIN = { ruRU = true, koKR = true, zhCN = true, zhTW = true }
if NOT_LATIN[GetLocale()] then
  TITLE_FILE = GameFontNormal:GetFont()
  TEXT_FILE = TITLE_FILE
end

local function newFont(name, file, size, hex)
  local font = CreateFont("CouchCraftFont" .. name)
  font:SetFont(file, size, "")
  font:SetTextColor(color(hex):GetRGB())
  font:SetShadowColor(0, 0, 0, 1)
  font:SetShadowOffset(1, -1)
  return font
end

Theme.fonts = {
  title = newFont("Title", TITLE_FILE, 14, "ffd100"),
  section = newFont("Section", TITLE_FILE, 12, "ffd100"),
  name = newFont("Name", TITLE_FILE, 11, "ffffff"),
  gold = newFont("Gold", TEXT_FILE, 12, "ffd100"),
  goldSmall = newFont("GoldSmall", TEXT_FILE, 11, "ffd100"),
  white = newFont("White", TEXT_FILE, 12, "ffffff"),
  whiteSmall = newFont("WhiteSmall", TEXT_FILE, 11, "ffffff"),
  greySmall = newFont("GreySmall", TEXT_FILE, 11, "c7bfae"),
  offSmall = newFont("OffSmall", TEXT_FILE, 11, "7d7a75"),
}

---------------------------------------------------------------------------
-- Boutons rouges
---------------------------------------------------------------------------
-- Dessine un cadre ou un bouton en rouge. Un bouton réagit au survol, au clic et au grisage.
function Theme.red(frame, isButton)
  Theme.border(frame, 1, "5c4c42")
  local box = Theme.box(frame, "red", 1)
  if not isButton then return end

  local over, down = false, false
  local function update()
    if not frame:IsEnabled() then
      box:SetStyle("redOff")
    elseif down then
      box:SetStyle("redPushed")
    else
      box:SetStyle(over and "redHover" or "red")
    end
  end
  frame:HookScript("OnEnter", function() over = true; update() end)
  frame:HookScript("OnLeave", function() over = false; update() end)
  frame:HookScript("OnMouseDown", function() down = true; update() end)
  frame:HookScript("OnMouseUp", function() down = false; update() end)
  frame:HookScript("OnHide", function() over, down = false, false; update() end)
  frame:HookScript("OnEnable", update)
  frame:HookScript("OnDisable", update)
end

-- Petit triangle doré au centre d'un cadre ; renvoie la fonction qui l'oriente ("up" ou "down").
function Theme.triangle(frame, width, height)
  local triangle = solid(frame, "OVERLAY", 1)
  triangle:SetVertexColor(1, 0.72, 0.25)
  triangle:SetSize(width, height)
  triangle:SetPoint("CENTER")
  -- On réunit au milieu les deux coins du haut ou du bas.
  return function(direction)
    local top, bottom = direction == "up" and width / 2 or 0, direction == "down" and width / 2 or 0
    triangle:SetVertexOffset(UPPER_LEFT_VERTEX, top, 0)
    triangle:SetVertexOffset(UPPER_RIGHT_VERTEX, -top, 0)
    triangle:SetVertexOffset(LOWER_LEFT_VERTEX, bottom, 0)
    triangle:SetVertexOffset(LOWER_RIGHT_VERTEX, -bottom, 0)
  end
end

-- Carré rouge à triangle, purement décoratif : c'est le contrôle qui le porte qui reçoit les clics.
function Theme.redSquare(parent, size, direction)
  local square = CreateFrame("Frame", nil, parent)
  square:SetSize(size, size)
  Theme.red(square)
  Theme.triangle(square, 7, 4)(direction)
  return square
end

---------------------------------------------------------------------------
-- Barre de défilement du jeu, redessinée ; son fonctionnement ne change pas
---------------------------------------------------------------------------
function Theme.scrollBar(bar)
  bar.Background:SetAlpha(0)
  bar.Backplate:SetAlpha(0)

  local groove = CreateFrame("Frame", nil, bar.Track)
  groove:SetFrameLevel(bar.Track:GetFrameLevel())
  groove:SetWidth(9)
  groove:SetPoint("TOP", 0, 2)
  groove:SetPoint("BOTTOM", 0, -2)
  Theme.box(groove, "field")

  local thumb = bar.Track.Thumb
  for _, key in ipairs({ "Begin", "Middle", "End" }) do thumb[key]:SetAlpha(0) end
  local knob = solid(thumb, "ARTWORK", 1)
  knob:SetVertexColor(color("a18e5e"):GetRGB())
  knob:SetWidth(5)
  knob:SetPoint("TOP", -2.5, 0)
  knob:SetPoint("BOTTOM", -2.5, 0)

  local function dress(stepper, direction)
    stepper.Texture:SetAlpha(0)
    stepper.Overlay:SetAlpha(0)
    Theme.redSquare(stepper, 14, direction):SetPoint("CENTER")
  end
  dress(bar.Back, "up")
  dress(bar.Forward, "down")
end
