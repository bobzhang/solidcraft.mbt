# solidcraft, in MoonBit

A port, in progress, of the headless core of
[SolidCraft](https://github.com/tangency-labs/solidcraft), a parametric CAD
program written in Rust. It is an independent project, not SolidCraft itself.

**This is a part of it.** SolidCraft is about 4.8 million lines of Rust without its
tests; what is here is about 547,000 lines. It opens SolidCraft's design files, solves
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
  body, which follows it.
- **Solids.** Extrude (to both sides, up to a face, tapered, or as a thin wall), revolve, sweep
  (with a twist), pipe and loft; box, cylinder, cone, sphere, torus, coil and a box round other
  bodies; hole, thread, fillet, chamfer of edges or corners, shell, rib, web, emboss, dome; boss,
  rest, snap fit, lip and groove, tab and slot, finger joint, dogbone, cell grid, living hinge;
  fill a space between bodies; move, slope, turn, split, replace or delete a face; move, align,
  mirror, combine, split, scale and remove bodies, and pattern bodies or steps. Each tool
  shows its result before you accept it.
- **Surfaces.** From lines, swept, lofted, or filling a boundary; offset, trim, extend, blend,
  fillet, chamfer, match, stitch and unstitch, turn over, and thicken into solids.
- **Sheet metal.** Plates, flanges along edges or a path, tabs, folds, hems, joined corners,
  beads and perforations; solids recognised as sheet metal; laid flat and folded up again.
- **Construction.** Planes, axes and points in 22 ways, picked in the view; sketch on a
  plane of yours, or mirror, split and draft with it.
- **Parameters.** Add, rename, delete and comment them, see where each is used, and take
  the list out or in as a table.
- **Section.** Cut the picture open along X, Y or Z and slide the cut through; cut faces are
  hatched. The design stays as it is.
- **Looks.** A colour, an opacity and a material for each body, saved in the design.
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
- **Motion studies.** Make, play and chart them, trace the way of a point, export the placements as a table, and find
  parts that pass into each other.
- **Drawings.** Sheets with views of a body from any side, hidden lines worked out, with a
  scale of their own, moved and added to; dimensions of lengths, diameters, radii and angles;
  sections and enlarged details; flat patterns with their bend lines; notes, tolerance frames, balloons and lists;
  saved in the design, or as PDF, SVG or DXF. They can be drawn on a phone too.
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
| `surfaces` | Sheets: patches, extruded, turned and ruled sheets, sheets from control nets, thickening, offsets, trimming, untrimming, extending and stitching | `crates/kernel-solidcore` and `solidcore-kernel` | common cases; the rest is refused |
| `network` | A surface through a net of curves | `solidcore-kernel` (`nurbs/network`) | corners and crossings it can't meet are refused |
| `faces` | Moving, turning, deleting and splitting faces | texts and rules from `crates/kernel-solidcore`; the geometry is new | common cases; the rest is refused |
| `step` | STEP files, both ways, with exact surfaces: written as AP242, read from AP203, AP214 and AP242 | `solidcore-step-export`, `solidcore-step` and `crates/kernel-solidcore` (`step_in`) | bodies with their names and colours; no drawings, meshes or kinematics |
| `thin` | The outline of a wall along sketch lines, for thin extrudes | `crates/sketch` (`thin`) | complete |
| `sheetmetal` | Sheet metal: base, edge and contour flanges, hems, folds, jogs, tabs, corners, beads, cuts, unfolding, conversion and flat patterns | `crates/doc` (`sheet_surface`, `sheet_surface_convert`, `eval_more`) | flat and bent plates with straight bends; the rest is refused |
| `frame` | Frames of beams and tubes: members along lines and arcs, their corners, trims, end caps, plates with their mating holes, joint plates, gussets and copes; a cut list, which SolidCraft does not have | `crates/doc` (`frame_*`, `end_cap` and others), `crates/feature-frames` and `solidcore-kernel` | used by `build`; not on the page yet |
| `joints` | The joints of an assembly: read, solved, limited, driven and edited | `crates/doc` (`joints`) and `crates/engine` (`cmd/joints`) | used by `build` and the page |
| `limits` | How far a joint can go before parts meet, and how near two bodies come | `crates/engine` (`cmd/contact_sweep`, `cmd/motion_sweep`) and `crates/geom` (`bvh`) | from the bodies' meshes, as in the original |
| `flats` | Where flat parts touch as they slide or turn, on their outlines | `crates/feature-contact` | flat parts, also with holes drilled across them |
| `motion` | Motion studies: made, changed, played, charted, traced and checked for collisions | `crates/doc` and `crates/engine` (motion studies) | how deep parts are in each other, and forces, are left out |
| `components` | The components of a design: made, named, coloured, placed and removed, and bodies moved between them | `crates/engine` (`cmd/component` and others) and `crates/doc` (`document`, `assembly`) | those changes |
| `timeline` | Moving, copying and removing steps with what depends on them | `crates/engine` (`cmd/edit`) | those changes |
| `configs` | The table of configurations of a design with its bodies | `crates/engine` (`cmd/config`) | switching to a row, and changes of the table |
| `threads` | The sizes, classes and grooves of threads | `solidcore-threads` and `crates/doc` (`thread_forms`) | those tables |
| `hlr` | Which edges of a body are seen from a side, and which are hidden | `solidcore-hlr` | used by `drawing` |
| `drawing` | Technical drawings: sheets with views of a body, a border, a title block, labels and texts, saved in the design and written as SVG, DXF and PDF | `crates/doc`, `crates/engine`, `crates/geom` and `crates/io` (`drawing`, `paper`) | views, sections, details, dimensions, notes and tables; no pictures or templates yet |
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
| `sheetfile` | Flat patterns as DXF files, with layers, and their bends as a table | `crates/engine` (`cmd/sheet`) and `crates/io` (`dxf_out`) | one body to a file |
| `inspect` | What the Inspect commands say: mass and inertia, interference, clearance, continuity, radii, isocurves, combs, hole stacks (may miss a hole), silhouettes, which side points are on, comparison of two bodies, and values for shading | `crates/engine` (`cmd`), `crates/geom` (`compare`, `inertia`), `crates/feature-holes` (`hole_stacks`), `crates/kernel-solidcore` (`iso`, `continuity`, `curvature_comb`), `solidcore-ops` (`eval_surface`) and `crates/viewport` (`camera`) | without thread engagements, envelopes and mesh bodies |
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
matched, stitched, turned over and thickened; sheet metal bases, flanges, contours, paths, folds, jogs, tabs, beads, corners, hems, unfolding, perforation and conversion; frames of beams and tubes, with trims, end caps, plates, joint plates, gussets and copes;
construction planes, axes and points; and imported STEP files.

**Kinds it has no code for yet** are left out of the list above and seldom occur in the designs
compared below, so those numbers don't show them: imported meshes and free forms, rebuilt
and faired surfaces, and some rarer ones.

**How it was checked.** In four ways. First, every design file in SolidCraft's repository was opened in the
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
feature each, were built here and in the app: 52,194 of them. 45,300 came out the same. The others:

- 3,414 where this port refuses a step
- 367 where the released app is known to be off: it gives up on a step, is less exact, or its newer source says otherwise (each checked by a formula, an integral or the source)
- 1,853 where both SolidCraft and this port refuse a step
- 459 differ in the number of edges or corners
- 535 where the app refuses a step and this port builds it
- 129 differ in volume or area by more than one part in a million, or in which piece of a cut body has which name
- 17 where which piece of a cut body has which name is in doubt, and the body says so
- 21 where a step fails here and not in the app
- 6 where the bodies are not the same ones
- 93 where the released app shows two walls closer than a thousandth of the part as one, by an older rule than its source has

Volumes and areas can't show a shape that is mirrored or in the wrong place. So where the volumes agree, the
centre of mass and the outer box were compared too, for 63,020 bodies that carry no note. All agree but 104.
In 51 a sketch takes over lines of another sketch and the file was made with the two out of step (see the limits
below). 30 overlap or just touch by a few millionths of a millimetre, and their centres differ by at most two
ten-thousandths of the size. In 15 the app's box is larger by a skin of no thickness. Seven are known cases where the
app refuses a step that is built here or its own numbers are off, and one is a hexagon whose unfolding step says that
it may lie elsewhere.

The numbers of this second way are from just before this version's last four corrections. Those were compared by
themselves, before and after, on the recorded designs they concern.

Third, the samples of the demo are compared with several settings
of their parameters each: `node demo/check.mjs`.

Fourth, designs were changed: one size, or one step switched off, here and in the app, and the bodies compared again.
All 8,325 small designs with a step or a sketch on a face have been through, with 20,561 changes. The first half ran
on engines from just before this version's last corrections, the second half on this version:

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

**The two differences.** In `hairline_slivers_between_picked_regions` the volume, the area and the
modelled faces, edges and corners are the same; the app shows 8 faces, 14 edges and 10 corners
after merging some, and this port 9, 18 and 12. In `torus-touching-box-edge` a ring only just touches an edge:
volume and area agree, and the app has a sliver of an edge there that this port lacks.

**Files of older versions.** Some steps meant something else in older versions of SolidCraft. A design is read by
the rules of the format it was saved in; a step whose old meaning isn't covered is refused with the reason.

**Limits to know of.**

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
- After a Scale or an Align step a sketch can still stay in its old place when a value is changed. This is said after
  the change, but not when the file is opened again.
- Where the line of a fold or a jog halves a sheet exactly, the other half can stay in place than in SolidCraft. The
  step and the body say so. Set a fixed point on the step.
- A round along a curved edge that ends within a boss is refused, unless it runs round a whole rim. Between several
  posts on a rim SolidCraft may round only one of the gaps; this port rounds the whole rim, and the body says so.
- Shells: still refused are some with holes that cut into each other or into the edge of the body, or that lie partly
  under a block added later; ball-shaped hollows deeper than half a ball; some walls added outward that are as thick
  as the gap beside them; and one of a perforated sheet.
- Offset Face, inwards past or exactly onto an opposite wall (for example a pocket's floor moved down through a second
  pocket below): SolidCraft often refuses this because it can't show that there is room behind the face. This port
  refuses some of these moves and builds the rest, without saying that SolidCraft may refuse them.
- A face can't be moved so far that one of its edges runs over another, or that an opening leaves the face. SolidCraft
  builds some of these. Versions up to 19 built some of them slightly wrong without saying so; opening the design in
  this version shows the step as refused.
- Sketches on a wall of a contour flange, in designs from SolidCraft, could open in the wrong place in version 19 or
  earlier. This is put right by opening the design from SolidCraft again.
- Outlines taken over from another sketch stay as they were when a change moves that other sketch, and a message says
  so. If the design is then saved here and opened again, the message is missing and the old outline is still there.
  SolidCraft takes such outlines over again when it opens the file.
- The curves of a 3D sketch, in designs from SolidCraft, stay where they were saved when a parameter they depend on is
  changed, and nothing says so. In our test this was so for 88 of 201 changes.
- Sketches on the walls of sheet metal: after a change, some stay behind, and a message says so. If the design is then
  saved here and opened again, that message can be missing: this happened in 17 of 604 test cases.
- A flange between two rounded corners is built at some angles where SolidCraft refuses it by rounding (92 to 105,
  109, 111 and 112 degrees in the design we found), and nothing says so. Its volume agrees with a separate calculation.
- A colour given to a single face can be missing on parts of that face after a later step cuts it into pieces, and on
  faces of round parts such as a torus it can appear on the neighbouring piece. This affects the picture and STEP
  files, not the shape. Check face colours before you pass a STEP file on.
- SolidCraft refuses a joint plate when one of its packers has a side of about a millionth of a millimetre. Here it is
  built, and nothing says so.
- Sweeps along a spline are still refused where the path has a corner or the closed free-form profile starts inside
  a curve; rounds, chamfers, shells and moved faces beside the walls of such sweeps are refused too.
- Surface Chamfer: where the chamfer ends at a slanted edge of a sheet, its end can run over its own side beside the
  corner, by up to about 0.05 mm. SolidCraft refuses such chamfers; here some are built without a note.
- Interference and Clearance need too much memory in very large assemblies. With 500 copies of a plate Interference took
  37 seconds; with 1,000 the page stopped answering after one to two minutes, without a message. Press Stop within the
  first minute, or load the page again: it offers the design with its unsaved changes. Choosing fewer bodies to look at
  should avoid this.
- Thicken: a trimmed sheet whose remaining parts touch in only one point gives a faulty solid with volume 0, and nothing
  says so. SolidCraft refuses it.
- Sheet metal: a counterbored hole that reaches over a whole bend of small radius can take away the wrong amount of
  material, and nothing says so. In our test this was so for 55 of 151 such holes, by 6 to 400 mm³. The 284 plain and
  countersunk holes built there were right.
- A surface swept along arcs or splines thickens to the side SolidCraft chooses. Versions up to 17 sometimes took
  the other side: check older parts. A surface swept from a profile that leans on a path with a corner is refused
  where SolidCraft leaves the sheet open at the corner.
- A face or an edge picked at a point that a later step has changed is refused where two are as near: pick it again.
- Convert to Sheet Metal, up to version 19, could build a wrong body without saying so where a strip between a window
  and an edge, or between two windows, was narrower than about 3.5 times the thickness. Open such designs again.
- Sheet metal: a slightly slanted cut in a bend that ends within the thickness of the sheet can go straight through,
  and nothing says so. SolidCraft refuses such cuts. Of 400 designs made to look for this it refuses 9 that are
  built here, and 19 of about 3,600 other sheet metal designs with a cut or a hole. Not all of these are wrong, but look
  at such cuts before you use the part.
- Recognize Sheet Metal refuses a countersink in the side the sheet is made from. Cuts through a bend are refused
  when their walls are neither flat nor cylindrical, or when they reach only part of the way.
- When a cut leaves two pieces that mirror each other, they can be numbered the other way round than in SolidCraft,
  and nothing says so.
- A mirrored part whose plane is a construction plane on a face that has moved, and, in designs with captured
  positions, mirrored parts and parts moved by a typed parameter, can stand elsewhere after a change. They say so.
- Motion: missing are how deep parts are in each other, a time limit for the check, keeping a traced path, saving a
  study as an animation, and simulating motion with forces. Round parts stop where they touch; SolidCraft stops them
  up to about 0.05 mm or 0.6 degrees earlier.
- Pictures placed in a design (canvases and decals) are kept when it is saved, but not shown yet.
- Giving a colour to the second or a further copy of a component does nothing, and nothing says so. Choose the first copy
  instead: its colour is for all of them.
- Drawings that are set to follow the model only when they are updated (`"updates": "deferred"` in the file) are drawn
  here from the model as it is now, and nothing says so. SolidCraft keeps showing the last update.
- Drawings: sketches, fills and symbols on a sheet are shown but can't be added or changed yet. Left out are pictures
  and logos, templates, shaded views, and views of meshes, of linked designs and of designs with threads that are
  noted but not cut.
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
