-- Petit jeu simulé : événements, minuteries et fenêtre de métier. Les réponses imitent
-- celles relevées en jeu (positions vides, liste non triée, recettes non apprises).
return function()
  local game = {
    now = 1795213500, combat = false, ready = true, changing = false, owner = "me",
    professions = {},  -- [position] = { skillLine, name, level, maxLevel }
    window = nil,      -- skillLine du métier ouvert
    recipes = {},      -- [skillLine] = { { id, name, learned, itemID, reagents }… }
    schematicCalls = 0,
    items = {},        -- [itemID] = { name, loaded, missing }
    itemRequests = 0,
    guild = nil, inGuild = nil, -- numéro de la guilde ; inGuild : réponse de IsInGuild si elle diffère
    clubs = {},        -- [clubId] = { name, community, needsFocus, members = { { name, presence… }… } }
    focused = {}, chatLocked = false,
  }
  local frames, timers = {}, {}

  function CreateFrame()
    local frame = { events = {} }
    function frame:RegisterEvent(event) self.events[event] = true end
    function frame:UnregisterEvent(event) self.events[event] = nil end
    function frame:SetScript(_, handler) self.handler = handler end
    frames[#frames + 1] = frame
    return frame
  end

  C_Timer = { After = function(delay, callback)
    timers[#timers + 1] = { at = game.now + delay, callback = callback }
  end }

  function game.fire(event, ...)
    for _, frame in ipairs(frames) do
      if frame.events[event] then frame.handler(frame, event, ...) end
    end
  end

  -- Avance l'heure en déclenchant les minuteries dans l'ordre.
  function game.wait(seconds)
    local target = game.now + seconds
    while true do
      local nextIndex
      for index, timer in ipairs(timers) do
        if timer.at <= target and (not nextIndex or timer.at < timers[nextIndex].at) then nextIndex = index end
      end
      if not nextIndex then break end
      local timer = table.remove(timers, nextIndex)
      game.now = math.max(game.now, timer.at)
      timer.callback()
    end
    game.now = target
  end

  function game.open(skillLine)
    game.window = skillLine
    game.fire("TRADE_SKILL_SHOW")
    for _ = 1, 3 do game.fire("TRADE_SKILL_LIST_UPDATE") end
    game.wait(2)
  end

  function game.close()
    game.window = nil
    game.fire("TRADE_SKILL_CLOSE")
    game.wait(2)
  end

  function GetServerTime() return math.floor(game.now) end
  function InCombatLockdown() return game.combat end
  function UnitClassBase() return "MAGE", 8 end
  function GetLocale() return "frFR" end

  function GetProfessions()
    local slots = {}
    for position = 1, 7 do slots[position] = game.professions[position] and position or nil end
    return unpack(slots, 1, 7)
  end

  function GetProfessionInfo(position)
    local entry = game.professions[position]
    return entry.name, 136240, entry.level, entry.maxLevel, 0, 0, entry.skillLine
  end

  local function find(recipeID)
    for _, list in pairs(game.recipes) do
      for _, recipe in ipairs(list) do
        if recipe.id == recipeID then return recipe end
      end
    end
  end

  C_TradeSkillUI = {
    IsTradeSkillReady = function() return game.ready end,
    IsDataSourceChanging = function() return game.changing end,
    IsTradeSkillLinked = function() return game.owner == "linked" end,
    IsTradeSkillGuild = function() return game.owner == "guild" end,
    IsTradeSkillGuildMember = function() return game.owner == "guildMember" end,
    IsNPCCrafting = function() return game.owner == "npc" end,
    GetBaseProfessionInfo = function() return { professionID = game.window or 0 } end,
    GetAllRecipeIDs = function()
      local ids = {}
      for _, recipe in ipairs(game.recipes[game.window] or {}) do ids[#ids + 1] = recipe.id end
      return ids
    end,
    GetRecipeInfo = function(recipeID)
      local recipe = find(recipeID)
      if not recipe or recipe.unavailable then return nil end
      return { recipeID = recipeID, name = recipe.name, learned = recipe.learned, icon = recipe.icon }
    end,
    GetRecipeSchematic = function(recipeID)
      game.schematicCalls = game.schematicCalls + 1
      local recipe = find(recipeID)
      if not recipe then return nil end
      local slots = {}
      for _, reagent in ipairs(recipe.reagents or {}) do
        slots[#slots + 1] = {
          required = not reagent.optional, quantityRequired = reagent.quantity,
          reagents = { { itemID = reagent.itemID } },
        }
      end
      return {
        outputItemID = recipe.itemID, reagentSlotSchematics = slots,
        quantityMin = recipe.low or 1, quantityMax = recipe.high or 1,
      }
    end,
  }
  -- Un objet jamais vu n'a pas de nom : le jeu le charge sur demande, puis prévient.
  C_Item = {
    GetItemNameByID = function(itemID)
      local item = game.items[itemID]
      return item and item.loaded and item.name or nil
    end,
    RequestLoadItemDataByID = function(itemID)
      game.itemRequests = game.itemRequests + 1
      C_Timer.After(0.5, function()
        local item = game.items[itemID]
        local success = item ~= nil and not item.missing
        if success then item.loaded = true end
        game.fire("ITEM_DATA_LOAD_RESULT", itemID, success)
      end)
    end,
  }
  Enum = {
    ClubType = { BattleNet = 0, Character = 1, Guild = 2, Other = 3 },
    ClubMemberPresence = { Unknown = 0, Online = 1, OnlineMobile = 2, Offline = 3, Away = 4, Busy = 5 },
  }
  local function readable(clubId) return not game.clubs[clubId].needsFocus or game.focused[clubId] end
  C_Club = {
    GetGuildClubId = function() return game.guild end,
    GetSubscribedClubs = function()
      local clubs = {}
      for clubId, club in pairs(game.clubs) do
        clubs[#clubs + 1] = { clubId = clubId, name = club.name, clubType = club.community and 1 or 2 }
      end
      return clubs
    end,
    GetClubInfo = function(clubId) return game.clubs[clubId] and { name = game.clubs[clubId].name } end,
    FocusMembers = function(clubId) game.focused[clubId] = true end,
    AreMembersReady = function(clubId) return readable(clubId) and not game.clubs[clubId].loading end,
    GetClubMembers = function(clubId)
      local ids = {}
      for index in ipairs(game.clubs[clubId].members) do ids[index] = index end
      return ids
    end,
    GetMemberInfo = function(clubId, memberId)
      local member = game.clubs[clubId].members[memberId]
      if not member then return nil end
      local info = { presence = member.presence or 1, classID = member.classID }
      for key, value in pairs(member) do info[key] = value end
      if not readable(clubId) then info.name, info.presence = nil, 0 end
      return info
    end,
  }
  C_CreatureInfo = { GetClassInfo = function(classID)
    return classID == 8 and { classFile = "MAGE" } or classID == 4 and { classFile = "ROGUE" } or nil
  end }
  C_ChatInfo = { InChatMessagingLockdown = function() return game.chatLocked end }
  function IsInGuild()
    if game.inGuild ~= nil then return game.inGuild end
    return game.guild ~= nil
  end
  return game
end
