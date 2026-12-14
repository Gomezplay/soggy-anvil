# The Soggy Anvil
Murloc Bath Water's guild crafting addon for WoW Forever. Mrglglgl!

See who in the guild can craft what, order crafts, ask for materials, share your bank, and plan raids.

**Open it:** click the anvil on the minimap, or type `/anvil` (`/soggy` and `/gp` work too).
Type `/anvil help` for every command inside the game.

## Contents
- [Install](#install)
- [Quick start](#quick-start)
- [Features](#features)
  - [Recipes and members](#recipes-and-members)
  - [Craft orders](#craft-orders)
  - [Paying for orders](#paying-for-orders)
  - [Material requests](#material-requests)
  - [Stock (guild bank)](#stock-guild-bank)
  - [Cooldowns and attunements](#cooldowns-and-attunements)
  - [Events](#events)
  - [Wishlist](#wishlist)
  - [Bounties](#bounties)
  - [Quests](#quests)
  - [Notes](#notes)
- [Commands](#commands)
- [Troubleshooting](#troubleshooting)
- [How it works](#how-it-works)
- [For developers](#for-developers)

## Install
1. Unzip `SoggyAnvil.zip` into your AddOns folder, so you end up with
   `World of Warcraft\_forever_\Interface\AddOns\SoggyAnvil\SoggyAnvil.toc`
2. Had the old "Guild Profs" version? Delete its `GuildProfs` folder.
3. Restart the game.

Everyone who wants to share or see recipes needs the addon.

## Quick start
1. **Open each profession window once**, on every character. Your recipes are saved and sent to the guild.
   Do it again after you learn new recipes.
2. **Open the window** (minimap anvil or `/anvil`) and type in the search box: a recipe, a person or a profession.
3. **Right-click a recipe** to order it from a guildmate.

## Features

### Recipes and members
- The sidebar switches between **Recipes** and **Members**, and filters by profession.
- Hover a recipe to see everyone who can craft it, their cooldowns, and the materials: how many you have in your bags
  and bank, whether you have them all, and what they cost (needs Auctionator or TSM for prices).
- Hover **any item** in the game (bags, chat links, the auction house) and a "Guild crafters" line shows who can make it,
  online people first.
- Click a recipe to whisper an online crafter with the item linked. Shift-click links it in chat.
- Missing a material? The recipe tooltip shows who has it in shared [Stock](#stock-guild-bank).
- In **Members**, click someone to see all their recipes. Click the name tag (or press Backspace) to go back.
- **Mains and alts:** type `/anvil main` on your main. Your other characters show as "alt of ..." in Members and
  in recipe tooltips, and searching a main's name finds their alts. Until you pick one, the first character you
  log in with is the main. Each alt is linked once it has logged in with the addon.
- A green dot marks people who are online.
- Minimap button: right-click to sync, drag to move.
- Drag the window's bottom-right corner to resize it (double-click the corner for the default size).

### Craft orders
Right-click a recipe, then pick how many, the crafter (or "anyone") and a note.

| Step | Who | What happens |
|---|---|---|
| 1. Ordered | Buyer | The crafter gets a message and the order shows in their **Orders** tab. |
| 2. Accepted | Crafter | Clicks **Accept**. Orders are crafted first come, first served; the buyer sees their place ("#2 of 3 in Zingo's queue"). |
| 3. Crafted | Crafter | Clicks **Crafted**. |
| 4. Mailed | Crafter | At the mailbox, opens **Send Mail** and clicks the order in the small panel. Name, subject and items are filled in; pressing Send marks it mailed. |
| 5. Received | Buyer | Clicks **Got it**. |

Traded it in person instead? Once someone has taken the order, either side can click **Done**. Finished orders
stay in the **Finished** list for 24 hours, then clear.

- Both sides are told at each step, and a progress bar on the order shows how far it is.
- The **Orders** sidebar filters by: waiting on you, your crafting queue, your orders, open guild orders, finished.
- When you log in you get a short reminder of orders waiting on you, your queue, and upcoming events.
- The mailbox panel sits under Mastercraft's box if you use that addon.

### Paying for orders
- Add a price or tip when you order: `5g`, `2g50s`.
- Once a crafter takes the order, the mailbox panel shows a "pay 5g" row. Click it, press Send, and the order is marked paid.
- Or click **Paid** by hand. The crafter can click **Unpaid** to undo.
- Everyone sees "paid" or "not paid" on the order.

### Material requests
`/anvil need 20 [Thorium Bar]` (shift-click the item into chat) posts a request anyone can fill.
A guildmate clicks **Accept**, mails it from the mailbox panel, and it's done.
You can also request an item from the **Stock** tab: hover a row and click **Request**.

### Stock (guild bank)
- `/anvil stock on` shares this character's bags and bank with the guild. Open the bank once so it can be read.
- It's off until you turn it on, per character. Soulbound items are never shared.
- The **Stock** tab shows who has what, and the total across the guild.

### Cooldowns and attunements
- **Cooldowns** (transmutes, Mooncloth and the like) are picked up when you open the profession window.
  The recipe list shows when the next one can be made ("ready" or "1d 3h"), and recipe and member
  tooltips show each crafter's cooldown. You're told in chat when one of your characters' cooldowns is ready.
- **Attunements** are detected automatically: Molten Core, Onyxia, Blackwing Lair, Naxxramas, and the UBRS and Scholomance keys.
  Hover a member to see theirs, or search "Onyxia" in Members to list everyone attuned.

### Events
- `/anvil event fri 20:00 Molten Core` posts an event. Days can also be `today`, `tomorrow` or a date like `2026-12-05`.
- Everyone signs up as Tank, Heal, DPS or Can't in the **Events** tab.
- You get a reminder 15 minutes before it starts, with any consumables you're short on.
- `/anvil event weekly fri 20:00 Molten Core` repeats every week: when it starts, the organizer's addon posts next
  week's. **Stop weekly** on the event ends the series.
- Events with MC, Ony, BWL, Naxx, UBRS or Scholo in the title are raid events. Hover one to see who signed up without
  the attunement, and your own consumables against a suggested amount (the list is `CONSUMES` in `Guild.lua`).

### Wishlist
`/anvil wish Flask of the Titans` asks the guild for someone to learn a recipe.
The **Wishlist** tab shows when someone knows it.

At the bottom, **Nobody in the guild knows** lists important raid recipes (flasks, protection potions, Crusader...)
that nobody has shared. Click **Wish** to put one on the wishlist. The list is `GAP_RECIPES` in `Guild.lua`.

### Bounties
`/anvil bounty Gankalot - 50g, camped me in STV` puts a bounty on a player (`/anvil bounty target - 50g` uses
the player you have targeted). Everyone in the guild with the addon gets a raid warning and a chat line when that
player comes near: when their nameplate shows, you target or mouse over them, or (on clients that let addons read
the combat log) they fight nearby. At most one warning per player every 5 minutes. The **Bounties** tab lists them
all with when and where you last saw each target.

Claiming and paying: when you or your group kill a bounty target, the addon claims the bounty for everyone in the
group and tells whoever posted it. No kill seen (or on newer retail clients, where addons can't read the combat log)?
Click **Claim**. The poster opens the Send Mail tab at a mailbox and clicks **Pay** next to a claimer: the amount at
the start of the reward (`50g, ...`) is filled in, and sending the mail closes the bounty. A reward without an amount
is paid by hand; then click **Remove**.

### Quests
The **Quests** tab lists the time-gated quests on WoW: Forever: In Demand (weekly, Pix Xizzix in Booty Bay),
Field of Honor (weekly PvP), Craftsman's Writs (daily), the Sunday Fishing Extravaganza, the Darkmoon Faire and
Winter Veil. Each shows whether this character has done it and when it resets or starts; hover for where, what
it needs, the reward, and which of your other characters have done it. A quest counts as done once you hand it
in with the addon running. In Demand and Field of Honor are also recognized by quest ID, and the Darkmoon
Faire timer follows its schedule (the Monday after the first Friday of the month).

### Notes
The **Notes** tab is a simple notepad: type anything you want to remember. It saves as you type, is shared by
all your characters on this account, and stays on your computer (nobody in the guild sees it). The footer shows
the line and column of the cursor and how long the note is, like Notepad's status bar.

Write in markdown and click **Read view** (or press Ctrl+E) to see the note as a page, like Obsidian's
Reading view: `#`/`##`/`###` headings, `-` and `1.` lists, `- [ ]` tasks (click the box to tick it), `**bold**`,
`*italic*`, `~~struck~~`, `` `code` ``, code blocks, `>` quotes and `---` dividers. WoW can't mix fonts within a
line, so bold, italic and code show as colors. Item links pasted into a note show their tooltip on hover.

## Commands
| Command | What it does |
|---|---|
| `/anvil` | Open or close the window |
| `/anvil search <text>` | Open the window and search |
| `/anvil help` | Help tab: every command and how to use it (click one to put it in chat) |
| `/anvil orders` | Open the Orders tab |
| `/anvil need <count> <item>` | Ask the guild for materials |
| `/anvil stock on` / `off` | Share this character's bags and bank, or stop |
| `/anvil event [weekly] <day> <HH:MM> <title>` | Post an event, optionally every week (no text: show events) |
| `/anvil main` | Make this character your main |
| `/anvil wish <recipe>` | Add to the recipe wishlist (no text: show it) |
| `/anvil bounty <name> [- reward]` | Put a bounty on a player (no text: show bounties) |
| `/anvil notes` | Open the Notes tab |
| `/anvil sync` | Ask guildmates for fresh data |
| `/anvil clear` | Forget all guildmates' data (keeps yours) |
| `/anvil minimap` | Show or hide the minimap button |
| `/anvil status` (or `who`) | Who has the addon and which version, what's saved, and whether sending works |
| `/anvil log [n]` | Show the last n sync log lines (default 15) |
| `/anvil debug` | Also print every sync message and profession scan in chat |

## Troubleshooting
**Guildmates can't see each other's recipes**
1. Both type `/anvil status`. It lists the guildmates it has heard from. If your friend isn't there,
   addon messages aren't arriving; it also says if the game refuses to send.
2. The person whose recipes are missing opens each profession window once.
3. Still stuck? Type `/reload`, then send the file
   `World of Warcraft\_forever_\WTF\Account\<ACCOUNT>\SavedVariables\SoggyAnvil.lua`.
   It holds a log of the last 500 sync events.

**An attunement shows wrong:** the quest and item IDs are in a table at the top of `Guild.lua`
(Classic IDs; WoW Forever may differ).

## How it works
- Everything is saved in your SavedVariables, so you see guildmates' data even when they're offline.
- When someone logs in, the addon asks who's online what they have and fetches only what's new or changed.
- It sends in the background (about one message per second) and pauses in combat.
- Lost messages are asked for again. Every ~10 minutes everyone repeats a short "here's what I have",
  so anything missed gets picked up.
- Characters are saved under their full name ("Name Surname" on WoW Forever), matching the guild list.
- Newer versions still work with 1.1 and 1.2, but everyone should run the latest.
  The bottom right of the window shows your version, and "vX.Y.Z available" when a guildmate runs a newer one.

## For developers
MIT licensed. Pull requests welcome.

```
SoggyAnvil/
  SoggyAnvil.toc   addon info + load order (## Interface: 16001 = WoW Forever)
  Core.lua         saving your recipes, guild sync over the hidden addon channel, slash commands
  Orders.lua       craft orders and material requests (sync + the mailbox panel)
  Guild.lua        attunements, cooldowns, shared stock, wishlist, events, bounties, login reminders
  Quests.lua       the time-gated quest list, reset timers and turn-in tracking
  UI.lua           the main window (sidebar, search, list, tooltips)
  Minimap.lua      the minimap button
```

- **Testing:** copy the `SoggyAnvil` folder into `World of Warcraft\_forever_\Interface\AddOns\`, then `/reload` after each change.
  `/anvil status` shows what's saved and syncing.
- **Sync protocol:** described at the top of `Core.lua`. Older versions ignore message types they don't know,
  so adding new ones is fine. If you change the format of an existing message, also change `PREFIX` in `Core.lua`
  so old and new versions don't mix data.
- **Release zip:** zip the `SoggyAnvil` folder itself, so the zip contains `SoggyAnvil\SoggyAnvil.toc`.

**Ideas:** a button on the profession window, an "online crafter" alert.
