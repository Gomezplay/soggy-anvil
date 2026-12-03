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
  - Click a recipe to whisper an online crafter (the item is linked); Shift-click to link it in chat.
  - In Members, click someone to see all their recipes. Click the name tag (or Backspace) to see everyone again.
- **Order a craft:** right-click a recipe, pick how many, the crafter (or anyone who can make it) and a note.
  - Crafters get a message and see it in the **Orders** tab: Accept, then Crafted.
  - At the mailbox, a small panel (under Mastercraft's box, if you use it) lists what to mail. Open the Send Mail tab, click a row:
    the name, subject and the right items are filled in. Press Send and the order is marked as mailed.
  - You're told at each step; click **Got it** when it arrives.
  - Crafters work through a queue: first ordered, first crafted. Buyers see their place ("#2 of 3 in Zingo's queue").
  - In the Orders tab the sidebar filters by: waiting on you, your crafting queue, your orders, open guild orders, finished.
  - Recipe tooltips list the materials, with how many you have.

## Commands
- `/anvil` - open/close the window
- `/anvil search <text>` - open and search
- `/anvil orders` - open the Orders tab
- `/anvil sync` - ask guildmates for fresh data
- `/anvil clear` - forget all guildmates' data (keeps yours)
- `/anvil minimap` - show/hide the minimap button
- `/anvil status` (or `/anvil who`) - who in the guild has the addon (and which version), what's saved, and whether sending works
- `/anvil log [n]` - show the last n lines of the sync log (default 30)
- `/anvil debug` - also print every sync message and profession scan in chat as it happens

## How it works
Data is saved in your SavedVariables, so you can see guildmates' recipes even when they're offline.
When someone logs in, the addon asks everyone online what they have, and only fetches lists that are new or changed.
It sends quietly in the background (about one message per second) and pauses in combat.
If a message gets lost, it asks again for just the missing pieces. Every ~10 minutes everyone repeats a short
"here's what I have", so anything missed gets picked up later.

Characters are saved under their full name ("Name Surname" on WoW Forever), matching the guild list.
Newer versions keep working with 1.1 and 1.2, but everyone should run the latest version.

## For developers
Want to add something? Go for it - it's MIT licensed.

```
SoggyAnvil/
  SoggyAnvil.toc   addon info + file load order (## Interface: 16001 = WoW Forever)
  Core.lua         saving your recipes, guild sync over the hidden addon channel, slash commands
  Orders.lua       craft orders (sync + the mailbox panel)
  UI.lua           the main window (sidebar, search, list, tooltips)
  Minimap.lua      the minimap button
```

- **Testing:** copy the `SoggyAnvil` folder into `World of Warcraft\_forever_\Interface\AddOns\`, then `/reload` in game after each change. `/anvil status` shows what's saved and syncing.
- **Sync protocol:** described at the top of `Core.lua`. Older versions ignore message types they don't know, so new message types are fine. If you change the format of an existing message, also change `PREFIX` in `Core.lua`, so old and new versions don't mix their data.
- **Release zip:** zip the `SoggyAnvil` folder itself (so the zip contains `SoggyAnvil\SoggyAnvil.toc`).

## Troubleshooting
If guildmates can't see each other's recipes:
1. Both type `/anvil status`. It lists the guildmates it has heard from. If your friend isn't listed, the addon messages aren't arriving; it also tells you if the game is refusing to send.
2. The person whose recipes are missing opens each profession window once.
3. Still stuck? Type `/reload`, then send the file
   `World of Warcraft\_forever_\WTF\Account\<ACCOUNT>\SavedVariables\SoggyAnvil.lua`.
   It has a log of the last 500 sync events (what was sent, received, and why).

Idea list: reagents in tooltips, a button on the profession window, an "online crafter" alert.
