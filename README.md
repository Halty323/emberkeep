# Emberkeep

A cozy, first-person 3D dungeon roguelike built in Godot for Android, iOS, Linux and Windows. Carved, painted stone and timber, warm fixture lighting and cool shadows give the tower its look. An animated hearth room welcomes you before each climb.

**Style experiment:** `experiment/stylized-lighting` replaces the photographic look with original painted materials, chipped relief, forged metal, reflected indirect light and first-person water reflections. See the [experiment notes and previews](docs/STYLIZED_EXPERIMENT.md). The experiment is isolated from `main` and preserves the expedition gameplay/save format. Each floor again has its own wall and ground artwork, carried through ceilings, galleries and corridors: [material themes and comparison screenshots](docs/THEME_MATERIALS.md).

**Climb together:** two to four players on the same network can share a climb, each on their own device with their own loot. See [co-op](docs/COOP.md).

**Roblox port:** a Luau version for Roblox, built with Rojo, lives in [`roblox/`](roblox/README.md). It is separate from the Godot game and does not change it.

You wake as a captive at the bottom of a tower, remembering nothing, with only a little light of your own. Each run climbs five floors toward the hearth at the top, and no two seeds climb the same tower or carry the same weapons. The tower's story is in [docs/LORE.md](docs/LORE.md).

## Play from source

Use **Godot 4.7.2 Standard**; no .NET, external libraries or asset downloads are required to run the source.

1. Import `project.godot` into Godot.
2. Press **F6** with `scenes/main.tscn` open, or **F5** to run the project.
3. Choose **New journey**, select one of the four spellbooks written for this run's seed (**Reforge** writes four more), then **Enter the tower**. The Paint Sprayer joins them once the painting collection or the PAINTSPRAYER code unlocks it.

From a terminal:

```sh
godot --path /path/to/emberkeep
```

If a companion `emberkeep.pck` is supplied, it can be run with the same Godot version using `godot --main-pack /path/to/emberkeep.pck`. This still requires the Godot executable and is not an Android installer.

Android export instructions are in [docs/ANDROID.md](docs/ANDROID.md). The repository includes an Android export preset; an SDK, matching Godot export templates and a debug signing key are still required to produce an APK. The **Android APK** workflow supplies signed standard and separately installable Preview APKs.

Windows: the **Windows build** GitHub Actions workflow produces a single, self-contained `Emberkeep.exe` (64-bit, no installer, not code-signed) whenever code on `main` changes, or on demand from the Actions tab. Download the **Emberkeep-Windows** artifact, unzip it and run the exe; if SmartScreen warns, choose *More info* → *Run anyway*. Locally, `GODOT_BIN=/path/to/godot ./tools/build_windows.sh` does the same with Godot 4.7.2 and its Windows templates installed.

Linux: the **Linux AppImage** workflow builds a standalone x86-64 AppImage on code changes to `main` or on demand. Download **Emberkeep-Linux-AppImage**, unzip it, make the AppImage executable and launch it. See [Linux build and launch instructions](docs/LINUX.md), including the option to run without FUSE.

iPhone/iPad: [unsigned iOS builds and sideloading](docs/IOS.md) are available through the **iOS unsigned IPA** GitHub Actions workflow, with no owned Mac or paid Apple Developer membership required for personal testing.

## Controls

| Action | Android touch | Keyboard and mouse | Controller |
| --- | --- | --- | --- |
| Move | Drag on the lower left | WASD / arrows | Left stick |
| Look | Swipe on the right | Mouse | Right stick |
| Fire | Hold FIRE; drag it to keep aiming. Dragging to look also casts while a fight is on (Settings → Controls, on by default) | Hold left click | Right trigger |
| Run (uses stamina) | Push the movement stick to its edge | Hold Ctrl | Click the left stick |
| Jump | JUMP button | Space | A |
| Dash (graze embers to catch sparks) | Dash button | Shift | Right shoulder |
| Use held item | Item button (shows its cooldown) | F | Left shoulder |
| Place a bomb | Bomb button | B | X |
| Interact | Face the object and tap its prompt | E | Y |
| Floor map (tap or click a cleared room to go back to it) | Tap the minimap | M | — |
| Pause | Top-right pause button / Android Back | Escape / P | Start |
| Journal (relics and paintings) | Pause, then Journal | Tab | Menu button via focus navigation |

Running is 45% faster than walking and drains stamina; a dash spends a share of it too. Stamina refills after a short breath, shown as a small arc left of the crosshair while it is not full. Run it dry and you are winded (the arc turns red): no running and no dashing until a third has come back. Every keyboard action except pause can be rebound in Settings → Keys (to a key or a mouse button other than the left); a key that is already taken swaps with the action that had it. Touch and controller play get a gentle aim assist (Settings → Controls): the sight slows a little while it is over a foe, and spells bend onto a visible foe a few degrees off the crosshair. A mouse never gets assist.

The left movement stick floats to its initial touch position. Right-side swipe-look, FIRE, JUMP and the action buttons each track their own finger, so moving and looking continue while another finger fires or jumps. Every touch control can be moved and resized in Settings → Controls → Arrange touch controls, and the layout is kept on the device. Jump includes coyote time and a short input buffer. Dash grants a brief invulnerability window, and while it recharges a small arc under the crosshair fills, so a thumb on the button never hides it; low ground waves can also be jumped. When a fight begins the doors slam shut from wide open in about a tenth of a second, knock against the frame, rebound and settle, with a heavy thud, the bolt's clank, dust from the threshold and a kick to the view if you stand close. Crates, barrels and jars crumble when broken: the body buckles and sinks while planks, staves and rolling hoops, or curved clay shards, burst out, bounce and settle, with recorded splintering wood or shattering pottery. Doors open when the fight ends: walking through an open doorway preserves your facing and uses a brief fade. Pause, Android Back and focus loss cancel captured input safely. An interaction prompt never takes a touch that lands where the movement stick lives.

Danger you cannot see is marked: small red arrowheads round the crosshair point to each foe close by and out of view (larger and pulsing while it winds up or charges), and to each foe's spell flying at you from out of view. The damage arc points where a hit came from, or beneath the sight for a burning floor. A foe that has just appeared cannot hurt by touch for a moment. Foes you have hurt show a small health bar for a few seconds. Foes' spells are always crimson with a dark rim; no spell of yours looks like them. When a run ends in a fall, the end screen names what struck the last blow.

The play screen keeps out of the way: one small slab top left for health, coins, keys, bombs, wards, weapon and held item (relics as a row of gems beneath), the minimap and pause button top right, and the boss's name and health only while it fights. A floor's name is not shown all the time; it appears as a compact warm banner when the floor opens, then fades. Screens wider than 16:9, such as tall phones and ultrawide monitors, show more of the dungeon instead of black bars: the left-hand HUD keeps to the left edge, the right-hand HUD and touch controls follow the right edge, and menus stay centred. Narrower screens such as 4:3 tablets keep the 16:9 framing.

## What is in the game

- **A different tower every seed.** A run climbs five floors drawn from eight themes: the first is the Waking Cellar or the Drowned Cistern, the last is always the Last Hearth, and the three between are three of the Mosslit Halls, the Candle Crypt, the Frostbound Archive, the Ashen Kiln and the Clockwork Belfry, in the seed's own order. Each theme has its own stone, walls, drifting motes, light, hazard, foes and boss; its name spells itself across the screen with a line of its story. Every floor past the first, and sometimes the first, also draws a **twist**: Guttering (half the lanterns dead), Overgrown, Gilded (more elites and coins), Flooded, Swarming, Restless or Windswept (shots drift and the kindle cools faster). The journal's Floors tab keeps every theme you have reached and its story.
- **A tower that brightens as you climb.** Light follows height, with dim ambient fill and distinct colored pools rather than an even wash. Each floor pairs pale primary and accent colors in hanging chandeliers, chained candles or iron cages; their local volumetric shafts add depth, while only thin ground mist lingers on the first two floors. Chains attach to ceilings and gallery slabs, and fixtures illuminate both storeys. The bottom floor keeps many lanterns dead and the top is warmer, with every lantern burning. Foes retain their readability floor in the dark. See [room atmosphere, palettes and rendering budgets](docs/ROOM_ATMOSPHERE.md). Open doorways are enclosed stone connectors with actual hinged wooden leaves, keeping their depth readable without a black portal panel. Every foe is gelatin: a translucent, wet-looking body you can see the room through, deeper in colour where it is thick and pale at its edges, with sharp highlights from the lanterns, light glowing through from behind, small bubbles hanging inside and its eyes suspended in it. Round foes are smooth and blocks have rounded edges, as if turned out of a mould. They wobble from the feet up as they move and shudder when struck. Parts that are glass, ghost, crystal or burning bright stay as they were. Foes answer your power: with a bare spellbook they have their own health, and as relics arrive (eight) or your damage and casting rate double, whichever comes first, they grow to half again as much. Difficulty rises with depth: foes grow 30% stronger and 8% faster a floor, bosses 16%, and elites grow commoner.
- **The way up is a stair.** When a floor's boss falls, a spiral stair builds itself in the boss room, step by step behind a climbing light. Movement, aim, weapons, items and timers keep running during assembly, so you can collect the reward while it appears. Climbing slides the first-person camera back, follows your character up the spiral and eases back into the standing eye as you emerge on the next floor. The last stair, at the top of the tower, carries the light home.
- **A map drawn as you go.** Every floor cell you walk into is scribbled onto the map in crayon, a leaning zig-zag trail filling it in with a soft scratch of a quill; rooms you have only glimpsed through a doorway of any room you have walked through, and parts of large rooms you have not reached, stay faint pencil outlines, so every unexplored way on stays on the map. The map remembers with the run. The first-person minimap rotates with your view, keeping forward at the top inside its lit frame.
- **Fights that change as you play them.** Light is contested: cast at a dead lantern to relight it, and foes standing in lantern light take a quarter more damage; enemy bodies remain visible and take their shading from the room, with a small readability floor in the darkest rooms. Dash past an enemy ember by a hair to catch it as a spark (three at most); your next shot sends sparks out as homing embers. Quick kills kindle your flame in three steps (more light, more damage, and burning embers at full), and one hit gutters it. Shots, dashes and bombs make noise that some foes hunt by.
- **What a fight leaves behind.** Every floor liquid has a body: in first person each patch is real raised geometry that domes up from a soft contact shadow at its rounded shore (wax pours thickest, then ink, moss and water), glossy where it should be, with drifting caustics and a foam line on water. Patches spread out over a third of a second and drain away rather than popping, land with a splash of droplets in their colour, and give off embers, bubbles, spores, glints or drips. Wax ignites under burn and the fire spreads along it (fire you or your party lit, and spores you set off, never hurt you; a foe's fire, a vent's and burning spores a foe set off do); chill turns it to ice that you and foes slide on; soft spore clouds burst under fire and carry poison to every foe within; glass splits any shot that crosses it into three, yours or theirs; moss drags at your feet. Water slows everyone, puts burning foes out, freezes under chill, boils into softly lit steam under fire, and carries lightning to every foe standing in the same pool; ink drags hardest and burns away. Floor themes lay their own lasting pools, fire vents that breathe on a rhythm (the Kiln), and pendulum blades that cut foes as well as you (the Belfry); vents and pendulums stop once a room is cleared.
- **Each floor has its own foes.** The Waking Cellar: Snuffers that fly to lanterns and put them out, Drips that cling to the ceiling as a shadow following the last noise before dropping in a splash of wax, and the Shackled, chained to a post until you shoot it free. The Mosslit Halls: Sporecaps lobbing spores, Rootlings that grow in pairs joined by a thorny vine (kill one and the other rages; both within two seconds for a little extra), Lichen beetles whose shell turns shots back, brutes that hurl motes, and splitter wisps that fuse back if left alive. The Last Hearth: Lampwrights whose light hurries every foe in it (their dropped lantern bursts when shot), Prisms that drink your embers and throw them back until a dash shatters them, Cinderlings whose ember rekindles unless you step on it, and chargers that rebound off walls. The Drowned Cistern: Lurkers that glide under the water where nothing can strike them (lightning can) and surface to lunge, and Bailers whose pails leave pools and douse lanterns. The Candle Crypt: Mourners that pass through walls as faint ghosts and become solid enough to strike only in light, and Tallow golems that melt and quicken in fire and harden under chill. The Frostbound Archive: flocks of loose Pages that dive in turns and catch fire from each other, and Scriveners whose glyphs flare and leave ink. The Ashen Kiln: Clinkers whose shell turns blows until they burn, and Bellows whose gust shoves you and blows your shots away and fans fire along it. The Clockwork Belfry: Cogs that move only on the tick, and Chimes whose rings spread with gaps to slip through. A floor also brings back, rarely, the foes of the floors you climbed before it. From the second floor up some foes are elites: gilded (coins with every hit, then they run), twinned (one shared life), volatile (a ring of embers when they fall) or warded (a bubble only a dash or a blast can pop).
- **Eight bosses.** The Sluice Mother floods her room, all but dry islands around the lanterns, and lunges at anyone wading; drained, she is stranded, and lightning or frost in the flood finds her anyway. The Chandler pours wax lines and then sets all the wax alight at once, and from half health casts wax effigies that mirror your steps and fire your own weapon. The Hoarfrost Archivist's frost turns your shots unless she is burning (a full kindle's flame will do), and she raises shelves and freezes the floor. The Kilnmother can be hurt only while her furnace door is open, and chill on her heart holds it open longer. The Hour Keeper's hands sweep the floor and strike a room-wide ring whenever they meet; chill slows them. The Hearth Warden is blind and hunts by sound; only inside its swinging lantern's light can you hurt it, and at half health it puts out every lantern until you shoot its own apart. The Mosskeeper is a rooted heart that grows moss from your missed shots and its own roots and heals through it, while fire running along that moss burns it; then it sinks into three bulbs that grow back unless all three wilt within three seconds. The Last Light fires your own weapon back at you and drains the lanterns to grow stronger, weakened by every one you relight; at the end it swallows them all and can be hurt only in light, and when it falls your light returns.
- **Rooms of several shapes.** Floors mix single rooms with 2×1 and 1×2 halls, 2×2 great halls and rotated three-cell L passages. Rooms join only through explicit doorways; a long wall can hold more than one. The boss always waits in the farthest dead end that can hold it: one doorway in, and no way on. Enemies path around bends and furniture, and each new first-person floor includes a proper two-storey chamber on every route to the boss, with a walkable room beneath its upper gallery, a broad staircase, upstairs enemies and a normal chest after the fight. Additional rooms can gain an upper annex or cellar. See the [two-storey report and screenshots](docs/TWO_STOREY_ROOMS.md). New floors have 9–11 rooms including their secret, with internal masonry partitions and varied furniture clusters. Terrain blueprints persist across visits. Upper storeys use the normal saved furniture system, with varied furnishings, tabletop details and breakable containers at their own elevation; stair approaches, enemy/reward positions and lanterns remain clear. Wall candles avoid furniture footprints on both floors.
- **Furnished rooms.** Seventeen furniture types and fifteen room compositions (bookcases, cupboards, tables and chairs, crates, barrels, jars, braziers, cots, workbenches, rugs and more) form reading rooms, stores, workshops, living quarters, shrines, galleries, guard posts, supper halls, bunkhouses, apothecaries, armories and other inhabited spaces. Crates, barrels and jars break and stay broken.
- **Secrets.** Every floor hides one optional room behind a wall with subtle cracks and rubble. A bomb opens it; the Miner's Lantern points to it. Secrets are never on the way to the boss.
- **Pickups and supplies.** Copper and silver coins, half and full hearts, wards (persistent protective hits), keys for locked chests, bombs, and small and full batteries for your held item. New runs start with one bomb.
- **One held item.** Eight original actives — Pocket Hearth, Gale Bell, Ember Flask, Winter Globe, Copper Kettle, Moth Jar, Miner's Lantern and Bell Jar — acquired only from chests, with cooldowns that run only during play. Only a useful activation starts the timer, and swapping never resets one.
- **Twelve classic paintings.** A rest room on every floor shows a painting, and secret galleries may hold more. Inspect one to add it to the permanent journal; finding all twelve unlocks the **Paint Sprayer**, an eleventh weapon that cycles red, blue and green bursts (burn, chill, poison). All twelve public-domain reproductions are committed in `assets/paintings/`, with 1K wall and 2K inspection images and [source/rights records](docs/PAINTING_CREDITS.md). Builds work offline and reject missing required artwork. Three documented alternates remain outside the collection.
- **Spellbooks written for every seed.** There is no fixed list: each spellbook is a casting pattern (single bolts, bursts, sprays, twin bolts, rings, spirals, lances, slow bursting orbs, returning wisps), an element (ember, frost, storm, venom, radiance, glass, wax, tide) and two traits (piercing, ricochet, seeking, weaving, splitting, bursting, chaining, accelerating, lingering mines, swelling, forking, kindled, keen, heavy), balanced against one damage budget and named from its parts, such as *Crystal Catherine Wheel* or *Tidal Mortar*. Wax, tide and frost spells leave their element on the floor as they fly. Shops sell new ones; the dark store binds stronger ones with a third trait. You hold the open book in your hand, its pages written in its colour, and every relic you find adds its own mark to the book or your arm.
- **The dark store.** After the first floor, new expeditions have a 35% chance of a dark room with a violet altar. Its merchant takes no coins, only maximum health, 2 to 5 half-hearts for each bargain and never your last heart: one of eight dark relics (Black Wick, Hollow Crown, Widow's Lantern, Grave Glass, Dark Star, Starving Flame, Night Moth, Ash Mantle), a dark-forged weapon or a precious relic, and something small. Take as many bargains as you can afford.
- 60 stackable relics with homing, piercing, ricochets, elemental status, chain lightning, split shots, explosions, orbitals and dash attacks, plus the eight dark relics. New expeditions begin with 4 coins; ordinary foes average 0.2 coins, healing is scarcer, and at most one ordinary combat room per floor awards a passive relic. Boss rewards remain separate. Enemies apply more pressure through bounded speed, count and attack cadence.
- Six classic enemy types shared by every floor, plus each theme's own foes and boss.
- Dim, colored lantern pools and theme-specific hanging fixtures with one directional shadow caster and at most one local shadow spotlight; first-person rooms keep all their burning lantern and candle lights active as you move. Restrained, budgeted effects: muzzle flecks, impact chips, footstep motes, dust, paint splashes and a few candle wisps and fireflies.
- **Distinct surfaces with real relief.** Each first-person floor has its own wall and ground artwork: earth and rubble, wet river stone, mossy flagstones, carved memorials, pale ashlar and silvered boards, firebrick and basalt, iron panels and brass-inlaid timber, or plaster and terracotta. Matching normals, cavities, roughness and height catch the existing lantern light. Desktop uses 2K maps, mobile uses 1K maps, and previous floor textures leave the architecture cache when you climb. Ceilings, stairs, galleries, partitions, doorways and corridors follow the same floor theme. Every wall theme includes seeded mineral variation, erosion and pitted relief with matching roughness/cavities, occasional inscriptions, and slow world-space weathering to soften visible texture repeats.
- **Water and ice.** The inexpensive water material keeps its color, ripples and surface detail in first person; the overhead mirror is disabled pending perspective reflection tests. Standing water rolls with slow swells as real vertex motion, rings where shots land and feet wade, and is pocked by rain in the Cistern. Ice is the same water frozen: cracked, frosted at the rim, a fainter mirror. Fire flickers in two drifting layers, wax is glossy, ink has an oily sheen.
- **Light that moves.** Shots are glowing embers: a white-hot core, a soft halo, a ribbon of light along their flight and, at High detail, a pool of light on the floor; they bloom in when fired and flash out when they end. Bloom makes every lantern, candle, ember and shot glow. A full-screen pass bends the frame outward from blasts, slams, hits and a falling boss, shimmers the air over fire and the Kilnmother, fringes the colours at the edges when you are hurt, and gives each floor its own colour grade. Foes carry a rim of their own colour and flash white when struck.
- **Display and graphics settings** that work on each platform: desktop fullscreen/windowed mode with restored window size, bounded SSAO quality on supported devices, 3D render resolution (50–100 %, with the resulting pixel size), FPS limit (30–120 or unlimited), VSync where the platform honours it (shown as *System controlled* on Android and iOS), an FPS readout, Low/Balanced/High effects and small-details levels that never change gameplay, Screen warps and flashes at Full, Reduced or Off, and Bloom at Off, Soft or Strong: bright things (flames, spells, highlights on the gelatin foes) bleed light into the frame. The full-screen bloom pass runs on every device, PowerVR phones included (only effects detail Low skips it); flames also carry a soft glow of their own. Sound has its own page: effects and music each switch on and off and have a volume (0–100 % in tens; right-click steps a setting back). Effects detail also sets the look: Low lays floors flat and keeps a plain vignette with no bloom, warps, water mirror, shot ribbons or foe rims; Balanced adds them at reduced cost; High adds the most floor relief, a sharper mirror, shot floor light and stronger warps.
- Optional seeds and a date-derived “Today’s seed.” This is a local mode using the device’s UTC date, with no server verification or online ranking. Daily runs follow a fixed painting schedule.

This is a playable implementation, not a balanced release. Device performance, touch comfort and long-run item combinations still need testing on real Android and iOS hardware. Local-network co-op is in ([docs/COOP.md](docs/COOP.md)); internet play, accounts, leaderboards and cloud saves are planned, not implemented ([docs/ONLINE.md](docs/ONLINE.md)). The [expansion plan](docs/EXPANSION_PLAN.md) records what was built and what remains.

## Secret codes

During a run, pause and type a code on a physical keyboard. On Android (or with a mouse), tap/click the **Catch your breath** pause title five times, enter the code, and choose **Make a wish** or submit from the keyboard.

- **ALLRELICS** adds one of every missing relic, preserves existing stacks, activates their effects immediately and saves the collection. It is passive-only: it never discovers paintings or unlocks a weapon. Repeating it does not add duplicates or refill health/guards.
- **PAINTSPRAYER** puts the Paint Sprayer in your hands and unlocks it for good, so it is offered as a starting weapon in every later run. It discovers no paintings, so the journal's progress stays as it was, and it leaves relics, coins and rooms alone. Repeating it changes nothing.

Codes work only during an active run. They ignore letter case and surrounding spaces; Back/Escape cancels the hidden entry.

## Saves

- `user://settings.json` (version 1) holds device preferences: display, graphics, sound and volumes, touch, aim assist and rebound keys. Older profiles' settings migrate into it once.
- `user://profile.json` (version 2) holds discovered relics, the painting collection, unlocked rewards and lifetime counters. It survives death and new runs.
- `user://run.json` (version 3) holds the active run: seed, floor rooms and doorways (including resolved furniture, chests, paintings and opened secrets), health, inventory, weapon, coins, keys, bombs, wards, the held item and its cooldown ledger, the map's explored cells, timed effects, lit bombs, Paint Sprayer's pigment, facing, resolved raised-gallery blueprints and the gameplay RNG state.

Safe rooms save automatically, as do bombs and item uses. Co-op climbs are not saved, and they leave a solo save untouched. If the app closes mid-fight, continuing restarts that encounter rather than restoring an exact combat frame: projectiles and enemy positions are not saved, but your resources, timers and lit fuses are, and a foe you already defeated never pays out twice. Timers never catch up on time spent away. Version 2 saves migrate with their inventory and rooms intact and keep flat layouts; permanent discoveries remain in the profile. Version 1 run saves load through an adapter that keeps their floor, offers, drops and RNG state, and later floors of such a run use the original generator. Death or victory removes the active run save; the profile remains.

## First-person update

The [co-op update](docs/COOP.md) lets two to four players climb together on the same local network. Choose **Climb together**, then host a party or join one (parties on the network are listed, or type the host's address). Every player keeps their own relics, spellbook, health, coins and loot, with their own drops and their own pick at every reliquary and shop. Foes chase the nearest teammate. A fallen player is rekindled by a teammate standing beside them, and the climb ends only when everyone is down at once. Rooms change once the whole party is in the passage, and the party climbs each stair together.

The [magic update](docs/MAGIC_UPDATE.md) puts a spellbook in your hand instead of a gun. Every relic adds its own mark to the book or the arm that holds it. Spells fly as swirling orbs inside turning rune circles. Relics are rarer and stronger, and wait in a carved reliquary.

The [frame pacing update](docs/FRAME_PACING.md) targets first-person stutter. Neighbour rooms build a slice per frame while you walk their corridor, foes' route grids are ready before a fight starts, and the eye moves smoothly between physics ticks. Each floor also compiles its shaders behind the opening light veil, not on the first fight, kill or puddle.

The [0.5.0 expedition update](docs/EXPEDITION_UPDATE.md) adds compact denser towers, internal walls, upper rooms/cellars, chest-exclusive active items, scarcer rewards, stronger encounters, physical doorway presentation, ember-crust hazards, fullscreen, real SSAO and a third-person stair-climb sequence. On `experiment/stylized-lighting`, the [corridor update](docs/CORRIDOR_UPDATE.md) replaces first-person doorway teleports with physical lit corridors, guarantees a two-level chamber on each new floor's boss route and enables SSAO on PowerVR. Start a **new run** for the full generation guarantee; existing runs retain their saved economy.

The [0.4.0 lighting and material update](docs/LIGHTING_UPDATE.md) replaces the PS2 material direction with genuine high-resolution CC0 surfaces, mapped roughness/occlusion, warmer real fixture light, softer shadows, flame lanterns and a more detailed dark-iron weapon. Mobile selects smaller mipmapped maps while keeping the same surface response.

The [0.3.0 presentation overhaul](docs/PRESENTATION_OVERHAUL.md) adds an authored hearth title screen, separate armament preparation, 27 packed material sheets and distinct interior details for all eight floor themes. Decorations use at most four mesh batches per room and preserve interaction and movement space.

The [0.2.1 traversal and visual update](docs/PS2_UPDATE.md) fixes the reported ramp trap and dash overrun, adds a PS2-inspired painted stone/timber look and expands physical movement and stress coverage.

First-person gameplay is the default: full-height capsule movement, gravity, jumping, yaw-relative strafing, 3D aiming and swept projectile hits, a procedural held weapon, crosshair/hit confirmation and directional damage feedback. Full walls, ceilings, instanced vault ribs and beams give rooms an eye-level silhouette. Camera settings include FOV, mouse/touch sensitivity, invert Y and optional head bob (off by default). Existing weapons, relics, actives, bosses, paintings and secrets remain connected to the same run systems.

The [migration plan and implementation status](docs/FIRST_PERSON_UPDATE_PLAN.md) records the architecture and remaining device/balance gates. PowerVR uses the existing safe Compatibility policy. Baked GI and perspective water reflections remain gated; they are not enabled by this update. The old presentation is available to maintain regression coverage via `--isometric`.

## Development

```sh
# Import resources and check that scripts load.
godot --headless --editor --path . --import --quit

# Stateful regression checks with disposable user data.
./tools/test.sh

# Export every preset's resource pack and check the packaged catalog runs.
./tools/verify_pack.sh

# Opt-in OpenGL captures and pixel checks; requires a display (or Xvfb).
./tools/render_lighting.sh
./tools/render_ui.sh
./tools/render_stress.sh        # worst-case workload report
./tools/render_visibility.sh    # lit enemy bodies and non-stacking mist
./tools/render_mobile_startup.sh # PowerVR fallback startup and wet-room regression
./tools/render_fire_art.sh       # animated braziers and bundled painting viewer

# Verify the bundled high-resolution material derivatives offline.
python3 tools/import_dungeon_materials.py --check

# Optional authoring: refresh selected approved reproductions and provenance.
python3 tools/import_paintings.py --only mona_lisa --force
# Offline completeness, composition and SHA-256 checks (also run by CI).
python3 tools/import_paintings.py --check

# Rebuild the relic and weapon catalog after editing its authoring source.
python3 tools/make_content.py
```

Forty headless suites cover settings, the content catalog, multi-cell geometry and generation, items, furniture and secrets, pooled effects, the painting collection, gameplay, lighting, combat, the tower (climbs, themes, twists, hazards, the new foes and bosses, forged weapons and Death's bargain), secret codes, camera presentation, UI, title navigation, themed interiors, stylized lighting, dense room layouts, vertical traversal, reward transactions, physical doorways, SSAO/fullscreen, the stair cinematic, reversible corridor streaming, real overlapping storeys, live theme-material bindings, frame pacing, the spellbook, co-op, combinations, spells breaking props and the fairness and comfort pass (own fire, spawn grace, threat markers, aim assist, warps, volumes, keys and map travel). See [docs/TESTING.md](docs/TESTING.md) for what is verified and what still needs real devices.

| Location | Purpose |
| --- | --- |
| `scripts/main.gd` | Run flow, spawning, rooms, rewards and input |
| `scripts/first_person/` | Fixed-step player motor, camera/weapon rig, persistent ramp galleries and instanced vault architecture |
| `scripts/run.gd` | Run state, painting assignment and versioned local saves |
| `scripts/settings_service.gd` | Device settings: render scale, FPS, VSync, detail levels |
| `scripts/content.gd`, `content/*.json` | Typed, validated content families |
| `scripts/dungeon/` | Room geometry, floor generation, navigation, furnishing and batched themed interiors |
| `scripts/presentation/` | Authored hearth title room and armament preview |
| `assets/audio/impacts/` | Recorded CC0 impacts (Kenney's Impact Sounds) for breaking props and slamming doors; see its CREDITS.md |
| `assets/materials/pbr/` | Real 2K stone/wood, 1K mobile variants, physical surface maps and CC0 provenance |
| `scripts/items/`, `scripts/interactions/` | Pickups, drops, active items, bombs and the validated action handlers |
| `scripts/effects/effects_pool.gd`, `scripts/fx.gd` | Pooled, budgeted effects behind the `Effects` facade |
| `scripts/progression/` | Painting collection, library and wall views |
| `scripts/avatar.gd`, `enemy.gd`, `shot.gd` | Combat: the player, the foe base class and projectiles |
| `scripts/foes/` | Each floor theme's foes, fight scenery, the eight bosses and encounter rosters |
| `content/floors.json`, `docs/LORE.md` | Floor themes, climbs and twists, and the tower's story |
| `scripts/combat/residue.gd`, `floor_hazards.gd` | What lies on the floor (wax, ice, fire, moss, glass, water, ink, spores, steam) and each theme's pools, vents and pendulums |
| `scripts/items/forge.gd` | Weapons forged from a seed: pattern, element, traits, budget, name |
| `scripts/world.gd`, `geo.gd`, `shaders/` | Room views, lighting and shaders |
| `scripts/ui.gd`, `ui_surface.gd`, `ui_setting_row.gd` | Menus, HUD, touch controls, map, journal and painting viewer |
| `tools/make_content.py`, `assets/data.json` | Relic and weapon authoring and runtime catalog |
| `tools/import_paintings.py` | Authoring-only painting importer and provenance |
| `scripts/session.gd` | Offline command/snapshot boundary |

Font notices and licenses are in [THIRD_PARTY.md](THIRD_PARTY.md) and `assets/fonts/licenses/`; painting provenance is in [docs/PAINTING_CREDITS.md](docs/PAINTING_CREDITS.md). No Binding of Isaac art, audio or characters are included.

Map ink is drawn once per complete room silhouette, including concave rooms, with a continuous pencil trail and a bounded geometry cache shared by the minimap and full map. `tests/room_map_ink.gd` checks rotated footprints, empty notches and full-room coverage.
