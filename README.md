# AutoTalentSwapper

AutoTalentSwapper suggests or applies a saved Blizzard talent loadout when you enter a supported environment in World of Warcraft Retail 12.1.7. No other addons are required.

## Install

1. Extract the release ZIP directly into `World of Warcraft\_retail_\Interface\AddOns\`.
2. Check that the file is at `AddOns\AutoTalentSwapper\AutoTalentSwapper.toc`. Restart WoW and enable AutoTalentSwapper on the AddOns list.
3. Save your current build and any alternatives as **named loadouts** in the Talents tab. Switching away from an unnamed build can replace it.

## Configure

Open **Settings → AddOns → AutoTalentSwapper**. You can also type `/ats` or click **AutoTalentSwapped** below the Talents tab.

Choose **Suggest** (default) for a Yes/No prompt or **Automatic** to request the change immediately. The mode applies to all specializations on this character.

The **Specialization** dropdown starts on your active spec. Choose any spec for your class to edit its seven assignments without switching specs in game. Each dropdown lists that spec's saved talent loadouts. Choose **None** (default) to leave your talents alone in that environment. Only your active spec's rules can trigger a swap.

| Environment | Applies to |
| --- | --- |
| 2v2 Arenas | Active arena matches reporting two players per side |
| 3v3 Arenas & Solo Shuffle | Active three-player brackets and Solo Shuffle |
| Dungeons & Mythic+ | Five-player instances, including the preparation period before a key starts |
| Raids | Raid instances at all difficulties |
| Battlegrounds, Blitz & RBGs | Regular battlegrounds, rated battlegrounds and Battleground Blitz |
| Epic Battlegrounds | Alterac Valley, Isle of Conquest, Ashran, Wintergrasp, Slayer's Rise and other large battlegrounds reporting capacity of at least 40 |
| Open World | Areas outside instances, including cities |

Close the panel to check your current environment. The addon also checks on login, loading screens, specialization changes and relevant game events. Declining a suggestion skips that visit. Use `/ats check` to try the current rule again. A successful switch prints a local chat message.

**None** does not restore your previous build. For example, assign an Open World loadout if you want to switch back when leaving a dungeon.

For Blitz and rated battlegrounds, assign a loadout under **Battlegrounds, Blitz & RBGs**. The addon retries for up to 10 seconds if talent data is still loading. Type `/ats status` during preparation to see the detected activity, specialization, mode, assigned loadout and any restrictions. This command never changes talents.

## Game limits

- WoW controls when talents can change. Finish the swap before starting a Mythic+ key or before PvP preparation ends. Combat defers the check until combat ends. An interrupted swap can be retried with `/ats check`.
- If a swap is interrupted or times out, the addon undoes its pending changes once you are out of combat. It checks that the specialization, active loadout, talent choices and ranks still match the original request. If it cannot verify the changes, it leaves them for you to review.
- Existing unapplied edits are preserved. Apply or discard them yourself before retrying. An unavailable or deleted loadout is skipped until you select a valid one.
- The addon uses the active arena queue, so an unknown bracket is skipped until WoW reports it. Scenarios and other unsupported instance types have no rule.
- Rules select existing class talent loadouts for the current specialization. They do not change specialization or manage separate PvP talent slots.

## Verification

Run `lua tests/run.lua` from the repository root with Lua 5.1. The suite loads the files in manifest order with simulated WoW APIs. For local testing, copy the root `.toc` and three `.lua` files into `AddOns\AutoTalentSwapper\`. The version placeholder is replaced only during packaging.

For an in-game check, save two different builds, select the first and assign the second to Open World in Suggest mode. Close the panel, decline, run `/ats check`, then accept. Check the selected build and chat message. Next, set Automatic and assign the first build to Dungeons. Enter a dungeon out of combat and confirm the change before activating a key.

API references include [Blizzard's loadout code](https://github.com/Gethe/wow-ui-source/blob/live/Interface/AddOns/Blizzard_PlayerSpells/ClassTalents/Blizzard_ClassTalentsFrame.lua), [talent restrictions](https://worldofwarcraft.blizzard.com/en-gb/news/23814291/dragonflight-pre-expansion-update-notes), [arena queue data](https://warcraft.wiki.gg/wiki/API_GetBattlefieldStatus) and [instance IDs](https://warcraft.wiki.gg/wiki/MapID).

## CurseForge releases

The repository root is the addon directory. `.pkgmeta` names the packaged folder `AutoTalentSwapper` and excludes the images, tests and README. Keep release ZIPs out of Git.

For [CurseForge automatic packaging](https://support.curseforge.com/support/solutions/articles/9000197281-automatic-packaging), connect the hosted repository to the project, configure its webhook and select tagged commits only. Keep the webhook token out of the repository.

After testing and pushing the release commit, push a version tag such as `1.0.3`. CurseForge uses the tag for `@project-version@` in the TOC. Use an `alpha` or `beta` suffix for prereleases. Check that the packaged archive contains `AutoTalentSwapper/AutoTalentSwapper.toc` and all three Lua files alongside it.
