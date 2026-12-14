# Smart Tile Draw

Editor-only tool that paints a `TileMapLayer` from a weighted **pool** of tiles
and meta tiles, and never draws over or under a tile that's already there.

- Nothing is ever replaced. Only the right mouse button, or the **Eraser**, takes
  tiles out.
- A meta tile is placed whole or not at all, never cut off and never overlapping
  anything.
- At each cell, the picked entry is tried at every position that still covers the
  cell before another entry is tried, so the pool's randomness holds up near
  walls and in tight corners.

## Setup

1. Enable **Smart Tile Draw** in *Project -> Project Settings -> Plugins*.
2. Select any `TileMapLayer`. A **Smart Draw** strip appears in the 2D viewport
   toolbar.
3. Flip it on. The **Smart Draw** tab opens in the bottom panel, in front of the
   *TileMap* tab. Pick what to draw there, then draw in the viewport.

Smart Draw only draws while its tab is showing, the same rule the *TileMap* tab
follows, so the two never paint at once. Clicking the *TileMap* tab hands the
viewport back to Godot's own tools, and clicking **Smart Draw** takes it again.

Smart Draw and **Rect Paint** (`addons/rect_tile_painter`) share the viewport:
switching one on switches the other off.

Only the layer you're painting counts. Tiles on other layers never block it.

## Drawing

| Input | Does |
| --- | --- |
| LMB | Draws from the pool in the current mode |
| RMB, or LMB with **Eraser** on | Erases in the current mode |
| `D` `L` `R` `B` | Paint, Line, Rect, Fill (the *TileMap* tab's letters) |
| `E` | Toggles the Eraser |
| `Shift`+drag in Paint | Draws a line; `Ctrl+Shift`+drag draws a rectangle |
| `Esc`, or the other mouse button mid-drag | Cancels the drag and puts the layer back |
| `Ctrl+Z` | Undoes a whole stroke as one action |

- **Paint**: every cell you drag over gets something from the pool. A meta tile
  may stick out past the stroke to fit whole.
- **Line**: drag a straight line. A meta tile may stick out past it to fit whole.
- **Rect**: drag a rectangle and fill it. Nothing is placed outside it.
- **Fill**: click to fill the empty area joined to that cell. The area stays
  inside the rectangle spanning every tile layer in the scene, so a click
  outside a room can't run off forever. An area over 40,000 cells is refused.

Line and Rect redraw from the layer as it was when the drag began, with the same
random seed, so pulling one back gives back what it covered and the tiles don't
reshuffle while you drag.

## How a cell is filled

Each cell gets one entry from the pool, picked at random by weight. The entry is
tried at every position that still covers the cell, top-left first, so a row of
2x2s comes out aligned and only slides left or up when something is in the way.
Only when it fits nowhere around the cell is another entry picked, from the ones
not yet tried.

With only a 2x2 in the pool, a line five cells long gives three whole 2x2s; the
last one sticks out past the line. Drawn one row above a ceiling, the 2x2 slides
up to sit on it instead of giving up.

Big entries come up as often as their weights say wherever there's room for
them, and small ones fill the gaps.

## Erasing

Erasing takes out whole tiles:

- A big atlas tile goes when you erase any cell its texture covers.
- A meta tile goes all at once when every one of its parts is still there in
  place. Bigger meta tiles are matched first. Otherwise only the tile you erased
  goes.
- **Fill** with the right button empties the joined area made of the pool's
  tiles, so a random fill comes back out in one click. If the clicked tile isn't
  in the pool, it empties the joined area of that one tile instead.

## The Smart Draw tab

**Add to pool**, in the tab's bar, decides whether picking something adds it to
the pool or replaces the pool with it:

| | Off | On |
| --- | --- | --- |
| Click a tile or meta tile | It becomes the whole pool | It joins the pool, or comes back out if it's already in |
| Drag a box over tiles | They become the whole pool | They all join the pool |
| Capture | The new meta tile becomes the pool | The new meta tile joins the pool |

Holding `Ctrl` does the other one for that click. The hint under the palette
always says what a click will do, and the switch is remembered between sessions.

### Tiles

The palette shows one atlas at a time; the dropdown picks which.

- Click a tile, or drag a box over several, to pick them.
- `Ctrl`+wheel, or the **-** / **+** buttons, zoom.

Pool tiles are highlighted. Big atlas tiles are outlined at their full size, and
animated tiles carry an orange flag in their corner.

### Meta Tiles

Meta tiles are the TileSet's own **patterns**, the same list as the *TileMap*
tab's *Patterns*, so anything made in either shows in both.

- Click a meta tile to pick it.
- **Capture**: click it, then drag over tiles painted in the viewport. Every tile
  in the box becomes a new meta tile, which goes into the pool. Paint the parts
  where they belong first, with any tool.
- **Delete** removes the last meta tile you clicked from the TileSet.
- `Ctrl`+wheel resizes the thumbnails, and hovering one lists its parts.

Capture, Delete and **Make Meta Tile** are all undoable.

### The pool

Each row is one entry: a thumbnail, its name, its **weight** and a remove button.

- A weight of 2 comes up twice as often as 1. A weight of 0 is never placed, but
  still counts as part of the pool for erasing with Fill.
- A single tile starts at its *Probability* from the TileSet. A meta tile starts
  at 1.
- **Make Meta Tile** joins two or more single tiles from one atlas into a new
  meta tile, laid out as they sit in the atlas. The new meta tile takes their
  place in the pool, whatever **Add to pool** is set to.
- **Clear** empties the pool.
- The **Saved pools** dropdown keeps named pools per TileSet: **+** saves the
  current one, **-** deletes the selected one. They're stored in
  `smart_pools.cfg` next to this file.

The current pool is remembered per TileSet between sessions, in the editor's own
project metadata rather than the repo.

## Meta tiles

A meta tile is a set of parts, each a tile at an offset. Unlike a big atlas tile:

- Its parts needn't sit side by side in the atlas.
- Each part keeps its own animation, so a 2x1 can animate just one half.
- The layer stores every cell, so other tools and scripts see what's there.

Pool entries are copies of the meta tile, so deleting or reordering the TileSet's
patterns never changes a pool you've saved.

**Big atlas tiles** (*Size in Atlas* above 1x1) still work. Smart Draw treats
every cell their texture covers as taken, wherever their texture origin puts it.
For new art, prefer meta tiles.

## When the atlas changes under a meta tile

- A meta tile can hold cells under one of its own big tiles that name atlas cells
  which are only part of that big tile, usually left over from before the tiles
  were merged into it. Those draw nothing, so Smart Draw leaves them out, and the
  meta tile's tooltip marks them *(under a big tile, left out)*.
- A meta tile with a part whose tile isn't in the atlas anymore, such as one
  made before tiles were merged into a big tile or turned into animation frames,
  is marked red with *missing tiles* and can't be drawn. Its tooltip marks the
  missing parts *(no such tile)*. Delete it and Capture it again. A pool entry
  in the same state is marked *(missing tiles)* and skipped.
- A layer cell naming a tile the atlas doesn't have draws nothing. Smart Draw
  still treats it as taken, since an atlas that failed to load would make every
  cell look like that. The exception is a cell under a big tile, which belongs to
  that big tile and is erased with it.

## Files

| File | What it holds |
| --- | --- |
| `smart_tile_draw.gd` | The plugin: input, strokes, undo, Capture |
| `smart_placer.gd` | The placement, fill and erase rules, with no editor code so they can be tested headless |
| `smart_entry.gd` | One pool entry: its parts and weight |
| `smart_tiles.gd` | What a tile covers on a layer, and drawing tiles into the UI |
| `smart_draw_toolbar.gd` | The viewport toolbar strip |
| `smart_dock_panel.gd` | The Smart Draw tab |
| `smart_atlas_view.gd`, `smart_meta_view.gd`, `smart_entry_thumb.gd` | The palette, the meta tile list and the pool's thumbnails |
| `smart_pools.cfg` | Saved pools, created on first save |
