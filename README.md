# solidcraft, in MoonBit

A port, in progress, of the headless core of
[SolidCraft](https://github.com/tangency-labs/solidcraft), a parametric CAD
program written in Rust. It is an independent project, not SolidCraft itself.

**This is a part of it.** SolidCraft is about 4.8 million lines of Rust without its
tests; what is here is about 516,000 lines. It opens SolidCraft's design files, solves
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
  the smallest radius, curvature, draft angles and overhangs shown in colours; kept views and notes.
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
  by gears, racks, screws and cams, and move them until they meet.
- **Drawings.** Sheets with views of a body from any side, hidden lines worked out, with a
  scale of their own, moved and added to; dimensions of lengths, diameters, radii and angles;
  enlarged details; saved in the design, or as SVG or DXF.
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
| `components` | The components of a design: made, named, coloured, placed and removed, and bodies moved between them | `crates/engine` (`cmd/component` and others) and `crates/doc` (`document`, `assembly`) | those changes |
| `timeline` | Moving, copying and removing steps with what depends on them | `crates/engine` (`cmd/edit`) | those changes |
| `configs` | The table of configurations of a design with its bodies | `crates/engine` (`cmd/config`) | switching to a row, and changes of the table |
| `threads` | The sizes, classes and grooves of threads | `solidcore-threads` and `crates/doc` (`thread_forms`) | those tables |
| `hlr` | Which edges of a body are seen from a side, and which are hidden | `solidcore-hlr` | used by `drawing` |
| `drawing` | Technical drawings: sheets with views of a body, a border, a title block, labels and texts, saved in the design and written as SVG and DXF | `crates/doc`, `crates/engine`, `crates/geom` and `crates/io` (`drawing`, `paper`) | views, dimensions and details; no sections yet |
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
| `inspect` | What the Inspect commands say: mass and inertia, interference, clearance, continuity, radii, isocurves, combs, hole stacks, silhouettes, which side points are on, comparison of two bodies, and values for shading | `crates/engine` (`cmd`), `crates/geom` (`compare`, `inertia`), `crates/feature-holes` (`hole_stacks`), `crates/kernel-solidcore` (`iso`, `continuity`, `curvature_comb`), `solidcore-ops` (`eval_surface`) and `crates/viewport` (`camera`) | without thread engagements, envelopes and mesh bodies |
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

**How it was checked.** In three ways. First, every design file in SolidCraft's repository was opened in the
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
feature each, were built here and in the app: 47,342 of them. 40,736 came out the same. The others:

- 3,701 where this port refuses a step
- 194 where the released app is known to be off: it gives up on a step, is less exact, or its newer source says otherwise (each checked by a formula, an integral or the source)
- 1,665 where both SolidCraft and this port refuse a step
- 520 differ in the number of edges or corners
- 276 where the app refuses a step and this port builds it
- 107 differ in volume or area by more than one part in a million, or in which piece of a cut body has which name
- 16 where which piece of a cut body has which name is in doubt, and the body says so
- 32 where a step fails here and not in the app
- 93 where the released app shows two walls closer than a thousandth of the part as one, by an older rule than its source has
- 2 where the bodies are not the same ones

Volumes and areas can't show a shape that is mirrored or in the wrong place. So where the volumes agree, the
centre of mass and the outer box were compared too, for 57,877 bodies that carry no note. All agree but 28.
Seven of these are known cases where the app refuses a step that is built here or its own numbers are off. In 12 the
app's box is larger by a skin of no thickness, one is a sliver, and one centre is off by four millionths of the size.
Seven are sheets in the right shape at the wrong place: six folded exactly in the middle (see the limits below) and
one hexagon whose unfolding step says that it may lie elsewhere.

Third, the samples of the demo are compared with several settings
of their parameters each: `node demo/check.mjs`.

**The two differences.** In `hairline_slivers_between_picked_regions` the volume, the area and the
modelled faces, edges and corners are the same; the app shows 8 faces, 14 edges and 10 corners
after merging some, and this port 9, 18 and 12. In `torus-touching-box-edge` a ring only just touches an edge:
volume and area agree, and the app has a sliver of an edge there that this port lacks.

**Files of older versions.** Some steps meant something else in older versions of SolidCraft. A design is read by
the rules of the format it was saved in; a step whose old meaning isn't covered is refused with the reason.

**Limits to know of.**

- **After changing a size in a design made in SolidCraft, check sketches that lie on the side or the end of an
  extrusion, and what is made from them.** When the body under them is moved by the change, such a sketch can stay
  where it was, and nothing says so. A design that is only opened is right, and so are sketches placed on faces
  here. This will be mended in the next version.
- A round along a curved edge that ends within a boss is refused, unless it runs round a whole rim
  and no other boss or hole stands within 2.5 of its radii: between several, SolidCraft leaves some
  of the edge as it was, by no rule that could be found.
- A mirrored part whose plane is a construction plane on a face that has moved, and, in designs with
  captured positions, mirrored parts and parts moved by a typed parameter, can stand elsewhere after a
  change. They say so; SolidCraft puts them right at the next change there.
- Two kinds of shell are refused, because SolidCraft cuts them in a way this port doesn't yet: a pocket
  that ends nearer to an opened face than the wall is thick, and walls outwards or to both sides where
  part of the body rises above an opened face. Versions up to 17 built them with a wrong volume and
  didn't say so: check older parts of these kinds.
- A surface swept along arcs or splines now thickens to the side SolidCraft chooses. Versions up to 17
  sometimes took the other side: check older parts. A sweep whose profile isn't drawn at the start of
  its path is refused where the path begins with an arc or has a sharp corner there.
- An edge picked at a point that a later cut has taken away, such as a notch in the middle of a rounded edge, is
  refused where another edge is as near: pick the edge again. Versions up to 18 could round the wrong one and
  didn't say so: check older parts of this kind.
- A sketch that holds where it goes through a body (Intersect), a body's whole outline or an included shape doesn't
  follow when that body is changed here. A note says so while the design is open, but not after it is saved and
  opened again. SolidCraft puts it right. This will be mended in the next version.
- A surface swept from a profile that leans on a path with a corner is refused where SolidCraft leaves the
  sheet open at the corner. Versions up to 18 closed it, with an area up to 4 % off, and didn't say so.
- A face picked exactly on a round rim, for Offset Face and the like, can be another than SolidCraft takes when
  its name is lost: click inside the face. This will be mended in the next version.
- Recognize Sheet Metal can lose a counterbore on the inside of a tray, and nothing says so. Compare the holes
  before and after the step. This will be mended in the next version.
- Hole stacks, in the Inspect menu, can miss a hole, and doesn't say so. Don't count on it for a complete list.
- Offset Face can build a slightly wrong body, and nothing says so, when the moved face reaches an edge it didn't
  touch before: up to 0.1 % of the volume in the design we found. SolidCraft refuses such a move.
- In a design from SolidCraft, a sketch on a wall of a contour flange can open in the wrong place, with what is made
  from it, and nothing says so. Compare such parts with SolidCraft. This will be mended.
- **Check countersunk and counterbored holes in flat patterns and their DXF files before cutting.** Many are too
  small there: the flat was wrong in 78 of 167 designs with such holes, most of them made to provoke this, at worst
  with a hole of 3 mm instead of 8.27. A hole that just touches the start of a bend or the edge of the sheet can be missing. The
  flat only says that a recess isn't shown. Plain holes elsewhere are right, and so is the folded part. This
  will be mended in the next version.
- Sweeps along a spline: a profile with smooth joins, such as a rounded rectangle, gives one wall all round where
  SolidCraft has one for each side, and a surface from a circle drawn in pieces has more walls than there. Shape and
  size are right, but check later steps that pick such a wall or its edges. This will be mended in the next version.
- Where the line of a fold or a jog halves a sheet exactly, the other half can stay in place than in SolidCraft, and
  nothing says so: 6 of 120 designs made to provoke this. Set a fixed point on the step.
- Combine refuses a tool that belongs to another placement of the same part; SolidCraft makes the cut.
- STEP, STL, 3MF and OBJ files of a perforated sheet lack its holes, unless the perforation is cut into the bent
  part too (a choice of the step). The page says so. The flat pattern's DXF always has them.
- A body that has both a colour and a material from its file is shown in the file's colour.
- Colours of an imported STEP file are not shown, and the STEP files written here have no colours of
  single faces.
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
