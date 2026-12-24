# CouchCraft

World of Warcraft addon (WoW Forever) to share professions with your guild and communities: who can craft what, with which reagents and at what cost. Order a craft from the right person, even if they are offline, and track it all the way to the mailbox.

- **Catalog**: every recipe known by your groups, with crafters, reagents and who is online
- **Orders**: ask one crafter, or everyone who knows the recipe
- **Mail**: letters are prepared for you, you check them and click Send
- **Shopping list**: with the optional [Auctionator](https://www.curseforge.com/wow/addons/auctionator) addon

Install the addon, open each of your professions once, then type `/couch`.

Your data is only sent to the guild and communities you checked in the options. CouchCraft never buys, crafts or sends anything on its own.

## Français

Addon World of Warcraft (WoW Forever) pour partager ses métiers avec sa guilde et ses communautés : qui sait fabriquer quoi, avec quels composants et à quel coût. Commande un craft à la bonne personne, même hors ligne, et suis-le jusqu'à la boîte aux lettres.

- **Catalogue** : toutes les recettes connues de tes groupes, avec les crafteurs, les composants et qui est en ligne
- **Commandes** : demande à un crafteur, ou à tous ceux qui connaissent la recette
- **Courrier** : les lettres sont préparées, tu vérifies et tu cliques sur Envoyer
- **Liste de courses** : avec l'addon facultatif [Auctionator](https://www.curseforge.com/wow/addons/auctionator)

Installe l'addon, ouvre une fois chacun de tes métiers, puis tape `/couch`.

Tes données ne sont envoyées qu'à la guilde et aux communautés cochées dans les options. CouchCraft n'achète, ne fabrique et n'envoie jamais rien tout seul.

## Development / Développement

Tests, with [LuaJIT](https://luajit.org), from the root of the repository / depuis la racine du dépôt :

```
luajit tests/run.lua
```

## License / Licence

[MIT](LICENSE). The libraries in `Libs` keep their own licenses. / Les librairies de `Libs` gardent leur propre licence.
