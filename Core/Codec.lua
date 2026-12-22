-- Transforme un message en texte compressé, et inversement. N'utilise que les librairies.
local _, ns = ...

local LibSerialize, LibDeflate = LibStub("LibSerialize"), LibStub("LibDeflate")

local Codec = {}
ns.Codec = Codec

local MAX_SIZE = 64 * 1024 -- un texte plus long ne vient pas de l'addon

function Codec.encode(message)
  return LibDeflate:EncodeForWoWAddonChannel(LibDeflate:CompressDeflate(LibSerialize:Serialize(message)))
end

-- Renvoie nil si le texte est illisible.
function Codec.decode(text)
  if #text > MAX_SIZE then return nil end
  local compressed = LibDeflate:DecodeForWoWAddonChannel(text)
  local serialized = compressed and LibDeflate:DecompressDeflate(compressed)
  if not serialized then return nil end
  local success, message = LibSerialize:Deserialize(serialized)
  return success and message or nil
end
