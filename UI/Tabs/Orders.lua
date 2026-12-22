-- Onglet Commandes : mes commandes passées et celles que j'ai reçues.
local _, ns = ...
local L, Widgets, Items = ns.L, ns.Widgets, ns.Items

local Tab = { key = "orders" }

local ROW_HEIGHT = 52
local MAX_MISSING = 8
local MISSING_LEFT = 330 -- début de la colonne des composants manquants
local ACTION_WIDTH = 80  -- bouton d'une commande passée
local widgets = {}

-- Couleur du texte de chaque statut (pas de pastille, voir la charte)
local STATUS_COLORS = {
  new = { 1, 0.82, 0 }, accepted = { 0.35, 0.75, 1 }, crafted = { 0.1, 1, 0.1 },
  delivered = { 0.72, 0.72, 0.72 }, cancelled = { 0.72, 0.72, 0.72 }, declined = { 1, 0.3, 0.3 },
}

function Tab.title()
  local active = 0
  for _, order in ipairs(ns.data.receivedOrders) do
    if not ns.Orders.isFinished(order) then active = active + 1 end
  end
  return active > 0 and L.TAB_ORDERS_COUNT:format(active) or L.TAB_ORDERS
end

local function setStatus(order, status)
  if ns.isDemo() then
    order.status = status
  else
    ns.OrderBook.setStatus(order.id, status)
    ns.loadData()
  end
  ns.Window.refresh()
end

local function setChecked(order, checked)
  order.checked = checked
  if not ns.isDemo() then ns.OrderBook.setChecked(order.id, checked) end
  ns.Window.refresh()
end

---------------------------------------------------------------------------
-- Partie commune aux deux listes : icône, objet, joueur, statut
---------------------------------------------------------------------------
-- Une recette pas encore décrite sur ce PC n'a que son numéro, qui est celui de son sort.
local function recipeOf(order)
  return ns.data.recipes[order.recipeID] or { spellID = order.recipeID, reagents = {} }
end

-- Une longue note ne tient pas toujours sur la ligne : on la lit au survol.
local function showDetail(row)
  if not row.detail:IsTruncated() then return end
  GameTooltip:SetOwner(row, "ANCHOR_CURSOR")
  GameTooltip:SetText(row.detail:GetText(), 1, 1, 1, 1, true)
  GameTooltip:Show()
end

-- right : limite des textes, depuis la gauche (positif) ou depuis la droite (négatif)
local function createOrderInfo(row, left, right)
  Widgets.rowBackground(row)
  row.icon = Widgets.itemIcon(row, 31, true)
  row.icon:SetPoint("LEFT", left, 0)
  row.name = Widgets.text(row, "name")
  row.name:SetPoint("TOPLEFT", left + 41, -6)
  row.name:SetPoint("TOPRIGHT", row, right < 0 and "TOPRIGHT" or "TOPLEFT", right, -6)
  row.detail = Widgets.text(row, "greySmall")
  row.detail:SetPoint("TOPLEFT", left + 41, -21)
  row.detail:SetPoint("TOPRIGHT", row, right < 0 and "TOPRIGHT" or "TOPLEFT", right, -21)
  row.status = Widgets.text(row, "whiteSmall")
  row.status:SetPoint("TOPLEFT", left + 41, -34)
  row.age = Widgets.text(row, "greySmall")
  row.age:SetPoint("LEFT", row.status, "RIGHT", 4, 0)
  row:SetScript("OnEnter", showDetail)
  row:SetScript("OnLeave", GameTooltip_Hide)
end

local function updateOrderInfo(row, order, playerFormat)
  local recipe = recipeOf(order)
  row.icon:SetRecipe(recipe)
  row.name:SetText(L.ORDER_ITEM:format(order.quantity, Items.recipeName(recipe)))
  row.name:SetTextColor(Items.recipeColor(recipe))

  local parts = {
    playerFormat:format(order.player),
    L.ORDER_REAGENTS:format(L["REAGENTS_" .. order.reagents]),
  }
  if order.note then parts[#parts + 1] = L.ORDER_NOTE:format(order.note) end
  row.detail:SetText(table.concat(parts, L.SEPARATOR))
  row.status:SetText(L["STATUS_" .. order.status])
  row.status:SetTextColor(unpack(STATUS_COLORS[order.status]))
  row.age:SetText(L.ORDER_SINCE:format(ns.Text.ago(L.ORDER_AGE, GetServerTime(), order.createdAt)))
end

---------------------------------------------------------------------------
-- Commandes passées
---------------------------------------------------------------------------
-- Bouton du client selon le nouveau statut qu'il donne
local PLACED_ACTIONS = { cancelled = "CANCEL", delivered = "RECEIVED" }

local function createPlacedRow(row)
  createOrderInfo(row, 34, MISSING_LEFT - 8)
  row.check = Widgets.checkbox(row, "", function(checked) setChecked(row.data, checked) end)
  row.check:SetPoint("LEFT", 10, 0)

  row.cost = Widgets.text(row, "white", "RIGHT")
  row.cost:SetPoint("RIGHT", -ACTION_WIDTH - 18, 0)
  row.action = Widgets.button(row, "", ACTION_WIDTH, function(self) setStatus(row.data, self.newStatus) end)
  row.action:SetPoint("RIGHT", -8, 0)
  row.missingTitle = Widgets.text(row, "goldSmall")
  row.missingTitle:SetPoint("TOPLEFT", MISSING_LEFT, -7)
  row.missing = Widgets.reagentRow(row, 22, MAX_MISSING)
  row.missing:SetPoint("TOPLEFT", row, "TOPLEFT", MISSING_LEFT, -22)
end

local function updatePlacedRow(row, order)
  updateOrderInfo(row, order, L.ORDER_FOR)
  local nothing, finished = #order.missing == 0, ns.Orders.isFinished(order)
  row.check:SetShown(order.canPrepare == true)
  row.check:SetChecked(order.checked and true or false)
  row.selected:SetShown(order.checked and true or false)
  row.missingTitle:SetShown(not finished)
  row.cost:SetShown(not finished)
  row.missingTitle:SetText(nothing and L.ORDER_NOTHING_MISSING or L.ORDER_MISSING)
  row.missing:SetReagents(order.missing)
  row.cost:SetText(Widgets.cost(ns.Catalog.cost(order.missing, ns.data.prices)))
  local newStatus = ns.Orders.actions(order, "client")[1]
  row.action:SetShown(newStatus ~= nil)
  row.action.newStatus = newStatus
  if newStatus then row.action:SetText(L[PLACED_ACTIONS[newStatus]]) end
end

---------------------------------------------------------------------------
-- Commandes reçues
---------------------------------------------------------------------------
-- Bouton du crafteur selon le nouveau statut qu'il donne : texte et largeur
local RECEIVED_ACTIONS = {
  accepted = { "ACCEPT", 72 }, declined = { "DECLINE", 72 },
  crafted = { "MARK_CRAFTED", 115 }, delivered = { "MARK_DELIVERED", 115 },
}

local function createReceivedRow(row)
  createOrderInfo(row, 8, -210)
  row.actions = {}
  for i = 1, 2 do
    row.actions[i] = Widgets.button(row, "", 72, function(self) setStatus(row.data, self.newStatus) end)
  end
  row.actions[1]:SetPoint("RIGHT", -8, 0)
  row.actions[2]:SetPoint("RIGHT", row.actions[1], "LEFT", -5, 0)
end

local function updateReceivedRow(row, order)
  updateOrderInfo(row, order, L.ORDER_FROM)
  local statuses = ns.Orders.actions(order, "crafter") -- de droite à gauche
  for i, button in ipairs(row.actions) do
    local action = RECEIVED_ACTIONS[statuses[i]]
    button:SetShown(action ~= nil)
    button.newStatus = statuses[i]
    if action then
      button:SetText(L[action[1]])
      button:SetWidth(action[2])
    end
  end
end

---------------------------------------------------------------------------
-- Construction de l'onglet
---------------------------------------------------------------------------
local function sendToAuctionator()
  if ns.isDemo() then
    ns.notAvailable()
    return
  end
  ns.loadData() -- mes sacs ont pu changer
  ns.OrderBook.sendShopping(ns.data.placedOrders)
  ns.Window.refresh()
end

local function showSendTooltip(button)
  if ns.AuctionPrices.canCreateList() then return end
  GameTooltip:SetOwner(button, "ANCHOR_TOP")
  GameTooltip:SetText(L.AUCTIONATOR_NEEDED, 1, 1, 1, 1, true)
  GameTooltip:Show()
end

-- Chaque panneau a la hauteur de ses lignes, dans la limite de la place disponible.
local function layout()
  local placed = Clamp(#ns.data.placedOrders, 1, 3) * ROW_HEIGHT + 8
  local received = math.max(1, #ns.data.receivedOrders) * ROW_HEIGHT + 8
  local free = widgets.placed:GetParent():GetHeight() - 52 - placed - 77 - 30
  widgets.placed:SetHeight(placed)
  widgets.received:SetHeight(math.min(received, free))
end

function Tab.create(parent)
  local placedTitle = Widgets.text(parent, "section")
  placedTitle:SetPoint("TOPLEFT", 48, -30)
  placedTitle:SetText(L.ORDERS_PLACED)

  widgets.placed = Widgets.list(parent, {
    height = ROW_HEIGHT, create = createPlacedRow, update = updatePlacedRow,
  })
  widgets.placed:SetPoint("TOPLEFT", 12, -52)
  widgets.placed:SetPoint("TOPRIGHT", -12, -52)

  widgets.summary = Widgets.text(parent, "gold")
  widgets.summary:SetPoint("TOPLEFT", widgets.placed, "BOTTOMLEFT", 3, -10)
  widgets.send = Widgets.button(parent, L.SEND_AUCTIONATOR, 140, sendToAuctionator)
  widgets.send:SetMotionScriptsWhileDisabled(true)
  widgets.send:HookScript("OnEnter", showSendTooltip)
  widgets.send:HookScript("OnLeave", GameTooltip_Hide)
  widgets.send:SetPoint("TOPRIGHT", widgets.placed, "BOTTOMRIGHT", 0, -11)
  local help = Widgets.text(parent, "greySmall")
  help:SetPoint("TOPLEFT", widgets.placed, "BOTTOMLEFT", 3, -26)
  help:SetPoint("TOPRIGHT", widgets.placed, "BOTTOMRIGHT", -182, -26)
  help:SetWordWrap(true)
  help:SetText(L.AUCTIONATOR_HELP)

  local receivedTitle = Widgets.text(parent, "section")
  receivedTitle:SetPoint("TOPLEFT", widgets.placed, "BOTTOMLEFT", 3, -56) -- laisse deux lignes à l'aide
  receivedTitle:SetText(L.ORDERS_RECEIVED)

  widgets.received = Widgets.list(parent, {
    height = ROW_HEIGHT, create = createReceivedRow, update = updateReceivedRow,
  })
  widgets.received:SetPoint("TOPLEFT", widgets.placed, "BOTTOMLEFT", 0, -77)
  widgets.received:SetPoint("TOPRIGHT", widgets.placed, "BOTTOMRIGHT", 0, -77)
  parent:HookScript("OnSizeChanged", layout)
end

function Tab.refresh()
  layout()
  widgets.placed:SetRows(ns.data.placedOrders)
  widgets.received:SetRows(ns.data.receivedOrders)

  local checked, total, isPartial = 0, 0, false
  for _, order in ipairs(ns.data.placedOrders) do
    if order.checked then
      checked = checked + 1
      local cost, isIncomplete = ns.Catalog.cost(order.missing, ns.data.prices)
      total = total + (cost or 0)
      isPartial = isPartial or isIncomplete or (not cost and #order.missing > 0)
    end
  end
  if checked == 0 then
    widgets.summary:SetText(L.ORDERS_CHECKED_NONE)
  else
    widgets.summary:SetText((checked > 1 and L.ORDERS_CHECKED_MANY or L.ORDERS_CHECKED_ONE)
      :format(checked, Widgets.cost(total, isPartial)))
  end
  widgets.send:SetEnabled(checked > 0 and (ns.isDemo() or ns.AuctionPrices.canCreateList()))
  ns.Window.setFooter(Widgets.priceDate(), L.ORDERS_FOOTER)
end

ns.Window.addTab(Tab)
