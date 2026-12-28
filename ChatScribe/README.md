# Chat Scribe

A tiny add-on for World of Warcraft: Forever that keeps a log of everything in chat. No map button.

- Turns on the game's own chat log at every login: `Logs\WoWChatLog.txt` in your WoW Forever folder.
- Keeps its own backup (dated, never deleted; older lines are packed under `archive`) in `WTF\Account\<account>\SavedVariables\ChatScribe.lua`,
  saved when you log out or reload.
- Logs guild, officer, party, raid, whispers (both ways, Battle.net too), say, yell, emotes, all channels,
  system messages, NPC and boss speech, loot, money, skill-ups, XP, honor and reputation.
- One line in chat at login confirms it's on.

## Guild chat from before you logged in

Click **Save guild history** on top of the Guild window (or Escape > Options > AddOns > Chat Scribe). The game sends
the older guild messages but only lets add-ons show them, not read or save them. So Chat Scribe puts them on screen a
page at a time and takes a screenshot of each page, into your `Screenshots` folder. The screen is covered while it runs;
Stop or Escape ends it, and the next run carries on from the last page saved. How far back it goes is up to the game's server.
Five days after the last finished run, a small pop-up reminds you to run it again, with **Save now** and **Later** (asks at your next login).
**Save officer chat**, next to it, does the same for officer chat. The game keeps officer chat's words out of every text log, so pictures are
the only way to save them. The reminder saves both, one after the other.
It doesn't work in dungeons, raids or battlegrounds, where the game hides chat from add-ons.

Install: unzip into your AddOns folder.

## Errors get saved

An error recorder ships in all of Dave's add-ons (Last Watch, Tendwell, Stashwise, Handiwork, See You Soon, Chat Scribe). Any error one of them hits is saved with the add-on, version, message, where it happened and how often, in that add-on's own file in `WTF\Account\<account>\SavedVariables`. The first time a new error happens, a small notice pops up with a **Show errors** button; to copy the list, click in the window and press Ctrl+A, then Ctrl+C.

**Sending them in:** off unless you switch it on, in this add-on's settings or under Options > AddOns > Add-on errors. Errors then go to the person who makes the add-on: one at a time, slowly, each different one once, with a count and your character's name. Nothing else is sent.
