# solidcraft, in MoonBit

A port, in progress, of the headless core of
[SolidCraft](https://github.com/tangency-labs/solidcraft), a parametric CAD
program written in Rust. It is an independent project, not SolidCraft itself.

**This is a part of it.** SolidCraft is about 4.8 million lines of Rust without its
tests; what is here is about 582,000 lines. It opens SolidCraft's design files, solves
their sketches, follows their parameters and rebuilds their bodies with the common
modelling features, and there is a [demo](#the-demo) that does so in a browser. What it
can't build it names, and leaves out: see [Rebuilding bodies](#rebuilding-the-bodies-of-a-design).
[PARITY.md](PARITY.md) goes through all of SolidCraft's commands and says which of them work here.

## The demo

**Try it: <https://bobzhang.github.io/solidcraft.mbt/>** (in a recent Chrome).

A page with the modelling engine in WebAssembly: open a design, change a parameter and
see the bodies follow, draw sketches, and add features.

To run it from the source:

```bash
sh demo/build.sh
```

```bash
python3 -m http.server -d demo/web 8000
```

Then open <http://localhost:8000>. It needs a recent browser: the engine uses WebAssembly's
garbage collection and built-in strings.

- **Designs.** Samples from the SolidCraft project, the largest of them with 1,936 bodies,
  a new design, or a file of yours, which stays in the browser: a design or a STEP file.
  *Save copy* writes a file SolidCraft opens.
- **Sketches.** On a plane, at a distance from one, on a flat face or on a construction plane:
  lines, rectangles, circles, arcs, splines, conics, polygons, slots, ellipses and text, with
  dimensions, constraints and construction lines; trim, extend, break, fillet, chamfer, offset,
  mirror, move, copy, turn, scale and repeat what is drawn; and take over the outline of a
  body, which follows it. Lines, arcs and splines in space, and groups of sketches.
- **Solids.** Extrude (to both sides, up to a face, tapered, or as a thin wall), revolve, sweep
  (with a twist), pipe and loft; box, cylinder, cone, sphere, torus, coil and a box round other
  bodies; hole, thread, fillet, chamfer of edges or corners, shell, rib, web, emboss, dome; boss,
  rest, snap fit, lip and groove, tab and slot, finger joint, dogbone, cell grid, living hinge;
  fill a space between bodies; move, slope, turn, split, replace or delete a face; move, align,
  mirror, combine, split, scale and remove bodies, and pattern bodies or steps. Each tool
  shows its result before you accept it.
- **Surfaces.** From lines, swept, lofted, or filling a boundary; offset, trim, extend, blend,
  fillet, chamfer, match, stitch and unstitch, turn over, and thicken into solids.
  Designs with rebuilt, faired or edited faces open and follow changes; the page has no tool to make them yet.
- **Sheet metal.** Plates, flanges along edges or a path, tabs, folds, hems, joined corners,
  beads and perforations; solids recognised as sheet metal; laid flat and folded up again.
- **Frames.** Members along sketch lines, their corners, trims, end caps, end plates, joint plates, gussets and copes, and
  a cut list.
- **Construction.** Planes, axes and points in 22 ways, picked in the view; sketch on a
  plane of yours, or mirror, split and draft with it.
- **Parameters.** Add, rename, delete and comment them, see where each is used, and take
  the list out or in as a table.
- **Section.** Cut the picture open along X, Y or Z and slide the cut through; cut faces are
  hatched. The design stays as it is.
- **Looks.** A colour, an opacity and a material for each body, saved in the design.
- **Pictures.** Put a PNG, JPEG or SVG picture on a plane or a flat face, set its size by two points, and draw over it, or
  put it on a face as a label.
- **Measure.** Lengths, areas and radii of faces and edges, and how far two are apart, exactly
  where they are flat or round.
- **Inspect.** Mass, centre and moments of bodies; bodies that overlap or stand too close; two bodies compared;
  the smallest radius, curvature, draft angles and overhangs shown in colours; wall thickness, whether a part can be
  milled, room for a tool, threads that engage, tolerance stacks, loose parts and other values of a parameter tried
  out; kept views and notes.
- **Unsaved work.** Kept in your own browser for 30 days and offered again after a crash; it can be turned
  off, and what it kept can be deleted.
- **History.** Go back to any step, or play them all; edit, rename, suppress or delete a
  step, change what it is made on, move it, copy it, put steps into folders, ask what needs
  a step, and undo.
- **Components.** The tree of parts: make, rename, colour and delete them, choose the one to
  work on, bring one part to another, move or copy bodies into them, and break the link to
  another file. Linked assemblies that are flexible stand and move for themselves.
- **Configurations.** Switch between the variants in a design's table, and change the table.
- **Joints.** Join parts with two clicks or as they stand; drive, limit and drag them, link them
  by gears, racks, screws and cams, and move them until they meet. Contact sets stop parts where they touch.
- **Motion studies.** Make, play and chart them, trace the way of a point, export the placements as a table (CSV)
  or the study as an animation (GIF or animated PNG), and find parts that pass into each other, and how deep.
- **Drawings.** Sheets with views of a body from any side, hidden lines worked out, with a
  scale of their own, moved and added to; dimensions of lengths, diameters, radii and angles;
  sections and enlarged details; flat patterns with their bend lines; shaded views; notes, tolerance frames, balloons and lists; pictures and logos;
  templates, also from other programs' SVG files; the model's own dimensions; and a check of the whole drawing.
  Saved in the design, or as PDF, SVG or DXF. They can be drawn on a phone too.
- **Export.** The bodies shown as STEP, with their exact shapes, or as STL, 3MF or OBJ.
  SolidCraft reads the STEP files of the samples with the same volumes, areas and counts.
- **Compare.** For the samples, the numbers SolidCraft 0.70.0 gives beside the ones worked
  out here. `node demo/check.mjs` does the same for all of them outside the browser.

It is not SolidCraft's interface, which is a Rust program of its own; the page is new.
Simulation, rendering and toolpaths, among others, are not in it.

## What is here

| Package | What it does | Ported from | State |
|---|---|---|---|
| `values` | Points, planes, loops and regions | `solidcore/crates/cad-values` | the types the rest needs |
| `numerics` | Neighbouring doubles, integer powers | `solidcore-numerics` | those functions |
| `det` | Elementary functions with the same bits on every backend | `solidcore/crates/cad-geom` (`det`) and the `libm` crate | complete |
| `geom` | Vectors, boxes, rings, interval arithmetic, affine and rigid maps, planes, Bézier curves, ellipses, cylinders, sweep paths, helices, arc fitting | `solidcore/crates/cad-geom` | about 25 modules of about seventy |
| `profile` | The maths of segments, loops and regions: length, area, distance, splitting, containment | `solidcore/crates/cad-geom` (`profile`) | complete |
| `nurbs` | NURBS curves and surfaces: evaluation, knots, splitting, interpolation | `solidcore/crates/solidcore-nurbs` | without evaluation plans and T-splines |
| `brep` | Bodies as SolidCraft records them, read, checked and written | `cad-values` (`brep`) and `solidcore-record` | complete |
| `build` | A design's features worked out in order, and again after a change | `crates/doc` (`eval`, `document`, `profile_refs`, `history_names` and others) | the common features; see below |
| `extrude` | Prisms of profiles, straight or tapered | `solidcore-kernel` and `crates/kernel-solidcore` | tapers on one side, of lines and circles |
| `primitives` | Box, cylinder, cone, sphere, torus and full or partial revolves | `solidcore-kernel` (`primitive`) and `crates/kernel-solidcore` | those shapes |
| `boolean` | Join, cut and intersect | new, but for separating pieces (`cad-values`, `brep/part`) | planes, cylinders, cones, spheres, tori, extruded splines and lofted or turned free-form walls; swept walls only where they are out of the way |
| `dress` | Fillets, chamfers, shells, holes, sweeps and coils | rules, picks, holes and coils from `crates/doc`, `crates/kernel-solidcore` and `solidcore-sweep`; the blends and shells are new | common cases; the rest is refused |
| `loft` | Lofts, with rails or a centreline, and pipes and sweeps along lines, arcs and splines in space, with mitred corners | `solidcore-sweep` and `solidcore-kernel` | the rest it refuses is named |
| `surfaces` | Sheets: patches, extruded, turned and ruled sheets, sheets from control nets, thickening, offsets, trimming, untrimming, extending and stitching; spline faces rebuilt, faired and edited by their control points | `crates/kernel-solidcore` and `solidcore-kernel` | common cases; the rest is refused |
| `network` | A surface through a net of curves | `solidcore-kernel` (`nurbs/network`) | corners and crossings it can't meet are refused |
| `faces` | Moving, turning, deleting and splitting faces | texts and rules from `crates/kernel-solidcore`; the geometry is new | common cases; the rest is refused |
| `step` | STEP files, both ways, with exact surfaces: written as AP242, read from AP203, AP214 and AP242 | `solidcore-step-export`, `solidcore-step` and `crates/kernel-solidcore` (`step_in`) | bodies with their names and colours; no drawings, meshes or kinematics |
| `thin` | The outline of a wall along sketch lines, for thin extrudes | `crates/sketch` (`thin`) | complete |
| `sheetmetal` | Sheet metal: base, edge and contour flanges, hems, folds, jogs, tabs, corners, beads, cuts, unfolding, conversion and flat patterns | `crates/doc` (`sheet_surface`, `sheet_surface_convert`, `eval_more`) | flat and bent plates with straight bends; the rest is refused |
| `frame` | Frames of beams and tubes: members along lines and arcs, their corners, trims, end caps, plates with their mating holes, joint plates, gussets and copes; a cut list, which SolidCraft does not have | `crates/doc` (`frame_*`, `end_cap` and others), `crates/feature-frames` and `solidcore-kernel` | used by `build` and the page |
| `joints` | The joints of an assembly: read, solved, limited, driven and edited | `crates/doc` (`joints`) and `crates/engine` (`cmd/joints`) | used by `build` and the page |
| `limits` | How far a joint can go before parts meet, and how near two bodies come | `crates/engine` (`cmd/contact_sweep`, `cmd/motion_sweep`) and `crates/geom` (`bvh`) | from the bodies' meshes, as in the original |
| `flats` | Where flat parts touch as they slide or turn, on their outlines | `crates/feature-contact` | flat parts, also with holes drilled across them |
| `motion` | Motion studies: made, changed, played, charted, traced and checked for collisions | `crates/doc` and `crates/engine` (motion studies) | forces are left out |
| `components` | The components of a design: made, named, coloured, placed and removed, and bodies moved between them | `crates/engine` (`cmd/component` and others) and `crates/doc` (`document`, `assembly`) | those changes |
| `timeline` | Moving, copying and removing steps with what depends on them | `crates/engine` (`cmd/edit`) | those changes |
| `configs` | The table of configurations of a design with its bodies | `crates/engine` (`cmd/config`) | switching to a row, and changes of the table |
| `threads` | The sizes, classes and grooves of threads | `solidcore-threads` and `crates/doc` (`thread_forms`) | those tables |
| `hlr` | Which edges of a body are seen from a side, and which are hidden | `solidcore-hlr` | used by `drawing` |
| `pixels` | The pixels of pictures and shaded views on a sheet, PNG and JPEG | `crates/geom` (`pixel_grid`) | used by `drawing` |
| `drawing` | Technical drawings: sheets with views of a body, a border, a title block, labels and texts, saved in the design and written as SVG, DXF and PDF | `crates/doc`, `crates/engine`, `crates/geom` and `crates/io` (`drawing`, `paper`) | views, sections, details, shaded views, dimensions, notes, tables, pictures and templates; views of meshes and linked designs are refused |
| `bom` | Parts lists of assemblies | `crates/doc` (`bom`) | for drawings and tables |
| `fonts` | The outlines of letters, from TrueType files | new, in place of the crate ttf-parser | what texts in sketches and drawings need |
| `tess` | Bodies to triangles, and their volume and area | `solidcore-tess` and `crates/kernel-solidcore` | see its refusals |
| `between` | One face or edge measured, and the nearest points of two | what it says from `crates/engine` (`measure_sel`, `measure_shape`); the search is new | exact for flat and round shapes, from a mesh for free ones |
| `counts` | Faces, edges and vertices as SolidCraft counts them | `crates/kernel-solidcore` | those counts |
| `dims` | Where a sketch's dimensions are drawn | `crates/sketch` and `crates/ui-egui` | layout only |
| `demo` | The browser demo: `engine` for JavaScript to call, and the page in `web` | new | runs on `wasm-gc` only |
| `union_find` | Disjoint sets | `crates/sketch` (`union_find`) | complete |
| `linalg` | Dense and sparse linear algebra for the solver | `crates/sketch` (`linalg`, `sparse`) | complete |
| `fit` | Cubic interpolation, open and closed, compact fits, and the closest point on a B-spline | `solidcore-kernel` (`curve/fit_projection`) and `crates/sketch` | what the solver needs |
| `sketch` | A 2D geometric constraint solver | `crates/sketch` | solving, saving and opening; see below |
| `sketchedit` | Editing sketches: trim, extend, break, fillet, chamfer, offset, mirror, and polygons, slots and ellipses | `crates/engine` (`cmd/sketch*`) and `crates/sketch` | splines and ellipses are not trimmed, extended or rounded; no mirror about an axis itself |
| `regions` | The closed regions of a sketch, intersections and snapping | `crates/sketch` (`profiles`, `shape`) | without its cache |
| `dxf` | DXF files: written, and read for a sketch; paths as their lines, arcs, ellipses, splines and polylines, or as arcs only | `crates/io` (`dxf`, `dxf_out`, `sketch2d`), `crates/geom` (`arcfit`) and `solidcore-sweep` (`prism/arc_conversion`, `prism/recognition`) | text of East Asian code pages is not decoded |
| `svg` | SVG drawings: written, and read for a sketch, with their shapes, transforms and units | `crates/io` (`svg`, `svg_out`) and `solidcore-kernel` (`curve/hermite_curve`) | without the fields of drawing templates |
| `sketchfile` | Sketches as DXF and SVG files, and such files put into a sketch | `crates/engine` (`cmd/sketch_import`) | without inserting by layer or in 3D |
| `viewfile` | The lines of the current view as a DXF file | `crates/engine` (`cmd/view_dxf`) | complete |
| `robot` | Robot files (URDF, MJCF, SDF) of a design with joints | `crates/io` (`urdf` and others) | with joint strength and collision shapes |
| `animation` | Animated PNG and GIF files | `crates/render` (`apng` and others) | used by the page |
| `sheetfile` | Flat patterns as DXF files, with layers, and their bends as a table | `crates/engine` (`cmd/sheet`) and `crates/io` (`dxf_out`) | one body to a file |
| `inspect` | What the Inspect commands say: mass and inertia, interference, clearance, continuity, radii, isocurves, combs, hole stacks (may miss a hole), silhouettes, which side points are on, comparison of two bodies, and values for shading | `crates/engine` (`cmd`), `crates/geom` (`compare`, `inertia`), `crates/feature-holes` (`hole_stacks`), `crates/kernel-solidcore` (`iso`, `continuity`, `curvature_comb`), `solidcore-ops` (`eval_surface`) and `crates/viewport` (`camera`) | without mesh bodies |
| `design` | The sketches, parameters and timeline of a design file, `.sc` or `.solidcraft` | `crates/io` (`design`), `crates/format` and `crates/doc` (`format`, `params`, `driven_own`, parts of `document`) | sketches and parameters; steps added, renamed, suppressed and deleted; see below |
| `inputs` | The numeric inputs of every type of feature, found in its JSON | `crates/doc` (`document`, `walk`) | where they are and what they say, not what a feature does with them |
| `uses` | Where else a design reads its parameters: configurations, joints, motion studies, rules | `crates/doc` (`params`, `config`, `joints`, `sheet` and others) | those places only |
| `paramtext` | Lists of parameters as CSV and JSON, and parameters that are texts | `crates/doc` (`csv`, `params`, `text_params`) | complete, but for what needs a design, which `design` does |
| `jsontext` | JSON text as SolidCraft writes it | `crates/doc/src/json_layout.rs` | without layout around fixed text |
| `expr` | The expression language of parameters: units, functions, references | `crates/doc/src/expr.rs` | complete, without its caches |
| `mesh` | Triangle meshes, normals, area and mass properties | `solidcore/crates/cad-mesh`, `cad-geom` (`mass`) and `crates/geom` (`mesh`) | without display plans |
| `meshio` | STL, OBJ and 3MF both ways, and reading PLY meshes and point clouds | `crates/io` | mesh level only |
| `zip` | ZIP archives and deflate, both ways | the behaviour the original gets from its `zip` crate; `safe_zip` | without encryption or writing ZIP64 |
| `xml` | A pull parser for XML | the behaviour the original gets from `quick-xml` | what 3MF and SVG need |

## Solving a sketch

```moonbit
let sk = @sketch.Sketch::new()
let base = sk.add_line(@values.vec2(0.3, -0.2), @values.vec2(38.0, 1.0), a=0)
sk.add_constraint(Horizontal(l=base)) |> ignore
sk.add_constraint(Length(l=base, value=40.0)) |> ignore
let report = sk.solve()
// report.ok(), report.dof == 0, and the far end is at (40, 0)
```

`solve` moves the geometry as little as it can. When the constraints conflict,
nothing moves and `report.failing` names them. The report also counts the
freedoms left, says which points and curves are fixed, and lists the redundant
constraints. `solve_with` holds points still, for dragging. After changing the
value of a dimension, `solve_after_value_edit` goes there in steps and
keeps, where it can, to the way round the shape was.

A solve starts from places worked out in closed form where the constraints pin
points down, and iterates on the rest. Beside the plain constraints there are:

- **Groups**, which move, turn and, when free, scale as one: `make_group`,
  `open_group`, `close_group`, `ungroup`.
- **Patterns**, in rows or round a point, whose copies follow what they copy:
  `patterns` and `update_pattern`.
- **Offsets** of chains of lines and arcs, and of free-form curves to a proven
  tolerance: `offset_freeform`, `offset_freeform_chain`, `add_convex_offset`. After
  a solve moved their sources, `refresh_offsets` makes them again.
- **Splines** through points or on control points, open or closed, with tangent
  handles or with knots and weights of their own.

## Saving a sketch

```moonbit
let text = sk.save()
let opened = @sketch.Sketch::open(text)
// opened.sketch, opened.notes and opened.unknown
```

The text is the JSON that a SolidCraft design has for a sketch, laid out the same
way. `open` treats it as SolidCraft treats a design it opens: it refuses damaged
or oversized sketches with an error, puts right what older versions left broken
(`notes` says what), and closes a group that was open. `unknown` lists the fields
this port does not know, such as a newer version's: saving again leaves them out.
`Sketch::from_json` and `to_json` only read and write, without those checks.

### What sketches do not have yet

- Text, 3D curves, links to geometry outside the sketch, formulas of curves and
  points: they are read, kept and saved, and linked geometry stays where it is in a
  solve, but nothing here makes or updates them. The checks SolidCraft makes on 3D
  curves and links when it opens a design are missing too.
- The memory of earlier runs that saves the original repeated work

## Changing the sketches of a design file

```moonbit
let design = @design.Design::open(bytes)
// design.sketches has the id and the name of each
let sketch = design.sketch(0).sketch
// change it, solve it
design.replace(0, sketch)
let bytes = design.save()
```

Both kinds of design file open: packages and plain JSON. This changes nothing
but the sketches, the parameters of their dimensions, and the sketches that read
those. The rest of the design's
text stays as it was, byte for byte, and other files in a package are copied.
SolidCraft works out the features made from a changed sketch when it opens the file.

- **Dimensions.** SolidCraft takes a dimension's value from the design's
  parameters, so `replace` writes a changed one there too. It refuses when that
  value comes from a formula or from the design's configurations.
- **What goes.** Saving a changed package leaves out its caches, among them the
  preview picture, which SolidCraft makes again, and its log of signatures, which was
  of the old design.
- **Formats.** A file keeps the number of its format. SolidCraft brings an older one
  up to date when it opens it, as it would have before.
- **Not checked.** Apart from the sketches a design is only checked for being a
  design, so a file SolidCraft refuses may open here. Sketches in drawings are not
  listed, and sketches can't be added or removed.

## Changing the parameters of a design

```moonbit
for p in design.parameters() {
  // p.name, p.expression, p.unit, p.value, p.error…
}
let followed = design.set_parameter("width", "2 * height + 5 mm")
// followed.changed: the sketches that moved; followed.left: those that could not
let bytes = design.save()
```

The table has the parameters of the user and of dimensions, the named inputs of
features, texts, and what named driven dimensions measure. `set_parameter` changes one
or adds it, `change_parameters` changes several at once, and there are
`rename_parameter`, `remove_parameter`, `parameter_users`, `set_comment`,
`set_favorite`, `parameters_csv` and `import_parameters`. A change that would leave a
parameter without a value is refused, and then nothing changes.

- **Sketches follow.** Every sketch that reads a changed parameter, straight or through
  a formula, takes the new value and is solved. One that can't, because its
  constraints conflict or it would turn over, stays as it was and is in `left`, with
  the reason. So is one with a text or a 3D dimension that reads
  the parameter: `sketch` can work out most of those (`follow_wires`), but `design` does
  not use it yet. Suppressed sketches wait.
- **Placed points.** Where only points placed by expressions move, the file keeps the
  sketch as it was drawn, as SolidCraft does: it is in `followed.placed`, and
  `design.solved(i)` has it as it is now.
- **Bodies don't**, in this package: that is `build`, below. What is projected onto a
  sketch from a body stays where it was; SolidCraft does it when it opens the file.
- **Refused.** Designs whose configurations have rules, since a rule may forbid a
  value; renaming and removing in a design that a later version of SolidCraft saved,
  which may use the parameter somewhere unknown here; and changes to a design from
  before format 78 with a parameter called as a unit is now, which SolidCraft renames.
- **As in the original.** A parameter that only the plane under a joint's origin or an
  annotation's plane reads counts as unused: it can be removed, and a rename misses it.
- **Not here.** Groups of parameters are kept, but can't be made or changed, and a
  parameter can't move from one namespace to another. Parameters can't be put in
  another order.

## Rebuilding the bodies of a design

`build` works a design's features out in their order and gives the bodies; after a change
it works out again only what the change reaches:

```moonbit
let model = @build.Model::open(bytes)
model.set_parameter("width", "120 mm") |> ignore
for body in model.bodies() {
  // body.name, body.brep, body.faces (their names), body.not_final
}
```

A step it can't do is never guessed at. It stays in the list with the reason, the bodies
it would have changed are marked, and the rest of the design is built.

**Steps it knows**, 99 of SolidCraft's 113 kinds, each in its common cases: extrude, revolve, sweep, pipe, loft, coil, rib, emboss and boss; box,
cylinder, cone, sphere, torus and wedge; hole, thread, fillet, chamfer, shell, lip and groove, rest, snap fit, tab and slot,
finger joint, dogbone, cell grid, living hinge, dome, vertex chamfer; move, offset, turn, draft, split, replace and delete faces; combine, split, mirror, pattern, scale, move, align and remove
bodies, bounding solids, and the volume a body sweeps; surfaces extruded, revolved, ruled, swept, lofted, patched, drawn through a network of curves, offset, trimmed, untrimmed, extended,
matched, stitched, rebuilt, faired, edited by their control points, turned over and thickened; sheet metal bases, flanges, contours, paths, folds, jogs, tabs, beads, corners, hems, unfolding, perforation and conversion; frames of beams and tubes, with trims, end caps, plates, joint plates, gussets and copes;
construction planes, axes and points; and imported STEP files.

**Kinds it has no code for yet** are left out of the list above and seldom occur in the designs
compared below, so those numbers don't show them: imported meshes and free forms, and some rarer ones.

**How it was checked.** In five ways. First, every design file in SolidCraft's repository was opened in the
released app (0.70.0), with the data saved in it, rebuilt and its bodies measured there. A body counts as right when its volume
and area agree within one part in a million and it has the same number of faces, edges and
vertices.

| Designs | All bodies right | Some steps not covered | Different from the app |
|---|---|---|---|
| 288 test designs, most made to try one hard case each | 234 | 34 | 1 |
| 52 example parts and assemblies | 50 | 1 | 1 |

17 more test designs come out as the source this port was made from has them, by its own
tests, where the released app is still wrong. 2 the app itself does not build.

Second, small designs, most of them random with two to nine steps and the rest made to try one
feature each, were built here and in the app: 64,584 of them. 53,683 came out the same. That is 91 fewer than in
version 21.2: they were right, but are of the kinds this version refuses. The others:

- 5,938 where this port refuses a step
- 512 where the released app is known to be off: it gives up on a step, is less exact, or its newer source says otherwise (each checked by a formula, an integral or the source)
- 2,571 where both SolidCraft and this port refuse a step
- 578 differ in the number of edges or corners
- 769 where the app refuses a step and this port builds it
- 6 where the bodies are not the same ones
- 26 where which piece of a cut body has which name is in doubt, and the body says so
- 215 differ in volume or area by more than one part in a million, or in which piece of a cut body has which name; it was 343 in
  version 21.2. In 17 of them SolidCraft's own body is broken: a round cut centred exactly on the start of a bend. Moved by
  0.001 mm, SolidCraft gives the body built here
- 101 where the released app shows two walls closer than a thousandth of the part as one, by an older rule than its source has
- 185 where a step fails here and not in the app; 122 of them at Recognize Sheet Metal, with a cut partway into a bend

Volumes and areas can't show a shape that is mirrored or in the wrong place. So where the volumes agree, the
centre of mass and the outer box were compared too, for 66,895 bodies that carry no note. All agree but 75.
In 7 a sketch takes over lines of another sketch or a corner of a body and the file was made with the two out of step.
30 overlap or just touch by a few millionths of a millimetre, and their centres differ by at most two
ten-thousandths of the size. In 15 the app's box is larger by a skin of no thickness, and in one it leaves out the tip of
a thin piece. Seven are known cases where the
app refuses a step that is built here or its own numbers are off, and one is a hexagon whose unfolding step says that
it may lie elsewhere. The last 14 are sheets: six
that the app refuses to unfold and shows folded, and eight with a flange on the other one of two pieces of a wall that mirror
each other.

Third, the samples of the demo are compared with several settings
of their parameters each: `node demo/check.mjs`.

Fourth, designs were changed: one size, or one step switched off, here and in the app, and the bodies compared again.
All 8,325 small designs with a step or a sketch on a face have been through, with 20,561 changes. That was done with
version 20 and engines from just before its last corrections, and hasn't been repeated with this version:

- 19,888 came out the same
- 211 differ and this port says so, or are the same with a note
- 57 differ without a word. One was a wrong body (Offset Face), which is refused now. In most of the others our body was
  confirmed by a formula, or only names, the number of faces or the last digits differ. In two it isn't settled which
  side is right: both have plates in a frame.
- 405 weren't judged, because the design differs as opened or is a known case

Of these designs, 385 were also changed several times: two sizes, undo, and steps left out, deleted, brought back or
moved. Of 2,787 comparisons, 3 differ without a word; our body is right in two of them and only names differ in the third.
18 deletions, all of sheet metal flanges, work in the app but not here. Four steps can be moved here to a place where the app
refuses them; those bodies haven't been checked. After a step of a frame is left out, its other end caps can get other
names, and in one design its plates stayed broken when the step came back, which the step says.

Fifth, what isn't a body was compared with the app too:

- **3D sketches:** 237 changes in 49 designs. 236 come out the same, and one design is refused with a reason.
- **Shaded views in drawings:** 359 pictures. 300 are the same, sample for sample. In 26 single samples on an edge differ,
  in 23 some shades by at most 8 of 255, and 10 have small differences along a curve or a line.
- **Check Drawing:** on 220 designs it finds the same 2,601 things; 177 more are on views that aren't drawn here.
- **Threads in drawings:** 798 of 865 views are the same, and the lines of the others that were measured lie within 0.08 mm on paper.
- **The model's own dimensions:** all 818 in 264 views are the same.
- **Templates from SVG files:** 80 of 82 files give the same sheet, and both refuse two. None of these files was made by
  another drawing program itself; 13 were written by hand after the ways of such programs.
- **Joint limits found from where parts meet:** 336 of 347 searches agree within the search's precision, both refuse 10,
  and one is refused only here.
- **Parts that stop each other:** 724 of 800 drives end in the same place. The other 76 stop in both programs, but round
  parts stop here where they touch, and in SolidCraft as a rule a little before, by up to 0.05 mm or 0.62 degrees.
- **How deep parts are in each other:** 24 of 30 depths agree within 0.002 mm, and 6 are larger here by up to 0.12 mm. For
  25 of the 30 a formula gives the depth, and this port agrees with it in all 25.

**The two differences.** In `hairline_slivers_between_picked_regions` the volume, the area and the
modelled faces, edges and corners are the same; the app shows 8 faces, 14 edges and 10 corners
after merging some, and this port 9, 18 and 12. In `torus-touching-box-edge` a ring only just touches an edge:
volume and area agree, and the app has a sliver of an edge there that this port lacks.

**Files of older versions.** Some steps meant something else in older versions of SolidCraft. A design is read by
the rules of the format it was saved in; a step whose old meaning isn't covered is refused with the reason.

**Limits to know of.** The first twelve can give another result than SolidCraft without a word; they were found on 31 December and 1 January.

- **Drawings of sheet metal that go from this port to SolidCraft or back: check dimensions at pockets.** Opposite walls of a
  pocket, made with the Box step and cut only partway into the sheet, are mixed up between the two programs, also on a flange
  or in the unfolded sheet. A dimension placed on one of these walls here sits on the opposite wall in SolidCraft, and the
  other way round, without a message: 20 mm from the edge can become 30 mm. Notes, balloons and centre lines do the same. The
  size of the pocket itself stays right. Boxes cut all the way through and pockets from drawn outlines are right. Before you
  use such a drawing, check every dimension from such a wall to something else.
- **A step that takes a piece of a round rim can take too long a piece, without a word.** This happens where a cut or a
  joined body ends flush on the face around a hole or a boss and crosses its rim, also when it takes nothing away.
  SolidCraft ends the edge there; here the edge runs on. The steps are a ruled surface along the edge, a plane at a point
  along the edge, and a sketch that takes the edge over: 28 of 36 such designs came out different where the rim lies
  partly under a block, and 14 of 24 on plain holes and bosses. Most say nothing. Check such steps. Rounds and chamfers
  are affected in designs from SolidCraft where they are set not to follow the smooth edges that run on (`tangent_chain`
  is false; this page has no such setting): 22 of 160 such designs were blended all the way round the rim, where
  SolidCraft blends only a part.
- **A step along a straight edge can take only part of it, without a word.** This happens where a sweep, or a loft through
  three sections, was joined with another body and a straight edge runs on from one to the other. A ruled surface and a
  sweep along such an edge came out too short in all the designs tried, for example 3.0 mm² instead of 4.5. Lofts through
  two sections were right. Check the length of such steps. The next version takes the whole edge.
- **In a design from SolidCraft, a step picked on one part of a wall can take the whole wall, without a word.** SolidCraft
  leaves some walls of joined sweeps in two parts that are one here. In the two designs tried, Surface Offset made 45.1 mm²
  instead of 22.5, and a ruled surface was 2 mm² instead of 1. Check such surfaces.
- **Offset Face can build a body that SolidCraft refuses, without a word,** where the moved face ends exactly on another
  edge. We found it in three blocks with a ball or a cone cut out; in two of them we also saw that one face isn't drawn.
  Move the face a little less or more. The next version refuses this step with a message.
- **A round or chamfer from a SolidCraft design that picks an edge at a corner where a smooth edge ends too.** If it picks
  several edges, SolidCraft may leave that one out with a note, while here it is blended without a word: on a block of
  40 × 30 × 8 mm with a corner rounded at 4 mm, a chamfer of 0.3 mm leaves 9,570.73 mm³ there and 9,567.67 mm³ here. Six
  of 28 such designs came out different. Edges picked on this page aren't stored that way.
- **Some chamfers on a sweep or a pipe along a straight line drawn as a spline have another size than in SolidCraft, without a
  word.** Between a flat side wall of a sweep and a ball or a cylinder lying along the wall they take off up to 2.2 times as
  much; beside a round wall of the sweep 15 to 22% less. Beside a flat cut along a pipe they take off 21% less on the outer wall and
  26% more on the inner one. Edges at the ends, and holes, cones and pins that cross the wall, were right. Draw such a path as a line. The
  next version refuses these chamfers.
- **Edges and faces of a chamfer or round that a later cut parts in pieces.** Two things can go wrong when a step picks one:
  - In a design from SolidCraft, *Change what it is made on* can mark another piece than the one the step uses. OK then
    moves the step there, and nothing says so. Look at the marked edge before you press OK, or cancel.
  - A design saved here with a step on an edge of such a piece can stop at that step in SolidCraft, with the message that the
    reference "no longer exists as it was picked". Pick the edge again there.
- **Pieces of a piece can have each other's names.** When a cut parts a body into pieces and a later cut parts one of the
  split-off pieces (such as "Body1 (1)") again, the new pieces can be named the other way round than in SolidCraft, and
  nothing says so. A later step that uses a piece by its name then takes the other one in the other program. This was so in 12 of 200
  designs made to try it. If a design with such cuts goes from one program to the other, check the steps after them.
- **A surface sweep that keeps its direction can lie on the wrong side of its section.** This happens in the Surface
  Sweep window with "Keeps its direction" ("parallel" in the file) when the path is a smooth run of several curves, at
  least one of them bent, and was drawn towards the section. SolidCraft then starts at the far end, this version at the
  section. Shape and size are right, only the place is not. To avoid it, draw the path away from the section, starting at
  the section. Sweeps that make solids and pipes aren't affected.
- **A thread's own chamfer can differ on a shaft whose end is chamfered already.** This concerns threads made as "Only a
  note of it" with "Chamfered" set to an end, where the chamfer that is there is deeper than about half of the thread's
  (from 0.32 mm on an M6 shaft). SolidCraft 0.70.0 then takes more off that end: 0.4% to 1% of the shaft in the designs we tried. To avoid
  it, leave the end unchamfered and let the thread chamfer it, or set "Chamfered" to "No end".
- **A cut thread can start too close to the tip on a shaft whose end is chamfered already,** such as a bolt from
  SolidCraft's library whose thread is cut as a real groove. The full thread begins one chamfer's width nearer to the tip than in
  SolidCraft: 0.6 mm on an M6, 0.9 mm on an M10. The rest of the thread is right. Where that matters, use "Only a note of it".
- **On the page, an edge that a cut has divided in two can't be filleted or chamfered, and can't take a flange or a hem.**
  The step stops with the message that the reference no longer exists, also right after you picked the edge, and picking it
  again doesn't help. Make the step before the cut instead, where the design allows it.
- **A projected outline can stay behind in SolidCraft.** If you project a face with two or more pockets in the same edge
  into a sketch here and later move a pocket, the sketch follows here, but not in SolidCraft 0.70.0 (2 of 2 designs tried). With one
  pocket it follows in both. If you go on with such a design in SolidCraft, project the face again there.
- **Version 21.3 refuses some steps that versions up to 21.2 could build wrong without a word. A saved design can stop at
  such a step now;** the message says why.
  - Chamfers with two different distances, or with a distance and an angle. The page's own Chamfer tool makes only chamfers with one
    distance, so this concerns designs from SolidCraft and programs that use the packages. The two sizes could be the
    wrong way round: on straight edges, mostly after a Move step had turned the body, which is right now; on the rims of
    drawn circles and arcs in upright walls, on bodies revolved about a level axis, and on upright edges beside a round
    wall, which are refused now, because SolidCraft's choice of side can't be told there. This also refuses some that were
    right. One distance works, and for a round hole or a boss so does the Hole or the Cylinder step.
  - Chamfers with an angle on the rim of a ball-shaped or ring-shaped pocket: they took off another amount.
  - Recognize Sheet Metal where a cut reaches only part of the way into a bend and it isn't known which piece of the bend
    SolidCraft reads: 0.7% of the volume in one design we tried, up to 5% with cuts from both sides. Make such a cut
    after this step.
- **Export flat patterns again if a DXF file came from version 19 or earlier** and the sheet has countersunk or
  counterbored holes, or holes that just touch a bend or the edge: the holes could be too small or missing there.
  This also holds for sheets made with Convert or Recognize Sheet Metal. The design needs no change.
- A design from SolidCraft whose sizes were changed and saved with version 19 or earlier: sketches on the side or the
  end of an extrusion could stay behind there. Opening it in this version puts most of them right. Some still open where
  they were saved, and nothing says so: those on the end of an extrusion whose sketch has other lines ending at the
  corners of its outline; on a body that was patterned, mirrored, scaled, aligned, split or moved after the face was
  made; on imported bodies that were moved; on the inner face of a shell made twice; and those that take over lines of
  another sketch or a corner of a body. If in doubt, make the change
  again in the design as SolidCraft saved it.
- Where the line of a fold or a jog halves a sheet exactly, the other half can stay in place than in SolidCraft. The
  step and the body say so. Set a fixed point on the step.
- A round along a curved edge that ends within a boss is refused, unless it runs round a whole rim. Between several
  posts on a rim SolidCraft may round only one of the gaps; this port rounds the whole rim, and the body says so.
- Shells: still refused are some with holes that cut into each other or into the edge of the body, or that lie partly
  under a block added later; ball-shaped hollows deeper than half a ball; some walls added outward that are as thick
  as the gap beside them; and one of a perforated sheet.
- Offset Face, inwards past or exactly onto an opposite wall: SolidCraft often refuses this because it can't show that
  there is room behind the face. This port builds it where its own check finds the body sound, and the step says that
  SolidCraft may refuse. On bodies that were moved, mirrored, patterned or split before, it doesn't say so.
- SolidCraft refuses to move a face so that it ends exactly level with a neighbouring one, or to grow a ball or a cone until
  it just touches an edge. Here most such bodies are built, and nothing says that SolidCraft refuses them.
- A face can't be moved so far that one of its edges runs over another, or that an opening leaves the face. SolidCraft
  builds some of these. Versions up to 19 built some of them slightly wrong without saying so; opening the design in
  this version shows the step as refused.
- Sketches on a wall of a contour flange, in designs from SolidCraft, could open in the wrong place in version 19 or
  earlier. This is put right by opening the design from SolidCraft again.
- Outlines taken over from another sketch stay as they were when a change moves that other sketch, and a message says
  so. SolidCraft takes such outlines over again. In designs changed and saved with version 20 or earlier the old outline
  can still be there: opening them in this version shows the message. It is still missing where a sketch took over a
  corner of a body.
- The curves of a 3D sketch could stay behind after a change in version 20, and nothing said so. They follow now, and
  opening such a design in this version puts them right. Export STEP, STL and drawing files made from it in version 20
  again.
- Sketches on the walls of sheet metal follow most changes now. Where one stays behind, a message nearly always says so;
  it can be missing once the design has been saved and opened again. In designs changed and saved with version 20 or
  earlier a sketch can have stayed behind: make the change again in the design as SolidCraft saved it.
- A flange between two rounded corners is built at some angles where SolidCraft refuses it by rounding (92 to 105,
  109, 111 and 112 degrees in the design we found), and nothing says so. Its volume agrees with a separate calculation.
- A colour given to a single face can be missing on parts of that face after a later step cuts it into pieces, and on
  faces of round parts such as a torus it can appear on the neighbouring piece. This affects the picture and STEP
  files, not the shape. Check face colours before you pass a STEP file on.
- *Paste look* on the page takes over the colour and the opacity, not the name and the shine as in SolidCraft.
- SolidCraft refuses some plates at the end of a frame member that was cut to fit ("this end isn't flat"), or when the
  saved name of a face stands for several. Here they are built at the picked place, and nothing says so.
- SolidCraft refuses a joint plate when one of its packers has a side shorter than a hundred-thousandth of a millimetre.
  Here it is built with a damaged edge, and nothing says so until it is saved: STL and 3MF files of it are refused.
- Sweeps along a spline are still refused where the path has a corner or the closed free-form profile starts inside
  a curve; rounds, chamfers, shells and moved faces beside the walls of such sweeps are refused too.
- Where edges of a finished body cross, for example at the end of some surface chamfers, the body says so and by how far;
  its volume can be off. Versions up to 20 built such bodies without a word. SolidCraft refuses many of them.
- Interference and Clearance also look at the envelope of a component, a simple body that stands for its outer size. So
  they can report a clash with it that is none. A real clash is never left out because of it.
- Interference and Clearance are refused where the different shapes of the bodies looked at come to more than 5 million
  triangles together. Copies of a part count once. Version 20 stopped answering from about 1,000 bodies.
- Version 21.1 puts three things right that could go wrong without a word in version 21 and before. If you used those,
  check the designs concerned once:
  - A design made in SolidCraft could get a round or chamfer, or another step that picks an edge or face, on the wrong
    one, where two curved edges lie between the same two faces: on thickened sheets, and on ordinary solids with slanted
    holes or countersinks, for example. Such edges have SolidCraft's numbers now, and the place picked is checked
    against the name. Where they contradict each other, the step goes by the place and says so, or is refused.
  - The other way round, a design saved here with those versions can get the round on the other edge **in SolidCraft**,
    and nothing says so there. Opened here, it is right or says so. To put the file right, select
    the step that has the note, choose *Change what it is made on*, press OK and save. Do this before you change sizes:
    after a larger change the step can go to the other edge, with the same note as before. A line in a sketch that was
    taken from such an edge behaves the same way: delete it and take it from the edge again.
  - A step that picks a corner on a round rim, where a cut lies flush with the rim's face, could land in another place,
    for example a mirror through such a corner. It is refused now where the corner found isn't the one picked.
  - A measuring dimension with a name, in a design made in SolidCraft, lost the name when it was made to drive the
    sketch, and formulas that read the name failed. It keeps the name now.
- A few edges on unusual sheets are still taken for another one without a word: 5 in 3 of the 193 designs with sheets we
  looked at. And a colour given to a face made from an edge with such a number can sit on the neighbouring face.
- Faces of surfaces that were extended, matched or sewn often have other names here than in SolidCraft. A design saved
  here with a pick on such a face mostly stops there with a message that the reference no longer exists. In 6 of 193
  designs SolidCraft took another face, and said that it "was found by geometry". Check such steps there.
- Where a round or chamfer makes several bands between the same two faces, for example on the rim of a boss with a notch,
  the bands have other names here than in SolidCraft. In a design made there, a later step that picks such a band is
  mostly refused: 44 of the 48 tried. We know of no wrong body from it.
- A very narrow chamfer round a cone with two different distances is made here with the distances given. SolidCraft takes
  off more: mostly 1 to 20%, on very flat cones up to 4.5 times as much. This happens where the smaller distance is under
  about 0.06 mm on a 45 degree cone; on tilted cylinders and spherical rims under about 0.01 mm, by less than 1%.
  Nothing says so here yet; the next version adds a note.
- A sweep along a path with a corner, made of lines and arcs: its faces at the corner can have other numbers here than in
  SolidCraft. A step here on such a face can take another one when the file is opened in SolidCraft, and nothing says so.
  This was so in 3 of 69 such sweeps we looked at, and in one more that we knew. Check steps after such a sweep there. In this port the
  face picked is used.
- A loft whose sections cross each other, or whose wall folds back, makes a body that crosses itself. SolidCraft makes it
  too, but mostly refuses to combine it where it crosses itself. Here, intersecting such a body with another gave a wrong
  solid without a word in 2 of the 254 designs we tried. The same can happen with such bodies from a STEP file. Look
  at the loft before you combine it.
- Laying a slit tube flat is sometimes refused because "the sheet runs into itself", though it doesn't. The next version
  builds these.
- Version 21.2 puts right how a body with a single face, such as a ball, is told to lie inside another one that has an
  S-shaped spline edge. In rare places that went wrong, even when the two were millimetres apart: a join lost the ball
  and said that it adds no material, an intersection kept it without a word, a cut was refused. Open such designs again.
- A sliver between walls or corners about a hundred-thousandth of a millimetre apart can vanish without a word, and its
  measured volume can be wrong, even below zero.
- Versions up to 20 gave three kinds of wrong bodies without a word that are refused now: a sheet thickened whose parts
  touch in only one point, a counterbored hole that reaches over a whole bend of small radius, and a slightly slanted
  cut in a bend that ends within the thickness of the sheet and went straight through. Open such designs again.
- A round cut that stands on the line of a bend and runs down along the flange, but doesn't reach the flange's outer
  side, should leave a groove with a thin floor. Here it goes right through the flange, up to 1.4% of the volume too much
  in the designs we worked out, and nothing says so. SolidCraft cuts through there as well, sometimes a little
  wider. Check such cuts.
- A slanted cut through a bend of a sheet metal part is read as its shadow on the sheet, as in SolidCraft: its walls end
  up square to the sheet, as a laser cuts them, and it takes more than the slanted tool itself.
- A surface swept along arcs or splines thickens to the side SolidCraft chooses. Versions up to 17 sometimes took
  the other side: check older parts. A surface swept from a profile that leans on a path with a corner is refused
  where SolidCraft leaves the sheet open at the corner.
- A face or an edge picked at a point that a later step has changed is refused where two are as near: pick it again.
- Convert to Sheet Metal, up to version 19, could build a wrong body without saying so where a strip between a window
  and an edge, or between two windows, was narrower than about 3.5 times the thickness. Open such designs again.
- Recognize Sheet Metal refuses a countersink in the side the sheet is made from. Cuts through a bend are refused
  when their walls are neither flat nor cylindrical, or when they reach only part of the way.
- When a cut leaves two pieces that mirror each other, they can be numbered the other way round than in SolidCraft,
  and nothing says so.
- A mirrored part whose plane is a construction plane on a face that has moved, and, in designs with captured
  positions, mirrored parts and parts moved by a typed parameter, can stand elsewhere after a change. They say so.
- Motion: missing are a time limit for the check, keeping a traced path, and simulating motion with forces. Round parts stop where they touch; SolidCraft stops them
  up to about 0.05 mm or 0.6 degrees earlier.
- A drawing whose *Updates* setting is *Deferred* is drawn here from the model as it is now, and nothing says so.
  SolidCraft keeps showing the lines of the last update.
- Drawings: sketches, fills and symbols on a sheet are shown but can't be added or changed on the page yet. Views of
  meshes and of linked designs are refused, and so is a shaded view where it can't be told which face has a colour of
  its own.
- Inspect: the table of holes is missing. The list of hole stacks doesn't name a round cut
  that isn't a hole step, nor a hole with material over both ends. It can also leave out a hole with a cut thread when the
  body was scaled after the thread was cut.
  Comparing bodies with long cut threads, or looking for loose parts among many bodies, can take minutes.
- STEP, STL, 3MF and OBJ files of a perforated sheet lack its holes, unless the perforation is cut into the bent
  part too (a choice of the step). The page says so. The flat pattern's DXF always has them.
- A body that has both a colour and a material from its file is shown in the file's colour.
- Six steps (dome, parting draft, replace face, convert to sheet metal, surface fillet and chamfer)
  take the face at the picked point when its name is lost after a change, where SolidCraft refuses.
  Check them after changing an earlier step.
- A dimension on a drawing whose edge has no name of its own is found again by its size. It shows the true
  size of the edge it points to, but after a change that can be another edge than before.
- Most small designs take well under a second. A few with patches or lofts across
  several bodies take five to fifteen.
- Where curved faces cross, the edge is a curve fitted to within 10⁻⁶ mm.
- The order of a body's faces is not the app's; their names are.
- Threads are cut as real grooves, or kept as a note. A body that touches a cut thread in
  passing may be refused.
- Imported meshes and forms are not covered.
- Parts are put where the joints of the design hold them. Where a step records positions and the
  design has joints, the bodies it may place otherwise say so.
- Along the end of some surface chamfers SolidCraft may take a slightly different curve; the
  sheet says so.
- A chamfer along the slanted rim of a cone keeps its distance all the way here. The app
  sometimes lets it drift from the distance asked, so the two can differ there, by up to
  0.04% of the volume in the designs compared. The body's note says so.
- Where a curved wall runs into the plane of a cut and stays in it, SolidCraft leaves a skin of no thickness
  standing, and with it a larger area or one body where there are two. This port leaves none.
- Where a ring only just touches an edge, the app leaves a sliver of an edge and this port
  refuses, or counts one short edge otherwise.
- A tube trimmed by a slanted plane has one edge fewer here than in SolidCraft 0.70.0; its shape and
  area are the same.
- When a cut leaves a body in pieces, which piece keeps the name can differ from the app.
  This port says so where it can't tell.

## Files from strangers

Readers refuse malformed files with an error. Their size limits are the
original's, meant for a desktop program: a small 3MF that places one object many
times may stay within them and still need more memory than the `wasm-gc` and `js`
backends have, which ends the program. Give `read_3mf` a lower `max_triangles`
there; in one measurement `wasm-gc` managed 5 million and `js` 10 million.

## Developing

`wasm-gc` is the default backend; every package is tested on all four.

```bash
moon test
```

```bash
moon test --target all
```

The original's test expectations are the reference. There was no Rust toolchain where
this was ported; the bodies were compared with what the released SolidCraft (0.70.0, in
the browser) says of the same designs.

### Rust and MoonBit's core differ

- `Double::min` and `max` give NaN when either side is NaN (since toolchain
  0.1.20261218); Rust gives the other side. Use a package's own `fmin`/`fmax`.
- `Double::signum(0.0)` is 0, where Rust gives 1.
- `@string.parse_double` raises on overflow and accepts `1_000`.
- `Array::sort_by` is not stable.
- Numbers from 1e21 up print with an exponent, where Rust writes them out. A
  message showing a `Vec3` that far out reads differently.

## Licence

[Apache-2.0](LICENSE-APACHE) as a whole, because the parts from solidcore are
under it alone. The parts from SolidCraft's own crates may also be used under the
[MIT licence](LICENSE-MIT). [NOTICE](NOTICE) says which is which.

The SolidCraft name and logo are under a separate brand licence and are not
covered by these.
