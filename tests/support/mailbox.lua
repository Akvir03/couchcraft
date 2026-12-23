-- Boîte aux lettres et sacs simulés, à ajouter à tests/support/game.lua. Le comportement est celui
-- relevé en jeu : une partie de pile déposée directement joint toute la pile, un objet joint reste dans
-- son sac, verrouillé, et les objets joints ne sont plus lisibles une fois le courrier parti.
return function(game)
  local LAG = 0.5 -- réponse du serveur
  local mail = {
    bags = { [0] = {} }, sizes = { [0] = 16 }, families = {}, -- [sac][case] = { itemID, count, isLocked, isBound }
    bank = {},      -- [itemID] = quantité
    attached = {},  -- [emplacement] = { bag, slot }
    inbox = {},     -- { sender, subject, returned, items = { [emplacement] = { itemID, count } } }…
    sent = {},      -- courriers partis : { to, subject, body, items }
    calls = {}, tab = 1,
    failNextTake = false, refuseSend = false, ignoreAttach = false, refuseSplit = false,
  }
  local cursor
  BACKPACK_CONTAINER, NUM_BAG_SLOTS, NUM_TOTAL_EQUIPPED_BAG_SLOTS, ATTACHMENTS_MAX_RECEIVE = 0, 4, 5, 16

  local function at(bag, slot) return mail.bags[bag] and mail.bags[bag][slot] end

  function mail.put(slot, itemID, count, fields)
    local stack = { itemID = itemID, count = count, isLocked = false, isBound = false }
    for key, value in pairs(fields or {}) do stack[key] = value end
    local bag = stack.bag or 0
    mail.bags[bag] = mail.bags[bag] or {}
    mail.bags[bag][slot] = stack
    return stack
  end

  function mail.count(itemID, withBank)
    local total = withBank and mail.bank[itemID] or 0
    for _, bag in pairs(mail.bags) do
      for _, stack in pairs(bag) do
        if stack.itemID == itemID then total = total + stack.count end
      end
    end
    return total
  end

  C_Container = {
    GetContainerNumSlots = function(bag) return mail.sizes[bag] or 0 end,
    GetContainerNumFreeSlots = function(bag) return 0, mail.families[bag] or 0 end,
    GetContainerItemInfo = function(bag, slot)
      local stack = at(bag, slot)
      return stack and { itemID = stack.itemID, stackCount = stack.count, isLocked = stack.isLocked, isBound = stack.isBound }
    end,
    PickupContainerItem = function(bag, slot)
      if not cursor then
        local stack = at(bag, slot)
        if not stack or stack.isLocked then return end
        cursor, stack.isLocked = { bag = bag, slot = slot, count = stack.count }, true
        return
      end
      local held, source = cursor, at(cursor.bag, cursor.slot)
      cursor = nil
      assert(not at(bag, slot), "case occupée")
      C_Timer.After(LAG, function()
        source.count, source.isLocked = source.count - held.count, false
        if source.count == 0 then mail.bags[held.bag][held.slot] = nil end
        mail.put(slot, source.itemID, held.count, { bag = bag })
        game.fire("BAG_UPDATE_DELAYED")
      end)
    end,
    SplitContainerItem = function(bag, slot, count)
      local stack = at(bag, slot)
      if cursor or not stack or stack.isLocked or mail.refuseSplit then return end
      cursor, stack.isLocked = { bag = bag, slot = slot, count = count }, true
    end,
  }
  function ClearCursor()
    if cursor then at(cursor.bag, cursor.slot).isLocked = false end
    cursor = nil
  end

  function ClickSendMailItemButton(index, clear)
    if clear then
      local item = mail.attached[index]
      if item then at(item.bag, item.slot).isLocked = false end
      mail.attached[index] = nil
    elseif cursor and not mail.ignoreAttach then
      mail.attached[index], cursor = { bag = cursor.bag, slot = cursor.slot }, nil
    end
    game.fire("MAIL_SEND_INFO_UPDATE")
  end
  function HasSendMailItem(index) return mail.attached[index] ~= nil end
  function GetSendMailItem(index)
    local item = mail.attached[index]
    local stack = item and at(item.bag, item.slot)
    if stack then return "objet " .. stack.itemID, stack.itemID, 134000, stack.count, 1 end
  end

  local function box()
    local text = ""
    return { SetText = function(_, value) text = value end, GetText = function() return text end }
  end
  SendMailNameEditBox, SendMailSubjectEditBox, SendMailBodyEditBox = box(), box(), box()
  function MailFrameTab_OnClick(_, tab) mail.tab = tab end

  function hooksecurefunc(name, hook)
    local original = _G[name]
    _G[name] = function(...)
      original(...)
      hook(...)
    end
  end

  function SendMail(to, subject, body)
    C_Timer.After(LAG, function()
      if mail.refuseSend then
        game.fire("MAIL_FAILED")
        return
      end
      local items = {}
      for index, item in pairs(mail.attached) do
        local stack = at(item.bag, item.slot)
        items[index] = { itemID = stack.itemID, count = stack.count }
        mail.bags[item.bag][item.slot] = nil
      end
      mail.attached = {}
      mail.sent[#mail.sent + 1] = { to = to, subject = subject, body = body, items = items }
      for _, field in ipairs({ SendMailNameEditBox, SendMailSubjectEditBox, SendMailBodyEditBox }) do field:SetText("") end
      game.fire("MAIL_SEND_INFO_UPDATE")
      game.fire("MAIL_SEND_SUCCESS")
      game.fire("MAIL_SUCCESS")
      game.fire("BAG_UPDATE_DELAYED")
    end)
  end
  -- Le joueur clique sur Envoyer
  function mail.clickSend()
    SendMail(SendMailNameEditBox:GetText(), SendMailSubjectEditBox:GetText(), SendMailBodyEditBox:GetText())
  end

  function GetInboxHeaderInfo(index)
    local one = mail.inbox[index]
    if not one then return nil end
    local count = 0
    for _ in pairs(one.items) do count = count + 1 end
    return nil, nil, one.sender, one.subject, 0, 0, 30, count > 0 and count or nil, false, one.returned
  end
  function GetInboxItem(index, slot)
    local item = mail.inbox[index] and mail.inbox[index].items[slot]
    if item then return "objet " .. item.itemID, item.itemID, 134000, item.count end
  end
  -- Signal d'abord, contenu ensuite : l'ordre n'est pas garanti par le jeu.
  local function take(index, slots)
    local one = mail.inbox[index]
    local fails = mail.failNextTake
    mail.failNextTake = false
    C_Timer.After(LAG, function()
      if fails then
        game.fire("MAIL_FAILED", one.items[slots[1]].itemID)
        return
      end
      game.fire("MAIL_SUCCESS")
      for _, slot in ipairs(slots) do one.items[slot] = nil end
      if not next(one.items) and one.vanishes then table.remove(mail.inbox, index) end
      game.fire("MAIL_INBOX_UPDATE")
    end)
  end
  function TakeInboxItem(index, slot) take(index, { slot }) end
  function AutoLootMailItem(index)
    local slots = {}
    for slot in pairs(mail.inbox[index].items) do slots[#slots + 1] = slot end
    take(index, slots)
  end

  function mail.open()
    game.fire("MAIL_SHOW")
  end
  function mail.close()
    game.fire("MAIL_CLOSED")
  end
  return mail
end
