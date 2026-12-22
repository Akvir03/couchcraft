-- Prix des composants et liste de courses, par l'API publique d'Auctionator. Seul fichier qui lui parle.
-- Sans Auctionator, ou s'il a changé, il n'y a simplement pas de prix.
local addonName, ns = ...

local AuctionPrices = {}
ns.AuctionPrices = AuctionPrices

local function getApi()
  return Auctionator and Auctionator.API and Auctionator.API.v1
end

local function readAll(api, prices)
  for _, recipe in pairs(ns.db.recipes) do
    for _, reagent in ipairs(recipe.reagents) do
      local itemID = reagent.itemID
      prices[itemID] = prices[itemID] or ns.Catalog.unitPrice(api.GetVendorPriceByItemID(addonName, itemID),
        api.GetAuctionPriceByItemID(addonName, itemID), api.GetAuctionAgeByItemID(addonName, itemID))
    end
  end
end

-- { [itemID] = prix à l'unité, en cuivre } pour les composants des recettes connues
function AuctionPrices.read()
  local api, prices = getApi(), {}
  if not api or not pcall(readAll, api, prices) then return {} end
  return prices
end

-- Auctionator garde des prix séparés pour chaque faction : la date suit.
function AuctionPrices.updatedAt()
  return ns.db.pricesAt[UnitFactionGroup("player")]
end

function AuctionPrices.canCreateList()
  local api = getApi()
  return api ~= nil and api.CreateShoppingList ~= nil and api.ConvertToSearchString ~= nil
end

-- Vrai si Auctionator a déjà vu l'objet chez un marchand
function AuctionPrices.isSoldByVendor(itemID)
  local api = getApi()
  if not api then return false end
  local ok, price = pcall(api.GetVendorPriceByItemID, addonName, itemID)
  return ok and price ~= nil
end

-- terms : { name, quantity }… La liste du même nom est remplacée. Renvoie vrai si elle est créée.
-- Auctionator lance la recherche si son onglet est ouvert ; l'achat reste au joueur.
function AuctionPrices.createList(listName, terms)
  if not AuctionPrices.canCreateList() then return false end
  local api = getApi()
  return (pcall(function()
    local searches = {}
    for index, term in ipairs(terms) do
      searches[index] = api.ConvertToSearchString(addonName,
        { searchString = term.name, isExact = true, quantity = term.quantity })
    end
    api.CreateShoppingList(addonName, listName, searches)
  end))
end

-- Aussi appelé après une simple recherche : Auctionator ne dit pas si c'était un scan complet.
local function onUpdate()
  ns.db.pricesAt[UnitFactionGroup("player")] = GetServerTime()
  ns.refreshSoon()
end

function AuctionPrices.start()
  local api = getApi()
  if not api then return end
  pcall(api.RegisterForDBUpdate, addonName, onUpdate)
  -- Auctionator apprend le prix des marchands quand on les visite.
  local frame = CreateFrame("Frame")
  frame:RegisterEvent("MERCHANT_CLOSED")
  frame:SetScript("OnEvent", function() ns.refreshSoon() end)
end
