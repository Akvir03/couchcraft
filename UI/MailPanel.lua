-- Panneau « Envois CouchCraft », à côté de la fenêtre du courrier : ce que le personnage connecté doit
-- envoyer, avec un bouton Préparer. Il ne s'ouvre que s'il y a quelque chose à envoyer.
local _, ns = ...
local L, Widgets, Items, Theme = ns.L, ns.Widgets, ns.Items, ns.Theme

local MailPanel = {}
ns.MailPanel = MailPanel

local WIDTH, LEFT, GAP = 480, 14, 12
local LIST_TOP, LIST_BOTTOM = -48, 122
local ROW_HEIGHT, STATE_HEIGHT = 58, 14 -- une ligne sans état, et la place de l'état
local TEXT_LEFT, TITLE_TOP, NAME_TOP = 50, -7, -21

local GREEN, ORANGE, GREY, GOLD = { 0.1, 1, 0.1 }, { 1, 0.6, 0.3 }, { 0.72, 0.72, 0.72 }, Theme.GOLD

local panel
local isOpen, isDismissed = false, false -- boîte aux lettres ouverte ; panneau fermé par le joueur

---------------------------------------------------------------------------
-- Lignes
---------------------------------------------------------------------------
-- Texte et couleur de l'état, ou nil s'il n'y a rien à dire
local function describeState(row)
  local state = ns.Mailbox.state(row.id)
  if state == "prepared" then return L.MAIL_PREPARED_HINT, GREEN end
  if state == "preparing" then return L.MAIL_PREPARING_HINT, GOLD end
  if #row.missing > 0 then return L.MAIL_MISSING:format(ns.Mailbox.describe(row.missing)), ORANGE end
  if row.isTest then return L.MAIL_TEST_HINT, GREY end
  if row.isDiscussed then return L.MAIL_DISCUSS_HINT, GREY end
end

local function describeButton(row)
  if row.isTest then return L.MAIL_SIMULATE end
  if ns.Mailbox.state(row.id) == "prepared" then return L.MAIL_PREPARED end
  return row.isRest and L.MAIL_PREPARE_REST or L.MAIL_PREPARE
end

local function rowHeight(row)
  return ROW_HEIGHT + (describeState(row) and STATE_HEIGHT or 0)
end

local function createRow(row)
  Widgets.rowBackground(row)
  row.icon = Widgets.itemIcon(row, 32, true)
  row.icon:SetPoint("LEFT", 9, 0)
  row.button = Widgets.button(row, "", 80, function() ns.Mailbox.prepare(row.data.id) end)
  row.button:SetPoint("TOPRIGHT", -8, -9)
  -- Le bouton est à côté du titre : les objets ont toute la largeur.
  local function addText(style, top)
    local text = Widgets.text(row, style)
    text:SetPoint("TOPLEFT", TEXT_LEFT, top)
    text:SetPoint("TOPRIGHT", -8, top)
    return text
  end
  row.title = addText("goldSmall", TITLE_TOP)
  row.name = addText("name", NAME_TOP)
  row.content = addText("greySmall", -37)
  row.state = addText("whiteSmall", -51)
  row:SetScript("OnEnter", function(self) -- le contenu ou l'état, s'il est coupé
    if not row.content:IsTruncated() and not row.state:IsTruncated() then return end
    GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
    GameTooltip:SetText(row.content:GetText(), 1, 1, 1, 1, true)
    local state, color = describeState(self.data)
    if state then GameTooltip:AddLine(state, color[1], color[2], color[3], true) end
    GameTooltip:Show()
  end)
  row:SetScript("OnLeave", GameTooltip_Hide)
end

local function updateRow(row, data)
  local recipe = ns.db.recipes[data.recipeID]
  row.icon:SetRecipe(recipe)
  row.title:SetText(L["MAIL_TO_" .. data.kind]:format(data.to))
  row.name:SetText(L.ORDER_ITEM:format(data.quantity, Items.recipeName(recipe)))
  row.name:SetTextColor(Items.recipeColor(recipe))
  row.content:SetText(ns.Mailbox.describe(data.items))
  local state, color = describeState(data)
  row.state:SetText(state or "")
  if color then row.state:SetTextColor(unpack(color)) end
  row.selected:SetShown(ns.Mailbox.state(data.id) ~= nil)
  Widgets.fitButton(row.button, describeButton(data))
  local right = -16 - row.button:GetWidth()
  row.title:SetPoint("TOPRIGHT", right, TITLE_TOP)
  row.name:SetPoint("TOPRIGHT", right, NAME_TOP)
  row.button:SetEnabled(not ns.Mailbox.isBusy() and (data.canPrepare or data.isTest))
end

---------------------------------------------------------------------------
-- Création
---------------------------------------------------------------------------
-- À droite de la fenêtre du courrier, ou de celle du message ouvert quand le joueur en lit un
local function place()
  local neighbor = OpenMailFrame:IsShown() and OpenMailFrame or MailFrame
  panel:ClearAllPoints()
  panel:SetPoint("TOPLEFT", neighbor, "TOPRIGHT", GAP, 0)
end

local function createFooter()
  local box = Widgets.panel(panel)
  box:SetPoint("BOTTOMLEFT", LEFT, 14)
  box:SetPoint("BOTTOMRIGHT", -LEFT, 14)
  box:SetHeight(74)
  local title = Widgets.text(box, "goldSmall")
  title:SetPoint("TOPLEFT", 9, -8)
  title:SetText(L.MAIL_FOOTER_TITLE)
  local text = Widgets.text(box, "whiteSmall")
  text:SetPoint("TOPLEFT", 9, -23)
  text:SetWidth(WIDTH - 2 * LEFT - 18)
  text:SetWordWrap(true)
  text:SetText(L.MAIL_FOOTER)
end

local function create()
  panel = CreateFrame("Frame", nil, MailFrame) -- se ferme et se déplace avec elle
  panel:Hide()
  panel:SetSize(WIDTH, MailFrame:GetHeight())
  panel:SetClampedToScreen(true)
  panel:EnableMouse(true)
  Theme.window(panel)
  Widgets.titlePlate(panel, L.MAIL_TITLE, 190)
  Widgets.closeButton(panel, function()
    isDismissed = true
    panel:Hide()
  end)

  panel.intro = Widgets.text(panel, "white")
  panel.intro:SetPoint("TOPLEFT", LEFT, -25)
  panel.intro:SetPoint("TOPRIGHT", -36, -25)

  local list = Widgets.panel(panel)
  list:SetPoint("TOPLEFT", LEFT, LIST_TOP)
  list:SetPoint("BOTTOMRIGHT", -LEFT, LIST_BOTTOM)
  panel.list = Widgets.list(list, { plain = true, height = rowHeight, create = createRow, update = updateRow })
  panel.list:SetPoint("TOPLEFT")
  panel.list:SetPoint("BOTTOMRIGHT")
  panel.empty = Widgets.text(list, "greySmall", "CENTER")
  panel.empty:SetPoint("CENTER")
  panel.empty:SetText(L.MAIL_NONE)

  panel.deliver = Widgets.checkbox(panel, L.MAIL_MARK_DELIVERED, function(checked)
    ns.db.options.mailDelivered = checked
  end)
  panel.deliver:SetPoint("BOTTOMLEFT", LEFT, 97)
  createFooter()

  OpenMailFrame:HookScript("OnShow", place)
  OpenMailFrame:HookScript("OnHide", place)
  place()
end

---------------------------------------------------------------------------
-- Affichage
---------------------------------------------------------------------------
function MailPanel.refresh()
  if not isOpen or isDismissed then return end
  local rows = ns.Mailbox.list()
  if not panel then
    if #rows == 0 then return end
    create()
  end
  if #rows > 0 then panel:Show() end -- vide après le dernier envoi, il reste ouvert pour le dire
  if not panel:IsShown() then return end
  local me = ns.db.characters[ns.me]
  panel.intro:SetText(L.MAIL_INTRO:format(me and Widgets.classColored({ name = ns.me, class = me.class }) or ns.me))
  panel.list:SetRows(rows)
  panel.empty:SetShown(#rows == 0)
  panel.deliver:SetChecked(ns.db.options.mailDelivered)
end

function MailPanel.open()
  isOpen, isDismissed = true, false
  MailPanel.refresh()
end

function MailPanel.close()
  isOpen = false
  if panel then panel:Hide() end
end
