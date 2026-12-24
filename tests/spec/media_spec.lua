-- Images de l'addon : le jeu n'affiche rien, sans prévenir, si un fichier manque ou a un mauvais format.
local PREFIX = "Interface\\AddOns\\CouchCraft\\"

local function readFile(path, mode)
  local file = io.open(path, mode or "r")
  if not file then return nil end
  local content = file:read("*a")
  file:close()
  return content
end

local toc = readFile("CouchCraft.toc")

-- Chemins de nos images, dans le .toc et dans l'interface
local function listImages()
  local images = { toc:match("## IconTexture: ([^\r\n]+)") }
  for file in toc:gmatch("(UI[/\\][%w/\\]+%.lua)") do
    for path in readFile((file:gsub("\\", "/"))):gmatch('"(Interface\\\\AddOns\\\\CouchCraft\\\\[^"]+)"') do
      images[#images + 1] = path:gsub("\\\\", "\\")
    end
  end
  return images
end

local function isPowerOfTwo(number)
  while number > 1 and number % 2 == 0 do number = number / 2 end
  return number == 1
end

describe("Images", function()
  it("le logo de l'addon est le nôtre dans la liste des addons et dans l'interface", function()
    local images = listImages()
    assert.is_true(#images >= 3)
    for _, path in ipairs(images) do assert.equals(PREFIX, path:sub(1, #PREFIX)) end
  end)

  it("chaque image existe, dans un format lu par le jeu", function()
    for _, path in ipairs(listImages()) do
      local name = path:sub(#PREFIX + 1):gsub("\\", "/") .. ".tga"
      local content = readFile(name, "rb")
      assert(content, name .. " est absent")
      local width, height = content:byte(13) + content:byte(14) * 256, content:byte(15) + content:byte(16) * 256
      assert.equals(2, content:byte(3))  -- couleurs, sans compression
      assert.equals(32, content:byte(17)) -- bits par pixel
      assert.is_true(isPowerOfTwo(width) and isPowerOfTwo(height))
      assert.equals(18 + width * height * 4, #content)
    end
  end)
end)
