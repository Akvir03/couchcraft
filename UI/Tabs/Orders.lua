-- Onglet Commandes : à gauche les commandes rangées par étape, à droite celle qui est choisie.
local _, ns = ...
local L, Widgets, Items, Theme = ns.L, ns.Widgets, ns.Items, ns.Theme
local Orders, OrderList = ns.Orders, ns.OrderList

local Tab = { key = "orders" }

local LIST_WIDTH, LIST_LEFT, DETAIL_LEFT = 308, 12, 326
local HEADING_HEIGHT, ORDER_HEIGHT, BAR_HEIGHT = 21, 40, 52
local REAGENT_HEIGHT, REAGENT_COLUMN = 21, 72
local STEPS_LEFT, STEPS_TOP = 54, -66            -- centre de la première étape, haut des ronds
local REAGENTS_TOP, MIN_LOG_HEIGHT = -106, 54
local TIME_WIDTH = 72                            -- dates du suivi
local SCROLL_BAR = 24

local widgets, detail = {}, {}
local filter = "all"
local selectedId

-- Couleurs des statuts (pas de pastille, voir la charte)
local GREY, RED, ORANGE = { 0.72, 0.72, 0.72 }, { 1, 0.3, 0.3 }, { 1, 0.6, 0.3 }
local BLUE, GREEN, WHITE, GOLD = { 0.35, 0.75, 1 }, { 0.1, 1, 0.1 }, { 1, 1, 1 }, Theme.GOLD
local STATUS_COLORS = {
  new = GOLD, open = GOLD, accepted = BLUE, crafted = GREEN, delivered = GREY, cancelled = GREY, expired = GREY,
  declined = RED,
}
-- Couleurs des lignes du suivi ; les autres sont blanches
local LOG_COLORS = {
  sent = GOLD, received = GREEN, declined = RED, abandoned = RED, cancelled = GREY, expired = GREY, alsoClaimed = GREY,
}

local function formatDay(at)
  return ns.Text.day(L, date("*t", at))
end

function Tab.title()
  local waiting = OrderList.countWaiting(ns.data.orders)
  return waiting > 0 and L.TAB_ORDERS_COUNT:format(waiting) or L.TAB_ORDERS
end

---------------------------------------------------------------------------
-- Actions
---------------------------------------------------------------------------
local function reload()
  ns.loadData()
  ns.Window.refresh()
end

local function setStatus(order, status)
  if ns.isDemo() then
    ns.refuseInDemo()
    return
  end
  if order.role == "candidate" then
    ns.OrderBook.claim(order.id)
  else
    ns.OrderBook.setStatus(order.id, status)
  end
  reload()
end

local function setChecked(order, checked)
  order.checked = checked
  if not ns.isDemo() then ns.OrderBook.setChecked(order.id, checked) end
  ns.Window.refresh()
end

-- wanted(order) : commandes dont les composants vont dans la liste de courses
local function sendToAuctionator(wanted)
  if ns.isDemo() then
    ns.refuseInDemo()
    return
  end
  ns.loadData() -- mes sacs ont pu changer
  local list = {}
  for _, order in ipairs(ns.data.orders) do
    if order.canPrepare and wanted(order) then list[#list + 1] = order end
  end
  ns.OrderBook.sendShopping(list)
  ns.Window.refresh()
end

local function showSendTooltip(button)
  if ns.AuctionPrices.canCreateList() then return end
  GameTooltip:SetOwner(button, "ANCHOR_TOP")
  GameTooltip:SetText(L.AUCTIONATOR_NEEDED, 1, 1, 1, 1, true)
  GameTooltip:Show()
end

local function createSendButton(parent, width, wanted)
  local button = Widgets.button(parent, L.SEND_AUCTIONATOR, width, function() sendToAuctionator(wanted) end)
  button:SetMotionScriptsWhileDisabled(true)
  button:HookScript("OnEnter", showSendTooltip)
  button:HookScript("OnLeave", GameTooltip_Hide)
  return button
end

local function canSend()
  return ns.isDemo() or ns.AuctionPrices.canCreateList()
end

---------------------------------------------------------------------------
-- Textes
---------------------------------------------------------------------------
-- Une recette pas encore décrite sur ce PC n'a que son numéro, qui est celui de son sort.
local function recipeOf(order)
  return ns.data.recipes[order.recipeID] or { spellID = order.recipeID, reagents = {} }
end

local function describeOther(order)
  if order.role == "late" then return L.ORDER_TAKEN_BY:format(order.to) end
  if order.role == "candidate" then return L.ORDER_LOOKING:format(order.from) end
  if order.role == "crafter" then return L.ORDER_FROM:format(order.from) end
  if order.to then return L.ORDER_FOR:format(order.to) end
  return order.isTest and L.ORDER_TO_EVERYONE_TEST or L.ORDER_TO_EVERYONE
end

local function describeStatus(order)
  if order.role == "late" then return L.STATUS_LATE, GREY end
  local progress = order.progress
  if progress then
    return L.STATUS_REAGENTS:format(progress.done, progress.total), progress.done == progress.total and GREEN or ORANGE
  end
  return L["STATUS_" .. order.status], STATUS_COLORS[order.status]
end

-- Nom à la couleur de sa classe si on la connaît, avec « (toi) » pour un de mes personnages
local function colored(name, isMine)
  local text = name
  for _, member in ipairs(ns.data.members) do
    if member.name == name and member.class then text = Widgets.classColored(member) end
  end
  return isMine and L.YOU:format(text) or text
end

local function describeParties(order)
  local isOwn = order.role == "own"
  local crafter = order.to and colored(order.to, isOwn or order.role == "crafter") or L.ORDER_NO_CRAFTER
  return L.ORDER_CLIENT:format(colored(order.from, isOwn or order.role == "client")) .. L.SEPARATOR
    .. L.ORDER_CRAFTER:format(crafter)
end

local function describeTerms(order)
  local provider = order.matsBy
  if provider == order.role then provider = "me" end
  local parts = { L["PROVIDED_" .. provider] }
  if order.isTest then table.insert(parts, 1, L.TEST_ORDER) end
  if order.note then parts[#parts + 1] = L.ORDER_NOTE:format(order.note) end
  parts[#parts + 1] = (order.isOpen and L.ORDER_OPENED_AT or L.ORDER_PLACED_AT)
    :format(formatDay(order.createdAt), date("%H:%M", order.createdAt))
  return table.concat(parts, L.SEPARATOR)
end

local function describeItems(items)
  local texts = {}
  for index, item in ipairs(items) do texts[index] = L.LOG_ITEM:format(item[2], Items.name(item[1])) end
  return table.concat(texts, L.LIST_SEPARATOR)
end

local function describeLog(line)
  local key, items = line.key, line.items and describeItems(line.items)
  if key == "wait_taker" then return L.LOG_wait_taker:format(formatDay(line.at), date("%H:%M", line.at)) end
  if key:find("_me$") then return L["LOG_" .. key]:format(items or "") end
  if line.isPending then return L.LOG_sentPending:format(line.who, items) end
  if not line.who then return L["LOG_" .. (key == "delivered" and "deliveredUnknown" or key)] end
  return L["LOG_" .. key]:format(line.who, items or "")
end

---------------------------------------------------------------------------
-- Liste de gauche
---------------------------------------------------------------------------
local function rowHeight(data)
  return data.heading and HEADING_HEIGHT or ORDER_HEIGHT
end

local function createRow(row)
  Widgets.rowBackground(row)
  row.heading = Widgets.text(row, "section")
  row.heading:SetPoint("LEFT", 4, 0)

  row.order = CreateFrame("Frame", nil, row)
  row.order:SetAllPoints()
  row.check = Widgets.checkbox(row.order, "", function(checked) setChecked(row.data, checked) end)
  row.check:SetPoint("LEFT", 5, 0)
  row.icon = Widgets.itemIcon(row.order, 26, true)
  row.icon:SetPoint("LEFT", 28, 0)
  row.status = Widgets.text(row.order, "whiteSmall", "RIGHT")
  row.status:SetPoint("TOPRIGHT", -5, -7)
  row.role = Widgets.text(row.order, "greySmall", "RIGHT")
  row.role:SetPoint("TOPRIGHT", -5, -22)
  row.name = Widgets.text(row.order, "name")
  row.name:SetPoint("TOPLEFT", 62, -7)
  row.name:SetPoint("TOPRIGHT", row.status, "TOPLEFT", -6, 0)
  row.other = Widgets.text(row.order, "greySmall")
  row.other:SetPoint("TOPLEFT", 62, -22)
  row.other:SetPoint("TOPRIGHT", row.role, "TOPLEFT", -6, 0)
  Widgets.showIfCut(row, row.name)
  row:SetScript("OnClick", function(self)
    if self.data.heading then return end
    PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
    selectedId = self.data.id
    ns.Window.refresh()
  end)
end

local function updateRow(row, order)
  local isHeading = order.heading ~= nil
  row:SetEnabled(not isHeading) -- un titre ne réagit pas à la souris
  row.heading:SetShown(isHeading)
  row.order:SetShown(not isHeading)
  row.selected:SetShown(not isHeading and order.id == selectedId)
  if isHeading then
    row.heading:SetText(L["STAGE_" .. order.heading])
    return
  end
  local recipe = recipeOf(order)
  row.check:SetShown(order.canPrepare)
  row.check:SetChecked(order.checked)
  row.icon:SetRecipe(recipe)
  row.name:SetText(L.ORDER_ITEM:format(order.quantity, Items.recipeName(recipe)))
  row.name:SetTextColor(Items.recipeColor(recipe))
  row.other:SetText(describeOther(order))
  local status, color = describeStatus(order)
  row.status:SetText(status)
  row.status:SetTextColor(unpack(color))
  row.role:SetText(L["ROLE_" .. order.role])
end

local function createList(parent)
  local panel = Widgets.panel(parent)
  panel:SetPoint("TOPLEFT", LIST_LEFT, -50)
  panel:SetPoint("BOTTOMLEFT", LIST_LEFT, 30)
  panel:SetWidth(LIST_WIDTH)
  widgets.list = Widgets.list(panel, { plain = true, height = rowHeight, create = createRow, update = updateRow })
  widgets.list:SetPoint("TOPLEFT")

  widgets.empty = Widgets.text(panel, "greySmall", "CENTER")
  widgets.empty:SetPoint("TOPLEFT", 20, -60)
  widgets.empty:SetPoint("TOPRIGHT", -20, -60)
  widgets.empty:SetWordWrap(true)

  -- Commandes cochées
  local bar = CreateFrame("Frame", nil, panel)
  bar:SetPoint("BOTTOMLEFT")
  bar:SetPoint("BOTTOMRIGHT")
  bar:SetHeight(BAR_HEIGHT)
  local line = bar:CreateTexture(nil, "ARTWORK")
  line:SetHeight(1)
  line:SetPoint("TOPLEFT", 4, 0)
  line:SetPoint("TOPRIGHT", -4, 0)
  line:SetColorTexture(0.64, 0.58, 0.44, 0.35)
  bar.summary = Widgets.text(bar, "whiteSmall")
  bar.summary:SetPoint("TOPLEFT", 9, -7)
  bar.summary:SetPoint("TOPRIGHT", -9, -7)
  bar.send = createSendButton(bar, LIST_WIDTH - 16, function(order) return order.checked end)
  bar.send:SetPoint("BOTTOM", 0, 7)
  widgets.bar = bar
end

local function refreshBar()
  local count, total, isPartial = 0, 0, false
  for _, order in ipairs(ns.data.orders) do
    if order.checked then
      count = count + 1
      local cost, isIncomplete = ns.Catalog.cost(order.missing, ns.data.prices)
      total = total + (cost or 0)
      isPartial = isPartial or isIncomplete or (not cost and #order.missing > 0)
    end
  end
  widgets.bar:SetShown(count > 0)
  widgets.list:SetPoint("BOTTOMRIGHT", 0, count > 0 and BAR_HEIGHT or 0)
  if count == 0 then return end
  widgets.bar.summary:SetText((count > 1 and L.ORDERS_CHECKED_MANY or L.ORDERS_CHECKED_ONE)
    :format(count, Widgets.cost(total, isPartial)))
  widgets.bar.send:SetText((count > 1 and L.SEND_CHECKED_MANY or L.SEND_CHECKED_ONE):format(count))
  widgets.bar.send:SetEnabled(canSend())
end

---------------------------------------------------------------------------
-- Détail : en-tête et frise
---------------------------------------------------------------------------
local function createHeader(parent)
  detail.icon = Widgets.itemIcon(parent, 36, true)
  detail.icon:SetPoint("TOPLEFT", 12, -11)
  detail.name = Widgets.text(parent, "title")
  detail.name:SetPoint("TOPLEFT", 60, -9)
  detail.name:SetPoint("TOPRIGHT", -12, -9)
  detail.parties = Widgets.text(parent, "greySmall")
  detail.parties:SetPoint("TOPLEFT", 60, -27)
  detail.parties:SetPoint("TOPRIGHT", -12, -27)
  -- Une longue note ne tient pas sur la ligne : on la lit au survol.
  local terms = CreateFrame("Frame", nil, parent)
  terms:SetPoint("TOPLEFT", 60, -40)
  terms:SetPoint("TOPRIGHT", -12, -40)
  terms:SetHeight(15)
  terms:EnableMouse(true)
  detail.terms = Widgets.text(terms, "greySmall")
  detail.terms:SetPoint("LEFT")
  detail.terms:SetPoint("RIGHT")
  Widgets.showIfCut(terms, detail.terms)

  detail.steps = {}
  for index = 1, 5 do
    local step = Theme.step(parent)
    step.label = Widgets.text(parent, "whiteSmall", "CENTER")
    step.label:SetPoint("TOP", step, "BOTTOM", 0, -3)
    detail.steps[index] = step
  end
end

local function refreshSteps(order)
  local steps = OrderList.steps(order)
  local gap = (detail.panel:GetWidth() - 2 * STEPS_LEFT) / (#steps - 1)
  for index, frame in ipairs(detail.steps) do
    local step, following = steps[index], steps[index + 1]
    frame:SetShown(step ~= nil)
    frame.label:SetShown(step ~= nil)
    frame.line:SetShown(following ~= nil)
    if step then
      local center = STEPS_LEFT + (index - 1) * gap
      frame:SetPoint("TOPLEFT", center - 8, STEPS_TOP)
      frame:SetState(step.state, following ~= nil and following.state ~= "todo")
      frame.label:SetText(L["STEP_" .. step.key])
      if step.state == "todo" then frame.label:SetTextColor(0.55, 0.53, 0.49) else frame.label:SetTextColor(1, 1, 1) end
      frame.line:SetPoint("TOPLEFT", center + 12, STEPS_TOP - 7)
      frame.line:SetWidth(math.max(1, gap - 24))
    end
  end
end

---------------------------------------------------------------------------
-- Détail : composants
---------------------------------------------------------------------------
local COLUMNS = { "name", "required", "sent", "received", "missing" }

local function isColumnShown(order, key)
  if key == "required" then return true end
  if key == "missing" then return order.canPrepare end
  return order.showsParcels
end

local function createReagentRow(row)
  row.icon = Widgets.itemIcon(row, 17)
  row.icon:SetPoint("LEFT", 3, 0)
  row.name = Widgets.text(row, "whiteSmall")
  row.name:SetPoint("LEFT", 27, 0)
  row.cells = {}
  for index = 2, #COLUMNS do
    local cell = Widgets.text(row, "whiteSmall", "RIGHT")
    cell:SetWidth(REAGENT_COLUMN - 12)
    row.cells[COLUMNS[index]] = cell
  end
end

local function updateReagentRow(row, reagent)
  local right = -8
  for index = #COLUMNS, 2, -1 do
    local key = COLUMNS[index]
    local cell, shown = row.cells[key], isColumnShown(detail.order, key)
    cell:SetShown(shown)
    if shown then
      cell:SetPoint("RIGHT", right, 0)
      right = right - REAGENT_COLUMN
      local value, color = reagent[key], WHITE
      if key == "missing" then
        color = value > 0 and ORANGE or GREY
      elseif key ~= "required" then
        color = value == 0 and GREY or value >= reagent.required and GREEN or ORANGE
      end
      cell:SetText(tostring(value))
      cell:SetTextColor(unpack(color))
    end
  end
  row.icon:SetItem(reagent.itemID)
  row.name:SetText(Items.name(reagent.itemID))
  row.name:SetPoint("RIGHT", right, 0)
end

local function createReagents(parent)
  local title = Widgets.text(parent, "section")
  title:SetPoint("TOPLEFT", 12, REAGENTS_TOP)
  title:SetText(L.COLUMN_REAGENTS)
  detail.reagents = Widgets.list(parent, {
    plain = true, height = REAGENT_HEIGHT, create = createReagentRow, update = updateReagentRow,
    columns = {
      { text = L.COLUMN_REAGENT },
      { text = L.COLUMN_REQUIRED, width = REAGENT_COLUMN, justify = "RIGHT" },
      { text = L.COLUMN_SENT, width = REAGENT_COLUMN, justify = "RIGHT" },
      { text = L.COLUMN_RECEIVED, width = REAGENT_COLUMN, justify = "RIGHT" },
      { text = L.COLUMN_MISSING, width = REAGENT_COLUMN, justify = "RIGHT" },
    },
  })
  detail.reagents:SetPoint("TOPLEFT", 8, REAGENTS_TOP - 16)
  detail.reagents:SetPoint("TOPRIGHT", -8, REAGENTS_TOP - 16)
  detail.unknown = Widgets.text(parent, "greySmall")
  detail.unknown:SetPoint("TOPLEFT", detail.reagents, "TOPLEFT", 8, -28)
  detail.unknown:SetText(L.ORDER_UNKNOWN_RECIPE)

  detail.cost = Widgets.text(parent, "white")
  detail.cost:SetPoint("TOPLEFT", detail.reagents, "BOTTOMLEFT", 6, -7)
  detail.send = createSendButton(parent, 150, function(order) return order.id == selectedId end)
  detail.send:SetPoint("TOPRIGHT", detail.reagents, "BOTTOMRIGHT", -4, -2)
end

-- Le tableau a la hauteur de ses lignes, mais laisse toujours quelques lignes au suivi.
local function refreshReagents(order)
  local buyHeight = order.canPrepare and 28 or 4
  local free = detail.panel:GetHeight() + REAGENTS_TOP - 16 - buyHeight - 22 - MIN_LOG_HEIGHT - 38
  local rows = math.max(1, #order.reagents)
  local shown = Clamp(math.floor((free - 29) / REAGENT_HEIGHT), 1, rows)
  detail.reagents:SetHeight(29 + shown * REAGENT_HEIGHT)
  detail.reagents:ShowColumns(function(index) return isColumnShown(order, COLUMNS[index]) end)
  detail.reagents:SetRows(order.reagents)
  detail.unknown:SetShown(#order.reagents == 0)

  detail.cost:SetShown(order.canPrepare)
  detail.send:SetShown(order.canPrepare)
  if order.canPrepare then
    detail.cost:SetText(#order.missing == 0 and L.ORDER_NOTHING_MISSING
      or L.ORDER_TO_BUY:format(Widgets.cost(ns.Catalog.cost(order.missing, ns.data.prices))))
    detail.send:SetEnabled(canSend())
  end
  detail.logTitle:SetPoint("TOPLEFT", detail.reagents, "BOTTOMLEFT", 4, -buyHeight)
end

---------------------------------------------------------------------------
-- Détail : suivi et boutons
---------------------------------------------------------------------------
-- Une longue ligne passe sur plusieurs : sa hauteur se mesure avec un texte invisible.
local function logHeight(line)
  detail.measure:SetText(line.text)
  return math.ceil(detail.measure:GetStringHeight()) + 5
end

local function createLog(parent)
  detail.logTitle = Widgets.text(parent, "section")
  detail.logTitle:SetText(L.ORDER_LOG)
  detail.measure = Widgets.text(parent, "whiteSmall")
  detail.measure:SetWordWrap(true)
  detail.measure:SetPoint("TOPLEFT")
  detail.measure:SetAlpha(0)
  detail.log = Widgets.list(parent, {
    plain = true, height = logHeight,
    create = function(row)
      row.time = Widgets.text(row, "greySmall")
      row.time:SetPoint("TOPLEFT", 2, -2)
      row.text = Widgets.text(row, "whiteSmall")
      row.text:SetWordWrap(true)
      row.text:SetPoint("TOPLEFT", TIME_WIDTH, -2)
    end,
    update = function(row, line)
      row.time:SetText(line.t and formatDay(line.t) .. date(" %H:%M", line.t) or L.LOG_WAITING)
      row.text:SetWidth(detail.measure:GetWidth())
      row.text:SetText(line.text)
      row.text:SetTextColor(unpack(line.t and (LOG_COLORS[line.key] or WHITE) or ORANGE))
    end,
  })
  detail.log:SetPoint("TOPLEFT", detail.logTitle, "BOTTOMLEFT", -4, -1)
  detail.log:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -8, 38)
end

local function refreshLog(order)
  detail.measure:SetWidth(math.max(50, detail.panel:GetWidth() - 24 - TIME_WIDTH - SCROLL_BAR))
  local lines = OrderList.history(order)
  for _, line in ipairs(lines) do line.text = describeLog(line) end
  detail.log:SetRows(lines)
end

-- Texte du bouton qui donne ce statut
local function actionText(order, status)
  if status == "accepted" then return L.ACCEPT end
  if status == "crafted" then return L.MARK_CRAFTED end
  if status == "delivered" then return order.role == "client" and L.MARK_RECEIVED or L.MARK_DELIVERED end
  return status == "declined" and order.status == "new" and L.DECLINE or L.CANCEL
end

-- L'autre joueur, s'il y en a un vrai à qui parler
local function whisperTarget(order)
  if order.stage == "finished" or order.role == "own" or order.isTest then return nil end
  if order.role == "client" then return order.to end
  return order.from
end

local function createButtons(parent)
  detail.buttons = {}
  for index = 1, 3 do
    local button = Widgets.button(parent, "", 80, function(self) self.action() end)
    if index == 1 then
      button:SetPoint("BOTTOMRIGHT", -12, 10)
    else
      button:SetPoint("RIGHT", detail.buttons[index - 1], "LEFT", -5, 0)
    end
    detail.buttons[index] = button
  end
end

-- De droite à gauche : ce que la commande attend, l'abandon, puis Chuchoter
local function refreshButtons(order)
  local actions = {}
  if order.role == "candidate" then
    actions[1] = { L.CLAIM, function() setStatus(order) end }
  end
  for _, status in ipairs(Orders.actions(order, order.role)) do
    actions[#actions + 1] = { actionText(order, status), function() setStatus(order, status) end }
  end
  local target = whisperTarget(order)
  if target then actions[#actions + 1] = { L.WHISPER, function() Widgets.whisper(target) end } end
  for index, button in ipairs(detail.buttons) do
    local action = actions[index]
    button:SetShown(action ~= nil)
    if action then
      button.action = action[2]
      Widgets.fitButton(button, action[1])
    end
  end
end

local function refreshDetail(order)
  detail.order = order
  detail.content:SetShown(order ~= nil)
  if not order then return end
  local recipe = recipeOf(order)
  detail.icon:SetRecipe(recipe)
  detail.name:SetText(L.ORDER_ITEM:format(order.quantity, Items.recipeName(recipe)))
  detail.name:SetTextColor(Items.recipeColor(recipe))
  detail.parties:SetText(describeParties(order))
  detail.terms:SetText(describeTerms(order))
  refreshSteps(order)
  refreshReagents(order)
  refreshLog(order)
  refreshButtons(order)
end

---------------------------------------------------------------------------
-- Construction de l'onglet
---------------------------------------------------------------------------
function Tab.create(parent)
  local entries = {}
  for index, value in ipairs(OrderList.FILTERS) do entries[index] = { value = value, text = L["FILTER_" .. value] } end
  widgets.filters = Widgets.filterBar(parent, entries, function() return filter end, function(value)
    filter = value
    ns.Window.refresh()
  end)
  widgets.filters:SetPoint("TOPLEFT", 43, -27)
  createList(parent)

  detail.panel = Widgets.panel(parent)
  detail.panel:SetPoint("TOPLEFT", DETAIL_LEFT, -32)
  detail.panel:SetPoint("BOTTOMRIGHT", -12, 30)
  detail.content = CreateFrame("Frame", nil, detail.panel)
  detail.content:SetAllPoints()
  createHeader(detail.content)
  createReagents(detail.content)
  createLog(detail.content)
  createButtons(detail.content)
  parent:HookScript("OnSizeChanged", function()
    if detail.order then refreshDetail(detail.order) end
  end)
end

-- La commande choisie si elle est dans la liste, sinon la première
local function findSelected(rows)
  local first
  for _, row in ipairs(rows) do
    if row.id == selectedId and row.id then return row end
    first = first or not row.heading and row or nil
  end
  return first
end

local function footer(order)
  if order and order.isLocal then return L.ORDER_STAYS_HERE end
  if filter ~= "open" then return Widgets.priceDate() end
  local count = 0
  for _, one in ipairs(ns.data.orders) do
    if one.role == "candidate" then count = count + 1 end
  end
  return count == 0 and L.OPEN_NONE or ns.Text.count(count, L.OPEN_ONE, L.OPEN_MANY)
end

function Tab.refresh()
  local rows = OrderList.filter(ns.data.orders, filter)
  local selected = findSelected(rows)
  selectedId = selected and selected.id
  widgets.filters:Update()
  refreshBar()
  widgets.list:SetRows(rows)
  widgets.empty:SetShown(#rows == 0)
  widgets.empty:SetText(#ns.data.orders == 0 and L.ORDERS_NONE or L.ORDERS_NONE_FILTERED)
  refreshDetail(selected)
  ns.Window.setFooter(footer(selected), L.ORDERS_FOOTER)
end

ns.Window.addTab(Tab)
