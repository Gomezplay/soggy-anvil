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
  - **Price:** you can add a price or tip when you order ("5g", "2g50s"). Once a crafter takes it, the mailbox panel has a
    "pay 5g" row that fills in the gold; press Send and the order is marked paid. You can also click **Paid** by hand
    (the crafter can click **Unpaid** to undo). Everyone sees "paid" / "not paid" on the order.
  - Crafters work through a queue: first ordered, first crafted. Buyers see their place ("#2 of 3 in Zingo's queue").
  - In the Orders tab the sidebar filters by: waiting on you, your crafting queue, your orders, open guild orders, finished.
  - Recipe tooltips list the materials, with how many you have.
  - When you log in you get a short reminder: orders waiting on you, your queue, events coming up.
- **Ask for materials:** `/anvil need 20 [Thorium Bar]` (shift-click the item). It's an order anyone can take:
  Accept, mail it from the mailbox panel, done. Or right-click an item in the **Stock** tab.
- **Stock (guild bank):** `/anvil stock on` shares that character's bags and bank (open the bank once) with the guild.
  Soulbound items are left out, and it's off until you turn it on. The **Stock** tab shows who has what.
- **Cooldowns:** open your profession window and transmutes, Mooncloth and the like are tracked. Recipe tooltips show
  each crafter's cooldown ("ready" / "1d 3h"); so does the member tooltip.
- **Attunements:** detected automatically (Molten Core, Onyxia, Blackwing Lair, Naxxramas, UBRS and Scholomance keys).
  Hover a member to see them, or search "Onyxia" in Members to list who's attuned.
- **Events:** `/anvil event fri 20:00 Molten Core` (or `today`, `tomorrow`, `2026-12-05`). Everyone signs up as
  Tank / Heal / DPS / Can't in the **Events** tab; you get a reminder 15 minutes before.
- **Wishlist:** `/anvil wish Flask of the Titans` asks the guild for someone to learn a recipe. The **Wishlist** tab
  shows when someone knows it.

## Commands
- `/anvil` - open/close the window
- `/anvil search <text>` - open and search
- `/anvil help` - the Help tab: every command and how to use it (click one to put it in chat)
- `/anvil orders` - open the Orders tab
- `/anvil need <how many> <item>` - ask the guild for materials
- `/anvil stock on|off` - share this character's bags and bank
- `/anvil event <day> <HH:MM> <title>` - post an event (`/anvil event` alone shows them)
- `/anvil wish <recipe>` - add to the recipe wishlist (`/anvil wish` alone shows it)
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
  Orders.lua       craft orders and material requests (sync + the mailbox panel)
  Guild.lua        attunements, cooldowns, shared stock, wishlist, events, login reminders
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

Attunement shows wrong? The quest and item IDs are a table at the top of `Guild.lua` (Classic IDs; WoW Forever may differ).

Idea list: "who can craft this" on item tooltips, a button on the profession window, an "online crafter" alert, consumables check before raids.
