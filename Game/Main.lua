-- Démarrage de l'addon et commandes /couch et /couchcraft.
local addonName, ns = ...
local L = ns.L

local demo = false -- vrai : l'interface montre les données fictives

function ns.print(text)
  print(NORMAL_FONT_COLOR:WrapTextInColorCode(L.ADDON_NAME) .. " : " .. text)
end

function ns.loadData()
  if not demo then ns.data = ns.LiveData.build(ns.db, ns.me) end
end

-- À appeler seulement après un vrai changement des données enregistrées.
function ns.dataChanged()
  if demo then return end
  ns.loadData()
  ns.Window.refresh()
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
  ns.MinimapButton.setShown(ns.db.minimap.shown)
end

function handlers.PLAYER_LOGIN()
  ns.me = playerName()
  ns.loadData()
  ns.Scanner.start()
end

local frame = CreateFrame("Frame")
for event in pairs(handlers) do frame:RegisterEvent(event) end
frame:SetScript("OnEvent", function(self, event, ...) handlers[event](self, ...) end)

---------------------------------------------------------------------------
-- Commandes
---------------------------------------------------------------------------
local commands = {
  [""] = function() ns.Window.toggle() end,
  debug = function()
    local function formatDate(at) return date("%d/%m %H:%M:%S", at) end
    for _, line in ipairs(ns.Debug.lines(ns.db, ns.Scanner.last, formatDate)) do ns.print(line) end
  end,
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

SLASH_COUCHCRAFT1 = "/couch"
SLASH_COUCHCRAFT2 = "/couchcraft"
SlashCmdList["COUCHCRAFT"] = function(text)
  local command = commands[strtrim(text):lower()]
  if command then
    command()
    return
  end
  ns.print(L.HELP_TOGGLE)
  ns.print(L.HELP_DEBUG)
  if commands.demo then ns.print(L.HELP_DEMO) end
end
