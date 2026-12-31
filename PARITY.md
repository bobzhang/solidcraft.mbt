# Parity with SolidCraft

What this port has of the 1182 commands of SolidCraft at 07c0cabe. Written by `node demo/parity.mjs` from `demo/parity.json`; change that file, not this one.

Of 1129 commands that make sense in a web page, 665 can be done in it and 173 partly; designs made with 2 more open and rebuild. 289 are not there.

"Partly" is also said where the page has the tool but SolidCraft's own window for the command offers more, such as a chamfer by two distances. What only a command's text can ask for in SolidCraft isn't counted. Compared window by window: solids, surfaces, construction geometry, sheet metal, plastic parts, frames, sketches and joints. The other rows, such as drawings, the rest of the assemblies, files and views, were gone through by what their commands take and what the page offers, not with every window beside it, so a few that say "page" may still offer less than SolidCraft does.

Not counted are 42 more that SolidCraft itself only plans.

Earlier versions of this list were too short: they followed SolidCraft's own docs/features.md, which is older than its source. 219 commands came in when the list was taken from the source.

- **Page**: a person can do it in the demo; known limits are named.
- **Partly**: some of it; the reason is given.
- **Engine**: a design that uses it opens and rebuilds; the page has no tool for it.
- **Outside**: makes no sense in a web page.

| Area | Commands | Page | Partly | Engine | No | Outside |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Sketch | 170 | 128 | 20 | 1 | 21 | 0 |
| Solid modelling | 50 | 21 | 26 | 0 | 3 | 0 |
| Surfaces | 33 | 9 | 14 | 1 | 9 | 0 |
| Construction geometry | 25 | 18 | 6 | 0 | 1 | 0 |
| Sheet metal | 22 | 10 | 8 | 0 | 4 | 0 |
| Plastic parts | 7 | 3 | 1 | 0 | 3 | 0 |
| Components | 40 | 31 | 3 | 0 | 6 | 0 |
| Assembly joints | 21 | 17 | 4 | 0 | 0 | 0 |
| Configurations | 10 | 10 | 0 | 0 | 0 | 0 |
| Timeline | 27 | 24 | 0 | 0 | 3 | 0 |
| Inspect | 44 | 44 | 0 | 0 | 0 | 0 |
| Files | 37 | 6 | 13 | 0 | 10 | 8 |
| Documents | 5 | 4 | 0 | 0 | 1 | 0 |
| Edit | 5 | 5 | 0 | 0 | 0 | 0 |
| appearance | 10 | 6 | 1 | 0 | 3 | 0 |
| assembly | 12 | 12 | 0 | 0 | 0 | 0 |
| body | 9 | 5 | 2 | 0 | 2 | 0 |
| browser | 19 | 12 | 7 | 0 | 0 | 0 |
| canvas | 8 | 6 | 0 | 0 | 2 | 0 |
| contact | 7 | 7 | 0 | 0 | 0 | 0 |
| diagnostics | 8 | 0 | 0 | 0 | 0 | 8 |
| document | 10 | 5 | 0 | 0 | 5 | 0 |
| drawing | 125 | 99 | 20 | 0 | 6 | 0 |
| engine | 3 | 0 | 0 | 0 | 0 | 3 |
| explode | 4 | 4 | 0 | 0 | 0 | 0 |
| expr | 1 | 1 | 0 | 0 | 0 | 0 |
| face | 1 | 0 | 1 | 0 | 0 | 0 |
| form | 45 | 30 | 2 | 0 | 13 | 0 |
| frame | 18 | 11 | 4 | 0 | 3 | 0 |
| layout | 6 | 0 | 0 | 0 | 6 | 0 |
| library | 18 | 0 | 0 | 0 | 13 | 5 |
| material | 8 | 3 | 3 | 0 | 2 | 0 |
| mesh | 3 | 0 | 2 | 0 | 1 | 0 |
| model | 7 | 3 | 0 | 0 | 4 | 0 |
| motion | 13 | 8 | 1 | 0 | 4 | 0 |
| note | 4 | 4 | 0 | 0 | 0 | 0 |
| occurrence | 9 | 8 | 1 | 0 | 0 | 0 |
| panel | 25 | 3 | 2 | 0 | 20 | 0 |
| parameters | 18 | 14 | 4 | 0 | 0 | 0 |
| parts | 6 | 4 | 2 | 0 | 0 | 0 |
| plugin | 16 | 0 | 0 | 0 | 0 | 16 |
| pointcloud | 6 | 6 | 0 | 0 | 0 | 0 |
| pulley | 1 | 1 | 0 | 0 | 0 | 0 |
| render | 65 | 2 | 4 | 0 | 59 | 0 |
| scan | 1 | 0 | 0 | 0 | 1 | 0 |
| select | 12 | 5 | 3 | 0 | 4 | 0 |
| selection | 2 | 0 | 1 | 0 | 1 | 0 |
| settings | 7 | 0 | 0 | 0 | 7 | 0 |
| shaft_spline | 1 | 1 | 0 | 0 | 0 | 0 |
| storage | 5 | 0 | 0 | 0 | 0 | 5 |
| tab | 31 | 11 | 3 | 0 | 9 | 8 |
| ui | 6 | 2 | 0 | 0 | 4 | 0 |
| view | 64 | 35 | 10 | 0 | 19 | 0 |
| weld | 16 | 13 | 2 | 0 | 1 | 0 |
| window | 1 | 0 | 0 | 0 | 1 | 0 |
| annotation | 19 | 0 | 0 | 0 | 19 | 0 |
| assemble | 3 | 2 | 1 | 0 | 0 | 0 |
| bend_note | 3 | 0 | 0 | 0 | 3 | 0 |
| gear | 2 | 0 | 2 | 0 | 0 | 0 |
| generator | 6 | 0 | 0 | 0 | 6 | 0 |
| markup | 9 | 0 | 0 | 0 | 9 | 0 |
| route | 7 | 6 | 0 | 0 | 1 | 0 |
| named_selection | 6 | 6 | 0 | 0 | 0 | 0 |
| **All** | 1182 | 665 | 173 | 2 | 289 | 53 |

## Sketch

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Center Point Arc | `sketch.arc.center_point` | page |  |
| Tangent Arc | `sketch.arc.tangent` | page |  |
| 3-Point Arc | `sketch.arc.three_point` | page |  |
| 3D Arc | `sketch.arc3d` | page |  |
| AutoConstrain | `sketch.auto_constrain` | page | “Constrain all”, with or without sizes; the tolerances are the original's own. |
| AutoConstrain from Datum | `sketch.auto_constrain_from_datum` | page | “Constrain all” with one point selected. |
| Blend Curve | `sketch.blend_curve` | partly | Touching smoothly or with the same bend; not the two smoother ways, G3 and G4. |
| Break | `sketch.break` | page |  |
| Break Link | `sketch.break_link` | page |  |
| Cancel Sketch | `sketch.cancel` | page |  |
| Centerline | `sketch.centerline` | page |  |
| Chain | `sketch.chain` | page |  |
| Distance and Angle Chamfer | `sketch.chamfer.distance_angle` | partly | One corner at a time, each with sizes of its own. |
| Equal Distance Chamfer | `sketch.chamfer.equal_distance` | partly | One corner at a time, each with a size of its own. |
| Two Distance Chamfer | `sketch.chamfer.two_distance` | partly | One corner at a time, each with sizes of its own. |
| Center Diameter Circle (C) | `sketch.circle.center` | page |  |
| 3-Point Circle | `sketch.circle.three_point` | page |  |
| 3-Tangent Circle | `sketch.circle.three_tangent` | page |  |
| 2-Point Circle | `sketch.circle.two_point` | page |  |
| 2-Tangent Circle | `sketch.circle.two_tangent` | page |  |
| Conic Curve | `sketch.conic` | page |  |
| Sketch Constrainer | `sketch.constrainer` | page | “What fits best”. |
| Along Axis | `sketch.constraint.along_axis` | page |  |
| Coincident | `sketch.constraint.coincident` | page |  |
| Collinear | `sketch.constraint.collinear` | page |  |
| Concentric | `sketch.constraint.concentric` | page |  |
| Curvature | `sketch.constraint.curvature` | page |  |
| Equal | `sketch.constraint.equal` | page |  |
| Fix/Unfix | `sketch.constraint.fix` | page |  |
| Horizontal | `sketch.constraint.horizontal` | page |  |
| Horizontal/Vertical | `sketch.constraint.horizontal_vertical` | page | As two buttons. |
| MidPoint | `sketch.constraint.midpoint` | page |  |
| Parallel | `sketch.constraint.parallel` | page |  |
| Perpendicular | `sketch.constraint.perpendicular` | page |  |
| Polygon | `sketch.constraint.polygon` | page | “Regular polygon”, with the lines selected. |
| Symmetry | `sketch.constraint.symmetry` | page |  |
| Tangent | `sketch.constraint.tangent` | page |  |
| Vertical | `sketch.constraint.vertical` | page |  |
| Normal/Construction (X) | `sketch.construction` | page |  |
| Construction Line | `sketch.construction_line` | page |  |
| Construction Line at Angle | `sketch.construction_line.angle` | page |  |
| Angle Bisector | `sketch.construction_line.bisector` | page |  |
| Horizontal Construction Line | `sketch.construction_line.horizontal` | page |  |
| Parallel Construction Line | `sketch.construction_line.parallel` | page |  |
| Perpendicular Construction Line | `sketch.construction_line.perpendicular` | page |  |
| Tangent at Curve Point | `sketch.construction_line.tangent_at` | page |  |
| Tangent through External Point | `sketch.construction_line.tangent_external` | page |  |
| Common Tangent | `sketch.construction_line.tangent_two` | page |  |
| Vertical Construction Line | `sketch.construction_line.vertical` | page |  |
| Copy Sketch Entities | `sketch.copy` | page |  |
| Create Sketch | `sketch.create` | page |  |
| 3D Sketch | `sketch.create3d` | page |  |
| Coordinate Crosshairs | `sketch.crosshairs` | page |  |
| Cut Sketch Entities | `sketch.cut` | page |  |
| Delete Sketch Entities | `sketch.delete` | page |  |
| Detach Sketch Point | `sketch.detach_point` | page |  |
| Sketch Dimension (D) | `sketch.dimension` | page |  |
| Move Dimension Text | `sketch.dimension_text` | page | Drag the size. |
| Drag Sketch Geometry | `sketch.drag` | page |  |
| End Sketch Drag | `sketch.drag_end` | page |  |
| Edit Sketch | `sketch.edit` | page |  |
| Edit Text | `sketch.edit_text` | partly | What the tool Text sets, one text at a time. |
| Ellipse | `sketch.ellipse` | page |  |
| Equation Curve | `sketch.equation_curve` | partly | Curves in the plane of the sketch; not yet with a formula for z. |
| Edit Equation Curve | `sketch.equation_curve.edit` | partly | “Change the formulas”; not those of a 3D curve. |
| Save As DXF | `sketch.export_dxf` | page | “Sketch” under Export: exact curves, or arcs and lines within 0.001 mm. |
| Save As SVG | `sketch.export_svg` | page |  |
| Extend | `sketch.extend` | page |  |
| Fillet | `sketch.fillet` | partly | One corner at a time, each with a radius of its own. |
| Finish Sketch | `sketch.finish` | page |  |
| Finish with AutoConstrain | `sketch.finish_auto_constrain` | page | “Constrain all”, then Finish. |
| Freeze Link | `sketch.freeze_link` | page |  |
| Constraint Glyphs | `sketch.glyphs` | page |  |
| Include 3D Geometry | `sketch.include_3d` | engine | Opens as it was saved; an outline is followed where it is lines, arcs and circles. |
| Infinite Line | `sketch.infinite` | page |  |
| Insert Airfoil | `sketch.insert_airfoil` | page |  |
| Insert DXF | `sketch.insert_dxf` | partly | Into a sketch, on its plane; no 3D lines. |
| Insert SVG | `sketch.insert_svg` | page |  |
| Intersect | `sketch.intersect` | partly | Lines, arcs and circles; a cut that leaves another curve is refused. Bodies only, no planes, axes or sketch curves. |
| Line (L) | `sketch.line` | page |  |
| Midpoint Line | `sketch.line.midpoint` | page |  |
| 3D Line | `sketch.line3d` | page |  |
| Show/Hide Projection | `sketch.link_visibility` | page |  |
| Loose Ends | `sketch.loose_ends` | page |  |
| Tie Loose Ends | `sketch.loose_ends.tie` | page |  |
| Merge Lines | `sketch.merge_lines` | page |  |
| Mirror | `sketch.mirror` | page |  |
| Move/Copy Sketch Entities (M) | `sketch.move` | page |  |
| Move 3D Point | `sketch.move3d` | page |  |
| Drag Sketch Point | `sketch.move_point` | page |  |
| Offset (O) | `sketch.offset` | partly | One distance, to one side or both; no other distance for the second side, not several one behind the other, nor with loose ends. |
| Break Offset Association | `sketch.offset.break` | page |  |
| Sketch Palette Options | `sketch.options` | partly | The grid of the page has its own switch, and drawing off the plane is a tool of its own. |
| Paste Sketch Entities | `sketch.paste` | page |  |
| Circular Pattern | `sketch.pattern.circular` | partly | By number and angle; not centred on the original. |
| Rectangular Pattern | `sketch.pattern.rectangular` | partly | By number and distance, along the sketch or a line; not by the whole length, a list of distances, or centred, and the second direction is square to the first. |
| Point | `sketch.point` | page |  |
| Divide Curve | `sketch.point.divide` | page |  |
| 3D Point | `sketch.point3d` | page |  |
| Circumscribed Polygon | `sketch.polygon.circumscribed` | page |  |
| Edge Polygon | `sketch.polygon.edge` | page |  |
| Inscribed Polygon | `sketch.polygon.inscribed` | page |  |
| Project (P) | `sketch.project` | partly | Faces and edges of a body whose edges are straight, or round and faced by the sketch; they follow the body. Not yet: corners, whole bodies, splines, lines of other sketches, bodies of another component. |
| Center Rectangle | `sketch.rectangle.center` | page |  |
| Edge Center Rectangle | `sketch.rectangle.edge_center` | page |  |
| Rounded Rectangle | `sketch.rectangle.rounded` | page |  |
| 3-Point Rectangle | `sketch.rectangle.three_point` | page |  |
| 2-Point Rectangle (R) | `sketch.rectangle.two_point` | page |  |
| Redefine Sketch Plane | `sketch.redefine` | page |  |
| Sketch References | `sketch.references` | partly | each outline with its body, and whether it is frozen, hidden or its body went; that a frozen one has fallen behind shows only when it is read again |
| Remove Projection | `sketch.remove_link` | page |  |
| Repair Link | `sketch.repair_link` | partly | for an outline that leaves the same kind of lines as the old one |
| Replace Sketch | `sketch.replace` | page |  |
| Resume Link | `sketch.resume_link` | page |  |
| Sketch Scale | `sketch.scale` | page |  |
| Center Point Arc Slot | `sketch.slot.arc_center` | page |  |
| Three Point Arc Slot | `sketch.slot.arc_three_point` | page |  |
| Center Point Slot | `sketch.slot.center_point` | page |  |
| Center to Center Slot | `sketch.slot.center_to_center` | page |  |
| Overall Slot | `sketch.slot.overall` | page |  |
| Snap Inference | `sketch.snap` | page |  |
| Solve Sketch | `sketch.solve` | page |  |
| Control Point Spline with Knots | `sketch.spline.control_knots` | page | The points are typed or pasted. |
| Control Point Spline | `sketch.spline.control_point` | page |  |
| Control Point Spline (Degree 5) | `sketch.spline.control_point_5` | page |  |
| Add Control Polygon | `sketch.spline.control_polygon` | page |  |
| Fit Point Spline | `sketch.spline.fit_point` | page |  |
| Fit Spline Within Tolerance | `sketch.spline.fit_tolerance` | page | The points are typed or pasted. |
| Add Tangent Handles | `sketch.spline.handles` | page |  |
| Add Spline Point | `sketch.spline.insert_point` | page |  |
| Remove Spline Point | `sketch.spline.remove_point` | page |  |
| Reset Tangent Handles | `sketch.spline.reset_handles` | page |  |
| Reverse Spline Direction | `sketch.spline.reverse` | page |  |
| 3D Spline | `sketch.spline3d` | page |  |
| 3D Control Point Spline | `sketch.spline3d.control_point` | page |  |
| Text | `sketch.text` | partly | Lines of text in the built-in font, turned, set from their beginning, middle or end; numbers only. Not yet: other fonts, spacing, text along a curve, sizes that follow a parameter, scripts whose letters join. |
| Toggle Radius / Diameter | `sketch.toggle_diameter` | page |  |
| Toggle Driven Dimension | `sketch.toggle_driven` | page |  |
| Transform (G) | `sketch.transform` | partly | As Move, Turn and Scale; stretching in one direction is missing. |
| Trim (T) | `sketch.trim` | page |  |
| Trim Along Path | `sketch.trim.path` | page |  |
| Update References | `sketch.update_references` | partly | all the others are read whenever the design is worked out; places of joints are not captured with it, and linked files are read again from Components |
| Dimension Tolerance | `sketch.dimension_tolerance` | page |  |
| Sketch Color | `sketch.set_color` | page |  |
| Make Group | `sketch.group.make` | page |  |
| Ungroup | `sketch.group.ungroup` | page |  |
| Group Properties | `sketch.group.properties` | page |  |
| Edit Group Contents | `sketch.group.open` | page |  |
| Close Group | `sketch.group.close` | page |  |

Not there: `sketch.auto_project`, `sketch.brush_3d`, `sketch.constraint.on_plane`, `sketch.draw.dimensioned`, `sketch.drawing_bounds`, `sketch.edit_ink`, `sketch.erase_ink`, `sketch.fit_curves_to_section`, `sketch.inspect`, `sketch.intersection_curve`, `sketch.isoparametric_curve`, `sketch.move_ink`, `sketch.move_points`, `sketch.paste_ink`, `sketch.project_to_surface`, `sketch.scale_ink`, `sketch.spun_profile`, `sketch.unlink_curve_group`, `sketch.blend_curve3d`, `sketch.helix`, `sketch.constraint.pierce`.

## Solid modelling

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Align | `solid.align` | partly | All three directions are always aligned; they can't be chosen one by one. |
| Boundary Fill | `solid.boundary_fill` | page |  |
| Bounding Solid | `solid.bounding_solid` | page |  |
| Box | `solid.box` | page |  |
| Cell Grid | `solid.cell_grid` | partly | One cell size; no separate pitches, shift of rows or keep-out areas. |
| Chamfer | `solid.chamfer` | partly | One distance for all edges; not two distances, nor a distance and an angle, and always with the edges that run on smoothly. |
| Coil | `solid.coil` | page |  |
| Combine | `solid.combine` | partly | Without a gap, rounded edges or a placement of the tools. |
| Cone | `solid.cone` | partly | Placed by a click or typed numbers; not by distances from edges. |
| Cylinder | `solid.cylinder` | partly | Placed by a click or typed numbers; not by distances from edges. |
| Dogbone | `solid.dogbone` | page |  |
| Dome | `solid.dome` | page |  |
| Draft | `solid.draft` | partly | One side at a time, sloped from a base plane or a construction plane; not from a flat face. |
| Emboss | `solid.emboss` | partly | Turned, but not moved in the plane. |
| Extrude (E) | `solid.extrude` | partly | A distance, up to a face or through everything; not to the next body, nor from another face. |
| Fillet (F) | `solid.fillet` | partly | One radius for all edges picked, always with the edges that run on smoothly; no setback at corners. |
| Finger Joint | `solid.finger_joint` | page |  |
| Hole (H) | `solid.hole` | partly | At a point of a face or the points of a sketch, sized for metric screws and threads; not up to a face, no inch sizes. |
| Loft | `solid.loft` | partly | Through sketches; no rails, points or tangency at the ends. |
| Mirror | `solid.mirror` | partly | Bodies and steps, across a plane; not single faces. |
| Move/Copy (M) | `solid.move` | page |  |
| Offset Face | `solid.offset_face` | page |  |
| Circular Pattern | `solid.pattern.circular` | partly | Bodies and steps about the origin axes or a construction axis; not about an edge. |
| Pattern on Path | `solid.pattern.path` | partly | Along the lines of a sketch from their start; not along edges, nor from another place on them. |
| Rectangular Pattern | `solid.pattern.rectangular` | partly | Bodies and steps along the origin axes; not up to an object. |
| Pipe | `solid.pipe` | partly | Along the lines of a sketch; not along edges of a body. |
| Press Pull (Q) | `solid.press_pull` | partly | Move Face pushes faces; Extrude does the regions. |
| Remove | `solid.remove` | page |  |
| Replace Face | `solid.replace_face` | page |  |
| Revolve | `solid.revolve` | page |  |
| Rib | `solid.rib` | partly | Along all lines of a sketch; no slope of the walls, not to both sides. |
| Scale | `solid.scale` | partly | One factor for all directions, about the middle or the origin; not a factor for each direction, nor about a point picked. |
| Shell | `solid.shell` | page |  |
| Sphere | `solid.sphere` | page |  |
| Split Body | `solid.split_body` | partly | Along a plane, a flat face or a line of a sketch; not along curves or surfaces. |
| Split Face | `solid.split_face` | page |  |
| Sweep | `solid.sweep` | partly | Along the lines of a sketch; no rails, no edges of a body as the path. |
| Tab and Slot | `solid.tab_slot` | partly | The number of tabs, their width and the play; none of the other measures, such as spacing, reliefs or how far they stand out. |
| Thread | `solid.thread` | partly | Over the whole wall in the usual class; no length, class, several starts or measures of one's own. |
| Torus | `solid.torus` | page |  |
| Transform Face | `solid.transform_face` | page |  |
| Web | `solid.web` | partly | Along all lines of a sketch; no slope of the walls, not to both sides. |
| Wedge | `solid.wedge` | page |  |
| Living Hinge | `solid.living_hinge` | page |  |
| Parting Draft | `solid.parting_draft` | page |  |
| Solid Sweep | `solid.solid_sweep` | partly | No turning along the way; a ball or a turned body goes along straight lines only. |
| Vertex Chamfer | `solid.vertex_chamfer` | page |  |

Not there: `solid.convert_blend`, `solid.loft.handles`, `solid.cam`.

## Surfaces

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Blend Surface | `surface.blend` | partly | How smoothly it meets each side; no bulge, and not joined to the surfaces. |
| Boundary Surface | `surface.boundary` | partly | Between two to four lines of one sketch; no smooth start from neighbours. |
| Surface Chamfer | `surface.chamfer` | partly | One or two distances; not a distance and an angle, and it doesn't extend the surfaces. |
| Extend | `surface.extend` | partly | By a distance; not up to something, nor at an angle. |
| Surface Extrude | `surface.extrude` | partly | By a distance; not up to something, no slope. |
| Fair Surface | `surface.fair` | page |  |
| Surface Fillet | `surface.fillet` | partly | Only as far as both surfaces reach; it doesn't extend them. |
| Surface Loft | `surface.loft` | partly | Through the lines of sketches; no rails, centre line or edges. |
| Match Surface | `surface.match` | page |  |
| Midsurface | `surface.midsurface` | partly | The walls are clicked one by one; pairs aren't found and proposed. |
| Offset Surface | `surface.offset` | partly | One face at a time, without those that run on smoothly from it. |
| Patch | `surface.patch` | partly | All edges meet the faces beside them in the same way. |
| Reverse Normal | `surface.reverse_normal` | page |  |
| Surface Revolve | `surface.revolve` | partly | About an axis of the design; not about a line, nor to both sides. |
| Ruled Surface | `surface.ruled` | page |  |
| Stitch | `surface.stitch` | page |  |
| Surface Sweep | `surface.sweep` | partly | Along the lines of a sketch; twist and size at the end only for a closed section, no rails. |
| Thicken | `surface.thicken` | partly | Always a new body; not joined to or cut from another. |
| Trim | `surface.trim` | partly | By a plane, a face, a whole surface, the lines of a sketch, or two by each other; not yet lines at an angle, some lines only, or several parts kept. |
| Unstitch | `surface.unstitch` | page |  |
| Untrim | `surface.untrim` | page |  |
| Edit Face | `surface.edit_face` | page |  |
| Surface from Net | `surface.from_net` | engine |  |
| Rebuild Surface | `surface.rebuild` | page |  |

Not there: `surface.midsurface_analyze`, `surface.morph`, `surface.offset_curve`, `surface.loft.handles`, `surface.tspline`, `surface.tspline.move_points`, `surface.tspline.split`, `surface.tspline.merge`, `surface.tspline.net`.

## Construction geometry

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Axis | `construct.axis` | page |  |
| Axis Through Edge | `construct.axis.edge` | page |  |
| Axis Perpendicular To Face or Plane | `construct.axis.normal_to_face` | page |  |
| Axis Through Cylinder/Cone/Torus | `construct.axis.through_cylinder` | page |  |
| Axis Through Two Planes | `construct.axis.two_planes` | page |  |
| Axis Through Two Points | `construct.axis.two_points` | page |  |
| Plane | `construct.plane` | page |  |
| Plane at Angle | `construct.plane.at_angle` | partly | About a line in the plane; a line elsewhere can't give the direction only. |
| Plane Through Axis And Point | `construct.plane.axis_point` | partly | Lines of a construction or an axis work, edges of a body are refused. |
| Midplane | `construct.plane.midplane` | page |  |
| Offset Plane | `construct.plane.offset` | page |  |
| Perpendicular Plane | `construct.plane.perpendicular` | partly | Lines of a construction or an axis work, edges of a body are refused. |
| Plane Through Point, Square To Line | `construct.plane.square_to_line` | page |  |
| Tangent Plane | `construct.plane.tangent` | page |  |
| Plane Through Three Points | `construct.plane.three_points` | page |  |
| Plane Through Two Edges | `construct.plane.two_edges` | partly | Lines of a construction or an axis work, edges of a body are refused. |
| Point | `construct.point` | page |  |
| Point Along Path | `construct.point.along_path` | partly | Along one edge; not along those that run on smoothly from it. |
| Point at Average of Points | `construct.point.average` | page |  |
| Point At Center Of Circle/Sphere/Torus | `construct.point.center` | page |  |
| Point At Edge And Plane | `construct.point.edge_plane` | partly | Where there are two crossings, the other one can't be chosen. |
| Point Through Three Planes | `construct.point.three_planes` | page |  |
| Point Through Two Edges | `construct.point.two_edges` | page |  |
| Point At Vertex | `construct.point.vertex` | page |  |

Not there: `construct.plane.along_path`.

## Sheet metal

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Bead | `sheet.bead` | page |  |
| Convert to Sheet Metal | `sheet.convert` | partly | With a thickness and a bend radius; the rule and the side can't be chosen, and the body isn't kept. |
| Corner Join | `sheet.corner_join` | page |  |
| Export Bend Table | `sheet.export_bend_table` | page |  |
| Export Flat Pattern as DXF | `sheet.export_dxf` | page |  |
| Flange | `sheet.flange` | partly | Plain walls along whole edges; no ends set back, reliefs, contours or rules. Base plates have a tool of their own. |
| Create Flat Pattern | `sheet.flat_pattern` | partly | The sheet can be laid flat; there is no flat pattern beside the model. |
| Fold | `sheet.fold` | page |  |
| Hem | `sheet.hem` | partly | Closed hems only, without a gap. |
| Sheet Metal Rules | `sheet.manage_rules` | partly | A rule is made from a thickness and a bend radius; there is no list to edit. |
| Path Flange | `sheet.path_flange` | page |  |
| Perforate | `sheet.perforate` | partly | Round holes only, in the flat pattern or cut into the bent part too. |
| Recognize Sheet Metal | `sheet.recognize` | partly | With the rule it finds; another one can't be chosen. |
| Refold | `sheet.refold` | page |  |
| List Sheet Metal Rules | `sheet.rules` | partly | A rule is made from a thickness and a bend radius; there is no list to edit. |
| Tab | `sheet.tab` | page |  |
| Unfold | `sheet.unfold` | page |  |
| Jog | `sheet.jog` | page |  |

Not there: `sheet.hardware`, `sheet.measure_body`, `sheet.rule_library`, `sheet.bend_notes.add`.

## Plastic parts

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Boss | `plastic.boss` | partly | With a hole, slope and ribs; not rounded at the foot. |
| Lip | `plastic.lip` | page |  |
| Rest | `plastic.rest` | page |  |
| Snap Fit | `plastic.snap_fit` | page |  |

Not there: `plastic.assign_rule`, `plastic.manage_rules`, `plastic.rules`.

## Components

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Activate Component | `component.activate` | page |  |
| Activate Parent | `component.activate.parent` | page |  |
| Break Link | `component.break_link` | page |  |
| Capture Position | `component.capture_position` | page |  |
| Find Identical Copies | `component.copies` | page |  |
| Paste Bodies | `component.copy_bodies` | page |  |
| New Component | `component.create` | page |  |
| Cycle Component Color | `component.cycle_color` | page |  |
| Delete Component | `component.delete` | page |  |
| Extract to File | `component.extract` | page |  |
| Create Components from Bodies | `component.from_bodies` | page |  |
| Hide Component History | `component.hide_history` | page |  |
| Insert Design | `component.insert_design` | partly | Not a linked STEP file, nor one configuration of the design. |
| List Links | `component.links` | page |  |
| List Components | `component.list` | page |  |
| Part Properties | `component.metadata` | page |  |
| Change Part Properties | `component.metadata.set` | page |  |
| Move Bodies to Component | `component.move_bodies` | page |  |
| Move Features to Component | `component.move_features` | page |  |
| Move Sketches to Component | `component.move_sketches` | page |  |
| Move Sketches to Their Parts | `component.move_sketches.to_parts` | page |  |
| Paste New | `component.paste_new` | page | It stands in the same place first; Move takes it elsewhere. |
| Mass Override | `component.physical_override` | partly | Mass and centre; not the inertia. |
| Component Physical Properties | `component.properties` | page |  |
| Relink Source | `component.relink` | partly | In all its places at once; the bodies keep their names. |
| Rename Component | `component.rename` | page |  |
| Replace with Link | `component.replace_with_link` | page |  |
| Show Component History | `component.show_history` | page |  |
| Unlock Contents | `component.unlock` | page |  |
| Update Links | `component.update_links` | page |  |
| Component Color | `component.set_color` | page |  |
| Mirror Components | `component.mirror` | page |  |
| Change Link Mode | `component.link_mode` | page |  |
| Save as Part File | `component.save_part` | page |  |

Not there: `component.edit_in_place`, `component.finish_edit`, `component.paste_from_design`, `component.revert_position`, `component.set_link_parameters`, `component.split_all`.

## Assembly joints

| Command | Id | Have |  |
| --- | --- | --- | --- |
| As-Built Joint | `joint.as_built` | partly | Where the joint sits is found by the page; it can't be chosen. |
| Cam | `joint.cam` | page |  |
| Joint (J) | `joint.create` | partly | Moved along the direction it looks and turned; not sideways, nor in the middle between two faces, and limits are set afterwards. |
| Delete Joint | `joint.delete` | page |  |
| Drive Joints | `joint.drive` | page |  |
| Joint Dynamics | `joint.dynamics` | page |  |
| Edit Joint | `joint.edit` | partly | What New joint offers; not moved sideways. |
| Find Joint Limits | `joint.find_limits` | page |  |
| Gear | `joint.gear` | page |  |
| Inspect Joint | `joint.inspect` | page |  |
| Joint Limits | `joint.limits` | page |  |
| List Joints | `joint.list` | page |  |
| Motion Link | `joint.motion_link` | page |  |
| Joint Origin | `joint.origin` | partly | On the face or edge that is clicked; not in the middle between two faces. |
| Export Origin as Frame | `joint.origin_frame` | page |  |
| Rack and Pinion | `joint.rack_pinion` | page |  |
| Reach Point | `joint.reach` | page |  |
| Rigid Group | `joint.rigid_group` | page |  |
| Screw | `joint.screw` | page |  |
| Solve Joints | `joint.solve` | page |  |
| Sweep Joint | `joint.sweep` | page |  |

## Configurations

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Activate Configuration | `config.activate` | page |  |
| Configuration Column | `config.column` | page |  |
| Configure | `config.configure` | page |  |
| Preview Configuration | `config.preview` | page |  |
| Configuration Row | `config.row` | page |  |
| Configuration Rule | `config.rule` | page |  |
| Configuration Rules | `config.rules` | page |  |
| Display Configuration Table | `config.table` | page |  |
| Update Configuration from Design | `config.update_from_design` | page |  |
| Rebuild All Configurations | `config.rebuild_all` | page |  |

## Timeline

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Compute All | `timeline.compute_all` | page |  |
| Copy Features | `timeline.copy` | page |  |
| Delete (Delete) | `timeline.delete` | page |  |
| Feature Dependents | `timeline.dependents` | page |  |
| Edit Feature | `timeline.edit` | page |  |
| New Feature Folder | `timeline.group` | page |  |
| Inspect Feature | `timeline.inspect` | page |  |
| Move Timeline Items | `timeline.move_many` | page |  |
| Move Features to Folder | `timeline.move_to_group` | page |  |
| Paste Features | `timeline.paste` | page |  |
| Play History | `timeline.play` | page |  |
| Edit Feature | `timeline.redefine` | page |  |
| Rename | `timeline.rename` | page |  |
| Rename Feature Folder | `timeline.rename_group` | page |  |
| Reorder Feature | `timeline.reorder` | page |  |
| Reorder Features | `timeline.reorder_many` | page |  |
| Roll History Marker | `timeline.roll_to` | page |  |
| Roll History to End | `timeline.roll_to_end` | page |  |
| Roll History to Start | `timeline.roll_to_start` | page |  |
| Move Timeline Marker | `timeline.rollback` | page |  |
| Step History Back | `timeline.step_back` | page |  |
| Step History Forward | `timeline.step_forward` | page |  |
| Suppress Feature | `timeline.suppress` | page |  |
| Remove Feature Folders | `timeline.ungroup` | page |  |

Not there: `timeline.add`, `timeline.export_script`, `timeline.use_rebuilt`.

## Inspect

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Accessibility Analysis | `inspect.accessibility` | page |  |
| View Analysis | `inspect.analysis` | page |  |
| Center of Mass | `inspect.center_of_mass` | page |  |
| Classify Points | `inspect.classify_points` | page |  |
| Clearance | `inspect.clearance` | page |  |
| Component Colors | `inspect.colored_components` | page |  |
| Compare Bodies | `inspect.compare` | page |  |
| Compare Picture | `inspect.compare_picture` | page |  |
| Continuity Analysis | `inspect.continuity` | page |  |
| Curvature Comb Analysis | `inspect.curvature_comb` | page |  |
| Curvature Map Analysis | `inspect.curvature_map` | page |  |
| Draft Analysis | `inspect.draft` | page |  |
| Environment Map Analysis | `inspect.environment_map` | page |  |
| Find Hole Stacks | `inspect.hole_stacks` | page |  |
| Interference | `inspect.interference` | page |  |
| Isocurve Analysis | `inspect.isocurve` | page |  |
| Measure (I) | `inspect.measure` | page |  |
| Minimum Radius Analysis | `inspect.minimum_radius` | page |  |
| Parameter Sweep | `inspect.parameter_sweep` | page |  |
| Compare Parameter Variants | `inspect.parameter_variants` | page |  |
| Section Analysis | `inspect.section` | page |  |
| Delete Saved Section Analysis | `inspect.section.delete` | page |  |
| List Saved Section Analyses | `inspect.section.list` | page |  |
| Rename Saved Section Analysis | `inspect.section.rename` | page |  |
| Save Section Analysis | `inspect.section.save` | page |  |
| Show Saved Section Analysis | `inspect.section.show` | page |  |
| Silhouette | `inspect.silhouette` | page |  |
| Socket Reach | `inspect.socket_reach` | page |  |
| Zebra Analysis | `inspect.zebra` | page |  |
| Check Control Net | `inspect.control_net_check` | page |  |
| Control Net Analysis | `inspect.control_net` | page |  |
| Rationalize Fasteners | `inspect.fastener_rationalize` | page |  |
| Free Occurrences | `inspect.free_occurrences` | page |  |
| Inspect Holes | `inspect.holes` | page |  |
| Distance to Body | `inspect.distance_to_body` | page |  |
| Face Kernel Info | `inspect.face_kernel_info` | page |  |
| Surface Types | `inspect.surface_types` | page |  |
| Check Machinability | `inspect.machinability` | page |  |
| Overhang Analysis | `inspect.overhang` | page |  |
| Measure Overhangs | `inspect.overhang.report` | page |  |
| Thickness Analysis | `inspect.thickness` | page |  |
| Sweep Clearance | `inspect.sweep_clearance` | page |  |
| Tolerance Stackup | `inspect.tolerance_stack` | page |  |
| Where Used | `inspect.where_used` | page |  |

## Files

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Export | `file.export` | partly | STEP, STL, 3MF and OBJ of the bodies that are shown; no glTF, USD or 3DM, and how fine the triangles are can't be chosen. |
| Export 3MF | `file.export_3mf` | partly | Of the bodies that are shown; how fine the triangles are can't be chosen. |
| Export Face as DXF | `file.export_face_dxf` | page |  |
| Export MJCF | `file.export_mjcf` | partly | A linked design is one part, and pictures are not in the file. |
| Export OBJ | `file.export_obj` | partly | Of the bodies that are shown; how fine the triangles are can't be chosen. |
| Export SDF Model | `file.export_sdf` | partly | A linked design is one part, and pictures are not in the file. |
| Export STEP | `file.export_step` | page |  |
| Export STL | `file.export_stl` | partly | Of the bodies that are shown; how fine the triangles are can't be chosen. |
| Export URDF | `file.export_urdf` | partly | A linked design is one part, and pictures are not in the file. |
| Export URDF with Options | `file.export_urdf_options` | partly | A linked design is one part, and pictures are not in the file. |
| Export Current View as DXF | `file.export_view_dxf` | partly | The bodies only, in a parallel view; no sketches, no sections. |
| Import with Plugin | `file.import` | partly | Opens a STEP file as a design; not into one that is open. |
| Insert STEP | `file.insert_step` | partly | Opens a STEP file as a design; not into one that is open. |
| New Design (Ctrl+N) | `file.new` | page |  |
| Revert to Saved | `file.revert_saved` | page | To what this page saved or opened last. |
| Save (Ctrl+S) | `file.save` | partly | Saves a copy to the downloads. |
| Save As (Ctrl+Shift+S) | `file.save_as` | page |  |
| Save As Mesh | `file.save_mesh` | partly | STL, 3MF and OBJ of the bodies that are shown; how fine the triangles are can't be chosen. |
| Convert STL to STEP | `file.stl_to_step` | page |  |

Not there: `file.copy`, `file.gerber_files`, `file.import_cache_clear`, `file.insert_gerber`, `file.insert_mesh`, `file.move`, `file.verify`, `file.verify_export`, `file.package`, `file.save_all`.

Outside: `file.gpg_keys`, `file.open_in_easyprint`, `file.send_to_slicer`, `file.slicers`, `file.trash`, `file.send_to_app`, `file.apps`, `file.locks`. Starts or asks other programs on the computer. Programs, files and windows of the computer, out of reach of a web page.

## Documents

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Open (Ctrl+O) | `doc.open` | page |  |
| Recover Design | `doc.recover` | page |  |
| Discard Recovered Design | `doc.recovery_discard` | page |  |
| Recoverable Designs | `doc.recovery_list` | page |  |

Not there: `doc.info`.

## Edit

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Checkpoint | `edit.checkpoint` | page |  |
| Redo (Ctrl+Y) | `edit.redo` | page |  |
| Repeat Last Command (Shift+R) | `edit.repeat` | page |  |
| Restore Checkpoint | `edit.restore_checkpoint` | page | Undo brings back what was there before. |
| Undo (Ctrl+Z) | `edit.undo` | page |  |

## appearance

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Appearance (A) | `appearance.assign` | partly | A colour and an opacity for a body or a face; no component's look, no shine. |
| Copy Look (Ctrl+Alt+C) | `appearance.copy` | page |  |
| List Appearances | `appearance.list` | page | Those given to bodies, faces and components. |
| Paint Appearance (B) | `appearance.paint` | page |  |
| Paste Look (Ctrl+Alt+V) | `appearance.paste` | page |  |
| Pick Up Appearance (I) | `appearance.pick_up` | page | The look of a body, for others. |
| Replace Appearance | `appearance.replace` | page | In the whole design. |

Not there: `appearance.chain`, `appearance.favorite`, `appearance.library`.

## assembly

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Bill of Materials | `assembly.bom` | page |  |
| Change Item Number | `assembly.bom.item.set` | page |  |
| Renumber Items | `assembly.bom.renumber` | page |  |
| Constrain | `assembly.constraint.create` | page |  |
| Edit Constraint | `assembly.constraint.edit` | page |  |
| Mass Properties | `assembly.mass_properties` | page |  |
| Stability | `assembly.stability` | page |  |
| Drag Scope | `assembly.drag_scope` | page |  |
| Mark Contact Intended | `assembly.intended_contact.add` | page |  |
| Remove Intended Contact | `assembly.intended_contact.remove` | page |  |
| List Intended Contacts | `assembly.intended_contact.list` | page |  |
| Propagate Changes | `assembly.propagate` | page |  |

## body

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Collision Shape | `body.collision` | page |  |
| Edge Lines | `body.edge_lines` | page |  |
| Print Face (Ctrl+B) | `body.print_face` | page | Kept in the design file. |
| Check Print Faces | `body.print_faces` | partly | Each body tells its own. |
| Rename Body | `body.rename` | page | One body at a time, with a name no other has. |
| Repair Part | `body.repair` | partly | Closes flat holes; gaps are not sewn yet. |
| Include in Mass | `body.mass` | page |  |

Not there: `body.remove_history`, `body.triangle_edges`.

## browser

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Collapse All | `browser.collapse_all` | page |  |
| Expand All | `browser.expand_all` | page |  |
| Search the Browser | `browser.find` | page |  |
| New Group | `browser.group` | partly | Bodies only. |
| Isolate (Ctrl+I) | `browser.isolate` | page |  |
| Move Browser Items | `browser.move` | partly | Bodies only. |
| Opacity | `browser.opacity` | page |  |
| Order Browser Items | `browser.order` | partly | Bodies and their groups; not components or sketches. |
| Rename Group | `browser.rename_group` | partly | Bodies only. |
| Move to Component | `browser.reparent` | partly | A component, its steps or its bodies, one kind at a time. |
| Show/Hide Planes | `browser.toggle_planes` | partly | Together with the axes and sketches, or the planes one by one. |
| Show/Hide Reference Geometry | `browser.toggle_reference` | page |  |
| Ungroup | `browser.ungroup` | partly | Bodies only. |
| Exit Isolation (Ctrl+Shift+I) | `browser.unisolate` | page |  |
| Show/Hide | `browser.visibility` | page |  |
| Show Hidden Body Under Cursor | `browser.show_hidden_at` | page |  |
| Show All | `browser.show_all` | page |  |
| Swap Shown and Hidden | `browser.swap_visibility` | page |  |
| Expand All Visible | `browser.expand_visible` | page |  |

## canvas

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Calibrate Canvas | `canvas.calibrate` | page |  |
| Decal | `canvas.decal` | page |  |
| Delete Canvas | `canvas.delete` | page |  |
| Edit Canvas | `canvas.edit` | page |  |
| Canvas | `canvas.insert` | page |  |
| Straighten Canvas | `canvas.straighten` | page |  |

Not there: `canvas.frame_sketch`, `canvas.to_sketch`.

## contact

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Check Contact | `contact.check` | page |  |
| New Contact Set | `contact.create` | page |  |
| Disable Contact | `contact.disable_all` | page |  |
| Edit Contact Set | `contact.edit` | page |  |
| Enable All Contact | `contact.enable_all` | page |  |
| Enable Contact Sets | `contact.enable_sets` | page |  |
| List Contact Sets | `contact.list` | page |  |

## diagnostics

Outside: `diagnostics.crash_report`, `diagnostics.crash_reports`, `diagnostics.crash_reports.clear`, `diagnostics.crash_test`, `diagnostics.profile`, `diagnostics.report_issue`, `diagnostics.report_issue_status`, `diagnostics.validation`. Crash reports and self-tests of the original program.

## document

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Inspect Design | `document.inspect` | page |  |
| Design Properties | `document.metadata` | page |  |
| Remove Design Property | `document.metadata.remove` | page |  |
| Change Design Properties | `document.metadata.set` | page |  |
| Change Design Units | `document.units` | page |  |

Not there: `document.activate`, `document.close`, `document.list`, `document.revision`, `document.certify_geometry`.

## drawing

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Exclude Automatic Center Mark | `drawing.auto_center_mark.exclude` | page |  |
| Include Automatic Center Mark | `drawing.auto_center_mark.include` | page |  |
| Set Automatic Center Marks | `drawing.auto_center_mark.set` | page |  |
| Add Balloon | `drawing.balloon.add` | page |  |
| Delete Balloon | `drawing.balloon.delete` | page |  |
| Edit Balloon | `drawing.balloon.edit` | page |  |
| Inspect Balloon | `drawing.balloon.inspect` | page |  |
| Repair Balloon | `drawing.balloon.repair` | page |  |
| Preview View Breaks | `drawing.break.preview` | partly | By how much the picture gets shorter; not what is left of its lines. |
| Add Center Line | `drawing.center_line.add` | page |  |
| Edit Center Line | `drawing.center_line.edit` | page |  |
| Inspect Center Line | `drawing.center_line.inspect` | page |  |
| Remove Center Line | `drawing.center_line.remove` | page |  |
| Add Center Mark | `drawing.center_mark.add` | page |  |
| Edit Center Mark | `drawing.center_mark.edit` | page |  |
| Inspect Center Mark | `drawing.center_mark.inspect` | page |  |
| Remove Center Mark | `drawing.center_mark.remove` | page |  |
| Check Drawing | `drawing.check` | page |  |
| Close Drawing | `drawing.close` | page |  |
| Create Drawing | `drawing.create` | page |  |
| Delete Drawing | `drawing.delete` | page |  |
| Add Drawing Dimension | `drawing.dimension.add` | partly | Lengths, distances, angles, diameters and radii, whole bodies; rows of them from one to the next or from the first; its tolerance afterwards, under its settings. |
| Edit Drawing Dimension | `drawing.dimension.edit` | partly | Place, text, decimals, tolerance, ends, kind, direction, side and reading; not which points a row of dimensions has. |
| Model Dimensions | `drawing.dimension.from_model` | page |  |
| Inspect Drawing Dimension | `drawing.dimension.inspect` | page |  |
| Repair Drawing Dimension | `drawing.dimension.repair` | page |  |
| Export Sheet | `drawing.export` | partly | SVG, DXF and PDF with black lines on white; no PNG, no colours and no other paper. |
| Delete Sheet Fill | `drawing.fill.delete` | page |  |
| Edit Sheet Fill | `drawing.fill.edit` | page |  |
| Inspect Sheet Fill | `drawing.fill.inspect` | page |  |
| List Fill Profiles | `drawing.fill.profiles` | partly | A click finds the outline; there is no list of them. |
| Hole Callout | `drawing.hole_callout` | page |  |
| Add Image | `drawing.image.add` | page |  |
| List Drawings | `drawing.list` | page |  |
| Add Note | `drawing.note.add` | page |  |
| Delete Note | `drawing.note.delete` | page |  |
| Edit Note | `drawing.note.edit` | page |  |
| Inspect Note | `drawing.note.inspect` | page |  |
| Open Drawing | `drawing.open` | page |  |
| Renumber | `drawing.parts_list.renumber` | page |  |
| Delete Fill Pattern | `drawing.pattern.delete` | page |  |
| Import Fill Pattern | `drawing.pattern.import` | partly | From a file in millimetres or inches and the two built-in ones; without a scale. |
| Inspect Fill Pattern | `drawing.pattern.inspect` | partly | Its name and what the file says of it; not its lines. |
| Print Drawing (Ctrl+P) | `drawing.print` | partly | As a PDF of all sheets with black lines; no colours for the kinds of lines. |
| Drawing Properties | `drawing.properties` | page |  |
| Remove Drawing Property | `drawing.properties.remove` | page |  |
| Change Drawing Properties | `drawing.properties.set` | page |  |
| Issue Revision | `drawing.revise` | page |  |
| Add Drawing Revision | `drawing.revision` | page |  |
| Add Revision | `drawing.revision.add` | page |  |
| Delete Revision | `drawing.revision.delete` | page |  |
| Edit Revision | `drawing.revision.edit` | page |  |
| Add Revision Tag | `drawing.revision.tag.add` | page |  |
| Delete Revision Tag | `drawing.revision.tag.delete` | page |  |
| Edit Revision Tag | `drawing.revision.tag.edit` | partly | Its place, size and text; not its sheet. |
| Revision Table | `drawing.revision_table` | page |  |
| Draw Sheet | `drawing.scene` | page |  |
| What Is Under a Point | `drawing.scene.hit` | page |  |
| Drawing Settings | `drawing.set` | page |  |
| Add Sheet | `drawing.sheet.add` | page |  |
| Delete Sheet | `drawing.sheet.delete` | page |  |
| Reorder Sheets | `drawing.sheet.reorder` | page |  |
| Sheet Settings | `drawing.sheet.set` | page |  |
| Create Sheet Sketch | `drawing.sketch.create` | partly | Lines, rectangles, circles and arcs on the sheet; not on a view, and without constraints and sizes. |
| Edit Sheet Sketch | `drawing.sketch.edit` | partly | Shapes are added, moved and removed; no constraints and sizes. |
| Fill Sheet Sketch | `drawing.sketch.fill` | page |  |
| Inspect Sheet Sketch | `drawing.sketch.inspect` | partly | How many shapes there are, and which kind one is; not its measures. |
| Drawing Status | `drawing.status` | page |  |
| Define Symbol | `drawing.symbol.define` | partly | From what is drawn on the sheet, with one text; not on a view, and without painted parts. |
| Delete Symbol | `drawing.symbol.delete` | page |  |
| Edit Symbol | `drawing.symbol.edit` | partly | Its name; not its lines. |
| Add Table | `drawing.table.add` | page |  |
| Delete Table | `drawing.table.delete` | page |  |
| Edit Table | `drawing.table.edit` | partly | Place, sheet, heading, sizes, columns, which rows, and the text of cells; no filter by a text. |
| Inspect Table | `drawing.table.inspect` | page |  |
| Apply Drawing Template | `drawing.template.apply` | page |  |
| List Drawing Templates | `drawing.template.list` | page |  |
| Save as Drawing Template | `drawing.template.save` | page |  |
| Title Block Logo | `drawing.title_block.logo` | page |  |
| Auxiliary View | `drawing.view.auxiliary` | page |  |
| Base View | `drawing.view.base` | partly | Of the whole design as it stands; not of one component or some bodies, an exploded view, another position or configuration. |
| Break View | `drawing.view.break` | partly | One piece at a time, level or upright; not at another angle. |
| Copy View to Sheet | `drawing.view.copy_to_sheet` | page |  |
| Detail View | `drawing.view.detail` | page |  |
| Edit Drawing View | `drawing.view.edit` | partly | Scale, look, direction, turn, name and label; not a detail's region or a section's line afterwards, nor how reference parts look. |
| Flat Pattern View | `drawing.view.flat` | page |  |
| Inspect Drawing View | `drawing.view.inspect` | page |  |
| Move View | `drawing.view.move` | page |  |
| Move View to Sheet | `drawing.view.move_to_sheet` | page |  |
| Projected View | `drawing.view.projected` | page |  |
| Projected View at Point | `drawing.view.projection_for` | page |  |
| Section View | `drawing.view.section` | page |  |
| Standard Views | `drawing.view.standard` | page |  |
| Add Center Circle | `drawing.center_circle.add` | page |  |
| Edit Center Circle | `drawing.center_circle.edit` | page |  |
| Inspect Center Circle | `drawing.center_circle.inspect` | page |  |
| Remove Center Circle | `drawing.center_circle.remove` | page |  |
| Add Center Marks from Holes | `drawing.center_marks.from_holes` | page |  |
| Attach Drawing Dimension | `drawing.dimension.attach` | page |  |
| Set Dimension Spacing | `drawing.dimension_spacing.set` | page |  |
| Drawing Dimension Snaps | `drawing.dimension.snaps` | page |  |
| Open Drawing File | `drawing.open_file` | partly | It becomes a drawing of the design that is open; that it is the right one is told by the name of the file. |
| Save Drawing to File | `drawing.save_file` | partly | The drawing stays in the design as well, and a later save doesn't write to that file. |
| Add Feature Control Frame | `drawing.gdt.frame.add` | page |  |
| Edit Feature Control Frame | `drawing.gdt.frame.edit` | page |  |
| Inspect Feature Control Frame | `drawing.gdt.frame.inspect` | page |  |
| Remove Feature Control Frame | `drawing.gdt.frame.remove` | page |  |
| Add Datum Feature | `drawing.gdt.datum.add` | page |  |
| Edit Datum Feature | `drawing.gdt.datum.edit` | page |  |
| Inspect Datum Feature | `drawing.gdt.datum.inspect` | page |  |
| Remove Datum Feature | `drawing.gdt.datum.remove` | page |  |
| Set GD&T Standard | `drawing.gdt.standard` | page |  |
| GD&T Choices | `drawing.gdt.choices` | page |  |
| Move on Sheet | `drawing.object.move` | page |  |
| Place Symbol | `drawing.symbol.place` | page |  |
| Edit Placed Symbol | `drawing.symbol.placed.edit` | page |  |
| Delete Placed Symbol | `drawing.symbol.placed.delete` | page |  |
| Inspect Placed Symbol | `drawing.symbol.placed.inspect` | page |  |
| Import Drawing Template | `drawing.template.import` | page |  |

Not there: `drawing.auto_center_mark.inspect`, `drawing.inspect`, `drawing.scene.line`, `drawing.update`, `drawing.view.snapshot`, `drawing.hardware_callout.add`.

Only planned in SolidCraft: `drawing.annotations.align`, `drawing.annotations.space`, `drawing.balloon`, `drawing.balloon.auto`, `drawing.centre_mark`, `drawing.check.planned`, `drawing.datum`, `drawing.dimension`, `drawing.dimension.chain`, `drawing.dimension.from_model.planned`, `drawing.dimension.suggest`, `drawing.dimension.tidy`, `drawing.gdt`, `drawing.hatch`, `drawing.hole_callout.planned`, `drawing.image`, `drawing.leader`, `drawing.line`, `drawing.note`, `drawing.note.chamfer`, `drawing.parts_list`, `drawing.replace_model`, `drawing.resources`, `drawing.revise.planned`, `drawing.revision.tag.add.planned`, `drawing.sheet_sketch`, `drawing.surface_texture`, `drawing.table.edit.planned`, `drawing.update.planned`, `drawing.view.auxiliary.planned`, `drawing.view.base.planned`, `drawing.view.copy_to_sheet.planned`, `drawing.view.detail.planned`, `drawing.view.draft`, `drawing.view.flat_pattern`, `drawing.view.move_to_sheet.planned`, `drawing.view.pictorial`, `drawing.view.projected.planned`, `drawing.view.section.planned`, `drawing.views.align`, `drawing.weld`, `drawing.centre_line`.

## engine

Outside: `engine.commands`, `engine.describe`, `engine.script_types`. Describes the original's command interface to scripts. Programs, files and windows of the computer, out of reach of a web page.

## explode

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Exploded View | `explode.create` | page |  |
| Delete Exploded View | `explode.delete` | page |  |
| List Exploded Views | `explode.list` | page |  |
| Show Exploded View | `explode.show` | page |  |

## expr

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Evaluate Expression | `expr.evaluate` | page |  |

## face

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Delete Face | `face.delete` | partly | One face, and the hole is always closed. |

## form

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Cancel Form | `form.prototype.close` | page |  |
| Finish Form | `form.prototype.commit` | partly | Shaped and checked on the page, and its body saved as a STEP file; it can't be kept as a step of the design yet. |
| Create Form | `form.prototype.create` | page |  |
|  | `form.prototype.extrude_drag` | page |  |
| Form Finish Options | `form.prototype.finish_options` | page |  |
|  | `form.prototype.insert_edge` | page |  |
|  | `form.prototype.insert_loop` | page |  |
|  | `form.prototype.insert_points` | page |  |
| Inspect Form | `form.prototype.inspect` | page |  |
| Form Parameters | `form.prototype.parameters` | page |  |
| Straighten or Flatten Form | `form.prototype.project` | page |  |
| Form Preview Quality | `form.prototype.quality` | page |  |
| Redo Form Edit | `form.prototype.redo` | page |  |
|  | `form.prototype.refine` | page |  |
| Pull Form Surface | `form.prototype.set_surface_vertices` | page |  |
| Pull Form Vertices | `form.prototype.set_vertices` | page |  |
| Form Symmetry | `form.prototype.symmetry` | page |  |
| Apply Form Tool | `form.prototype.tool.apply` | page |  |
| Preview Form Tool | `form.prototype.tool.begin` | page |  |
| Cancel Form Tool | `form.prototype.tool.cancel` | page |  |
| Update Form Tool Preview | `form.prototype.tool.preview` | page |  |
|  | `form.prototype.topology` | page |  |
| Place Form | `form.prototype.transform` | page |  |
| Undo Form Edit | `form.prototype.undo` | page |  |
| Unweld Form | `form.prototype.unweld` | page |  |
| Check Form CAD | `form.prototype.validate` | page |  |
| Weld Forms | `form.prototype.weld` | partly | With a Form that was taken apart from it; not yet with one of another step. |
| Smooth Form | `form.prototype.smooth` | page |  |
| Freeze Form Points | `form.prototype.freeze` | page |  |
| Make Form Symmetric | `form.prototype.make_symmetric` | page |  |
| Make Form Circular | `form.prototype.make_circular` | page |  |
| Show Only This Form | `form.prototype.isolate` | page |  |

Not there: `form.blend.export`, `form.blend.import`, `form.edit`, `form.pipe`, `form.prototype.match`, `form.refined_weld`, `form.refined_weld.remove`, `form.repair`, `form.surface`, `form.edit_face`, `form.extrude`, `form.prototype.pull`, `form.prototype.detach_surface`.

## frame

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Cope Round Tube | `frame.cope` | page |  |
| End Cap | `frame.end_cap` | partly | Set in by a distance; not by a share of the wall. |
| Export Cope Template as DXF | `frame.export_cope_dxf` | page |  |
| Gusset | `frame.gusset` | page |  |
| Frame Member | `frame.member` | partly | On the lines of one sketch, with a section of the library or typed dimensions; one way of meeting for all corners. |
| Multi-Trim Corner | `frame.multi_trim` | page |  |
| Mounting Plate | `frame.plate` | page |  |
| Insert Profile | `frame.profile.insert` | page |  |
| Profile Library | `frame.profile.list` | page |  |
| Profile Properties | `frame.profile.properties` | page |  |
| Remove Tube | `frame.remove_member` | page |  |
| Rotate Member | `frame.rotate_member` | page |  |
| Trim/Extend | `frame.trim` | page |  |
| Endplate Connector | `frame.end_plate` | partly | On ends of members; not against a face, nor with its counterpart. |
| Joint Plate | `frame.joint_plate` | partly | One joint at a time, and not fitted to holes that are there. |

Not there: `frame.end_plate.inspect`, `frame.end_plate.split`, `frame.joint_plate.check`.

## layout

Not there: `layout.apply`, `layout.delete`, `layout.get`, `layout.reset`, `layout.save`, `layout.workspace.select`.

## library

Not there: `library.apply`, `library.export`, `library.inspect`, `library.create`, `library.entry.list`, `library.entry.add`, `library.entry.edit`, `library.entry.remove`, `library.entry.copy`, `library.entry.status`, `library.entry.update`, `library.entry.favorite`, `library.entry.picks`.

Outside: `library.places.list`, `library.places.add`, `library.places.remove`, `library.places.set`, `library.places.refresh`. Programs, files and windows of the computer, out of reach of a web page.

## material

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Physical Material | `material.assign` | page |  |
| New Physical Material | `material.create` | partly | Name, density and colour; not how shiny or metallic it is, nor how much shows through. |
| Delete Physical Material | `material.delete` | page |  |
| Edit Physical Material | `material.edit` | partly | Name, density and colour; not the engineering record. |
| Inspect Physical Material | `material.inspect` | partly | Density and colour; not the engineering record. |
| List Materials | `material.list` | page |  |

Not there: `material.properties.directional`, `material.properties.validate`.

## mesh

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Convert Mesh | `mesh.convert` | partly | From an STL file into a design of its own: a design can't hold a mesh here. |
| Reduce Mesh | `mesh.reduce` | partly | From an STL file into another one: a design can't hold a mesh here. |

Not there: `mesh.section_stack`.

## model

| Command | Id | Have |  |
| --- | --- | --- | --- |
| List Body Features | `model.body_features` | page |  |
| List Threads | `model.threads` | page |  |
| Read Control Net | `model.control_net` | page |  |

Not there: `model.edges`, `model.faces`, `model.mesh`, `model.select`.

## motion

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Delete Motion Study | `motion.delete` | page |  |
| Export Motion Study | `motion.export` | page |  |
| Export Motion Animation | `motion.export_animation` | page |  |
| Motion Interference | `motion.interference` | page |  |
| List Motion Studies | `motion.list` | page |  |
| Play Motion Study | `motion.play` | page |  |
| Plot Motion Study | `motion.plot` | page |  |
| Motion Study | `motion.study` | page |  |
| Motion Trace | `motion.trace` | partly | The way of a point is shown, but not kept in the design. |

Not there: `motion.simulate`, `motion.trace.edit`, `motion.trace.keep`, `motion.load_case`.

## note

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Add Note | `note.add` | page |  |
| Delete Note | `note.delete` | page |  |
| List Notes | `note.list` | page |  |
| Edit Note | `note.update` | page |  |

## occurrence

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Align Occurrence | `occurrence.align` | page |  |
| Bill of Materials Type | `occurrence.bom_type` | page |  |
| Paste (Instance) | `occurrence.copy` | page |  |
| Drag Occurrence | `occurrence.drag` | page |  |
| Ground | `occurrence.ground` | page |  |
| Move Occurrence | `occurrence.move` | page |  |
| Occurrence Physical Properties | `occurrence.properties` | partly | Of a component at its first place, not of each place. |
| Move to Component | `occurrence.reparent` | page |  |
| Enable/Disable | `occurrence.enable` | page |  |

## panel

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Activate Panel Tab | `panel.activate` | page |  |
| Close Panel | `panel.close` | page |  |
| Collapse Panel Section | `panel.collapse` | partly | The Browser folds and the panel at the side closes; there are no other sections. |
| Open Panel | `panel.open` | page |  |
| Toggle Focused Panel | `panel.toggle` | partly | By a click, not by a key. |

Not there: `panel.action`, `panel.dismiss`, `panel.float`, `panel.focus`, `panel.focus.next`, `panel.focus.previous`, `panel.list`, `panel.move`, `panel.move.next_zone`, `panel.native_close`, `panel.peek`, `panel.popout`, `panel.reset_pair`, `panel.resize`, `panel.resize_pair`, `panel.sash.down`, `panel.sash.left`, `panel.sash.reset`, `panel.sash.right`, `panel.sash.up`.

## parameters

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Add User Parameter | `parameters.add` | page |  |
| Change Parameters | `parameters.change` | page |  |
| Comment Parameter | `parameters.comment` | page |  |
| Complete Expression | `parameters.complete` | page |  |
| Delete Parameter | `parameters.delete` | page |  |
| Export Parameters | `parameters.export` | page |  |
| Favorite Parameter | `parameters.favorite` | page |  |
| Parameter Graph | `parameters.graph` | partly | Told for one parameter at a time, by what uses it; not all of them as one graph. |
| Import Parameters | `parameters.import` | page |  |
| List Parameters | `parameters.list` | page |  |
| Move Parameter | `parameters.move` | page |  |
| Rename Parameter | `parameters.rename` | page |  |
| Parameter Users | `parameters.users` | page |  |
| New Parameter Group | `parameters.group.create` | partly | Groups whose name is part of their parameters' names are shown, but can't be made or changed yet. |
| Rename Parameter Group | `parameters.group.rename` | partly | Groups whose name is part of their parameters' names are shown, but can't be made or changed yet. |
| Delete Parameter Group | `parameters.group.delete` | partly | Groups whose name is part of their parameters' names are shown, but can't be made or changed yet. |
| Assign Parameter to Group | `parameters.group.assign` | page |  |
| Name Driven Dimension | `parameters.name_driven` | page |  |

## parts

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Insert Fastener | `parts.fastener` | partly | A spring washer can't be made yet. |
| Insert Part | `parts.insert` | partly | A spring washer can't be made yet. |
| Standard Parts | `parts.library` | page |  |
| Change Part Size | `parts.resize` | page |  |
| Resolve Fastener Seats | `parts.seats` | page |  |
| Size for a Hole | `parts.hole_size` | page |  |

## plugin

Outside: `plugin.check`, `plugin.edit`, `plugin.grants`, `plugin.inspect`, `plugin.install`, `plugin.list`, `plugin.precompile`, `plugin.preview`, `plugin.remove`, `plugin.revoke`, `plugin.run`, `plugin.tools`, `plugin.last_failure`, `plugin.screen`, `plugin.screen_run`, `plugin.screens`. Plugins run programs of the desktop app. Programs, files and windows of the computer, out of reach of a web page.

## pointcloud

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Delete Point Cloud | `pointcloud.delete` | page |  |
| Point Cloud Deviation | `pointcloud.deviation` | page |  |
| Edit Point Cloud | `pointcloud.edit` | page |  |
| Insert Point Cloud | `pointcloud.insert` | page |  |
| Point Clouds | `pointcloud.list` | page |  |
| Reload Point Cloud | `pointcloud.reload` | page |  |

## pulley

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Insert Pulley | `pulley.insert` | page |  |

## render

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Frame Render Subject | `render.camera.fit` | page |  |
| Inspect Render Camera | `render.camera.get` | partly | The angles are shown; “Named views” keeps all of it. |
| Set Render Camera | `render.camera.set` | partly | By angles, by the mouse or from a named view, not by a target and a distance. |
| Export Render Image | `render.export` | partly | A picture of the 3D view as it is drawn, as PNG. There is no renderer yet, and no EXR. |
| Set Render Output Size | `render.output.size` | page |  |
| Copy Render Image | `render.result.copy` | partly | A picture of the 3D view, not of the renderer. |

Not there: `render.aging.describe`, `render.backends`, `render.batch`, `render.cancel`, `render.coat.bind`, `render.coat.unbind`, `render.compare`, `render.compare.divider`, `render.effects.describe`, `render.environment.set`, `render.hdr.inspect`, `render.library.appearance.apply`, `render.library.describe`, `render.library.environment.apply`, `render.library.list`, `render.library.physical.prepare`, `render.library.preview`, `render.library.studio.apply`, `render.library.studio.prepare`, `render.library.surface.bind`, `render.library.surface.prepare`, `render.library.surface.unbind`, `render.library.targets`, `render.lights.add`, `render.lights.duplicate`, `render.lights.list`, `render.lights.mute`, `render.lights.remove`, `render.lights.set`, `render.lights.solo`, `render.optics.bind`, `render.optics.unbind`, `render.preflight`, `render.preflight.copy`, `render.preset.apply`, `render.preset.resolve`, `render.quality.prepare`, `render.result.close`, `render.result.discard`, `render.result.pin`, `render.result.regrade`, `render.result.select`, `render.result.view`, `render.scene`, `render.settings.apply`, `render.settings.capture_hdr`, `render.settings.get`, `render.settings.set`, `render.shot.duplicate`, `render.shot.remove`, `render.shot.rename`, `render.stage.backdrop`, `render.stage.clear`, `render.stage.ground`, `render.start`, `render.status`, `render.surface.import`, `render.texture.list`, `render.texture.remove`.

## scan

Not there: `scan.align`.

## select

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Select All (Ctrl+A) | `select.all` | partly | All shown bodies, for a tool that takes bodies. |
| Clear Selection | `select.clear` | page | One face or body at a time. |
| Select Edge Loop | `select.edge_loop` | page | For Fillet, Chamfer and the flange tools. |
| Invert Selection | `select.invert` | partly | The other bodies, for a tool that takes bodies. |
| Select Same Look | `select.same_look` | partly | Bodies by their colour, for a tool that takes bodies. |
| Select | `select.set` | page | One face or body at a time. |
| Select Sharp Edges | `select.sharp_edges` | page | For Fillet and Chamfer, at 30 degrees. |
| Select Parallel Edges | `select.parallel_edges` | page | For Fillet, Chamfer and the flange tools. |

Not there: `select.boundary`, `select.filter`, `select.mode`, `select.dimensions_on_click`.

## selection

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Delete | `selection.delete` | partly | Steps, components and single places, each in its own panel. |

Not there: `selection.get`.

## settings

Not there: `settings.profile.apply`, `settings.profile.delete`, `settings.profile.export`, `settings.profile.import`, `settings.profile.list`, `settings.profile.rename`, `settings.profile.save`.

## shaft_spline

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Shaft Spline | `shaft_spline.insert` | page |  |

## storage

Outside: `storage.delete_blob`, `storage.get`, `storage.list`, `storage.patch`, `storage.set`. The plugins' own storage.

## tab

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Show View | `tab.view.activate` | page |  |
| Show View Beside | `tab.view.beside` | partly | Always after the others; where it stands follows from the list. |
| Close View | `tab.view.close` | page |  |
| Close Other Views | `tab.view.close_others` | page |  |
| Duplicate View | `tab.view.duplicate` | page |  |
| Equal Sizes | `tab.view.equal_sizes` | page |  |
| Show Views Together | `tab.view.layout` | page |  |
| Link Cameras Between Views | `tab.view.link` | page |  |
| List Views | `tab.view.list` | page |  |
| Move View | `tab.view.move` | partly | One place at a time. |
| Open Another View (Ctrl+T) | `tab.view.open` | partly | Views of the model; a sheet opens over them. |
| Rename View (F2) | `tab.view.rename` | page |  |
| Reopen Closed View (Ctrl+Shift+T) | `tab.view.reopen` | page |  |
| Reset All Cameras | `tab.view.reset_cameras` | page |  |

Not there: `tab.layout.apply`, `tab.layout.list`, `tab.layout.remove`, `tab.layout.rename`, `tab.layout.save`, `tab.view.close_right`, `tab.view.collapse`, `tab.view.move_to_window`, `tab.view.pop_out`.

Outside: `tab.window.clean`, `tab.window.close`, `tab.window.focus`, `tab.window.list`, `tab.window.move_to_display`, `tab.window.options`, `tab.window.rename`, `tab.window.set_options`. Windows of the desktop; the browser has its own.

## ui

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Search Commands (S) | `ui.palette` | page |  |
| Show/Hide Selection (V) | `ui.toggle_visibility` | page |  |

Not there: `ui.appBarCustomize`, `ui.appBarReset`, `ui.assistant`, `ui.dialog_ok`.

## view

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Ambient Occlusion | `view.ambient_occlusion` | page |  |
| View Angles | `view.angle_readout` | page |  |
| Restore Named View | `view.apply` | partly | Not views kept with another axis upwards; one leaning to a side is shown upright. |
| Back View (Ctrl+2) | `view.back` | page |  |
| Bottom View (Ctrl+6) | `view.bottom` | page |  |
| Browser Tree | `view.browser` | page |  |
| Delete Named View | `view.delete` | page |  |
| Fit (End) | `view.fit` | page |  |
| Set View Orientation | `view.frame` | page |  |
| Front View (Ctrl+1) | `view.front` | page |  |
| Graphics Preset | `view.graphics_preset` | partly | Two ways: with soft shading and all pixels, or without. |
| Grid | `view.grid` | page |  |
| Ground Shadow | `view.ground_shadow` | partly | On and off together with the soft shading; one kind of shadow. |
| Home View (Home) | `view.home` | page |  |
| Show Isolated-Away Parts | `view.isolate_others` | partly | The others are hidden; not see-through, nor as their edges. |
| Isometric View (Ctrl+7) | `view.isometric` | page |  |
| Left View (Ctrl+3) | `view.left` | page |  |
| List Named Views | `view.list` | page |  |
| Navigate View | `view.navigate` | partly | The view stays upright: it can't lean to a side. |
| Navigation Bar | `view.navigation_bar` | page |  |
| Custom View Navigator | `view.navigator` | partly | Three axes in the corner to click; no body of one's own for it, and no other look. |
| Normal to Selection | `view.normal_to` | page |  |
| Orbit Mode | `view.orbit_mode` | page | With the mouse, a pen or fingers, without a mode. |
| Origin Axes Across the Whole View | `view.origin_axes_across_view` | partly | They always run across the view; with the grid they can be hidden. |
| Pan Mode | `view.pan_mode` | page | With the mouse, a pen or fingers, without a mode. |
| Perspective view | `view.perspective` | page |  |
| Pick by Ray | `view.pick` | partly | By a click, not by rays of numbers. |
| Resize Plane | `view.plane_size` | page |  |
| Rename Named View | `view.rename` | page |  |
| Reset Home View | `view.reset_home` | page |  |
| Right View (Ctrl+4) | `view.right` | page |  |
| New Named View | `view.save` | page |  |
| Scale Bar | `view.scale_bar` | page |  |
| Set View Compass | `view.set_compass` | page |  |
| Set Current View as Home | `view.set_home` | page |  |
| Continuous Orbit | `view.spin` | page |  |
| Navigation Tool | `view.tool` | page |  |
| Drag to Zoom | `view.tool.zoom` | page |  |
| Top View (Ctrl+5) | `view.top` | page |  |
| Visual Style | `view.visual_style` | partly | Shaded or not, with edges or without. |
| Zoom Mode | `view.zoom_mode` | page | With the mouse, a pen or fingers, without a mode. |
| History Timeline | `view.timeline` | page |  |
| Level View | `view.level` | page |  |
| Toggle Wireframe | `view.wireframe` | page |  |
| Quick Measurement | `view.quick_measure` | partly | Of the body and the face chosen, in Details at the side; between two things it is the Measure tool. |

Not there: `view.history_layout`, `view.layout`, `view.next_tab`, `view.parts_library`, `view.previous_tab`, `view.render_browser`, `view.render_dock`, `view.render_focus`, `view.render_frame`, `view.render_inspector`, `view.render_live`, `view.render_select`, `view.render_stage`, `view.ribbon_tabs_only`, `view.shots_strip`, `view.status_details`, `view.status_items`, `view.toolbar_reset_all`, `view.review`.

## weld

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Weld | `weld.create` | partly | Fillet welds along straight edges. All around, in passes, corners wrapped or mitred. Butt, edge, seam, plug, spot, stud, surfacing and tack welds can't be made on the page, nor stretches of a joint. |
| Delete Weld | `weld.delete` | page |  |
| Copy Weld | `weld.copy` | page |  |
| Suppress Weld | `weld.suppress` | page |  |
| Convert Welds to Bodies | `weld.to_bodies` | page |  |
| Delete Weld Symbol | `weld.symbol.delete` | page |  |
| Edit Welds | `weld.edit` | partly | Not the tests a weld is to pass. |
| Execution Class | `weld.execution_class` | page |  |
| Weld Sequence | `weld.sequence` | page |  |
| Size Up To | `weld.size_up_to` | page |  |
| Weld Status | `weld.status` | page |  |
| Move Weld Symbol | `weld.symbol.place` | page |  |
| Weld Symbol Look | `weld.symbol.look` | page |  |
| Show or Hide Weld Symbols | `weld.symbol.visibility` | page |  |
| Export Welds | `weld.export` | page |  |

Not there: `weld.import_points`.

## window

Not there: `window.options.use_as_default`.

## annotation

Not there: `annotation.plane.add`, `annotation.plane.edit`, `annotation.plane.delete`, `annotation.plane.list`, `annotation.frame.add`, `annotation.frame.edit`, `annotation.frame.delete`, `annotation.frame.inspect`, `annotation.datum.add`, `annotation.datum.edit`, `annotation.datum.delete`, `annotation.datum.inspect`, `annotation.standard`, `annotation.choices`, `annotation.list`, `annotation.check`, `annotation.begin`, `annotation.finish`, `annotation.cancel`.

## assemble

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Assemble Mode | `assemble.begin` | partly | joints can't be changed any more after a loose part was dragged freely |
| Finish Assemble | `assemble.finish` | page |  |
| Cancel Assemble | `assemble.cancel` | page |  |

## bend_note

Not there: `bend_note.place`, `bend_note.delete`, `bend_note.list`.

## gear

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Edit Gear | `gear.edit` | partly | spur gears only: slanted teeth are refused |
| Insert Gear | `gear.insert` | partly | spur gears only: slanted teeth are refused |

## generator

Not there: `generator.list`, `generator.parse`, `generator.code`, `generator.template`, `generator.insert`, `generator.check`.

## markup

Not there: `markup.list`, `markup.add`, `markup.edit`, `markup.reply`, `markup.image`, `markup.resolve`, `markup.reject`, `markup.reopen`, `markup.delete`.

## route

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Route Check | `route.check` | page |  |
| New Cable Route | `route.create` | page |  |
| List Cable Routes | `route.list` | page |  |
| Edit Cable Route | `route.edit` | page |  |
| Accept Cable Installation | `route.accept` | page |  |
| Delete Cable Route | `route.delete` | page |  |

Not there: `route.body`.

## named_selection

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Save Named Selection | `named_selection.save` | page |  |
| Select Named Selection | `named_selection.apply` | page |  |
| Update Named Selection | `named_selection.update` | page |  |
| Rename Named Selection | `named_selection.rename` | page |  |
| Delete Named Selection | `named_selection.delete` | page |  |
| List Named Selections | `named_selection.list` | page |  |
