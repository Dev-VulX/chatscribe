# Chat Scribe

A tiny add-on for World of Warcraft: Forever that keeps a log of everything in chat. No map button, no window.

- Turns on the game's own chat log at every login: `Logs\WoWChatLog.txt` in your WoW Forever folder.
- Keeps its own backup (newest 100,000 lines, dated) in `WTF\Account\<account>\SavedVariables\ChatScribe.lua`,
  saved when you log out or reload.
- Logs guild, officer, party, raid, whispers (both ways, Battle.net too), say, yell, emotes, all channels,
  system messages, NPC and boss speech, loot, money, skill-ups, XP, honor and reputation.
- One line in chat at login confirms it's on.

Install: unzip into your AddOns folder.

## Errors get saved

An error recorder ships in all of Dave's add-ons (Last Watch, Tendwell, Stashwise, Handiwork, See You Soon, Chat Scribe). Any error one of them hits is saved with the add-on, version, message, where it happened and how often, in that add-on's own file in `WTF\Account\<account>\SavedVariables`. The first time a new error happens, a small notice pops up with a **Show errors** button; to copy the list, click in the window and press Ctrl+A, then Ctrl+C.
