-- Petit jeu simulé : événements, minuteries et fenêtre de métier. Les réponses imitent
-- celles relevées en jeu (positions vides, liste non triée, recettes non apprises).
return function()
  local game = {
    now = 1795213500, combat = false, ready = true, changing = false, owner = "me",
    professions = {},  -- [position] = { skillLine, name, level, maxLevel }
    window = nil,      -- skillLine du métier ouvert
    recipes = {},      -- [skillLine] = { { id, name, learned, itemID, reagents }… }
    schematicCalls = 0,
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
      if recipe.unavailable then return nil end
      return { recipeID = recipeID, name = recipe.name, learned = recipe.learned }
    end,
    GetRecipeSchematic = function(recipeID)
      game.schematicCalls = game.schematicCalls + 1
      local recipe = find(recipeID)
      local slots = {}
      for _, reagent in ipairs(recipe.reagents or {}) do
        slots[#slots + 1] = {
          required = not reagent.optional, quantityRequired = reagent.quantity,
          reagents = { { itemID = reagent.itemID } },
        }
      end
      return { outputItemID = recipe.itemID, reagentSlotSchematics = slots }
    end,
  }
  return game
end
