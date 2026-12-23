-- Petite fenêtre « Commander », ouverte depuis le Catalogue à côté d'un crafteur, ou « Demander à tous ».
local _, ns = ...
local L, Widgets, Items, Theme = ns.L, ns.Widgets, ns.Items, ns.Theme

local OrderWindow = {}
ns.OrderWindow = OrderWindow

local WIDTH, HEIGHT = 350, 304
local LEFT, FIELD = 20, 110            -- intitulés, puis champs
local ICON, MAX_REAGENTS, FITTING = 24, 8, 5 -- au-delà de 5 composants, la fenêtre s'élargit
local PROVIDERS = { "client", "crafter", "discuss" }

local overlay, window -- voile sur l'onglet, et fenêtre posée dessus
local current         -- { member, level, recipeID, recipe, name } ; member absent : à tous
local matsBy

local function quantity()
  return tonumber(window.quantity:GetText()) or 0
end

-- Composants pour la quantité choisie, et leur coût
local function updateNeeds()
  local count, needs = quantity(), {}
  for index, reagent in ipairs(current.recipe.reagents) do
    needs[index] = { itemID = reagent.itemID, quantity = reagent.quantity * math.max(count, 1) }
  end
  window.needs:SetReagents(needs)
  local cost, isPartial = ns.Catalog.cost(needs, ns.data.prices)
  window.cost:SetText(Widgets.cost(cost, isPartial))
  window.confirm:SetEnabled(count > 0)
end

local function setProvider(provider)
  matsBy = provider
  for key, radio in pairs(window.radios) do radio:SetChecked(key == provider) end
end

local function confirm()
  if quantity() == 0 then return end
  if ns.isDemo() then
    ns.refuseInDemo()
  elseif not ns.OrderBook.place({
    to = current.member and current.member.name, recipeID = current.recipeID, quantity = quantity(),
    matsBy = matsBy, note = window.note:GetText(),
  }) then
    return -- la raison est dans la discussion : on laisse corriger
  end
  overlay:Hide()
end

---------------------------------------------------------------------------
-- Création
---------------------------------------------------------------------------
local function addLabel(text, top)
  local label = Widgets.text(window, "gold")
  label:SetPoint("TOPLEFT", LEFT, top)
  label:SetText(text)
end

local function addField(top, maxLetters)
  local box = CreateFrame("EditBox", nil, window, "InputBoxTemplate")
  box:SetAutoFocus(false)
  box:SetMaxLetters(maxLetters)
  box:SetHeight(20)
  box:SetFontObject(Theme.fonts.whiteSmall)
  box:SetPoint("TOPLEFT", FIELD + 5, top)
  Widgets.dressEditBox(box)
  box:SetScript("OnEnterPressed", box.ClearFocus)
  return box
end

-- parent : contenu de l'onglet ; la fenêtre se ferme avec lui
local function create(parent)
  overlay = CreateFrame("Frame", nil, parent)
  overlay:SetPoint("TOPLEFT", 3, -3)
  overlay:SetPoint("BOTTOMRIGHT", -3, 3)
  overlay:SetFrameLevel(parent:GetFrameLevel() + 100)
  overlay:EnableMouse(true) -- rien n'est cliquable derrière
  overlay:SetScript("OnHide", overlay.Hide)
  local veil = overlay:CreateTexture(nil, "BACKGROUND")
  veil:SetAllPoints()
  veil:SetColorTexture(0, 0, 0, 0.55)

  window = CreateFrame("Frame", nil, overlay)
  window:SetSize(WIDTH, HEIGHT)
  window:SetPoint("CENTER")
  Theme.window(window)
  window.title = Widgets.titlePlate(window, L.ORDER, 160)
  Widgets.closeButton(window, function() overlay:Hide() end)

  window.icon = Widgets.itemIcon(window, 34, true)
  window.icon:SetPoint("TOPLEFT", LEFT, -28)
  window.name = Widgets.text(window, "title")
  window.name:SetPoint("TOPLEFT", 64, -29)
  window.name:SetPoint("TOPRIGHT", -34, -29)
  window.crafter = Widgets.text(window, "greySmall")
  window.crafter:SetPoint("TOPLEFT", 64, -49)
  window.crafter:SetPoint("TOPRIGHT", -12, -49)

  addLabel(L.ORDER_QUANTITY, -86)
  window.quantity = addField(-81, 3)
  window.quantity:SetWidth(37)
  window.quantity:SetNumeric(true)
  window.quantity:SetJustifyH("CENTER")
  window.quantity:SetScript("OnTextChanged", updateNeeds)
  window.yield = Widgets.text(window, "greySmall")
  window.yield:SetPoint("LEFT", window.quantity, "RIGHT", 12, 0)

  addLabel(L.COLUMN_REAGENTS, -116)
  window.radios = {}
  for index, provider in ipairs(PROVIDERS) do
    local radio = Widgets.radio(window, L["PROVIDER_" .. provider], function() setProvider(provider) end)
    radio:SetPoint("TOPLEFT", FIELD, -113 - (index - 1) * 21)
    window.radios[provider] = radio
  end

  addLabel(L.ORDER_NOTE_LABEL, -184)
  window.note = addField(-179, ns.Orders.MAX_NOTE)
  window.note:SetPoint("TOPRIGHT", -20, -179)

  local line = window:CreateTexture(nil, "ARTWORK")
  line:SetHeight(1)
  line:SetPoint("TOPLEFT", LEFT, -211)
  line:SetPoint("TOPRIGHT", -LEFT, -211)
  line:SetColorTexture(0.64, 0.58, 0.44, 0.35)

  addLabel(L.ORDER_NEEDS, -224)
  window.needs = Widgets.reagentRow(window, ICON, MAX_REAGENTS)
  window.needs:SetPoint("TOPLEFT", FIELD, -219)
  window.cost = Widgets.text(window, "white", "RIGHT")
  window.cost:SetPoint("TOPRIGHT", -18, -225)

  window.confirm = Widgets.button(window, L.ORDER, 115, confirm)
  window.confirm:SetPoint("BOTTOMRIGHT", window, "BOTTOM", -9, 18)
  local cancel = Widgets.button(window, L.CANCEL, 115, function() overlay:Hide() end)
  cancel:SetPoint("BOTTOMLEFT", window, "BOTTOM", 9, 18)
end

-- Une fabrication peut donner plusieurs objets : la quantité, elle, compte les fabrications.
local function yieldText(recipeID)
  if ns.isDemo() then return "" end -- les recettes fictives n'existent pas dans le jeu
  local low, high = ns.RecipeBook.yield(recipeID)
  if high <= 1 then return "" end
  return L.ORDER_YIELD:format(low == high and tostring(high) or L.ORDER_YIELD_RANGE:format(low, high))
end

local function describeCrafter(order)
  local member = order.member
  if not member then
    return ns.TestMode.isActive(ns.db) and L.ORDER_TO_ALL_TEST or L.ORDER_TO_ALL
  end
  return table.concat({
    L.ORDER_TO:format(member.name),
    L.PROFESSION_LEVEL:format(Items.professionName(order.recipe.skillLine), order.level),
    member.online and L.ONLINE or ns.Text.ago(L, GetServerTime(), member.lastSeen),
  }, L.SEPARATOR)
end

-- order : { member, level, recipeID, recipe, name } ; member absent pour demander à tous
function OrderWindow.open(parent, order)
  current = order
  if not overlay then create(parent) end
  local recipe, title = order.recipe, order.member and L.ORDER or L.ASK_ALL
  window.title:SetText(title)
  window.confirm:SetText(title)
  window:SetWidth(WIDTH + math.max(0, #recipe.reagents - FITTING) * (ICON + 3))
  window.icon:SetRecipe(recipe)
  window.name:SetText(order.name)
  window.name:SetTextColor(Items.recipeColor(recipe))
  window.crafter:SetText(describeCrafter(order))
  window.yield:SetText(yieldText(order.recipeID))
  window.note:SetText("")
  window.quantity:SetText("1")
  setProvider("client")
  updateNeeds()
  overlay:Show()
end
