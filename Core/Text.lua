-- Mise en forme et comparaison de textes. Module pur, sans API du jeu.
local _, ns = ...

local Text = {}
ns.Text = Text

local MINUTE, HOUR, DAY = 60, 3600, 86400

-- string.lower ne connaît pas les accents : on les remplace par la lettre simple.
local ACCENTS = {
  ["à"] = "a", ["â"] = "a", ["ä"] = "a", ["À"] = "a", ["Â"] = "a", ["Ä"] = "a",
  ["é"] = "e", ["è"] = "e", ["ê"] = "e", ["ë"] = "e",
  ["É"] = "e", ["È"] = "e", ["Ê"] = "e", ["Ë"] = "e",
  ["î"] = "i", ["ï"] = "i", ["Î"] = "i", ["Ï"] = "i",
  ["ô"] = "o", ["ö"] = "o", ["Ô"] = "o", ["Ö"] = "o",
  ["ù"] = "u", ["û"] = "u", ["ü"] = "u", ["Ù"] = "u", ["Û"] = "u", ["Ü"] = "u",
  ["ç"] = "c", ["Ç"] = "c", ["œ"] = "oe", ["Œ"] = "oe", ["’"] = "'",
}

-- Forme simplifiée pour chercher et trier : « Élixir » devient « elixir ».
function Text.normalize(text)
  return (text:gsub("[\194-\244][\128-\191]*", ACCENTS):lower())
end

function Text.contains(text, search)
  return Text.normalize(text):find(Text.normalize(search), 1, true) ~= nil
end

-- Accord simple : count(3, L.RECIPES_ONE, L.RECIPES_MANY). « 0 recette », mais « 0 recipes ».
function Text.count(number, one, many)
  local isMany = number > 1 or (number == 0 and ns.L.ZERO_IS_MANY)
  return (isMany and many or one):format(number)
end

function Text.ago(L, now, timestamp)
  if not timestamp then return L.NEVER_SEEN end
  local elapsed = math.max(0, now - timestamp)
  if elapsed < MINUTE then return L.AGO_NOW end
  if elapsed < HOUR then return L.AGO_MINUTES:format(math.floor(elapsed / MINUTE)) end
  if elapsed < DAY then return L.AGO_HOURS:format(math.floor(elapsed / HOUR)) end
  if elapsed < 2 * DAY then return L.AGO_YESTERDAY end
  return L.AGO_DAYS:format(math.floor(elapsed / DAY))
end

-- Jour court, « 23/12 » ou « 23 Dec ». parts : résultat de date("*t", timestamp).
-- Le nom du mois vient de nos textes : celui du jeu suit la langue de Windows.
function Text.day(L, parts)
  return (L.DATE_DAY:gsub("%%(%a)", {
    d = ("%02d"):format(parts.day), m = ("%02d"):format(parts.month), b = L.MONTHS[parts.month],
  }))
end

function Text.priceDate(L, parts)
  return L.PRICE_DATE:format(parts.day, L.MONTHS[parts.month], parts.hour, parts.min)
end
