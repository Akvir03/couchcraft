-- Texte de /couch debug. Module pur, sans API du jeu.
local _, ns = ...
local L, Text = ns.L, ns.Text

local Debug = {}
ns.Debug = Debug

local function size(source)
  local count = 0
  for _ in pairs(source) do count = count + 1 end
  return count
end

local function describeProfession(entry, record, formatDate)
  local line = L.DEBUG_PROFESSION:format(entry.name, L.LEVEL_VALUE:format(entry.level, entry.maxLevel))
  if not entry.recipes then return line .. L.DEBUG_NOT_SCANNED end
  line = line .. Text.count(#entry.recipes, L.RECIPES_ONE, L.RECIPES_MANY)
  local scannedAt = record and record.scans and record.scans[entry.skillLine]
  return scannedAt and line .. L.DEBUG_SCANNED:format(formatDate(scannedAt)) or line
end

local function describeScan(scan, formatDate)
  if not scan then return L.DEBUG_NO_SCAN end
  local result = L["SCAN_RESULT_" .. scan.result]
  if scan.learned then result = result .. L.DEBUG_LEARNED:format(scan.learned, scan.total) end
  return L.DEBUG_LAST_SCAN:format(formatDate(scan.at), result)
end

-- formatDate(date) : texte d'une date du serveur
function Debug.lines(db, lastScan, formatDate)
  local lines = {
    table.concat({
      L.DEBUG_FORMAT:format(db.version),
      Text.count(size(db.characters), L.CHARACTERS_ONE, L.CHARACTERS_MANY),
      Text.count(size(db.recipes), L.RECIPES_ONE, L.RECIPES_MANY),
    }, L.CHAT_SEPARATOR),
  }
  if db.external then
    lines[2] = L.DEBUG_EXTERNAL:format(Text.count(size(db.external.icons), L.ICONS_ONE, L.ICONS_MANY),
      Text.count(size(db.external.items), L.REAGENT_NAMES_ONE, L.REAGENT_NAMES_MANY))
  end
  if next(db.linkRequests) then lines[#lines + 1] = L.DEBUG_LINKS:format(size(db.linkRequests)) end
  local names = {}
  for name in pairs(db.characters) do names[#names + 1] = name end
  table.sort(names)
  for _, name in ipairs(names) do
    local profile = db.characters[name]
    lines[#lines + 1] = L.DEBUG_CHARACTER:format(name, profile.signature, formatDate(profile.updatedAt))
    for _, entry in ipairs(ns.Profile.list(profile)) do
      lines[#lines + 1] = describeProfession(entry, db.mine[name], formatDate)
    end
  end
  lines[#lines + 1] = describeScan(lastScan, formatDate)
  return lines
end

-- Texte de /couch groupes. groups : { id, name, isGuild }…
function Debug.groupLines(groups)
  local lines = {}
  for index, group in ipairs(groups) do
    lines[index] = (group.isGuild and L.GROUP_GUILD or L.GROUP_COMMUNITY):format(group.name, group.id)
  end
  if #lines == 0 then lines[1] = L.GROUPS_NONE end
  return lines
end

local function describeCounts(label, counts)
  local kinds, parts = {}, {}
  for kind in pairs(counts) do kinds[#kinds + 1] = kind end
  table.sort(kinds)
  for index, kind in ipairs(kinds) do parts[index] = kind .. " " .. counts[kind] end
  return label:format(#parts > 0 and table.concat(parts, ", ") or L.DEBUG_NONE)
end

-- report : résultat de Sync.report()
function Debug.syncLines(report, formatDate)
  local lines = {
    L.DEBUG_SYNC:format(Text.count(report.waiting, L.WAITING_ONE, L.WAITING_MANY),
      report.lastSync and formatDate(report.lastSync) or L.DEBUG_NEVER),
  }
  for _, group in ipairs(report.groups) do
    lines[#lines + 1] = group.ready
      and L.DEBUG_GROUP:format(group.name, group.members, group.online, group.addon)
      or L.DEBUG_GROUP_LOADING:format(group.name)
  end
  lines[#lines + 1] = describeCounts(L.DEBUG_SENT, report.sent)
  lines[#lines + 1] = describeCounts(L.DEBUG_RECEIVED, report.received)
  lines[#lines + 1] = describeCounts(L.DEBUG_IGNORED, report.ignored)
  local pieces = report.pieces
  lines[#lines + 1] = L.DEBUG_PIECES:format(pieces.received, pieces.disorder, pieces.requested,
    pieces.resent, pieces.lost)
  return lines
end
