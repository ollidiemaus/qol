# Minimap

Part of the [developer notes](../DEVELOPMENT.md); their rules for touching Blizzard frames apply here.

The square minimap's bronze border, `Media/MinimapSquareBorder.tga` (512×512), is Forever's own
round frame (`ui-hud-minimap-frame-c60-2x`, file 8026708 of build 1.60.1.70291) unwrapped onto a
square: each pixel of a band along the square's edges, with rounded corners, takes the ring's pixel
at the same distance from the map's edge, walking around the ring as it walks around the square. The
north triangle is left out and the two ends of the walk are cross-faded at the top. The texture
reaches 9 units past each edge of the 198-unit map. `Media/Zeppelin.tga` and `Media/Tram.tga`
(64×64) are drawn in the style and colors of the boat's atlas (`flightmasterferry`): gold rims, a
dark brown body darker towards the bottom, a black outline. The client has no zeppelin or tram of
that kind. All three were made with small numpy scripts, not kept in the repository.

The square minimap replaces the minimap's mask and hides the round frame textures
(`MinimapCompassTexture` and its underlay). Forever's minimap code (`Blizzard_Minimap/Camelot/Minimap.lua`)
sets its round mask again when `rotateMinimap` changes, so a `CVAR_UPDATE` for it applies the square
mask again; the hybrid minimap has a mask of its own (`HybridMinimap.CircleMask`). `GetMinimapShape`
is set on `ADDON_LOADED`, not with the rest of the layout: LibDBIcon places its buttons on
`PLAYER_LOGIN` by what it answers then, and `ns.Later` runs a frame later, which would put them on the
circle after every reload. It is only a global of ours, so it needs no `ns.Later`. The zone text is
the game's own `MinimapCluster.ZoneTextButton`, moved: it keeps its tooltip and click. Its frame
goes to the hidden holder when it moves, or at its default spot when the player asks: before
Forever 1.60.1 the separate `MinimapCluster.BorderTop`, since then the button's own `StateTexture`
and `AddTexture` (the mouse-over glow, which the game shows with `SetShown` on every button state
change, so `Hide()` wouldn't hold). Only the textures are reparented; the button is untouched. The clock,
addon compartment, tracking button, day and night icon and mail icon are moved the same way, into a row above
or below a frame of ours around what is drawn of the minimap (the square and its border, or the
round frame with its north triangle). The tracking button, the day and night icon and the mail icon can
also go inside the map, anchored to its center: on a round map along the diagonal, clear of the round frame
(which covers about 7% of the radius). Inside the map they're raised above its frame level (the
cluster's buttons sit below the map) and get their level back when they leave. The zone text takes
the same position values but only the middle ones (`centerOnly`: a long name has no room at the
sides of a row or in a corner); saved data version 2 renamed its old `above`/`below` to
`top`/`bottom`. Inside the map it gets a width as in a row: on a square map the map's width less
the inside gap at both sides; on a round map the circle's width (inside the part the round frame
covers) at the spot's outer edge. At the very top of Forever's round map (198 across) that is only
about 54 units, too narrow for most names, so where it is less than 60% of the map's width
(`ROUND_ZONE_WIDTH`) the spot moves in until the circle is that wide, about 20 units below the
round frame; the other elements of the spot move with it. Hidden sends the button to the hidden
holder: on Forever the clock, the calendar, the mail icon and the instance difficulty are
children of `MinimapCluster`, only anchored to the button (`GameTimeFrameTemplate.xml`,
`MinimapIndicatorFrameTemplate.xml`, `Blizzard_TimeManager.xml`), so they keep showing. The header
bar goes whenever the zone text isn't at its default spot. The coordinates and the calendar button
have only two positions, Default and Hidden (`AT_GAME_SPOT`): they don't move into the rows, but are hidden
the same way as the others, so the settings have one place to hide each element. Saved data version
3 turned their old Hide checkboxes (`hideMinimapCoords`, `hideMinimapCalendar`) into Hidden. Positions are worked
out in screen units, since Edit Mode scales the minimap but not its header. Forever's skin sets the
day and night icon's center again whenever the minimap's scale is set; `Minimap.OnScaleUpdated` lays
it out again after that. The clock's text (`TimeManagerClockTicker`) and the coordinates'
(`PlayerCoords.CoordText`) keep their color once set; the zone text is colored again by the game on
every zone change, so the class color is put back on the zone events. A font size sets the text's
own font file and flags at the new size (`SetFont`); the game never sets these fonts itself. Set to
the game's size again, the text gets the game's font back with `SetFont` too, then its font object:
after `SetFont` the text still has that font object, and the client ignores a `SetFontObject` with
the one a text already has, so that alone left the larger font until a `/reload` (seen in game
2026-10-12; the stubs' `SetFontObject` does the same). A larger font makes the clock's button
wider and higher and the zone text's button and font string higher (`MinimapZoneText` has a height
of 12 and shows nothing of a line that doesn't fit), by the ratio to the game's size; a smaller one
leaves them as they are. The coordinates' text fills its frame, so their frame grows the same way.
The sizes are set before the positions, which go by the buttons' sizes.

Classic Era (1.15) has the same minimap with other names (`Blizzard_Minimap/Classic/Minimap.xml`),
so a few frames have a Classic Era path. Each asks the client for the frame, not which client it is:
- The round border is `MinimapBorder`, a texture on `MinimapBackdrop`; there is no compass
  underlay, and `MinimapCompassTexture` is the compass ring the game shows only while the map
  rotates. The square shape hides all three that exist.
- The tracking button is `MiniMapTracking` on `MinimapBackdrop` (`MinimapTracking_Simple.xml`), not
  `MinimapCluster.Tracking`. The game shows it only while something is tracked; the layout moves it
  the same either way.
- There is no calendar (no `ToggleCalendar`, which Forever's calendar bootstrap defines at startup):
  `GameTimeFrame` is the time of day icon on the round border (`GameTime_NoCalendar.xml`), not the
  calendar button. So without `ToggleCalendar` the day and night option moves `GameTimeFrame` (where
  the cluster has no `DielFrame`), and the calendar's line is left out of the settings, or its
  Hidden would hide the icon.
- The map is 140 across, not 198. The rows' distances from the round frame (`EDGES.round`) and the
  inside spots' cover of the round frame (`ROUND_COVER`) keep Forever's numbers until they're checked
  in game.
The zone text, the clock, the class colors, the font sizes and the FPS and ping text use the same
frames as Forever.

The FPS and ping text is a frame of ours (a child of `MinimapCluster`, like the clock) that the rows
place like any other element. The game has no place for it, so it has no "Default" position (an
unknown or inside value hides it), and it's only made the first time it has a row. It shows
`GetFramerate()` and the higher of `GetNetStats()`'s home and world latency, as the game's own latency
meter on the micro menu does. One `C_Timer.NewTicker(1)` updates it while it has a row and cancels itself
once it hasn't; no OnUpdate of ours runs every frame for it. The frame keeps the width of a reading of
999 and 999 and is as high as the clock's button, so its row never moves as the numbers change; the
text is anchored to the side of its spot (left, right or center), so it keeps to the minimap's edge or
to its neighbor. Its class color goes through the same code as the clock's, applied once more when the
frame is made, in case the colors ran before it was there. The Show choice (both, FPS or ping) has a
format string each; the frame is measured again from a three-digit reading of the chosen format when
the choice changes. With a font size of ours the text is measured at that size, so the width is
divided back to the game's size for `gameFonts`, from which the sizes grow it. Its font size goes
through the clock's code too: the frame grows both ways with a larger font, and Default gives the text the clock's font object
(`WhiteNormalNumberFont`) back. The sizes are applied before the positions, so the frame is made there
when it gets a row and has its size before it's first placed.

## The mail icon

It shows only while there is unread mail, and the settings don't change that. What the layout moves:
- Forever and Retail: the cluster's `IndicatorFrame`, not its `MailFrame`. On every
  `UPDATE_PENDING_MAIL` the mail frame calls `Layout()` on its parent, the box, which anchors the mail
  frame inside it again. The box's size is fixed (`fixedWidth`, `fixedHeight`: 32×24 on Forever, 20×15
  on Retail), so its room doesn't depend on mail.
- Classic Era: the global `MiniMapMailFrame` (33×33, a child of `Minimap`).

Hidden sends that frame to the hidden holder, except on Retail (the box has a `CraftingOrderFrame`),
where the crafting orders icon in the same box has to stay. There only the mail frame goes: alpha 0
and no mouse (the element's `hiddenPart`). It can't be reparented, as its parent has to have `Layout()`,
which the holder hasn't. The game sets neither the frame's alpha nor its mouse; its animations fade
textures in it. The box is at the game's own place meanwhile. With both icons showing, Retail's may
overlap a neighbor, as the box's width stays 20. No mail event, hook or timer is involved. The
element is last in `ELEMENTS`, so its empty place is at the inner side of its spot.

## Offsets

An offset is a shift of one element in screen units (`x / GetEffectiveScale()`), so a scaled minimap
doesn't change it. The rows and the spots inside the map work out places and widths without it and add
it only in `placeItem`: neighbors and the coordinates under a row don't move. The coordinates have no
element entry (their Position is only Default or Hidden); their offset goes on the row's anchor or on
the game's.

At the game's own place the game's saved anchors are shifted (`shift`, through `ns.Later` like all the
layout). With an offset of 0 a frame we don't hold isn't touched at all, and the offset keys count
towards `layoutActive` only when they aren't 0, as they're compared with their defaults.

Some elements hold other frames up, so there the offset moves what's inside the frame (`parts`):
- The zone text's button: on Forever the clock, the calendar, the mail icon (and through the
  calendar the compartment) and the instance difficulty hang on it (`GameTimeFrameTemplate.xml`,
  `MinimapIndicatorFrameTemplate.xml`, `Blizzard_TimeManager.xml`), so only `MinimapZoneText` moves
  and the button with its hover area stays. In a row the whole button moves. Classic Era and Retail get
  the same, for one way of working.
- `MinimapCluster.Tracking`: Retail's indicator frame anchors to it (`Minimap.xml`), so
  `Tracking.Button` and `Tracking.Background` move. Forever's template anchors the indicator to the
  zone text's button, but its source still has `MiniMapIndicatorFrame_UpdatePosition`, which anchors
  to `Tracking`; it gets the same path. `Background` has no anchors in the XML, which we take as
  filling its parent (to check in game). Classic Era's `MiniMapTracking` has nothing on it and moves
  whole.
Checked in Forever's, Retail's and Classic Era's UI source: nothing anchors to the clock, the
compartment, the day and night icon, the mail icon or the coordinates.

Edit Mode's "Header underneath" anchors the zone text, the compartment and the mail icon's box anew,
and Forever's skin the day and night icon on every minimap scale. A layout runs after leaving Edit Mode and on
`EDIT_MODE_LAYOUTS_UPDATED`, for a layout that changes outside it; inside Edit Mode the offset waits
for the exit. `originals` holds the game's anchors and `placed` what
the last layout left: anchors that aren't `placed` are the game's new ones (`followGame`) and become
the originals, also with the offset back at 0 or for a frame in a row.

## The page

The page has the Shape section (square, border) and below it a table of the elements, one line each:
`Element | Position | Font size | Class color | Offset X | Y` (see the settings window notes for
tables). A line has the cells its element has: the compartment, the tracking button, the
day and night icon and the mail icon no font size or class color, the calendar button only a Position. Hidden is set only
through Position, and a hidden element's other cells hide with it (there's nothing to size, color
or shift). Two extra lines, indented below their element, are there only while they apply: the zone
text's Hide its frame while it's at its default spot, and FPS and ping's Show while it isn't
hidden. The table keeps room for every line, so the page doesn't move when one comes or goes; on
Forever it is the page's tallest state that has to fit the 600.

## Addon bar

`Features/AddonBar.lua` holds the addon buttons in a bar of ours on `UIParent`: LibDBIcon-1.0's
buttons, and the ones addons make on their own minimap (Zygor's, CheapUpgrades', OpenMap's).

It finds the library through `LibStub("LibDBIcon-1.0", true)` at login, or on a later
`ADDON_LOADED` while no addon has loaded it yet; QoL ships no library. It takes the buttons in
`GetButtonList()` and registers for `LibDBIcon_IconCreated` (through the library's CallbackHandler,
which a newer copy of the library keeps) for the ones made later.

The others it finds among `Minimap:GetChildren()`: a named frame whose `GetObjectType()` is
`Button`, at most 40 units each way, not named `LibDBIcon10_*` (those come through the library), not
on the feature's `DENYLIST` of name patterns, and whose global `issecurevariable(name)` says another
addon set. Secure means the game's own frame (its XML and Lua run untainted); taint `QoL` is ours.
That taint is also the owning addon's folder, so the label (shown on the page and sorted by) is its
TOC `Title` without colour codes, else the frame's name. The key in `QoLDB.addonBarKept` is the
frame's name, so the table needs no migration. Unnamed frames are left out: nothing would key them.
Zygor's waypoint markers (`ZGVMarker<n>Mini`, 20×20 Buttons from
`ZygorGuidesViewerPointerMinimapMarker`) pass the rule, so they are the denylist's first entry; its
arrow is a `Model` and the arrow's frame a `Frame`, so they don't. HereBeDragons' pins are unnamed.

There is no event for "an addon made a frame", and nothing runs every frame, so the minimap is
looked at when the feature starts at login, on the next frame (handlers of `PLAYER_LOGIN` that run
after ours: CheapUpgrades makes its button there), 2 seconds later, and on the frame after each
`ADDON_LOADED` (after the loaded addon's own handler; several in one frame make one look). A button
made at any other time is taken at the next `/reload`. A look skips the frames it already knows (held,
or kept on the minimap), so it takes none twice and doesn't record a button's anchors again.

These are other addons' frames, not Blizzard's, and none of them is protected, so the taint rules
don't apply and nothing waits for combat: everything runs at once. The library places its buttons
on the minimap with a local `updatePosition` (from `Show`, `Refresh`, `SetButtonToPosition`, its
radius and its `PLAYER_LOGIN` handler), which can't be hooked and is redone by every version of the
library, so the bar hooks each held button's `SetPoint` instead (`hooksecurefunc`, once per button):
when the library anchors a held button, the bar lays itself out again, which puts the button back
in its place. The bar's own anchoring sets a flag the hook ignores. Hooks on the button's `Show`,
`Hide` and `SetShown` lay it out again when an addon shows or hides its button (the library's
`Show`, `Hide` and `Refresh`, or the addon's own calls); a hidden button takes no place, and with
none shown the bar hides. Not `OnShow` and `OnHide`: they don't run while the bar is hidden, so the
only button shown again (`Refresh` places it before it shows it) would leave the bar hidden; the
stubs' `SetShown` doesn't run them under a hidden parent either. Every hook does nothing once the
button isn't held.

A held button's drag is turned off with `RegisterForDrag()` and turned on again with
`RegisterForDrag("LeftButton")`, the library's own registration, when it is given back. The library's
`Lock` would do it too, but it writes `db.lock` into the addon's saved data. Giving a button back
(the switch off, or In bar unticked) reparents it to the parent it had, puts back the frame level it
had (a new parent can change it; the library set its own), and calls the library's
`Refresh(name)`, which places it from the addon's `db.minimapPos` and shows or hides it by
`db.hide`, as the addon alone would; on the square minimap it then follows `GetMinimapShape`. A
button made without the library has nothing that places it again, so its points (`GetPoint` for each
of `GetNumPoints()`) are recorded when it is first taken and set again when it is given back:
CheapUpgrades' anchor comes from its saved angle, and Zygor's (movable, dragged with `StartMoving`)
from the game's layout cache, so the anchor it had is where its addon had it. Its drag is registered
again with `"LeftButton"`, which is what Zygor's and CheapUpgrades' register. A button its addon
drags with `StartMoving` (Zygor's) is user-placed, and the game's layout cache saves a user-placed
frame's spot at logout and puts it there at the next login; held, that spot would be the bar's. So
a held one is made not user-placed (`SetUserPlaced(false)`) and user-placed again when given back.
The cost: a /reload or logout while it is held drops the cache's entry, so given back after that it
returns to its addon's own anchor on the minimap (Zygor's XML one), not where the player dragged it.
Two more limits: the anchors are recorded once, so an addon that moves its button while it is held
(a SetPoint the hook lays out again) gets the anchors from when it was taken, not its newest; and
none of this is in the stubs' layout cache, which they don't have: check Zygor's spot in game.

The bronze border is `Media/MinimapSquareBorder.tga` cut into nine pieces: its outer 48 of 512
pixels hold the band and its rounded corners, drawn 16 units wide, so the band keeps its width
whatever the bar's size. It ships with QoL, so every client has it; Forever's own metal frame
atlases (`UI-Frame-Metal-*`, which Forever draws in bronze) would look different, or not exist, on
the other clients. The fades are an
`Alpha` animation of the bar (0.15 s in, 0.3 s out); a leave starts one `C_Timer.After(1)` that
checks `bar:IsMouseOver()` (true over a held button too, since it's the bar's child) and does
nothing when the mouse came back in between. The bar takes only the mouse's motion
(`SetMouseMotionEnabled`), so clicks go through it. While unlocked, a handle frame in `HIGH` strata
covers the bar and its buttons and takes the drag; the place saved is the bar's top-left corner as
an offset from `UIParent`'s middle, so the bar grows right and down. Unset, it sits 24 units below
the minimap's bottom-left corner, clear of a row of minimap elements there. Its numbers (the
gap, the padding, the band's width, the fades) are to be checked in game on Forever. So are two
things the stubs don't model: in the bar, a button is drawn at `UIParent`'s scale, not the
minimap's (larger or smaller where Edit Mode scales the minimap); and a button whose addon turned
on the library's own show-on-mouse-over (`ShowOnEnter`) is at alpha 0 until the mouse is on the
button itself, since the library shows those buttons on the minimap's `OnEnter`.

The bar is placed with the reminder row's mover, `Core/Mover.lua` (`dev/bars-and-frames.md`): the
drag saved as a rounded offset from `UIParent`'s middle, Reset clearing it, and locking when the
settings window closes. The bar gives it a handle to drag (the highlight on top of the buttons,
which take the mouse themselves) and `point = "TOPLEFT"`, so its top-left corner is what's saved.

The settings are a page of their own after the Minimap page: the section and a list of a line per
button don't fit below the minimap's table in the 600 (the Minimap page alone would be 678 high).
The list's lines are made as buttons appear and reused, like the Junk list's; the page has room for
about a dozen before it would scroll.
