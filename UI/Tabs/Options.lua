-- Onglet Options : rubriques à gauche, réglages à droite.
local _, ns = ...
local L, Widgets, Text = ns.L, ns.Widgets, ns.Text

local Tab = { key = "options" }

local LEFT, LINE = 18, 28
local widgets = {}
local controls = {} -- fonctions qui remettent chaque contrôle à jour
local selectedSection = 1

function Tab.title()
  return L.TAB_OPTIONS
end

---------------------------------------------------------------------------
-- Aides de construction : chaque élément se place sous le précédent
---------------------------------------------------------------------------
local function newPanel(parent, title)
  local panel = CreateFrame("Frame", nil, parent)
  panel:SetAllPoints()
  panel.offset = -48
  local heading = Widgets.text(panel, "section")
  heading:SetPoint("TOPLEFT", LEFT, -16)
  heading:SetText(title)
  return panel
end

local function place(panel, control, indent, height)
  control:SetPoint("TOPLEFT", LEFT + (indent or 0), panel.offset)
  panel.offset = panel.offset - (height or LINE)
end

-- isEnabled (facultatif) : le contrôle est grisé quand la fonction renvoie faux
local function addCheckbox(panel, label, get, set, indent, isEnabled)
  local check = Widgets.checkbox(panel, label, function(checked)
    set(checked)
    ns.Window.refresh()
  end)
  place(panel, check, indent)
  controls[#controls + 1] = function()
    check:SetChecked(get())
    if isEnabled then Widgets.setCheckboxEnabled(check, isEnabled()) end
  end
end

local function addOption(panel, label, key, indent, isEnabled)
  addCheckbox(panel, label, function() return ns.db.options[key] end,
    function(checked) ns.db.options[key] = checked end, indent, isEnabled)
end

local function addHelp(panel, text)
  local help = Widgets.text(panel, "greySmall")
  help:SetWordWrap(true)
  help:SetPoint("TOPRIGHT", -LEFT, panel.offset)
  place(panel, help, 4, 40)
  help:SetText(text)
end

local function addButton(panel, text, width, onClick, isEnabled)
  panel.offset = panel.offset - 6
  local button = Widgets.button(panel, text, width, onClick)
  place(panel, button, 4)
  if isEnabled then
    controls[#controls + 1] = function() button:SetEnabled(isEnabled()) end
  end
end

local function addDropdown(panel, label, width, options)
  local text = Widgets.text(panel, "goldSmall")
  text:SetText(label)
  place(panel, text, 4, LINE + 6)
  local dropdown = Widgets.dropdown(panel, width, options)
  dropdown:SetPoint("LEFT", text, "RIGHT", 12, 0)
  controls[#controls + 1] = function() dropdown:GenerateMenu() end
end

---------------------------------------------------------------------------
-- Rubriques
---------------------------------------------------------------------------
local function createSharing(panel)
  addCheckbox(panel, L.SHARING_GUILD, function() return ns.db.options.shareGuild end, ns.Sync.setGuildShared)

  -- Les communautés sont lues après la connexion : les cases suivent la liste du moment, et
  -- l'aide et le bouton se placent dessous.
  local checks, top = {}, panel.offset
  local footer = CreateFrame("Frame", nil, panel)
  footer:SetHeight(120)
  footer.offset = 0
  addHelp(footer, L.SHARING_HELP)
  addButton(footer, L.SYNC_NOW, 190, function()
    ns.Sync.now()
    ns.print(L.SYNC_STARTED)
  end)

  controls[#controls + 1] = function()
    local count = 0
    for _, group in ipairs(ns.data.groups) do
      if not group.isGuild then
        count = count + 1
        local check = checks[count]
        if not check then
          check = Widgets.checkbox(panel, "", function(checked)
            -- Les groupes fictifs n'ont rien à faire dans mes vraies options.
            if not ns.isDemo() then ns.Sync.setCommunityShared(checks[count].groupId, checked) end
            ns.Window.refresh()
          end)
          check:SetPoint("TOPLEFT", LEFT, top - (count - 1) * LINE)
          checks[count] = check
        end
        check.groupId = group.id
        Widgets.setCheckboxText(check, L.SHARING_COMMUNITY:format(group.name))
        if ns.isDemo() then
          check:SetChecked(group.shared)
        else
          check:SetChecked(ns.db.options.shareCommunities[group.id] == true)
        end
      end
    end
    for index, check in ipairs(checks) do check:SetShown(index <= count) end
    footer:SetPoint("TOPLEFT", 0, top - count * LINE)
    footer:SetPoint("TOPRIGHT", 0, top - count * LINE)
  end
end

local function createNotifications(panel)
  addOption(panel, L.NOTIFY_CHAT, "notifyChat")
  addOption(panel, L.NOTIFY_SOUND, "notifySound")
end

local function createDisplay(panel)
  addCheckbox(panel, L.DISPLAY_MINIMAP, function() return ns.db.minimap.shown end,
    ns.MinimapButton.setShown)
  panel.offset = panel.offset - 10
  addDropdown(panel, L.DISPLAY_SCALE, 100, {
    values = function()
      local values = {}
      for percent = 70, 130, 10 do
        values[#values + 1] = { value = percent, text = L.SCALE_VALUE:format(percent) }
      end
      return values
    end,
    get = function() return math.floor(ns.db.window.scale * 100 + 0.5) end,
    set = function(percent) ns.Window.setScale(percent / 100) end,
  })
  addButton(panel, L.DISPLAY_RESET, 170, function()
    ns.Window.resetPosition()
    ns.Window.refresh()
  end)

  -- Les textes déjà affichés ne changent qu'au rechargement.
  panel.offset = panel.offset - 22
  addDropdown(panel, L.DISPLAY_LANGUAGE, 150, {
    values = function()
      local values = {}
      for _, language in ipairs({ ns.Language.AUTO, "frFR", "enUS" }) do
        values[#values + 1] = { value = language, text = L["LANGUAGE_" .. language] }
      end
      return values
    end,
    get = function() return ns.db.options.language end,
    set = function(language)
      ns.db.options.language = language
      ns.Window.refresh()
    end,
  })
  addHelp(panel, L.DISPLAY_LANGUAGE_HELP)
  addButton(panel, L.DISPLAY_LANGUAGE_APPLY, 170, function() C_UI.Reload() end, function()
    return ns.Language.resolve(ns.db.options.language, GetLocale()) ~= ns.Language.current
  end)
end

local function createData(panel)
  panel.offset = panel.offset - 6
  addDropdown(panel, L.DATA_CLEANUP, 110, {
    values = function()
      local values = {}
      for _, days in ipairs({ 15, 30, 60, 90, 180 }) do
        values[#values + 1] = { value = days, text = L.DAYS_VALUE:format(days) }
      end
      return values
    end,
    get = function() return ns.db.options.cleanupDays end,
    set = function(days) ns.db.options.cleanupDays = days end,
  })
  addOption(panel, L.DATA_REMOVE_LEFT, "removeLeft")
  addButton(panel, L.CLEAN_NOW, 170, function()
    ns.print(Text.count(ns.Sync.clean(), L.CLEAN_DONE_ONE, L.CLEAN_DONE_MANY))
  end)
end

local function createPrivacy(panel)
  addCheckbox(panel, L.PRIVACY_NO_EXTERNAL, function() return ns.db.options.noExternal end,
    function(checked)
      ns.Store.setNoExternal(ns.db, checked, GetServerTime())
      ns.dataChanged()
    end)
  addHelp(panel, L.PRIVACY_HELP)
end

local function createExternal(panel)
  local function enabled() return ns.db.options.externalSync end
  addCheckbox(panel, L.EXTERNAL_ENABLE, enabled, function(checked)
    ns.ExternalBook.setEnabled(checked)
    ns.dataChanged()
  end)
  addHelp(panel, L.EXTERNAL_HELP)

  local label = Widgets.text(panel, "goldSmall")
  label:SetText(L.LINK_CODE)
  place(panel, label, 4, LINE + 4)
  local code = CreateFrame("EditBox", nil, panel, "InputBoxTemplate")
  code:SetSize(120, 20)
  code:SetAutoFocus(false)
  Widgets.dressEditBox(code)
  code:SetMaxLetters(16)
  code:SetPoint("LEFT", label, "RIGHT", 16, 0)
  local function requestLink()
    if ns.requestLink(code:GetText()) then code:SetText("") end
    code:ClearFocus()
  end
  code:SetScript("OnEnterPressed", requestLink)
  local link = Widgets.button(panel, L.LINK, 80, requestLink)
  link:SetPoint("LEFT", code, "RIGHT", 8, 0)
  controls[#controls + 1] = function()
    code:SetEnabled(enabled())
    link:SetEnabled(enabled())
  end

  addOption(panel, L.EXTERNAL_RELAY, "relay", 0, enabled)
  -- Le jeu n'écrit ses données sur le disque qu'à la déconnexion ou au rechargement.
  addButton(panel, L.SEND_NOW, 210, function() C_UI.Reload() end, function()
    return ns.db.options.externalSync and ns.db.options.relay
  end)
end

local function createTest(panel)
  local function active() return ns.TestMode.isActive(ns.db) end
  addCheckbox(panel, L.TEST_ENABLE, active, function(checked)
    ns.TestMode.setActive(ns.db, checked)
    ns.TestWindow.modeChanged()
  end)
  addHelp(panel, L.TEST_LOCAL)
  addButton(panel, L.TEST_OPEN, 210, ns.TestWindow.open, active)
end

-- name et title : clés des textes, car la langue n'est pas encore connue ici.
-- isShown (facultatif) : la rubrique est absente quand la fonction renvoie faux
local SECTIONS = {
  { name = "SECTION_SHARING", title = "SHARING_TITLE", create = createSharing },
  { name = "SECTION_NOTIFICATIONS", create = createNotifications },
  { name = "SECTION_DISPLAY", create = createDisplay },
  { name = "SECTION_DATA", create = createData },
  { name = "SECTION_PRIVACY", create = createPrivacy },
  { name = "SECTION_EXTERNAL", create = createExternal },
  { name = "TEST_TITLE", create = createTest, isShown = function() return ns.TestMode.isUnlocked(ns.db) end },
}

---------------------------------------------------------------------------
-- Construction de l'onglet
---------------------------------------------------------------------------
local function createSectionRow(row)
  Widgets.itemBackground(row)
  row.name = Widgets.text(row, "goldSmall")
  row.name:SetPoint("LEFT", 10, 0)
  row:SetScript("OnClick", function(self)
    PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
    selectedSection = self.data.index
    ns.Window.refresh()
  end)
end

function Tab.create(parent)
  widgets.sections = Widgets.list(parent, {
    height = 26, spacing = 2, create = createSectionRow,
    update = function(row, data)
      row.name:SetText(data.name)
      Widgets.setItemSelected(row, data.index == selectedSection)
    end,
  })
  widgets.sections:SetPoint("TOPLEFT", 12, -46)
  widgets.sections:SetPoint("BOTTOMLEFT", 12, 30)
  widgets.sections:SetWidth(175)

  local content = Widgets.panel(parent)
  content:SetPoint("TOPLEFT", widgets.sections, "TOPRIGHT", 8, 0)
  content:SetPoint("BOTTOMRIGHT", -12, 30)
  for _, section in ipairs(SECTIONS) do
    section.panel = newPanel(content, L[section.title or section.name])
    section.create(section.panel)
  end

  local defaults = Widgets.button(parent, L.DEFAULTS, 150, function()
    ns.Store.resetOptions(ns.db, GetServerTime())
    ns.Sync.sharingChanged()
    ns.dataChanged()
    ns.MinimapButton.setShown(true)
    ns.Window.refresh()
  end)
  defaults:SetPoint("BOTTOMRIGHT", -24, 5)
end

function Tab.refresh()
  local rows = {}
  for index, section in ipairs(SECTIONS) do
    if not section.isShown or section.isShown() then rows[#rows + 1] = { index = index, name = L[section.name] } end
    section.panel:SetShown(index == selectedSection)
  end
  widgets.sections:SetRows(rows)
  for _, update in ipairs(controls) do update() end
  ns.Window.setFooter(L.VERSION:format(C_AddOns.GetAddOnMetadata("CouchCraft", "Version")))
end

ns.Window.addTab(Tab)
