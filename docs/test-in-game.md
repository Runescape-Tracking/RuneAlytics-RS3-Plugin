# Testing in the game

Plugins that are not approved yet only run on Jagex's test worlds. Nothing you do there changes your real character.

1. Open the test version of the game: the "Jagex Launcher beta" button on https://runescape.wiki/w/Plugin
2. In the lobby press "import save" and log in.
3. Copy the folder `runealytics` into `dev_plugins`, inside the test game's folder. On Windows that is `C:\ProgramData\Jagex\RuneScape-BETA\dev_plugins\runealytics`. Create `dev_plugins` if it is not there. For a new version, delete the old `runealytics` folder first, then restart the game. `main.lua` must be directly inside `runealytics`.
4. In the game press Alt and the key under Esc. Type these one at a time:
   - `prf`
   - `pon runealytics`
   - `ppe runealytics httpAccess`
   - `ppe runealytics chatAccess`
   If the game says a permission could not be changed: `ppr runealytics`, then `ppe runealytics httpAccess` again.
5. Open the Plugins window and press the RuneAlytics button ("R" or "RA").

## What to check

| Do this | It should |
|---|---|
| Open the panel | show three tiles, the new version number under them, and two buttons at the bottom |
| Make the panel bigger | show more skills |
| Train any skill, or type `!skilladdxp mining 1000` | show exactly that gain (1000, not 100 or 10000) |
| Get a code on runealytics.com/rs3/plugin, type it in the panel and press Link | show a green dot and "Linked" |
| Open runealytics.com/rs3/plugin while playing | show your character as "Online now" |
| Log out to the lobby, with that page still open | change to "Last seen" by itself |
| Gain XP with your RS3 profile open on runealytics.com | float up as a green "+XP" within 10 seconds |
| Kill a monster that leaves something on the ground | show the kill, the monster and exactly those items under Loot on your RS3 profile, within 20 seconds. The plugin's panel says "Last drop" |
| Kill one with no visible result | say in the panel "Not counted" with the reason, and more in the console (see below) |
| Kill a monster with a gold accumulator | show the coins once under Loot, not twice |
| Kill one while a spring cleaner breaks items down | show those items under Loot. If the panel shows `Chat: "..."` instead, note that line: the plugin does not know those words yet |
| Kill one while its bones are buried or its herbs or seeds are used up at once | show the kill with the Prayer, Herblore or Farming XP it gave |
| Drop an item from your backpack next to a monster while killing it | not count that item |
| Kill a monster next to another player who kills too | show only your own drops |
| Leave drops on the ground, change worlds or log in again there | not count them again |
| Look at Quests on your RS3 profile, 3 minutes after logging in | show the same finished quests, quest points and achievements as the game |
| Log out to the lobby and back in | not count your existing XP as a gain |
| Close and open the panel | keep counting |
| Unlink | show the code box again |

If something is wrong, open the console again (Alt and the key under Esc) and take a picture of the red text and of the lines that start with "RuneAlytics:".
