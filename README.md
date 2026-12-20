# AutoTalentSwapper

AutoTalentSwapper suggests or applies a saved Blizzard talent loadout when you enter a supported environment in World of Warcraft Retail 12.1.7. No other addons are required.

## Install

1. Extract the release ZIP directly into `World of Warcraft\_retail_\Interface\AddOns\`.
2. Check that the file is at `AddOns\AutoTalentSwapper\AutoTalentSwapper.toc`. Restart WoW and enable AutoTalentSwapper on the AddOns list.
3. Save your current build and any alternatives as **named loadouts** in the Talents tab. Switching away from an unnamed build can replace it.

## Configure

Open **Settings → AddOns → AutoTalentSwapper**. You can also type `/ats` or click **AutoTalentSwapped** below the Talents tab.

Choose **Suggest** (default) for a Yes/No prompt or **Automatic** to request the change immediately. The mode applies to all specializations on this character.

The **Specialization** dropdown starts on your active spec. Choose any spec for your class to edit its assignments without switching specs in game. Each dropdown lists that spec's saved talent loadouts. Choose **None** (default) to leave your talents alone in that environment. Only your active spec's rules can trigger a swap.

## Advanced options

Leave **Advanced options** unchecked under **Swap mode** to use four dropdowns. **Dungeons** applies to all dungeon difficulties, **Raids** applies to every raid, **Arenas** covers 2v2, 3v3 and Solo Shuffle, and **Battlegrounds** covers regular, rated, Blitz and epic battlegrounds.

**Advanced Setup** appears when a group's individual assignments differ, including a mix of loadouts and **None**. Open the dropdown to see the checked choice that basic mode uses. Switching to advanced mode shows the individual assignments.

Choosing **Arenas** in basic mode also sets 2v2, 3v3 and Solo Shuffle to that loadout. Choosing **Battlegrounds** also sets regular and rated battlegrounds, RBG Blitz and Epic Battlegrounds. Selecting **None** clears the entire group for the specialization you are editing.

Check **Advanced options** to customize individual PvP assignments or enable **Mythic+ Only**. Individual edits leave the basic group choice intact. Switching modes alone keeps your settings. Selecting the group loadout again overwrites those individual edits. Both modes share dungeon and raid loadouts.

New characters start in basic mode. Characters upgrading with individual PvP assignments or **Mythic+ Only** enabled start in advanced mode to preserve their settings. This preference applies to all specializations on the character.

| Advanced environment | Applies to |
| --- | --- |
| Dungeons | Five-player instances, including the preparation period before a key starts |
| Raids | Raid instances at all difficulties |
| 2v2 Arenas | Arena matches with two players per side |
| 3v3 Arenas | Arena matches with three players per side, excluding Solo Shuffle |
| Solo Shuffle | Solo Shuffle matches |
| Battlegrounds | Regular and group-rated battlegrounds |
| RBG Blitz | Battleground Blitz |
| Epic Battlegrounds | Alterac Valley, Isle of Conquest, Ashran, Wintergrasp, Slayer's Rise and other large battlegrounds reporting capacity of at least 40 |

Close the panel to check your current environment. The addon also checks on login, loading screens, specialization changes and relevant game events. Declining a suggestion skips that visit. Use `/ats check` to try the current rule again. A successful switch prints a local chat message.

Leaving an instance keeps your current talents. The addon ignores any Open World assignments saved by older versions.

In advanced mode, enable **Mythic+ Only** under **Dungeons** to wait until WoW reports a key in the Font of Power. This option is off by default and saved per specialization. Basic mode hides and ignores it. Another player's key may not be visible to your client. WoW can still require a cast, so wait for the swap to finish before starting the run.

The addon retries for up to 10 seconds if battleground talent data is still loading. Type `/ats status` during preparation to see the detected activity, specialization, mode, assigned loadout and any restrictions. This command never changes talents.

## Game limits

- WoW controls when talents can change. Finish the swap before starting a Mythic+ key or before PvP preparation ends. Combat defers the check until combat ends. An interrupted swap can be retried with `/ats check`.
- If a swap is interrupted or times out, the addon undoes its pending changes once you are out of combat. It checks that the specialization, active loadout, talent choices and ranks still match the original request. If it cannot verify the changes, it leaves them for you to review.
- Existing unapplied edits are preserved. Apply or discard them yourself before retrying. An unavailable or deleted loadout is skipped until you select a valid one.
- The addon uses the active arena queue, so an unknown bracket is skipped until WoW reports it. Scenarios and other unsupported instance types have no rule.
- Rules select existing class talent loadouts for the current specialization. They do not change specialization or manage separate PvP talent slots.

## Verification

Run `lua tests/run.lua` from the repository root with Lua 5.1. The suite loads the files in manifest order with simulated WoW APIs. For local testing, copy the root `.toc` and three `.lua` files into `AddOns\AutoTalentSwapper\`. The version placeholder is replaced only during packaging.

For an in-game check, save two different builds, select the first and assign the second to Dungeons in Suggest mode. Enter a dungeon, decline the prompt, run `/ats check`, then accept. Check the selected build and chat message. Leave the dungeon and confirm the second build stays active without another prompt.

API references include [Blizzard's loadout code](https://github.com/Gethe/wow-ui-source/blob/live/Interface/AddOns/Blizzard_PlayerSpells/ClassTalents/Blizzard_ClassTalentsFrame.lua), [talent restrictions](https://worldofwarcraft.blizzard.com/en-gb/news/23814291/dragonflight-pre-expansion-update-notes), [arena queue data](https://warcraft.wiki.gg/wiki/API_GetBattlefieldStatus) and [instance IDs](https://warcraft.wiki.gg/wiki/MapID).

## CurseForge releases

The repository root is the addon directory. `.pkgmeta` names the packaged folder `AutoTalentSwapper` and excludes the images, tests and README.
