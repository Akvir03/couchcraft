local load = require("addon")

local ANA, BO = "Ana Un", "Bo Deux"

describe("Messages en morceaux", function()
  local Pieces, sender, receiver, requests, now, timers

  before_each(function()
    Pieces = load("Core/Pieces.lua").Pieces
    requests, now, timers = {}, 0, {}
    local env = {
      now = function() return now end,
      after = function(delay, callback) timers[#timers + 1] = { at = now + delay, callback = callback } end,
      request = function(name, text) requests[#requests + 1] = { name = name, text = text } end,
    }
    sender, receiver = Pieces.new(env), Pieces.new(env)
  end)

  local function wait(seconds)
    now = now + seconds
    local due = timers
    timers = {}
    for _, timer in ipairs(due) do
      if timer.at <= now then timer.callback() else timers[#timers + 1] = timer end
    end
  end

  local long = ("0123456789"):rep(70)
  local function split(text) return sender:split(text or long, { target = BO }) end
  local function deliver(pieces, order)
    local result
    for _, index in ipairs(order) do result = receiver:accept(ANA, pieces[index]) or result end
    return result
  end

  it("laisse un message court en un seul morceau, sans dépasser la taille permise", function()
    assert.equals(1, #split("court"))
    local pieces = split()
    assert.equals(3, #pieces)
    for _, piece in ipairs(pieces) do assert.is_true(#piece <= 255) end
    assert.equals("court", deliver(split("court"), { 1 }))
  end)

  it("recolle les morceaux dans tous les ordres", function()
    for _, order in ipairs({ { 1, 2, 3 }, { 1, 3, 2 }, { 2, 1, 3 }, { 2, 3, 1 }, { 3, 1, 2 }, { 3, 2, 1 } }) do
      assert.equals(long, deliver(split(), order))
    end
    assert.is_true(receiver.counts.disorder > 0)
  end)

  it("ne mélange pas deux messages", function()
    local a, b = split(("a"):rep(400)), split(("b"):rep(400))
    receiver:accept(ANA, a[1])
    receiver:accept(ANA, b[2])
    receiver:accept(BO, b[1]) -- même numéro, mais un autre joueur
    assert.equals(("a"):rep(400), receiver:accept(ANA, a[2]))
    assert.equals(("b"):rep(400), receiver:accept(ANA, b[1]))
  end)

  it("redemande seulement les morceaux perdus", function()
    local pieces = split()
    assert.is_nil(deliver(pieces, { 1, 3 }))
    wait(10)
    assert.equals(1, #requests)
    assert.equals(ANA, requests[1].name)
    local again = sender:resend(BO, requests[1].text, function() return false end)
    assert.same({ pieces[2] }, again)
    assert.equals(long, receiver:accept(ANA, again[1]))
    wait(60)
    assert.equals(1, #requests)
  end)

  it("abandonne après trois demandes sans réponse", function()
    deliver(split(), { 1, 3 })
    for _ = 1, 10 do wait(10) end
    assert.equals(3, #requests)
    assert.equals(1, receiver.counts.lost)
  end)

  it("ne renvoie un message qu'à son destinataire, ou à un membre du groupe", function()
    deliver(split(), { 1, 3 })
    wait(10)
    local text = requests[1].text
    assert.same({}, sender:resend("Intrus", text, function() return true end))
    requests = {}
    deliver(sender:split(long, { group = 11 }), { 1, 3 })
    wait(10)
    text = requests[#requests].text -- la première est une relance du message précédent
    assert.equals(1, #sender:resend("Cy", text, function(group, name) return group == 11 and name == "Cy" end))
    assert.same({}, sender:resend("Intrus", text, function() return false end))
  end)

  it("ne garde pas les messages envoyés indéfiniment", function()
    deliver(split(), { 1, 3 })
    wait(10)
    local text = requests[1].text
    now = now + 600
    split("autre")
    assert.same({}, sender:resend(BO, text, function() return true end))
  end)

  it("signale un texte qui n'est pas un morceau", function()
    for _, text in ipairs({ "", "n'importe quoi", "P001002001x", "P001000001x", "P001001999x", "Pabcdefghi" }) do
      local result, reason = receiver:accept(ANA, text)
      assert.is_nil(result)
      assert.equals("format", reason)
    end
  end)
end)
