# The Soggy Anvil
Murloc Bath Water's guild crafting directory. Mrglglgl!

Share which profession recipes you know with your guild, and look up who can craft what.

## Install
1. Unzip `SoggyAnvil.zip` into your WoW Forever AddOns folder so you end up with
   `World of Warcraft\_forever_\Interface\AddOns\SoggyAnvil\SoggyAnvil.toc`
2. If you had the old "Guild Profs" version, delete the `GuildProfs` folder there.
3. Restart the game.
4. **Everyone in the guild who wants to share or see recipes needs the addon.**

## Use
- **Share your recipes:** open each of your profession windows once (on every character). That's it - it saves and sends them to the guild automatically. Open them again after learning new recipes.
- **Look things up:** click the anvil button on the minimap (or type `/anvil`; `/soggy` and `/gp` work too). Right-click it to sync, drag it to move it.
  - Type in the search box: a recipe name, a person, or a profession.
  - Sidebar: switch between Recipes and Members, or pick a profession.
  - Hover a recipe to see everyone who can craft it.
  - Click a recipe to whisper an online crafter; Shift-click to link it in chat.

## Commands
- `/anvil` - open/close the window
- `/anvil search <text>` - open and search
- `/anvil sync` - ask guildmates for fresh data
- `/anvil clear` - forget all guildmates' data (keeps yours)
- `/anvil minimap` - show/hide the minimap button
- `/anvil status` - show what's saved and syncing (handy if something seems off)
- `/anvil debug` - show every sync message and profession scan in chat (turn it on for both players when testing)

## How it works
Data is saved in your SavedVariables, so you can see guildmates' recipes even when they're offline.
When someone logs in, the addon asks everyone online what they have, and only fetches lists that are new or changed.
It sends quietly in the background (about one message per second) and pauses in combat.

## For developers
Want to add something? Go for it - it's MIT licensed.

```
SoggyAnvil/
  SoggyAnvil.toc   addon info + file load order (## Interface: 16001 = WoW Forever)
  Core.lua         saving your recipes, guild sync over the hidden addon channel, slash commands
  UI.lua           the main window (sidebar, search, list, tooltips)
  Minimap.lua      the minimap button
```

- **Testing:** copy the `SoggyAnvil` folder into `World of Warcraft\_forever_\Interface\AddOns\`, then `/reload` in game after each change. `/anvil status` shows what's saved and syncing.
- **Sync protocol:** described at the top of `Core.lua`. If you change the message format, also change `PREFIX` in `Core.lua`, so old and new versions don't mix their data.
- **Release zip:** zip the `SoggyAnvil` folder itself (so the zip contains `SoggyAnvil\SoggyAnvil.toc`).

## Troubleshooting
If guildmates can't see each other's recipes: both run the latest version (old and new versions ignore each other), both type `/anvil debug`, then open a profession window. You should see `-> guild:` and `<- Name:` lines. Send those lines when reporting a bug.

Idea list: reagents in tooltips, a button on the profession window, an "online crafter" alert, crafting request board.
