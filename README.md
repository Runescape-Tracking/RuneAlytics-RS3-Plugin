# RuneAlytics for RuneScape (RS3)

Tracks the XP you gain, with XP per hour for each skill, and can save your training sessions and drops on runealytics.com. The tracker works without the website.

- `runealytics/`: the plugin. Only this folder goes to players.
- `tests/`: `lua5.4 tests/run.lua` runs the plugin against a stand-in for the game.
- `docs/test-in-game.md`: trying it on Jagex's test worlds.
- `docs/release.md`: what has to be ready before it is submitted to mod.io.

What is sent, and only after a player links: the character's name, the XP gained and total XP of each trained skill, how long and when they trained, which quests they started or finished, how many achievements they have, their own drops (also coins that go straight to the money pouch items a spring cleaner breaks down, and the XP of bones, herbs or seeds that are used up on the drop) and the monster they came from, whether that character is playing now and on a members world, and the plugin's version. Nothing about other players.

The plugin can ask to read the chat. That is optional, and only used on this computer to see which items a spring cleaner broke down. Messages are never sent.
