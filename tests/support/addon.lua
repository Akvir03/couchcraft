-- Charge des fichiers de l'addon comme le fait le jeu : (nom, espace de noms partagé).
return function(...)
  local ns = {}
  for _, path in ipairs({ ... }) do
    local chunk, message = loadfile(path)
    if not chunk then error(message, 2) end
    chunk("CouchCraft", ns)
  end
  return ns
end
