local load = require("addon")

describe("File d'envoi", function()
  local Outbox, sent, allowed, timers, finish, outbox
  before_each(function()
    Outbox = load("Core/Outbox.lua").Outbox
    sent, timers, allowed, finish = {}, {}, true, nil
    outbox = Outbox.new({
      canSend = function() return allowed end,
      after = function(_, callback) timers[#timers + 1] = callback end,
      transmit = function(message, target, done)
        sent[#sent + 1] = message .. ">" .. tostring(target)
        finish = done
      end,
    })
  end)

  local function add(text, target, key) outbox:add({ target = target, key = key, build = function() return text end }) end
  local function runTimers()
    local list = timers
    timers = {}
    for _, callback in ipairs(list) do callback() end
  end

  it("envoie un seul message à la fois, dans l'ordre", function()
    add("a", "Ana") add("b")
    assert.same({ "a>Ana" }, sent)
    finish("sent")
    assert.same({ "a>Ana", "b>nil" }, sent)
  end)

  it("attend la fin du combat", function()
    allowed = false
    add("a", "Ana")
    runTimers()
    assert.same({}, sent)
    allowed = true
    runTimers()
    assert.same({ "a>Ana" }, sent)
  end)

  it("garde un message bloqué par le jeu et le renvoie plus tard", function()
    add("a", "Ana")
    finish("blocked")
    assert.equals(1, #sent)
    runTimers()
    assert.same({ "a>Ana", "a>Ana" }, sent)
  end)

  it("oublie les messages destinés à un joueur parti", function()
    add("a", "Ana") add("b", "Ana") add("c", "Bo")
    finish("offline")
    assert.same({ "a>Ana", "c>Bo" }, sent)
  end)

  it("abandonne après trois erreurs", function()
    add("a", "Ana") add("b", "Bo")
    for _ = 1, 3 do finish("error") runTimers() end
    assert.same({ "a>Ana", "a>Ana", "a>Ana", "b>Bo" }, sent)
  end)

  it("remplace un message en attente qui a la même clé", function()
    add("a", "Ana") add("vieux", "Bo", "k") add("neuf", "Bo", "k")
    finish("sent") finish("sent")
    assert.same({ "a>Ana", "neuf>Bo" }, sent)
  end)

  it("saute un message devenu inutile au moment de l'envoi", function()
    outbox:add({ target = "Ana", build = function() return nil end })
    add("b")
    assert.same({ "b>nil" }, sent)
    assert.equals(1, outbox:size())
  end)
end)
