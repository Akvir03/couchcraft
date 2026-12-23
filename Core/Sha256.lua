-- Empreinte SHA-256 (norme FIPS 180-4) d'un texte. L'API du jeu n'en fournit pas.
-- Module pur : seule la librairie « bit » est utilisée, présente dans le jeu.
local _, ns = ...
local band, bxor = bit.band, bit.bxor

local Sha256 = {}
ns.Sha256 = Sha256

local WORD = 2 ^ 32

local K = {
  0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
  0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
  0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
  0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
  0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
  0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
  0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
  0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
}

local function shift(value, count)
  return math.floor(value / 2 ^ count)
end

local function rotate(value, count)
  return shift(value, count) + value % 2 ^ count * 2 ^ (32 - count)
end

-- Selon le client, bit.bxor renvoie un nombre signé ou non : on repasse toujours entre 0 et 2^32.
local function mix(a, b, c)
  return bxor(a, b, c) % WORD
end

local function addBlock(state, text, start)
  local w = {}
  for index = 1, 16 do
    local b1, b2, b3, b4 = text:byte(start + index * 4 - 4, start + index * 4 - 1)
    w[index] = b1 * 2 ^ 24 + b2 * 65536 + b3 * 256 + b4
  end
  for index = 17, 64 do
    local x, y = w[index - 15], w[index - 2]
    w[index] = (w[index - 16] + mix(rotate(x, 7), rotate(x, 18), shift(x, 3)) + w[index - 7]
      + mix(rotate(y, 17), rotate(y, 19), shift(y, 10))) % WORD
  end
  local a, b, c, d, e, f, g, h = unpack(state)
  for index = 1, 64 do
    local choice = bxor(band(e, f), band(WORD - 1 - e, g)) % WORD
    local majority = mix(band(a, b), band(a, c), band(b, c))
    local first = h + mix(rotate(e, 6), rotate(e, 11), rotate(e, 25)) + choice + K[index] + w[index]
    local second = mix(rotate(a, 2), rotate(a, 13), rotate(a, 22)) + majority
    a, b, c, d, e, f, g, h = (first + second) % WORD, a, b, c, (d + first) % WORD, e, f, g
  end
  for index, value in ipairs({ a, b, c, d, e, f, g, h }) do state[index] = (state[index] + value) % WORD end
end

-- Renvoie 64 chiffres hexadécimaux.
function Sha256.hash(text)
  local bits = #text * 8
  local padded = text .. "\128" .. ("\0"):rep((55 - #text) % 64)
  for power = 7, 0, -1 do padded = padded .. string.char(math.floor(bits / 256 ^ power) % 256) end
  local state = {
    0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19,
  }
  for start = 1, #padded, 64 do addBlock(state, padded, start) end
  local parts = {}
  for index, value in ipairs(state) do -- en deux moitiés : %x n'accepte pas les grands nombres partout
    parts[index] = ("%04x%04x"):format(math.floor(value / 65536), value % 65536)
  end
  return table.concat(parts)
end
