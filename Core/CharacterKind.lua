-- Fiches de personnages, vues par le moteur de synchro. Module pur, sans API du jeu.
-- Les commandes et les demandes de liaison auront leur propre module, avec les mêmes fonctions.
local _, ns = ...
local Store = ns.Store

local CharacterKind = {}
ns.CharacterKind = CharacterKind

-- env : me, now(), isMember(groupe, nom)
function CharacterKind.new(db, env)
  local kind = {}

  -- Une fiche ne concerne un groupe que si son propriétaire l'y partage et en est encore membre.
  local function concerns(name, profile, group)
    return Store.belongs(profile, group) and (name == env.me or env.isMember(group, name))
  end

  function kind.entries(group)
    local entries = {}
    for name, trace in pairs(db.forgotten) do
      if concerns(name, trace, group) then
        entries[name] = { signature = trace.signature, updatedAt = trace.updatedAt, gone = true }
      end
    end
    for name, profile in pairs(db.characters) do
      if concerns(name, profile, group) then
        entries[name] = { signature = profile.signature, updatedAt = profile.updatedAt }
      end
    end
    return entries
  end

  -- Fiche à envoyer dans ce groupe, ou nil si elle n'a pas à y aller.
  function kind.get(name, group)
    local profile = db.characters[name]
    return profile and concerns(name, profile, group) and profile or nil
  end

  function kind.receive(name, profile, group)
    if type(profile.communities) ~= "table" or not concerns(name, profile, group) then return false end
    return Store.receive(db, name, profile, env.me, env.now())
  end

  -- Version de chaque fiche que ce PC est seul à modifier : { [nom] = version }
  function kind.mine()
    local versions = {}
    for name in pairs(db.mine) do
      local profile = db.characters[name]
      if profile then versions[name] = profile.signature .. "@" .. profile.updatedAt end
    end
    return versions
  end

  return kind
end
