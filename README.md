# Clan

Talk to your clan in Valheim’s chat, see your teammates’ health, and send map pings only they can see. Choose **Full** for named clans with ranks and emblems, or **Simple** for a persistent group of friends.


![Opening the Clan panel from gameplay](https://i.ibb.co/7N03t0K7/clanpanel.gif)

Press **J** to open the panel, even with chat closed.

![Clan directory and player list](https://i.ibb.co/1JwY7YF1/clanpanel.png)

Find a clan to apply to, or look up a player to invite.

![Clan profile and emblem editor](https://i.ibb.co/x86dw351/clan-edit-panel.png)

Leaders can rename the clan, edit its description, and choose an emblem.

![Clan chat beside the member health HUD](https://i.ibb.co/y7vJpTQ/clanchat.png)

The HUD shows up to 10 online members. Drag its header to move it.

![Chat view filter and sending channel](https://i.ibb.co/svz0wKX7/chatfilternchatmode.png)

Use the filter to choose what you read. The channel buttons choose who hears you.

![Clan button showing a pending notification](https://i.ibb.co/C3KzwXx1/clanalarm.gif)

The Clan button flags pending invitations and applications.

![Emoji picker inside chat](https://i.ibb.co/5XMRQdL0/emojipanel.png)

Press **H** to open chat and pick an emoji from the server’s collection.

![Animated GIF emoji in a chat message](https://i.ibb.co/S9q8YTG/gifemojis.gif)

GIF emoji play inline in chat.

## Getting started

Install BepInExPack for Valheim and the same version of Clan on the host or dedicated server and on every player’s client. The interface supports English and Korean.

| Default control | Action |
| --- | --- |
| `J` | Open or close the Clan panel |
| `H` | Open chat and the emoji picker |
| `F7` | Cycle the HUD through expanded, header only, and hidden |
| Hold `Left Shift` while using the map ping | Send a ping to your clan or group |

Set a panel or HUD shortcut to `None` to disable it, or bind it to another key. The HUD remembers its position and state. Drag the chat resize handle to change the chat scale from 1× to 2×.

## Choose a mode

**Full (default).** Create a named clan or apply to one in the directory. Leaders and officers manage the roster. Accepted applicants and invitees join as Guests. You can keep a primary clan while visiting another as a Guest. Your chat, HUD, pings, and shared XP or kill credit follow your Guest clan until you leave it.

**Simple.** Open **Players** and invite an online player who has no group. Each character can belong to one group. Anyone in it can invite, and the leader can remove members or transfer leadership. Groups and invitations survive restarts. Logging out keeps your leadership. If you leave, the earliest-joined online member takes over, or the earliest-joined remaining member if everyone is offline.

The server owner sets `Mode` in `BepInEx/config/sighsorry.Clan.cfg`. Restart the world or server to switch modes. Each mode keeps its own save. Simple groups grant no clan-based ward or portal access.

## Server settings and media

- **Friendly fire and positions.** `Clan Friendly Fire` defaults to `On`, so clanmates can damage each other. `Share Clan Positions` also defaults to `On`.
- **Emoji and emblems.** The package includes a collection. To add your own, put PNG or GIF emoji in `BepInEx/config/Clan/emoji` and PNG emblems in `BepInEx/config/Clan/emblems` on the host or server. The file `wave.png` becomes `:clan_wave:` in chat. Clients download missing files automatically. The catalog holds up to 100 emoji (including up to 50 GIFs) and 50 emblems. [Media file requirements](https://github.com/sighsorry1029/Clan/blob/163700b56695a759394ecfee5afe5252d74cfdc6/README.md#custom-emoji-and-emblems)
- **Save data.** Back up `<Valheim save data>/Clan/`. Full uses `clans.yml` and Simple uses `simple-groups.yml`. Worlds using the same save directory share these files. Use a separate `-savedir` for each server that needs its own roster.

## Compatibility

- **WackyEpicMMOSystem** shares combat XP with online clanmates using Epic MMO’s own range, level, and XP rules.
- **RtDQuestForge** shares kill credit with living clanmates within 70 metres of the kill by default. Each player must accept the quest and earns their own rewards.

For either integration, install the optional mod on the server and participating clients. Both sharing options default to on and can be changed under `3 - Compatibility`.

**InventorySlots** adds hover tooltips and middle-click pinning for item links in clan and group chat. If KGChat replaces vanilla chat, Clan disables its chat controls. You can still open the Clan panel with **J**.

[Clan API v6 reference](https://github.com/sighsorry1029/Clan/blob/163700b56695a759394ecfee5afe5252d74cfdc6/README.md#mod-api)
