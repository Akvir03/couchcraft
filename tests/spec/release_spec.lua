-- Publication : une erreur ici enverrait un mauvais paquet à tous les joueurs.
local Release = require("release")

local TOC = "## Title: Essai\n## Version: 1.2.0-beta.1\n## X-Curse-Project-ID: 123456\n"
local CHANGELOG = "# Changelog\n\n## 1.2.0-beta.1\n\n- Essai\n\n## 1.1.0\n"

local function readFile(path)
  local file = assert(io.open(path, "r"), path .. " est absent")
  local content = file:read("*a"):gsub("\r\n", "\n")
  file:close()
  return content
end

describe("Contrôle avant publication", function()
  it("accepte un tag égal à la version du .toc et du journal", function()
    assert.is_nil(Release.problem("v1.2.0-beta.1", TOC, CHANGELOG))
  end)

  it("refuse un tag différent du .toc", function()
    assert.equals("Le tag v1.2.0 ne correspond pas à la version 1.2.0-beta.1 du .toc.", Release.problem("v1.2.0", TOC, CHANGELOG))
    assert(Release.problem("1.2.0-beta.1", TOC, CHANGELOG))
    assert(Release.problem(nil, TOC, CHANGELOG))
  end)

  it("refuse une version absente du haut du journal", function()
    local late = "# Changelog\n\n## 1.1.0\n\n## 1.2.0-beta.1\n"
    assert.equals("Le journal commence par 1.1.0, pas par 1.2.0-beta.1.", Release.problem("v1.2.0-beta.1", TOC, late))
  end)

  -- Sans numéro, l'outil de publication n'enverrait rien et ne signalerait aucune erreur.
  it("refuse un projet sans numéro CurseForge", function()
    local toc = TOC:gsub("## X%-Curse[^\n]+\n", "")
    assert.equals("Le numéro du projet CurseForge manque dans le .toc.", Release.problem("v1.2.0-beta.1", toc, CHANGELOG))
  end)

  -- Le mot du tag décide du type : « 1.2.0-test » partirait comme une version publique.
  it("refuse une version qui n'est ni alpha, ni bêta, ni publique", function()
    for _, version in ipairs({ "1.2.0-test", "1.2", "1.2.0-alpha" }) do
      local toc, changelog = TOC:gsub("1%.2%.0%-beta%.1", version), CHANGELOG:gsub("1%.2%.0%-beta%.1", version)
      assert.equals("Version non reconnue : " .. version .. ".", Release.problem("v" .. version, toc, changelog))
    end
  end)
end)

describe("Paquet publié", function()
  local toc, package = readFile("CouchCraft.toc"), readFile(".pkgmeta")
  local ignored = {}
  for path in package:match("ignore:\n(.*)"):gmatch("%- ([^\n]+)") do ignored[path] = true end

  it("la version du .toc est la première du journal", function()
    assert.equals(Release.version(toc), Release.latest(readFile("CHANGELOG.md")))
  end)

  it("le journal envoyé est celui écrit à la main", function()
    assert.equals("CHANGELOG.md", package:match("filename: ([^\n]+)"))
    assert.equals("markdown", package:match("markup%-type: ([^\n]+)"))
  end)

  it("les fichiers de travail ne sont pas dans le paquet", function()
    for _, path in ipairs({ "Dev", "tests", "README.md" }) do assert.is_true(ignored[path] == true) end
  end)

  it("tous les fichiers chargés par le jeu y sont", function()
    local published, count = toc:gsub("#@do%-not%-package@.-#@end%-do%-not%-package@", ""), 0
    for path in published:gmatch("\n([^#\n]+%.lua)") do
      count = count + 1
      readFile(path)
      assert.is_nil(ignored[path] or ignored[path:match("^[^/]+")])
    end
    assert.is_true(count > 40)
  end)

  -- L'un de ces outils reçoit le jeton d'envoi : une version fixe ne peut pas changer à notre insu.
  it("les outils de publication sont fixés à une version précise", function()
    local count = 0
    for tool in readFile(".github/workflows/release.yml"):gmatch("uses: ([^\n]+)") do
      count = count + 1
      assert(tool:match("^[%w%-]+/[%w%-]+@%x+ # v[%d%.]+$") and #tool:match("@(%x+)") == 40, tool)
    end
    assert.equals(2, count)
  end)
end)
