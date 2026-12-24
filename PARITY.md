# Parity with SolidCraft

What this port has of the 1004 commands of SolidCraft at 07c0cabe. Written by `node demo/parity.mjs` from `demo/parity.json`; change that file, not this one.

Of 964 commands that make sense in a web page, 170 can be done in it and 19 partly; designs made with 68 more open and rebuild. 707 are not there.

- **Page**: a person can do it in the demo; known limits are named.
- **Partly**: some of it; the reason is given.
- **Engine**: a design that uses it opens and rebuilds; the page has no tool for it.
- **Outside**: makes no sense in a web page.

| Area | Commands | Page | Partly | Engine | No | Outside |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Sketch | 160 | 44 | 0 | 42 | 74 | 0 |
| Solid modelling | 42 | 29 | 7 | 5 | 1 | 0 |
| Surfaces | 24 | 5 | 0 | 10 | 9 | 0 |
| Construction geometry | 25 | 21 | 3 | 0 | 1 | 0 |
| Sheet metal | 20 | 5 | 3 | 2 | 10 | 0 |
| Plastic parts | 7 | 1 | 0 | 3 | 3 | 0 |
| Components | 34 | 2 | 0 | 3 | 29 | 0 |
| Assembly joints | 21 | 0 | 0 | 0 | 21 | 0 |
| Configurations | 9 | 0 | 0 | 0 | 9 | 0 |
| Timeline | 26 | 11 | 1 | 0 | 14 | 0 |
| Inspect | 29 | 2 | 0 | 0 | 27 | 0 |
| Files | 30 | 8 | 3 | 0 | 14 | 5 |
| Documents | 5 | 1 | 0 | 0 | 4 | 0 |
| Edit | 5 | 2 | 0 | 0 | 3 | 0 |
| appearance | 10 | 1 | 1 | 0 | 8 | 0 |
| assembly | 6 | 0 | 0 | 0 | 6 | 0 |
| body | 7 | 0 | 0 | 1 | 6 | 0 |
| browser | 15 | 5 | 0 | 0 | 10 | 0 |
| canvas | 8 | 0 | 0 | 0 | 8 | 0 |
| contact | 7 | 0 | 0 | 0 | 7 | 0 |
| diagnostics | 8 | 0 | 0 | 0 | 0 | 8 |
| document | 9 | 1 | 0 | 0 | 8 | 0 |
| drawing | 139 | 0 | 0 | 0 | 139 | 0 |
| engine | 2 | 0 | 0 | 0 | 0 | 2 |
| explode | 4 | 0 | 0 | 0 | 4 | 0 |
| expr | 1 | 0 | 0 | 0 | 1 | 0 |
| face | 1 | 1 | 0 | 0 | 0 | 0 |
| form | 36 | 0 | 0 | 0 | 36 | 0 |
| frame | 13 | 0 | 0 | 0 | 13 | 0 |
| layout | 6 | 0 | 0 | 0 | 6 | 0 |
| library | 3 | 0 | 0 | 0 | 3 | 0 |
| material | 8 | 0 | 0 | 0 | 8 | 0 |
| mesh | 3 | 0 | 0 | 0 | 3 | 0 |
| model | 5 | 0 | 0 | 0 | 5 | 0 |
| motion | 12 | 0 | 0 | 0 | 12 | 0 |
| note | 4 | 0 | 0 | 0 | 4 | 0 |
| occurrence | 8 | 0 | 0 | 2 | 6 | 0 |
| panel | 25 | 0 | 0 | 0 | 25 | 0 |
| parameters | 13 | 10 | 0 | 0 | 3 | 0 |
| parts | 5 | 0 | 0 | 0 | 5 | 0 |
| plugin | 12 | 0 | 0 | 0 | 0 | 12 |
| pointcloud | 6 | 0 | 0 | 0 | 6 | 0 |
| pulley | 1 | 0 | 0 | 0 | 1 | 0 |
| render | 65 | 0 | 0 | 0 | 65 | 0 |
| scan | 1 | 0 | 0 | 0 | 1 | 0 |
| select | 10 | 2 | 0 | 0 | 8 | 0 |
| selection | 2 | 0 | 0 | 0 | 2 | 0 |
| settings | 7 | 0 | 0 | 0 | 7 | 0 |
| shaft_spline | 1 | 0 | 0 | 0 | 1 | 0 |
| storage | 5 | 0 | 0 | 0 | 0 | 5 |
| tab | 31 | 0 | 0 | 0 | 23 | 8 |
| ui | 6 | 0 | 0 | 0 | 6 | 0 |
| view | 59 | 19 | 1 | 0 | 39 | 0 |
| weld | 2 | 0 | 0 | 0 | 2 | 0 |
| window | 1 | 0 | 0 | 0 | 1 | 0 |
| **All** | 1004 | 170 | 19 | 68 | 707 | 40 |

## Sketch

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Center Point Arc | `sketch.arc.center_point` | engine | The curves it leaves open and rebuild. |
| Tangent Arc | `sketch.arc.tangent` | engine | The curves it leaves open and rebuild. |
| 3-Point Arc | `sketch.arc.three_point` | page |  |
| AutoConstrain | `sketch.auto_constrain` | engine | The curves it leaves open and rebuild. |
| AutoConstrain from Datum | `sketch.auto_constrain_from_datum` | engine | The curves it leaves open and rebuild. |
| Blend Curve | `sketch.blend_curve` | engine | The curves it leaves open and rebuild. |
| Break | `sketch.break` | page |  |
| Cancel Sketch | `sketch.cancel` | page |  |
| Centerline | `sketch.centerline` | engine | The curves it leaves open and rebuild. |
| Distance and Angle Chamfer | `sketch.chamfer.distance_angle` | engine | The curves it leaves open and rebuild. |
| Equal Distance Chamfer | `sketch.chamfer.equal_distance` | page |  |
| Two Distance Chamfer | `sketch.chamfer.two_distance` | page |  |
| Center Diameter Circle (C) | `sketch.circle.center` | page |  |
| 3-Point Circle | `sketch.circle.three_point` | engine | The curves it leaves open and rebuild. |
| 3-Tangent Circle | `sketch.circle.three_tangent` | engine | The curves it leaves open and rebuild. |
| 2-Point Circle | `sketch.circle.two_point` | engine | The curves it leaves open and rebuild. |
| 2-Tangent Circle | `sketch.circle.two_tangent` | engine | The curves it leaves open and rebuild. |
| Conic Curve | `sketch.conic` | engine | The curves it leaves open and rebuild. |
| Sketch Constrainer | `sketch.constrainer` | engine | The curves it leaves open and rebuild. |
| Coincident | `sketch.constraint.coincident` | page |  |
| Collinear | `sketch.constraint.collinear` | page |  |
| Concentric | `sketch.constraint.concentric` | page |  |
| Curvature | `sketch.constraint.curvature` | engine | The curves it leaves open and rebuild. |
| Equal | `sketch.constraint.equal` | page |  |
| Fix/Unfix | `sketch.constraint.fix` | page |  |
| Horizontal | `sketch.constraint.horizontal` | page |  |
| Horizontal/Vertical | `sketch.constraint.horizontal_vertical` | page | As two buttons. |
| MidPoint | `sketch.constraint.midpoint` | page |  |
| Parallel | `sketch.constraint.parallel` | page |  |
| Perpendicular | `sketch.constraint.perpendicular` | page |  |
| Polygon | `sketch.constraint.polygon` | engine | The curves it leaves open and rebuild. |
| Symmetry | `sketch.constraint.symmetry` | page |  |
| Tangent | `sketch.constraint.tangent` | page |  |
| Vertical | `sketch.constraint.vertical` | page |  |
| Normal/Construction (X) | `sketch.construction` | page |  |
| Copy Sketch Entities | `sketch.copy` | engine | The curves it leaves open and rebuild. |
| Create Sketch | `sketch.create` | page |  |
| Delete Sketch Entities | `sketch.delete` | page |  |
| Sketch Dimension (D) | `sketch.dimension` | page |  |
| Drag Sketch Geometry | `sketch.drag` | page |  |
| End Sketch Drag | `sketch.drag_end` | page |  |
| Edit Sketch | `sketch.edit` | page |  |
| Ellipse | `sketch.ellipse` | page |  |
| Equation Curve | `sketch.equation_curve` | engine | The curves it leaves open and rebuild. |
| Extend | `sketch.extend` | page |  |
| Fillet | `sketch.fillet` | page |  |
| Finish Sketch | `sketch.finish` | page |  |
| Include 3D Geometry | `sketch.include_3d` | engine | Opens as it was saved; an outline is followed where it is lines, arcs and circles. |
| Intersect | `sketch.intersect` | engine | Opens as it was saved; an outline is followed where it is lines, arcs and circles. |
| Line (L) | `sketch.line` | page |  |
| Midpoint Line | `sketch.line.midpoint` | engine | The curves it leaves open and rebuild. |
| Merge Lines | `sketch.merge_lines` | engine | The curves it leaves open and rebuild. |
| Mirror | `sketch.mirror` | page |  |
| Move/Copy Sketch Entities (M) | `sketch.move` | engine | The curves it leaves open and rebuild. |
| Drag Sketch Point | `sketch.move_point` | page |  |
| Offset (O) | `sketch.offset` | page |  |
| Circular Pattern | `sketch.pattern.circular` | engine | The curves it leaves open and rebuild. |
| Rectangular Pattern | `sketch.pattern.rectangular` | engine | The curves it leaves open and rebuild. |
| Point | `sketch.point` | engine | The curves it leaves open and rebuild. |
| Divide Curve | `sketch.point.divide` | engine | The curves it leaves open and rebuild. |
| Circumscribed Polygon | `sketch.polygon.circumscribed` | page |  |
| Edge Polygon | `sketch.polygon.edge` | engine | The curves it leaves open and rebuild. |
| Inscribed Polygon | `sketch.polygon.inscribed` | page |  |
| Project (P) | `sketch.project` | engine | Opens as it was saved; an outline is followed where it is lines, arcs and circles. |
| Center Rectangle | `sketch.rectangle.center` | page |  |
| Edge Center Rectangle | `sketch.rectangle.edge_center` | engine | The curves it leaves open and rebuild. |
| Rounded Rectangle | `sketch.rectangle.rounded` | engine | The curves it leaves open and rebuild. |
| 3-Point Rectangle | `sketch.rectangle.three_point` | engine | The curves it leaves open and rebuild. |
| 2-Point Rectangle (R) | `sketch.rectangle.two_point` | page |  |
| Sketch Scale | `sketch.scale` | engine | The curves it leaves open and rebuild. |
| Center Point Arc Slot | `sketch.slot.arc_center` | engine | The curves it leaves open and rebuild. |
| Three Point Arc Slot | `sketch.slot.arc_three_point` | engine | The curves it leaves open and rebuild. |
| Center Point Slot | `sketch.slot.center_point` | engine | The curves it leaves open and rebuild. |
| Center to Center Slot | `sketch.slot.center_to_center` | page |  |
| Overall Slot | `sketch.slot.overall` | page |  |
| Snap Inference | `sketch.snap` | page |  |
| Solve Sketch | `sketch.solve` | page |  |
| Control Point Spline with Knots | `sketch.spline.control_knots` | engine | The curves it leaves open and rebuild. |
| Control Point Spline | `sketch.spline.control_point` | engine | The curves it leaves open and rebuild. |
| Control Point Spline (Degree 5) | `sketch.spline.control_point_5` | engine | The curves it leaves open and rebuild. |
| Fit Point Spline | `sketch.spline.fit_point` | page |  |
| Fit Spline Within Tolerance | `sketch.spline.fit_tolerance` | engine | The curves it leaves open and rebuild. |
| Add Tangent Handles | `sketch.spline.handles` | engine | The curves it leaves open and rebuild. |
| Text | `sketch.text` | engine | Opens as it was saved; an outline is followed where it is lines, arcs and circles. |
| Transform (G) | `sketch.transform` | engine | The curves it leaves open and rebuild. |
| Trim (T) | `sketch.trim` | page |  |

Not there: `sketch.arc3d`, `sketch.auto_project`, `sketch.break_link`, `sketch.brush_3d`, `sketch.chain`, `sketch.constraint.along_axis`, `sketch.constraint.on_plane`, `sketch.construction_line`, `sketch.construction_line.angle`, `sketch.construction_line.bisector`, `sketch.construction_line.horizontal`, `sketch.construction_line.parallel`, `sketch.construction_line.perpendicular`, `sketch.construction_line.tangent_at`, `sketch.construction_line.tangent_external`, `sketch.construction_line.tangent_two`, `sketch.construction_line.vertical`, `sketch.create3d`, `sketch.crosshairs`, `sketch.cut`, `sketch.detach_point`, `sketch.dimension_text`, `sketch.draw.dimensioned`, `sketch.drawing_bounds`, `sketch.edit_ink`, `sketch.edit_text`, `sketch.equation_curve.edit`, `sketch.erase_ink`, `sketch.export_dxf`, `sketch.export_svg`, `sketch.finish_auto_constrain`, `sketch.fit_curves_to_section`, `sketch.freeze_link`, `sketch.glyphs`, `sketch.infinite`, `sketch.insert_airfoil`, `sketch.insert_dxf`, `sketch.insert_svg`, `sketch.inspect`, `sketch.intersection_curve`, `sketch.isoparametric_curve`, `sketch.line3d`, `sketch.link_visibility`, `sketch.loose_ends`, `sketch.loose_ends.tie`, `sketch.move3d`, `sketch.move_ink`, `sketch.move_points`, `sketch.offset.break`, `sketch.options`, `sketch.paste`, `sketch.paste_ink`, `sketch.point3d`, `sketch.project_to_surface`, `sketch.redefine`, `sketch.references`, `sketch.remove_link`, `sketch.repair_link`, `sketch.replace`, `sketch.resume_link`, `sketch.scale_ink`, `sketch.spline.control_polygon`, `sketch.spline.insert_point`, `sketch.spline.remove_point`, `sketch.spline.reset_handles`, `sketch.spline.reverse`, `sketch.spline3d`, `sketch.spline3d.control_point`, `sketch.spun_profile`, `sketch.toggle_diameter`, `sketch.toggle_driven`, `sketch.trim.path`, `sketch.unlink_curve_group`, `sketch.update_references`.

## Solid modelling

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Align | `solid.align` | page |  |
| Bounding Solid | `solid.bounding_solid` | page |  |
| Box | `solid.box` | page |  |
| Cell Grid | `solid.cell_grid` | page |  |
| Chamfer | `solid.chamfer` | page |  |
| Coil | `solid.coil` | page |  |
| Combine | `solid.combine` | page |  |
| Cone | `solid.cone` | page |  |
| Cylinder | `solid.cylinder` | page |  |
| Dogbone | `solid.dogbone` | engine |  |
| Dome | `solid.dome` | page |  |
| Draft | `solid.draft` | page |  |
| Emboss | `solid.emboss` | page |  |
| Extrude (E) | `solid.extrude` | partly | A distance or through everything; not up to an object yet. |
| Fillet (F) | `solid.fillet` | page | One radius for all edges picked. |
| Finger Joint | `solid.finger_joint` | page |  |
| Hole (H) | `solid.hole` | partly | One hole a step, at a point of a face; no standard sizes. |
| Loft | `solid.loft` | page |  |
| Mirror | `solid.mirror` | partly | Copies bodies, not single features. |
| Move/Copy (M) | `solid.move` | page |  |
| Offset Face | `solid.offset_face` | page |  |
| Circular Pattern | `solid.pattern.circular` | partly | Copies bodies, not single features. |
| Pattern on Path | `solid.pattern.path` | engine |  |
| Rectangular Pattern | `solid.pattern.rectangular` | partly | Copies bodies, not single features. |
| Pipe | `solid.pipe` | page |  |
| Press Pull (Q) | `solid.press_pull` | partly | Move Face pushes faces; Extrude does the regions. |
| Remove | `solid.remove` | page |  |
| Replace Face | `solid.replace_face` | page |  |
| Revolve | `solid.revolve` | page |  |
| Rib | `solid.rib` | page |  |
| Scale | `solid.scale` | page |  |
| Shell | `solid.shell` | page |  |
| Sphere | `solid.sphere` | page |  |
| Split Body | `solid.split_body` | partly | Along the origin planes only. |
| Split Face | `solid.split_face` | engine |  |
| Sweep | `solid.sweep` | page |  |
| Tab and Slot | `solid.tab_slot` | page |  |
| Thread | `solid.thread` | page |  |
| Torus | `solid.torus` | page |  |
| Transform Face | `solid.transform_face` | engine |  |
| Web | `solid.web` | engine |  |

Not there: `solid.boundary_fill`.

## Surfaces

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Blend Surface | `surface.blend` | engine |  |
| Extend | `surface.extend` | engine |  |
| Surface Extrude | `surface.extrude` | page |  |
| Surface Fillet | `surface.fillet` | engine |  |
| Surface Loft | `surface.loft` | engine |  |
| Match Surface | `surface.match` | engine |  |
| Midsurface | `surface.midsurface` | engine |  |
| Offset Surface | `surface.offset` | page |  |
| Patch | `surface.patch` | engine |  |
| Surface Revolve | `surface.revolve` | page |  |
| Stitch | `surface.stitch` | page |  |
| Surface Sweep | `surface.sweep` | engine |  |
| Thicken | `surface.thicken` | page |  |
| Trim | `surface.trim` | engine |  |
| Unstitch | `surface.unstitch` | engine |  |

Not there: `surface.boundary`, `surface.chamfer`, `surface.fair`, `surface.midsurface_analyze`, `surface.morph`, `surface.offset_curve`, `surface.reverse_normal`, `surface.ruled`, `surface.untrim`.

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
| Plane at Angle | `construct.plane.at_angle` | page |  |
| Plane Through Axis And Point | `construct.plane.axis_point` | partly | Lines of a construction or an axis work, edges of a body are refused. |
| Midplane | `construct.plane.midplane` | page |  |
| Offset Plane | `construct.plane.offset` | page |  |
| Perpendicular Plane | `construct.plane.perpendicular` | partly | Lines of a construction or an axis work, edges of a body are refused. |
| Plane Through Point, Square To Line | `construct.plane.square_to_line` | page |  |
| Tangent Plane | `construct.plane.tangent` | page |  |
| Plane Through Three Points | `construct.plane.three_points` | page |  |
| Plane Through Two Edges | `construct.plane.two_edges` | partly | Lines of a construction or an axis work, edges of a body are refused. |
| Point | `construct.point` | page |  |
| Point Along Path | `construct.point.along_path` | page |  |
| Point at Average of Points | `construct.point.average` | page |  |
| Point At Center Of Circle/Sphere/Torus | `construct.point.center` | page |  |
| Point At Edge And Plane | `construct.point.edge_plane` | page |  |
| Point Through Three Planes | `construct.point.three_planes` | page |  |
| Point Through Two Edges | `construct.point.two_edges` | page |  |
| Point At Vertex | `construct.point.vertex` | page |  |

Not there: `construct.plane.along_path`.

## Sheet metal

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Convert to Sheet Metal | `sheet.convert` | page |  |
| Flange | `sheet.flange` | page | Base plates have a tool of their own. |
| Create Flat Pattern | `sheet.flat_pattern` | partly | The sheet can be laid flat; there is no flat pattern beside the model. |
| Hem | `sheet.hem` | page |  |
| Sheet Metal Rules | `sheet.manage_rules` | partly | A rule is made from a thickness and a bend radius; there is no list to edit. |
| Perforate | `sheet.perforate` | engine |  |
| Recognize Sheet Metal | `sheet.recognize` | engine |  |
| Refold | `sheet.refold` | page |  |
| List Sheet Metal Rules | `sheet.rules` | partly | A rule is made from a thickness and a bend radius; there is no list to edit. |
| Unfold | `sheet.unfold` | page |  |

Not there: `sheet.bead`, `sheet.corner_join`, `sheet.export_bend_table`, `sheet.export_dxf`, `sheet.fold`, `sheet.hardware`, `sheet.measure_body`, `sheet.path_flange`, `sheet.rule_library`, `sheet.tab`.

## Plastic parts

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Boss | `plastic.boss` | engine |  |
| Lip | `plastic.lip` | page |  |
| Rest | `plastic.rest` | engine |  |
| Snap Fit | `plastic.snap_fit` | engine |  |

Not there: `plastic.assign_rule`, `plastic.manage_rules`, `plastic.rules`.

## Components

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Find Identical Copies | `component.copies` | page |  |
| New Component | `component.create` | engine | Bodies of placed components are built and drawn where the design has them. |
| Create Components from Bodies | `component.from_bodies` | engine |  |
| List Components | `component.list` | page |  |
| Move Bodies to Component | `component.move_bodies` | engine |  |

Not there: `component.activate`, `component.activate.parent`, `component.break_link`, `component.capture_position`, `component.copy_bodies`, `component.cycle_color`, `component.delete`, `component.edit_in_place`, `component.extract`, `component.finish_edit`, `component.hide_history`, `component.insert_design`, `component.links`, `component.metadata`, `component.metadata.set`, `component.move_features`, `component.move_sketches`, `component.move_sketches.to_parts`, `component.paste_from_design`, `component.paste_new`, `component.physical_override`, `component.properties`, `component.relink`, `component.rename`, `component.replace_with_link`, `component.revert_position`, `component.show_history`, `component.unlock`, `component.update_links`.

## Assembly joints

Not there: `joint.as_built`, `joint.cam`, `joint.create`, `joint.delete`, `joint.drive`, `joint.dynamics`, `joint.edit`, `joint.find_limits`, `joint.gear`, `joint.inspect`, `joint.limits`, `joint.list`, `joint.motion_link`, `joint.origin`, `joint.origin_frame`, `joint.rack_pinion`, `joint.reach`, `joint.rigid_group`, `joint.screw`, `joint.solve`, `joint.sweep`.

## Configurations

Not there: `config.activate`, `config.column`, `config.configure`, `config.preview`, `config.row`, `config.rule`, `config.rules`, `config.table`, `config.update_from_design`.

## Timeline

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Delete (Delete) | `timeline.delete` | page |  |
| Edit Feature | `timeline.edit` | partly | Sizes of a step and its sketch can be changed; what it was made on can not. |
| Inspect Feature | `timeline.inspect` | page |  |
| Play History | `timeline.play` | page |  |
| Rename | `timeline.rename` | page |  |
| Roll History Marker | `timeline.roll_to` | page |  |
| Roll History to End | `timeline.roll_to_end` | page |  |
| Roll History to Start | `timeline.roll_to_start` | page |  |
| Move Timeline Marker | `timeline.rollback` | page |  |
| Step History Back | `timeline.step_back` | page |  |
| Step History Forward | `timeline.step_forward` | page |  |
| Suppress Feature | `timeline.suppress` | page |  |

Not there: `timeline.add`, `timeline.compute_all`, `timeline.copy`, `timeline.dependents`, `timeline.export_script`, `timeline.group`, `timeline.move_many`, `timeline.move_to_group`, `timeline.paste`, `timeline.redefine`, `timeline.rename_group`, `timeline.reorder`, `timeline.reorder_many`, `timeline.ungroup`.

## Inspect

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Measure (I) | `inspect.measure` | page |  |
| Section Analysis | `inspect.section` | page |  |

Not there: `inspect.accessibility`, `inspect.analysis`, `inspect.center_of_mass`, `inspect.classify_points`, `inspect.clearance`, `inspect.colored_components`, `inspect.compare`, `inspect.compare_picture`, `inspect.continuity`, `inspect.curvature_comb`, `inspect.curvature_map`, `inspect.draft`, `inspect.environment_map`, `inspect.hole_stacks`, `inspect.interference`, `inspect.isocurve`, `inspect.minimum_radius`, `inspect.parameter_sweep`, `inspect.parameter_variants`, `inspect.section.delete`, `inspect.section.list`, `inspect.section.rename`, `inspect.section.save`, `inspect.section.show`, `inspect.silhouette`, `inspect.socket_reach`, `inspect.zebra`.

## Files

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Export | `file.export` | page | STEP, STL, 3MF and OBJ. |
| Export 3MF | `file.export_3mf` | page |  |
| Export OBJ | `file.export_obj` | page |  |
| Export STEP | `file.export_step` | page |  |
| Export STL | `file.export_stl` | page |  |
| Import with Plugin | `file.import` | partly | Opens a STEP file as a design; not into one that is open. |
| Insert STEP | `file.insert_step` | partly | Opens a STEP file as a design; not into one that is open. |
| New Design (Ctrl+N) | `file.new` | page |  |
| Save (Ctrl+S) | `file.save` | partly | Saves a copy to the downloads. |
| Save As (Ctrl+Shift+S) | `file.save_as` | page |  |
| Save As Mesh | `file.save_mesh` | page | STEP, STL, 3MF and OBJ. |

Not there: `file.copy`, `file.export_mjcf`, `file.export_sdf`, `file.export_urdf`, `file.export_urdf_options`, `file.export_view_dxf`, `file.gerber_files`, `file.import_cache_clear`, `file.insert_gerber`, `file.insert_mesh`, `file.move`, `file.revert_saved`, `file.stl_to_step`, `file.verify`.

Outside: `file.gpg_keys`, `file.open_in_easyprint`, `file.send_to_slicer`, `file.slicers`, `file.trash`. Starts or asks other programs on the computer.

## Documents

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Open (Ctrl+O) | `doc.open` | page |  |

Not there: `doc.info`, `doc.recover`, `doc.recovery_discard`, `doc.recovery_list`.

## Edit

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Redo (Ctrl+Y) | `edit.redo` | page |  |
| Undo (Ctrl+Z) | `edit.undo` | page |  |

Not there: `edit.checkpoint`, `edit.repeat`, `edit.restore_checkpoint`.

## appearance

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Appearance (A) | `appearance.assign` | partly | A colour and an opacity, no materials. |
| Paint Appearance (B) | `appearance.paint` | page |  |

Not there: `appearance.chain`, `appearance.copy`, `appearance.favorite`, `appearance.library`, `appearance.list`, `appearance.paste`, `appearance.pick_up`, `appearance.replace`.

## assembly

Not there: `assembly.bom`, `assembly.bom.item.set`, `assembly.bom.renumber`, `assembly.constraint.create`, `assembly.constraint.edit`, `assembly.mass_properties`.

## body

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Repair Part | `body.repair` | engine |  |

Not there: `body.collision`, `body.edge_lines`, `body.print_face`, `body.print_faces`, `body.remove_history`, `body.rename`.

## browser

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Search the Browser | `browser.find` | page |  |
| Isolate (Ctrl+I) | `browser.isolate` | page |  |
| Opacity | `browser.opacity` | page |  |
| Exit Isolation (Ctrl+Shift+I) | `browser.unisolate` | page |  |
| Show/Hide | `browser.visibility` | page |  |

Not there: `browser.collapse_all`, `browser.expand_all`, `browser.group`, `browser.move`, `browser.order`, `browser.rename_group`, `browser.reparent`, `browser.toggle_planes`, `browser.toggle_reference`, `browser.ungroup`.

## canvas

Not there: `canvas.calibrate`, `canvas.decal`, `canvas.delete`, `canvas.edit`, `canvas.frame_sketch`, `canvas.insert`, `canvas.straighten`, `canvas.to_sketch`.

## contact

Not there: `contact.check`, `contact.create`, `contact.disable_all`, `contact.edit`, `contact.enable_all`, `contact.enable_sets`, `contact.list`.

## diagnostics

Outside: `diagnostics.crash_report`, `diagnostics.crash_reports`, `diagnostics.crash_reports.clear`, `diagnostics.crash_test`, `diagnostics.profile`, `diagnostics.report_issue`, `diagnostics.report_issue_status`, `diagnostics.validation`. Crash reports and self-tests of the original program.

## document

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Inspect Design | `document.inspect` | page |  |

Not there: `document.activate`, `document.close`, `document.list`, `document.metadata`, `document.metadata.remove`, `document.metadata.set`, `document.revision`, `document.units`.

## drawing

Not there: `drawing.annotations.align`, `drawing.annotations.space`, `drawing.auto_center_mark.exclude`, `drawing.auto_center_mark.include`, `drawing.auto_center_mark.inspect`, `drawing.auto_center_mark.set`, `drawing.balloon`, `drawing.balloon.add`, `drawing.balloon.auto`, `drawing.balloon.delete`, `drawing.balloon.edit`, `drawing.balloon.inspect`, `drawing.balloon.repair`, `drawing.break.preview`, `drawing.center_line.add`, `drawing.center_line.edit`, `drawing.center_line.inspect`, `drawing.center_line.remove`, `drawing.center_mark.add`, `drawing.center_mark.edit`, `drawing.center_mark.inspect`, `drawing.center_mark.remove`, `drawing.centre_mark`, `drawing.check`, `drawing.check.planned`, `drawing.close`, `drawing.create`, `drawing.datum`, `drawing.delete`, `drawing.dimension`, `drawing.dimension.add`, `drawing.dimension.chain`, `drawing.dimension.edit`, `drawing.dimension.from_model`, `drawing.dimension.from_model.planned`, `drawing.dimension.inspect`, `drawing.dimension.repair`, `drawing.dimension.suggest`, `drawing.dimension.tidy`, `drawing.export`, `drawing.fill.delete`, `drawing.fill.edit`, `drawing.fill.inspect`, `drawing.fill.profiles`, `drawing.gdt`, `drawing.hatch`, `drawing.hole_callout`, `drawing.hole_callout.planned`, `drawing.image`, `drawing.image.add`, `drawing.inspect`, `drawing.leader`, `drawing.line`, `drawing.list`, `drawing.note`, `drawing.note.add`, `drawing.note.chamfer`, `drawing.note.delete`, `drawing.note.edit`, `drawing.note.inspect`, `drawing.open`, `drawing.parts_list`, `drawing.parts_list.renumber`, `drawing.pattern.delete`, `drawing.pattern.import`, `drawing.pattern.inspect`, `drawing.print`, `drawing.properties`, `drawing.properties.remove`, `drawing.properties.set`, `drawing.replace_model`, `drawing.resources`, `drawing.revise`, `drawing.revise.planned`, `drawing.revision`, `drawing.revision.add`, `drawing.revision.delete`, `drawing.revision.edit`, `drawing.revision.tag.add`, `drawing.revision.tag.add.planned`, `drawing.revision.tag.delete`, `drawing.revision.tag.edit`, `drawing.revision_table`, `drawing.scene`, `drawing.scene.hit`, `drawing.scene.line`, `drawing.set`, `drawing.sheet.add`, `drawing.sheet.delete`, `drawing.sheet.reorder`, `drawing.sheet.set`, `drawing.sheet_sketch`, `drawing.sketch.create`, `drawing.sketch.edit`, `drawing.sketch.fill`, `drawing.sketch.inspect`, `drawing.status`, `drawing.surface_texture`, `drawing.symbol.define`, `drawing.symbol.delete`, `drawing.symbol.edit`, `drawing.table.add`, `drawing.table.delete`, `drawing.table.edit`, `drawing.table.edit.planned`, `drawing.table.inspect`, `drawing.template.apply`, `drawing.template.list`, `drawing.template.save`, `drawing.title_block.logo`, `drawing.update`, `drawing.update.planned`, `drawing.view.auxiliary`, `drawing.view.auxiliary.planned`, `drawing.view.base`, `drawing.view.base.planned`, `drawing.view.break`, `drawing.view.copy_to_sheet`, `drawing.view.copy_to_sheet.planned`, `drawing.view.detail`, `drawing.view.detail.planned`, `drawing.view.draft`, `drawing.view.edit`, `drawing.view.flat`, `drawing.view.flat_pattern`, `drawing.view.inspect`, `drawing.view.move`, `drawing.view.move_to_sheet`, `drawing.view.move_to_sheet.planned`, `drawing.view.pictorial`, `drawing.view.projected`, `drawing.view.projected.planned`, `drawing.view.projection_for`, `drawing.view.section`, `drawing.view.section.planned`, `drawing.view.snapshot`, `drawing.view.standard`, `drawing.views.align`, `drawing.weld`.

## engine

Outside: `engine.commands`, `engine.describe`. Describes the original's command interface to scripts.

## explode

Not there: `explode.create`, `explode.delete`, `explode.list`, `explode.show`.

## expr

Not there: `expr.evaluate`.

## face

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Delete Face | `face.delete` | page |  |

## form

Not there: `form.blend.export`, `form.blend.import`, `form.edit`, `form.pipe`, `form.prototype.close`, `form.prototype.commit`, `form.prototype.create`, `form.prototype.extrude_drag`, `form.prototype.finish_options`, `form.prototype.insert_edge`, `form.prototype.insert_loop`, `form.prototype.insert_points`, `form.prototype.inspect`, `form.prototype.match`, `form.prototype.parameters`, `form.prototype.project`, `form.prototype.quality`, `form.prototype.redo`, `form.prototype.refine`, `form.prototype.set_surface_vertices`, `form.prototype.set_vertices`, `form.prototype.symmetry`, `form.prototype.tool.apply`, `form.prototype.tool.begin`, `form.prototype.tool.cancel`, `form.prototype.tool.preview`, `form.prototype.topology`, `form.prototype.transform`, `form.prototype.undo`, `form.prototype.unweld`, `form.prototype.validate`, `form.prototype.weld`, `form.refined_weld`, `form.refined_weld.remove`, `form.repair`, `form.surface`.

## frame

Not there: `frame.cope`, `frame.end_cap`, `frame.export_cope_dxf`, `frame.gusset`, `frame.member`, `frame.multi_trim`, `frame.plate`, `frame.profile.insert`, `frame.profile.list`, `frame.profile.properties`, `frame.remove_member`, `frame.rotate_member`, `frame.trim`.

## layout

Not there: `layout.apply`, `layout.delete`, `layout.get`, `layout.reset`, `layout.save`, `layout.workspace.select`.

## library

Not there: `library.apply`, `library.export`, `library.inspect`.

## material

Not there: `material.assign`, `material.create`, `material.delete`, `material.edit`, `material.inspect`, `material.list`, `material.properties.directional`, `material.properties.validate`.

## mesh

Not there: `mesh.convert`, `mesh.reduce`, `mesh.section_stack`.

## model

Not there: `model.body_features`, `model.edges`, `model.faces`, `model.mesh`, `model.threads`.

## motion

Not there: `motion.delete`, `motion.export`, `motion.export_animation`, `motion.interference`, `motion.list`, `motion.play`, `motion.plot`, `motion.simulate`, `motion.study`, `motion.trace`, `motion.trace.edit`, `motion.trace.keep`.

## note

Not there: `note.add`, `note.delete`, `note.list`, `note.update`.

## occurrence

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Paste (Instance) | `occurrence.copy` | engine | Bodies of placed components are built and drawn where the design has them. |
| Move Occurrence | `occurrence.move` | engine | Bodies of placed components are built and drawn where the design has them. |

Not there: `occurrence.align`, `occurrence.bom_type`, `occurrence.drag`, `occurrence.ground`, `occurrence.properties`, `occurrence.reparent`.

## panel

Not there: `panel.action`, `panel.activate`, `panel.close`, `panel.collapse`, `panel.dismiss`, `panel.float`, `panel.focus`, `panel.focus.next`, `panel.focus.previous`, `panel.list`, `panel.move`, `panel.move.next_zone`, `panel.native_close`, `panel.open`, `panel.peek`, `panel.popout`, `panel.reset_pair`, `panel.resize`, `panel.resize_pair`, `panel.sash.down`, `panel.sash.left`, `panel.sash.reset`, `panel.sash.right`, `panel.sash.up`, `panel.toggle`.

## parameters

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Add User Parameter | `parameters.add` | page |  |
| Change Parameters | `parameters.change` | page |  |
| Comment Parameter | `parameters.comment` | page |  |
| Delete Parameter | `parameters.delete` | page |  |
| Export Parameters | `parameters.export` | page |  |
| Favorite Parameter | `parameters.favorite` | page |  |
| Import Parameters | `parameters.import` | page |  |
| List Parameters | `parameters.list` | page |  |
| Rename Parameter | `parameters.rename` | page |  |
| Parameter Users | `parameters.users` | page |  |

Not there: `parameters.complete`, `parameters.graph`, `parameters.move`.

## parts

Not there: `parts.fastener`, `parts.insert`, `parts.library`, `parts.resize`, `parts.seats`.

## plugin

Outside: `plugin.check`, `plugin.edit`, `plugin.grants`, `plugin.inspect`, `plugin.install`, `plugin.list`, `plugin.precompile`, `plugin.preview`, `plugin.remove`, `plugin.revoke`, `plugin.run`, `plugin.tools`. Plugins run programs of the desktop app.

## pointcloud

Not there: `pointcloud.delete`, `pointcloud.deviation`, `pointcloud.edit`, `pointcloud.insert`, `pointcloud.list`, `pointcloud.reload`.

## pulley

Not there: `pulley.insert`.

## render

Not there: `render.aging.describe`, `render.backends`, `render.batch`, `render.camera.fit`, `render.camera.get`, `render.camera.set`, `render.cancel`, `render.coat.bind`, `render.coat.unbind`, `render.compare`, `render.compare.divider`, `render.effects.describe`, `render.environment.set`, `render.export`, `render.hdr.inspect`, `render.library.appearance.apply`, `render.library.describe`, `render.library.environment.apply`, `render.library.list`, `render.library.physical.prepare`, `render.library.preview`, `render.library.studio.apply`, `render.library.studio.prepare`, `render.library.surface.bind`, `render.library.surface.prepare`, `render.library.surface.unbind`, `render.library.targets`, `render.lights.add`, `render.lights.duplicate`, `render.lights.list`, `render.lights.mute`, `render.lights.remove`, `render.lights.set`, `render.lights.solo`, `render.optics.bind`, `render.optics.unbind`, `render.output.size`, `render.preflight`, `render.preflight.copy`, `render.preset.apply`, `render.preset.resolve`, `render.quality.prepare`, `render.result.close`, `render.result.copy`, `render.result.discard`, `render.result.pin`, `render.result.regrade`, `render.result.select`, `render.result.view`, `render.scene`, `render.settings.apply`, `render.settings.capture_hdr`, `render.settings.get`, `render.settings.set`, `render.shot.duplicate`, `render.shot.remove`, `render.shot.rename`, `render.stage.backdrop`, `render.stage.clear`, `render.stage.ground`, `render.start`, `render.status`, `render.surface.import`, `render.texture.list`, `render.texture.remove`.

## scan

Not there: `scan.align`.

## select

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Clear Selection | `select.clear` | page | One face or body at a time. |
| Select | `select.set` | page | One face or body at a time. |

Not there: `select.all`, `select.boundary`, `select.edge_loop`, `select.filter`, `select.invert`, `select.mode`, `select.same_look`, `select.sharp_edges`.

## selection

Not there: `selection.delete`, `selection.get`.

## settings

Not there: `settings.profile.apply`, `settings.profile.delete`, `settings.profile.export`, `settings.profile.import`, `settings.profile.list`, `settings.profile.rename`, `settings.profile.save`.

## shaft_spline

Not there: `shaft_spline.insert`.

## storage

Outside: `storage.delete_blob`, `storage.get`, `storage.list`, `storage.patch`, `storage.set`. The plugins' own storage.

## tab

Not there: `tab.layout.apply`, `tab.layout.list`, `tab.layout.remove`, `tab.layout.rename`, `tab.layout.save`, `tab.view.activate`, `tab.view.beside`, `tab.view.close`, `tab.view.close_others`, `tab.view.close_right`, `tab.view.collapse`, `tab.view.duplicate`, `tab.view.equal_sizes`, `tab.view.layout`, `tab.view.link`, `tab.view.list`, `tab.view.move`, `tab.view.move_to_window`, `tab.view.open`, `tab.view.pop_out`, `tab.view.rename`, `tab.view.reopen`, `tab.view.reset_cameras`.

Outside: `tab.window.clean`, `tab.window.close`, `tab.window.focus`, `tab.window.list`, `tab.window.move_to_display`, `tab.window.options`, `tab.window.rename`, `tab.window.set_options`. Windows of the desktop; the browser has its own.

## ui

Not there: `ui.appBarCustomize`, `ui.appBarReset`, `ui.assistant`, `ui.dialog_ok`, `ui.palette`, `ui.toggle_visibility`.

## view

| Command | Id | Have |  |
| --- | --- | --- | --- |
| Ambient Occlusion | `view.ambient_occlusion` | page |  |
| Back View (Ctrl+2) | `view.back` | page |  |
| Bottom View (Ctrl+6) | `view.bottom` | page |  |
| Fit (End) | `view.fit` | page |  |
| Front View (Ctrl+1) | `view.front` | page |  |
| Grid | `view.grid` | page |  |
| Ground Shadow | `view.ground_shadow` | page |  |
| Home View (Home) | `view.home` | page |  |
| Show Isolated-Away Parts | `view.isolate_others` | page |  |
| Isometric View (Ctrl+7) | `view.isometric` | page |  |
| Left View (Ctrl+3) | `view.left` | page |  |
| Navigation Bar | `view.navigation_bar` | page |  |
| Custom View Navigator | `view.navigator` | page |  |
| Orbit Mode | `view.orbit_mode` | page | With the mouse, a pen or fingers, without a mode. |
| Pan Mode | `view.pan_mode` | page | With the mouse, a pen or fingers, without a mode. |
| Perspective view | `view.perspective` | page |  |
| Right View (Ctrl+4) | `view.right` | page |  |
| Top View (Ctrl+5) | `view.top` | page |  |
| Visual Style | `view.visual_style` | partly | Shaded or not, with edges or without. |
| Zoom Mode | `view.zoom_mode` | page | With the mouse, a pen or fingers, without a mode. |

Not there: `view.angle_readout`, `view.apply`, `view.browser`, `view.delete`, `view.frame`, `view.graphics_preset`, `view.history_layout`, `view.layout`, `view.list`, `view.navigate`, `view.next_tab`, `view.normal_to`, `view.origin_axes_across_view`, `view.parts_library`, `view.pick`, `view.plane_size`, `view.previous_tab`, `view.rename`, `view.render_browser`, `view.render_dock`, `view.render_focus`, `view.render_frame`, `view.render_inspector`, `view.render_live`, `view.render_select`, `view.render_stage`, `view.reset_home`, `view.ribbon_tabs_only`, `view.save`, `view.scale_bar`, `view.set_compass`, `view.set_home`, `view.shots_strip`, `view.spin`, `view.status_details`, `view.status_items`, `view.tool`, `view.tool.zoom`, `view.toolbar_reset_all`.

## weld

Not there: `weld.create`, `weld.delete`.

## window

Not there: `window.options.use_as_default`.
