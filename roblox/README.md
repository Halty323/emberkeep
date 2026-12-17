# Emberkeep on Roblox

This folder is the Roblox port of Emberkeep, written in Luau and synced into
Roblox Studio with [Rojo](https://rojo.space). The Godot game in the rest of
the repository is untouched.

**Milestone 1** is a playable core:

- **The Hearth.** A lobby where players gather. Two queue pads each start a climb for 1 to 4 players.
- **Saved progression.** Level, Embers, titles and a discovery index are saved, and new relics join the pool as you level.
- **Three seeded floors of the Waking Cellar,** each harder than the last. Each floor has 7 rooms with a reliquary and a shop. It also has lanterns to relight, and six kinds of foes.
- **A boss.** The Hearth Warden ends the floor.
- **Results.** A results screen shows XP, Embers, level-ups and unlocks.
- **Third-person camera.** It sits over your shoulder, and **V** switches to first person.

## Playtest on Fedora (Vinegar)

You need the toolchain from the setup guide: Studio through Vinegar, Rokit, and
the Rojo plugin in Studio.

```sh
git clone https://github.com/Halty323/emberkeep.git
cd emberkeep
cd roblox
rokit install                 # installs Rojo, Selene, StyLua and Lune at the pinned versions
rojo build -o Emberkeep.rbxl  # builds the place file once
```

1. In Studio, use **File > Open from File** to open `roblox/Emberkeep.rbxl`.
   Open this built place rather than a blank baseplate. The lighting,
   gravity and walk speed come from `default.project.json`.
2. *(Optional, for live editing)* Run `rojo serve` in the `roblox` folder.
   Then press **Connect** in the Rojo plugin, and saved `.luau` files update in Studio
   straight away.
3. *(Optional, to test saving)* Go to **Game Settings > Security** and turn on
   **Enable Studio Access to API Services**. This needs the place to be
   published first. Without it, progress lives in memory for the session, and
   the Output window says so.
4. Press **Play** (F5). You spawn in the Hearth. Walk onto a glowing pad, or
   press **Climb now** on the pad panel. In Studio the climb is built in the
   same server, away from the lobby, because Studio cannot teleport.
5. Pick one of four spellbooks, clear the rooms and beat the Hearth Warden.
   On the results screen, **Back to the Hearth** returns you to the lobby, and
   **Climb again** rolls a new seed.

**Co-op test:** on the **Test** tab, set **Clients and Servers** to 2 players
and press **Start**. Both players step on the same pad. You can try reactions
across players (your frost plus their ember is a Shatter) and rekindling a
downed teammate by standing near them for 3 seconds.

### Controls

| Action | Mouse and keyboard | Gamepad | Touch |
| --- | --- | --- | --- |
| Move | WASD | Left stick | Thumbstick |
| Aim / look | Mouse (locked to centre) | Right stick | Swipe the right side |
| Cast (hold) | Left mouse | R2 | FIRE |
| Dash (catches enemy embers as sparks) | Shift or Q | L1 | DASH |
| First / third person | V | Y | VIEW |
| Interact (reliquary, shop, stairs) | E | X | Tap the prompt |

### What to look for

- **Different seeds.** Each seed should give a different layout, books and relic offers.
- **Fun of casting and dashing.** Try catching embers while you dash, and check that Kindle builds and fades, and that reactions pop.
- **Lanterns.** Foes standing in lit pools should take more damage. Snuffers should put lanterns out, and your spells should relight them.
- **The Warden fight.** It has a lantern cone. In phase 2, shoot its lantern to stun it.
- **Feel.** Is anything too dark, too fast, too slow or too punishing? The numbers are all in `src/shared/Config.luau`.
- **Look.** Global light, fog, bloom and colour grade are in `default.project.json` (under `Lighting`). Each floor's colours, materials and ambient tint are in `src/shared/Floors.luau` (`look`), and ceilings, lanterns, furniture and other dressing are built in `src/server/Run/Decor.luau`.

## Publishing (real teleports)

Teleports only work in a published game. You can publish with **File > Publish
to Roblox** in Studio, or from GitHub without Studio (below). Either way, queue
pads then reserve a private server and teleport the party there, and
the same place runs as a climb server. When the climb ends, the results screen
sends players back to a public Hearth. Saving uses the DataStore
`EmberkeepProfiles_v1` with a session lock, so a player cannot load in two
servers at once.

### Publish from GitHub Actions

The workflow `.github/workflows/roblox-publish.yml` builds the place with Rojo on
every change to `roblox/`. It uploads to Roblox only when you start it by hand,
through the [Open Cloud place publishing API](https://create.roblox.com/docs/cloud/guides/usage-place-publishing).
The API key lives in a GitHub secret, so it never appears in a chat or a commit.

One-time setup:

1. **Make the experience.** On [Creator Hub](https://create.roblox.com/dashboard/creations),
   press **Create Experience**, or publish any place once from Studio. Open the
   experience, then its start place, and copy the **place ID** (the number in the
   place's roblox.com URL). The game uses one place, so you need no second place.
2. **Make an API key.** Go to [Creator Hub > Open Cloud > API Keys](https://create.roblox.com/dashboard/credentials)
   and press **Create API Key**. Create it under your own account, because a group
   key cannot publish. Then set it up as follows:
   - **Access Permissions:** add the **universe** system, pick the Emberkeep
     experience, and tick **publish** (`universe:publish`). To use the "save" mode,
     also add **universe-places** with **write** for the same experience.
   - **Accepted IP Addresses:** add `0.0.0.0/0`. GitHub's runners have no fixed IP.
   - **Expiration:** optional. If you set one, you will need to replace the secret when it ends.
   Copy the key when it is shown. Roblox only shows it once.
3. **Add two repository secrets.** In GitHub, go to **Settings > Secrets and
   variables > Actions > New repository secret**. Add `ROBLOX_API_KEY` (the key)
   and `ROBLOX_PLACE_ID` (the place ID).

To publish, open **Actions > Roblox build and publish > Run workflow** and pick
a mode. **publish** makes the build live for players. **save** adds a new
version without making it live, so you can check it in Studio first. The run
summary links to the place.

The API does not upload `PartOperation`, `EditableImage`, `EditableMesh`,
`SurfaceAppearance` or `BaseWrap` instances. This place builds its world from
scripts, so that does not affect it today.

These still need Creator Hub or Studio, because the API does not set them:

- the game icon, thumbnails, description and genre
- the maturity and compliance questionnaire, which is required before going public
- the server size (Places > Configure Place). Parties are 1 to 4, and the lobby can hold more.
- privacy (private, friends or public)
- *(optional)* **Enable Studio Access to API Services**, so that you can test saving in Studio

Live servers can use DataStores and reserved-server teleports with no extra setting.

## Layout

```
roblox/
  default.project.json   Rojo project: services, lighting, gravity
  rokit.toml             pinned tool versions
  src/shared/            ReplicatedStorage.Shared: pure game rules, used by server and client
    Rng                  seeded FNV-1a + mulberry32 (same hash as the Godot game)
    Config               every tunable number
    Floors, FloorGen     floor data and the seeded room-graph generator
    Forge                spellbooks: 9 flying patterns plus rays, 4 elements, traits
    Relics, Stats        31 relics, 3 pairings, stat totals
    Reactions            Shatter, Overload, Blight, Brittle
    Progression          profile, XP curve, titles, unlocks, run rewards
    Foes, Net            foe stats, remote events
  src/server/            ServerScriptService.Server
    Main                 decides lobby or climb server
    Lobby, Teleport      the Hearth, queue pads, reserved servers
    Profiles             DataStore save with session locking
    Run/                 one climb: RunDirector, WorldBuilder, Party, Spells, Foes, Loot
  src/client/            StarterPlayerScripts.Client
    CameraController     over-the-shoulder camera, first-person toggle
    Controls, Hud, Menus, SpellFx, Pickups, Sounds, Ui
  tests/run.luau         unit tests for src/shared, run with Lune
```

The server owns all of combat. It simulates projectiles and hits, and clients
only draw what the server reports. Each player's loot is personal, as in the
Godot co-op mode.

## Checks

```sh
stylua --check src tests     # formatting
selene src                   # lint
lune run tests/run.luau      # unit tests: seeds, floors, books, relics, reactions, rewards
rojo build -o Emberkeep.rbxl
```

## Not in this milestone

- The real floors 2 to 5 and their bosses. For now `Config.FLOORS_IN_BUILD` is 3: the stairs after the Warden lead to a new, harder seeded Cellar twice, and the third Warden's stairs end the climb as a win.
- Secrets, chests, elites, Death's bargain and the dark store.
- Real sounds. The sounds are placeholders, and real audio needs uploaded assets.
- Monetization: the Lantern Pass, the cosmetics shop and daily rewards.
- Kindling heat levels.
