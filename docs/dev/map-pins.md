# World map pins

Part of the [developer notes](../DEVELOPMENT.md); their rules for touching Blizzard frames apply here.

The world map pins are buttons on a frame of our own on the map's canvas, not pins from the map's
pools. Their places are zone coordinates in percent (as `/way` reads them), from Forever's tables;
the continent maps get them through `C_Map.GetMapRectOnMap`. Names come from `C_Map.GetAreaInfo`, so
they're in the player's language. Forever's UiMap IDs (1411 and up) don't exist on retail, so there
`MapPins.IsAvailable()` is false: the settings leave the World map page out and the map is never
touched.

Classic Era (1.15) has the same UiMap IDs for its zones, so the pins show there too, with a path of
their own for the places where its world differs from Forever's. `MapPins.World()` tells the two
apart by asking for Forever's Zephras Isle map (2521), not the build: a pin marked `world =
"forever"` (the Southshore stop, Stormwind Harbor, the Riverglades boat, the Zephras Isle airships,
Forever's own dungeons) is left out on Classic Era, and one marked `world = "classicEra"` (its
direct Menethil Harbor–Auberdine boat) on Forever. Classic Era's Stormwind City and Eastern Plaguelands maps cover another part of
the world than Forever's (Forever's Stormwind takes in the harbor), so the Stockade, the Deeprun
Tram, Stratholme and Naxxramas carry a `classicEra = { x, y }` place, converted through both
clients' zone rects; the continent pins follow from it, since `GetMapRectOnMap` gives Classic
Era's own rects. Classic Era has no `flightmasterferry` atlas, so the boat style names an
`orAtlas`, the garrison's `Ships_CargoShip-Map`, used where `C_Texture.GetAtlasInfo` doesn't know
the first.

Forever's own dungeons have no entrance in the client's tables: Map.db2 has no corpse position for
them and no area trigger leads in. Their places are OpenMap's (v0.8.7, `Data/Forever/Places.lua`,
MIT), set by hand on the zone maps where players found the entrances. When a new build gives them a
corpse position, take that instead, as for the old dungeons.

## The navigation marker

The World map page's last row is the game's `showInGameNavigation` CVar, written through
`ns.HiddenSettings` as the Group Frames page's game buffs checkbox is
([`group-frames.md`](group-frames.md)): QoL keeps no copy and writes it only on a click, and nothing of
ours touches the game's marker frame. It has no reset, as it's the game's setting and not one of the
map pins', so the page's Defaults button leaves it alone.

The row is on Forever only (`ns.IsForever()`, and the client knows the CVar). Retail's options have
the checkbox, and Classic Era's UI code offers one wherever its client has the setting; as Classic Era has
the World map page too, the page being there isn't enough. It isn't in `HiddenSettings.SETTINGS`: that
table is the Graphics & Camera page and `/qol probe`.
