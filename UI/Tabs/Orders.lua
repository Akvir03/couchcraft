-- Onglet Commandes : mes commandes passées et celles que j'ai reçues.
local _, ns = ...
local L, Widgets, Text, Items = ns.L, ns.Widgets, ns.Text, ns.Items

local Tab = { key = "orders" }

local ROW_HEIGHT = 54
local MAX_MISSING = 8
local widgets = {}

-- Couleur du texte de chaque statut (pas de pastille, voir la charte)
local STATUS_COLORS = {
  new = { 1, 0.82, 0 }, accepted = { 0.35, 0.75, 1 }, crafted = { 0.1, 1, 0.1 },
  delivered = { 0.72, 0.72, 0.72 }, cancelled = { 0.72, 0.72, 0.72 }, declined = { 1, 0.3, 0.3 },
}
local FINISHED = { delivered = true, cancelled = true, declined = true }

function Tab.title()
  local active = 0
  for _, order in ipairs(ns.data.receivedOrders) do
    if not FINISHED[order.status] then active = active + 1 end
  end
  return active > 0 and L.TAB_ORDERS_COUNT:format(active) or L.TAB_ORDERS
end

---------------------------------------------------------------------------
-- Partie commune aux deux listes : icône, objet, joueur, statut
---------------------------------------------------------------------------
local function createOrderInfo(row, left, right)
  Widgets.rowBackground(row)
  row.icon = Widgets.itemIcon(row, 36)
  row.icon:SetPoint("LEFT", left, 0)
  row.name = Widgets.text(row, "white")
  row.name:SetPoint("TOPLEFT", left + 44, -6)
  row.name:SetPoint("TOPRIGHT", right, -6)
  row.detail = Widgets.text(row, "greySmall")
  row.detail:SetPoint("TOPLEFT", left + 44, -22)
  row.detail:SetPoint("TOPRIGHT", right, -22)
  row.status = Widgets.text(row, "whiteSmall")
  row.status:SetPoint("TOPLEFT", left + 44, -36)
end

local function updateOrderInfo(row, order, playerFormat)
  local recipe = ns.data.recipes[order.recipeID]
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
end

---------------------------------------------------------------------------
-- Commandes passées
---------------------------------------------------------------------------
local function createPlacedRow(row)
  createOrderInfo(row, 36, -400)
  row.check = Widgets.checkbox(row, "", function(checked)
    row.data.checked = checked
    ns.Window.refresh()
  end)
  row.check:SetPoint("LEFT", 5, 0)

  row.cost = Widgets.text(row, "white", "RIGHT")
  row.cost:SetPoint("RIGHT", -10, 0)
  row.missingTitle = Widgets.text(row, "goldSmall")
  row.missingTitle:SetPoint("TOPLEFT", row, "TOPRIGHT", -390, -8)
  row.missing = Widgets.reagentRow(row, 24, MAX_MISSING)
  row.missing:SetPoint("TOPLEFT", row, "TOPRIGHT", -390, -23)
end

local function updatePlacedRow(row, order)
  updateOrderInfo(row, order, L.ORDER_FOR)
  local nothing = #order.missing == 0
  row.check:SetChecked(order.checked and true or false)
  row.selected:SetShown(order.checked and true or false)
  row.missingTitle:SetText(nothing and L.ORDER_NOTHING_MISSING or L.ORDER_MISSING)
  row.missing:SetReagents(order.missing)
  row.cost:SetText(nothing and L.UNKNOWN_PRICE
    or Widgets.money(ns.Catalog.cost(order.missing, ns.data.prices)))
end

---------------------------------------------------------------------------
-- Commandes reçues
---------------------------------------------------------------------------
-- Actions du crafteur selon le statut : texte, nouveau statut, largeur (de droite à gauche)
local ACTIONS = {
  new = { { "ACCEPT", "accepted", 90 }, { "DECLINE", "declined", 90 } },
  accepted = { { "MARK_CRAFTED", "crafted", 140 } },
  crafted = { { "MARK_DELIVERED", "delivered", 140 } },
}

local function createReceivedRow(row)
  createOrderInfo(row, 8, -210)
  row.actions = {}
  for i = 1, 2 do
    row.actions[i] = Widgets.button(row, "", 90, function(self)
      row.data.status = self.newStatus
      ns.Window.refresh()
    end)
  end
  row.actions[1]:SetPoint("RIGHT", -8, 0)
  row.actions[2]:SetPoint("RIGHT", row.actions[1], "LEFT", -5, 0)
end

local function updateReceivedRow(row, order)
  updateOrderInfo(row, order, L.ORDER_FROM)
  local actions = ACTIONS[order.status] or {}
  for i, button in ipairs(row.actions) do
    local action = actions[i]
    button:SetShown(action ~= nil)
    if action then
      button:SetText(L[action[1]])
      button.newStatus = action[2]
      button:SetWidth(action[3])
    end
  end
end

---------------------------------------------------------------------------
-- Construction de l'onglet
---------------------------------------------------------------------------
function Tab.create(parent)
  local placedTitle = Widgets.text(parent, "title")
  placedTitle:SetPoint("TOPLEFT", 74, -38)
  placedTitle:SetText(L.ORDERS_PLACED)

  widgets.placed = Widgets.list(parent, {
    height = ROW_HEIGHT, create = createPlacedRow, update = updatePlacedRow,
  })
  widgets.placed:SetPoint("TOPLEFT", 8, -64)
  widgets.placed:SetPoint("TOPRIGHT", -8, -64)
  widgets.placed:SetHeight(3 * ROW_HEIGHT + 8)

  widgets.summary = Widgets.text(parent, "gold")
  widgets.summary:SetPoint("TOPLEFT", widgets.placed, "BOTTOMLEFT", 6, -9)
  widgets.send = Widgets.button(parent, L.SEND_AUCTIONATOR, 170, ns.notAvailable)
  widgets.send:SetPoint("TOPRIGHT", widgets.placed, "BOTTOMRIGHT", -2, -10)
  local help = Widgets.text(parent, "greySmall")
  help:SetPoint("TOPLEFT", widgets.placed, "BOTTOMLEFT", 6, -26)
  help:SetPoint("TOPRIGHT", widgets.placed, "BOTTOMRIGHT", -182, -26)
  help:SetWordWrap(true)
  help:SetText(L.AUCTIONATOR_HELP)

  local receivedTitle = Widgets.text(parent, "title")
  receivedTitle:SetPoint("TOPLEFT", widgets.placed, "BOTTOMLEFT", 6, -62) -- laisse deux lignes à l'aide
  receivedTitle:SetText(L.ORDERS_RECEIVED)

  widgets.received = Widgets.list(parent, {
    height = ROW_HEIGHT, create = createReceivedRow, update = updateReceivedRow,
  })
  widgets.received:SetPoint("TOPLEFT", receivedTitle, "BOTTOMLEFT", -6, -8)
  widgets.received:SetPoint("BOTTOMRIGHT", -8, 28)
end

function Tab.refresh()
  widgets.placed:SetRows(ns.data.placedOrders)
  widgets.received:SetRows(ns.data.receivedOrders)

  local checked, total = 0, 0
  for _, order in ipairs(ns.data.placedOrders) do
    if order.checked then
      checked = checked + 1
      total = total + (ns.Catalog.cost(order.missing, ns.data.prices) or 0)
    end
  end
  if checked == 0 then
    widgets.summary:SetText(L.ORDERS_CHECKED_NONE)
  else
    widgets.summary:SetText((checked > 1 and L.ORDERS_CHECKED_MANY or L.ORDERS_CHECKED_ONE)
      :format(checked, GetMoneyString(total)))
  end
  widgets.send:SetEnabled(checked > 0)
  ns.Window.setFooter(Text.priceScan(L, date("*t", ns.data.pricesAt)), L.ORDERS_FOOTER)
end

ns.Window.addTab(Tab)
