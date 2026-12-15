# Rect Tile Painter

Editor-only tool for drawing rooms and halls on a `TileMapLayer` without
round-tripping through the TileSet palette. Drag out a room or lay a path, and
every cell gets the right corner, edge, step or fill piece from what it is joined
to. The drag draws live, so what you see while dragging is what you get.

The model is ported from the InteractivePortfolio Map Painter: a drawing is a set
of cells plus the borders between them, and each border is a wall, a door or open
floor. The borders are read back off the pieces already on the layer, so the
`TileMapLayer` is the only place a drawing lives. Work from earlier sessions,
including tiles placed by hand, joins up with new strokes.

## Setup

1. Enable **Rect Tile Painter** in *Project -> Project Settings -> Plugins*.
2. Select any `TileMapLayer` in the scene tree. A **Rect Paint** strip appears in
   the 2D viewport toolbar.
3. Flip the toggle on and set **Src** (the atlas source id), **Region** (the atlas
   X/Y of the *top-left* tile of your block) and the region's size (see below).

The region is remembered per **TileSet**, not per node: configure it once and
every layer using that tileset picks it up. Swapping the selected layer's TileSet
in the Inspector loads the new TileSet's region straight away. Settings live in
`tileset_regions.cfg` next to this file.

Toggle **Rect Paint** off and the layer edits exactly as it normally does. The
plugin stops touching viewport input, and the rest of the strip collapses so it
doesn't stretch the viewport. Your settings are kept.

Rect Paint and **Smart Draw** (`addons/smart_tile_draw`) share the viewport.
Switching one on switches the other off, so they never both act on one drag.

> **If dragging does nothing:** collapse the *TileMap* bottom panel, or switch the
> bottom panel to another tab. While that panel shows with a paint tool selected,
> Godot's built-in tile editor claims viewport clicks before any plugin sees them.

## Drawing

| Input | Does |
| --- | --- |
| LMB drag | Draws the current shape, **Rect** or **Path** |
| RMB drag | Erases the current shape |
| `Shift` held when the drag starts | Uses the other shape for this one drag |
| `Esc`, or the other mouse button mid-drag | Cancels the drag and puts the layer back |
| `Ctrl+Z` | Undoes a whole drag as one action |

- **Rect** drags out a rectangle as one room. A one-wide rectangle is a hall.
- **Path** lays a one-wide path through every tile you drag over. Dragging back
  along it shortens it.

In Soft, the drag label in the viewport shows `+` while drawing and `-` while
erasing.

## Soft, Hard and Blind

The **Soft / Hard / Blind** buttons decide what a stroke joins up with.

- **Soft** merges every stroke into the region's tiles it touches. Overlapping or
  touching drags come out as one shape with as few walls as possible. It never
  places a tile you didn't drag over; it only changes the pieces around the
  stroke so the walls between the joined parts go away.
- **Hard** lays rooms and halls out exactly as drawn. Cells only join where a
  stroke crosses between them. A rectangle is one room, and a room drawn right
  beside another keeps both walls. A path is a hall that joins a room only where
  it crosses into it.
- **Blind** draws every stroke as a shape of its own, as if nothing else were on
  the layer. Whatever it overlaps is replaced by its own complete shape, walls
  all round, and no tile outside the drag changes. It's the way to put a block
  inside a room, or overlap two shapes without merging them. A Blind path is a
  hall of its own, drawn over whatever it crosses.

Drawing replaces whatever is under the stroke in every mode. Erasing differs:

- **Soft** only takes the region's own tiles out, leaving any other tile alone,
  and walls off what's left.
- **Hard** clears everything under the drag and walls off what's left.
- **Blind** clears everything under the drag and leaves the tiles around it as
  they were, so a shape you cut into keeps its open sides.

Later strokes read a Blind shape like any other: its walls stay walls. A piece
Blind left open toward it closes up the next time a Soft or Hard stroke within
two cells redraws it.

A cell belongs to the region when its source id matches and its atlas coord is
one of the region's pieces. Any other tile is never joined to or redrawn, except
where a stroke covers it.

## Region sizes

Each region declares how much of the layout its art has drawn:

| Size | Adds | Pieces |
| --- | --- | --- |
| `4x4` | Corners, edges, fill, columns, bars and the single | 16 |
| `8x6` | Inner corners, double inner corners, small corners, tees, steps, step corners and the small cross | 47 |
| `11x6` | The 8 thick steps | 55 |

Pieces outside the region's size are never read or painted, because most sheets
keep other art beside their 4x4 block. Where such a piece belongs, its fallback
inside the size is drawn instead (see below). The size is saved with the region
and in presets. A region saved before sizes existed reads as `8x6`.

## The layout

Every coordinate is *relative* to the region origin, so the same table works for
any tileset that arranges its block the same way.
`DebugRectText/Debug TerrainGen.png` is the reference sheet: **red = big-block
walls** (4px), **yellow = small-block walls** (2px, anything one tile wide or
tall), **green = the lone 1x1**, **blue = the inside of the shape**.

```
        x=0        x=1        x=2         x=3         x=4        x=5         x=6         x=7          x=8           x=9           x=10
 y=0  Col Top    Corner TL  Edge Top    Corner TR   Inner BR   Inner BL    Step L-T    Step R-T
 y=1  Col Mid    Edge Left  Fill        Edge Right  Inner TR   Inner TL    Step L-B    Step R-B
 y=2  Col Bot    Corner BL  Edge Bottom Corner BR   Small TL   Small TR    Step T-L    Step T-R
 y=3  Single     Bar Left   Bar Mid     Bar Right   Small BL   Small BR    Step B-L    Step B-R     Thk Step R-B  Thk Step L-B
 y=4  Big Tee T  Big Tee B  Small Tee R Small Tee L Dbl TL-BR  StepCnr TL  StepCnr TR  Small Cross  Thk Step L-T  Thk Step R-T
 y=5  Big Tee L  Big Tee R  Small Tee T Small Tee B Dbl TR-BL  StepCnr BL  StepCnr BR  Thk Step T-R Thk Step B-L  Thk Step B-R  Thk Step T-L
```

Pieces the sheet draws as a bare corner nub straddling a 2x2 of tiles are four
orientations of one piece, one per tile. The nub sits in the corner of the tile
it belongs to.

- **Inner corner**: a cell open on all four sides but missing one *diagonal*.
  Named for the corner the nub sits in, which faces the hole.
- **Double inner corner**: the same, with *both* diagonals of one axis missing,
  as inside a filled hashtag. `Top Left Bottom Right` is the `\` pair.
- **Small corner**: a one-wide run turning 90 degrees. `Top Left` means the
  walls are on the top and left.
- **Big tee**: a big block's edge cell with a one-wide arm leaving it, named for
  where the arm points.
- **Small tee**: three one-wide runs meeting, named for the odd arm out.
- **Step**: a big block's edge cell whose neighbour along the edge is a one-wide
  arm leaving flush with the edge, so the wall jogs from 4px down to 2px. Named
  `Step <wall side> <arm side>`.
- **Thick step**: the same shape, where the neighbour along the edge belongs to
  another big block instead of a one-wide arm, so the wall that ends there is a
  4px one. This is the inside of a staircase: two blocks overlapping by one row
  or column. These are the 8 pieces the `11x6` size adds.
- **Step corner**: a block corner with an arm leaving both of its open sides.
  Named for which corner of the block it is. Three nubs; the inside corner stays
  open.

`rect_tile_layout.gd` holds all of it. `NAME_TO_TILE` maps each name to its
coordinate. If your art puts a piece somewhere else, change that one `Vector2i`;
nothing else in the plugin hardcodes a position. `SHAPES` holds what each piece
looks like as a 3x3 picture, which is how a piece is picked for a cell and how
borders are read back off a placed piece.

## Which piece goes where

A cell's piece follows from its 3x3 neighbourhood. A side counts as floor when
the neighbour there is in the region and the border between them isn't a wall. A
corner counts as floor only when all four borders meeting at it are open. A cell
with any open corner is part of a big block and wears 4px walls; otherwise it is
part of a one-wide run and wears 2px walls.

Rooms open every border inside them, so a room at least two tiles across both ways
is thick throughout. A Hard or Blind path joins
its cells with doors, which open the sides but never the corners, so a path
always reads as a one-wide hall even where it runs beside itself. A step looks at
the cell its arm points to and becomes a thick step when that cell is thick.

Each drag redraws two cells beyond the stroke (`RectGrid.REDRAW_MARGIN`), since a
changed border reshapes the cells sharing its corners, and a step looks one cell
further still.

## Missing pieces and fallbacks

The painter never trusts a coordinate blindly. For every cell it walks the
piece's `FALLBACK` chain and uses the first piece the atlas **actually has a tile
for**. A sheet that hasn't been drawn out yet degrades to the nearest piece
instead of leaving holes:

- **Thick steps** fall back to their thin step: a 2px seam instead of a 4px one.
- **Steps** fall back to the plain `Edge`: a seam where the wall thickness
  changes, never a wrong shape.
- **Step corners**, **inner corners**, **big tees** and the **small cross** fall
  back to `Fill`, which keeps every open side open. The plain corner would wall
  the arms off.
- **Double inner corners** fall back to one of their two inner corners.
- **Small corners** and **small tees** fall back to the big corner or edge with
  the same walls.

**Every substitution is reported.** The status text turns orange with a count,
and the Output panel names the piece, the coord it wanted and what it drew. A
silent fallback is indistinguishable from the tool picking the wrong piece.

Stand-ins for pieces outside the region's size get a quieter note instead: the
status says how many the stroke drew, as in `4x4 region: 4 pieces drawn as
stand-ins`, and hovering it lists them. On a `4x4` sheet that is expected, since
a hall turning a corner can only get the plain corner. It is also exactly what a
region saved with too small a size looks like, so check the size if the note
shows up on a sheet that has the bigger pieces.

A tile has to *exist in the atlas source*, not merely have pixels under it. Art
drawn into the sheet after the tileset was set up is invisible to the painter
until you create those tiles too.

## The (i) popover

Hovering the **(i)** beside the size pops a read-only preview of exactly what the
painter reads: the region's real pixels on the region's own grid, with the piece
name and absolute atlas coord on every cell. Cells the source has no tile for are
tinted red and counted in its footer, so it doubles as a to-draw list.

It is deliberately read-only. Which piece lives where is a fact about the art,
not a per-project setting, so it lives in code.

## Region presets

The dropdown after the (i) stores named Src + Region + size sets per TileSet, so
switching between two tilesheets is one click.

- **+** saves the current settings under a name. Saving under a name that
  exists overwrites it.
- **-** deletes the selected preset.

Presets are saved in `tileset_regions.cfg` alongside the region itself, under the
tileset's resource path.

## Debugging the table

The **Tile** dropdown lists every mapped name. Leave it on `Auto` for normal use.
Pick a name and every cell of the stroke gets that one tile, which is the fastest
way to confirm an entry points where you think it does: drag a 3x3 with
`Corner Top Left` selected and nine of them appear. Erasing ignores it.

The status text on the right shows the region's span, and turns orange if the
TileSet, the source or the region's `Fill` tile is missing.
