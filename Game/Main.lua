-- Démarrage de l'addon et commandes /couch et /couchcraft.
local addonName, ns = ...
local L = ns.L

local REFRESH_DELAY = 0.5 -- réunit les changements qui arrivent en rafale

local demo = false -- vrai : l'interface montre les données fictives
local refreshPlanned = false

function ns.print(text)
  print(L.CHAT_LINE:format(NORMAL_FONT_COLOR:WrapTextInColorCode(L.ADDON_NAME), text))
end

function ns.loadData()
  if demo then return end
  ns.data = ns.LiveData.build(ns.db, ns.me, ns.Roster.view(), ns.AuctionPrices.read(), ns.AuctionPrices.updatedAt(),
    GetServerTime(), ns.OrderBook.countItem)
end

-- Met l'interface à jour, une seule fois même si plusieurs changements se suivent.
function ns.refreshSoon()
  if refreshPlanned then return end
  refreshPlanned = true
  C_Timer.After(REFRESH_DELAY, function()
    refreshPlanned = false
    ns.ExternalBook.update()
    ns.OrderBook.announce()
    ns.loadData()
    ns.Window.refresh()
    ns.MailPanel.refresh()
  end)
end

-- À appeler seulement après un vrai changement des données enregistrées ou des membres.
function ns.dataChanged()
  ns.Sync.checkMine()
  ns.refreshSoon()
end

function ns.isDemo()
  return demo
end

-- Sur Forever, la deuxième valeur est le nom de famille, pas le royaume.
local function playerName()
  local firstName, lastName = UnitNameUnmodified("player")
  if lastName and lastName ~= "" then return firstName .. " " .. lastName end
  return firstName
end

local handlers = {}

function handlers.ADDON_LOADED(self, name)
  if name ~= addonName then return end
  self:UnregisterEvent("ADDON_LOADED")
  CouchCraftDB = ns.Store.prepare(CouchCraftDB, GetServerTime())
  ns.db = CouchCraftDB
  ns.Language.use(ns.db.options.language, GetLocale())
  ns.MinimapButton.setShown(ns.db.minimap.shown)
end

function handlers.PLAYER_LOGIN()
  ns.me = playerName()
  ns.ExternalBook.start()
  ns.AuctionPrices.start()
  ns.loadData()
  ns.Sync.start()
  ns.Roster.start()
  ns.Scanner.start()
  ns.OrderBook.start()
  ns.Mailbox.start()
end

local frame = CreateFrame("Frame")
for event in pairs(handlers) do frame:RegisterEvent(event) end
frame:SetScript("OnEvent", function(self, event, ...) handlers[event](self, ...) end)

---------------------------------------------------------------------------
-- Commandes
---------------------------------------------------------------------------
local function formatDate(at)
  return ns.Text.day(L, date("*t", at)) .. date(" %H:%M:%S", at)
end

local function printLines(lines)
  for _, line in ipairs(lines) do ns.print(line) end
end

-- Aussi appelé par le bouton « Lier » des options. Renvoie vrai si le code est enregistré.
function ns.requestLink(text)
  local result = ns.Links.request(ns.db, text, GetServerTime(), function() ns.ExternalBook.setEnabled(true) end)
  ns.print(L["LINK_RESULT_" .. result])
  if result == "invalid" or result == "optedOut" then return false end
  ns.dataChanged()
  return true
end

local commands = {
  [""] = function() ns.Window.toggle() end,
  ["debug"] = function() printLines(ns.Debug.lines(ns.db, ns.Scanner.last, formatDate)) end,
  ["groupes"] = function() printLines(ns.Debug.groupLines(ns.Roster.view().groups)) end,
  ["debug sync"] = function() printLines(ns.Debug.syncLines(ns.Sync.report(), formatDate)) end,
}

-- Les données fictives n'existent que dans la version de développement.
if ns.createFakeData then
  function commands.demo()
    demo = not demo
    if demo then ns.data = ns.createFakeData(GetServerTime()) else ns.loadData() end
    ns.print(demo and L.DEMO_ON or L.DEMO_OFF)
    ns.Window.refresh()
  end
end

commands["groups"] = commands["groupes"]

SLASH_COUCHCRAFT1 = "/couch"
SLASH_COUCHCRAFT2 = "/couchcraft"
SlashCmdList["COUCHCRAFT"] = function(text)
  -- La phrase de déblocage garde ses majuscules et ses espaces.
  local word, phrase = strtrim(text):match("^(%S+)%s*(.*)$")
  if word and word:lower() == "test" and ns.TestMode.command(ns.db, phrase) then
    ns.TestWindow.modeChanged()
    return
  end
  local wanted = strtrim(text):lower():gsub("%s+", " ")
  local code = wanted:match("^lier (.+)$") or wanted:match("^link (.+)$")
  if code then
    ns.requestLink(code)
    return
  end
  local command = commands[wanted]
  if command then
    command()
    return
  end
  ns.print(L.HELP_TOGGLE)
  ns.print(L.HELP_GROUPS)
  ns.print(L.HELP_LINK)
  ns.print(L.HELP_DEBUG)
  ns.print(L.HELP_DEBUG_SYNC)
  if commands.demo then ns.print(L.HELP_DEMO) end
end
