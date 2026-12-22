-- Démarrage de l'addon et commandes /couch et /couchcraft.
local addonName, ns = ...

function ns.print(text)
  print(NORMAL_FONT_COLOR:WrapTextInColorCode(ns.L.ADDON_NAME) .. " : " .. text)
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:SetScript("OnEvent", function(self, _, name)
  if name ~= addonName then return end
  self:UnregisterEvent("ADDON_LOADED")
  CouchCraftDB = ns.Store.prepare(CouchCraftDB)
  ns.db = CouchCraftDB
  ns.options = ns.Store.defaultOptions()
  ns.data = ns.createFakeData(GetServerTime())
  ns.MinimapButton.setShown(ns.db.minimap.shown)
end)

SLASH_COUCHCRAFT1 = "/couch"
SLASH_COUCHCRAFT2 = "/couchcraft"
SlashCmdList["COUCHCRAFT"] = function()
  ns.Window.toggle()
end
