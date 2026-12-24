// The original's record of every feature's expressions. Ported from
// `crates/doc/src/feature_walk_tests.rs`: `fixtures` is its `fixtures.rs` written out as
// JSON, and `golden` is `golden_exprs.txt` as it is.

///|
/// One feature for every type, and for every fillet style, pattern, kind of hole and
/// construction: its name, then the feature. Each expression says which field it is.
let fixtures : String =
  #|newer_file_feature {"type":"newer_file_feature","raw":{"type":"gyroid_lattice","cell":2}}
  #|frame_end_cap {"type":"frame_end_cap","ends":[{"plane":{"type":"at_angle","angle":"cap1.angle","axis_origin":[0,0,0],"axis_dir":[1,0,0],"base":{"type":"offset","distance":"cap1.offset","base":{"type":"construction","feature":8}}},"member":{"feature":7,"line":"l1"}}],"thickness":"cap.thickness","ratio":"cap.ratio","chamfer":"cap.chamfer","direction":"inward"}
  #|frame_end_plate {"type":"frame_end_plate","mark":"EP-1","variant":{"profile":{"source":"library","profile":{"kind":"rect_tube","width":40,"height":40,"wall":3}},"tilt":0.0,"axis":"y"},"ends":[{"plane":{"type":"at_angle","angle":"ep1.angle","axis_origin":[0,0,0],"axis_dir":[1,0,0],"base":{"type":"offset","distance":"ep1.offset","base":{"type":"construction","feature":8}}},"member":{"feature":7,"line":"l1"},"number":1}],"plate":{"x0":"ep.x0","x1":"ep.x1","y0":"ep.y0","y1":"ep.y1","thickness":"ep.thickness","hole":"ep.hole","edge_limit":"ep.edge_limit","chamfer":{"corner":"ep.corner","top":"ep.top","bottom":"ep.bottom","hole_top":"ep.hole_top","hole_bottom":"ep.hole_bottom"}},"holes":[{"x":"ep.hole1.x","y":"ep.hole1.y"},{"x":"ep.hole2.x","y":"ep.hole2.y","vertical":true}],"bolt":"ep.bolt","slot":"ep.slot","face":{"plate":{"x0":"fp.x0","x1":"fp.x1","y0":"fp.y0","y1":"fp.y1","thickness":"fp.thickness","hole":"fp.hole","edge_limit":"fp.edge_limit","chamfer":{"corner":"fp.corner","top":"fp.top","bottom":"fp.bottom","hole_top":"fp.hole_top","hole_bottom":"fp.hole_bottom"}},"slot":"fp.slot"},"direction":"inward"}
  #|frame_end_plate_mating {"type":"frame_end_plate","mark":"EP-2","variant":{"profile":{"source":"library","profile":{"kind":"rect_tube","width":40,"height":40,"wall":3}},"tilt":0.0,"axis":"y"},"ends":[{"plane":{"type":"at_angle","angle":"ep2.angle","axis_origin":[0,0,0],"axis_dir":[1,0,0],"base":{"type":"offset","distance":"ep2.offset","base":{"type":"construction","feature":8}}},"member":{"feature":7,"line":"l1"},"number":1}],"plate":{"x0":"ep2.x0","x1":"ep2.x1","y0":"ep2.y0","y1":"ep2.y1","thickness":"ep2.thickness","chamfer":{"corner":"ep2.corner","top":"ep2.top","bottom":"ep2.bottom","hole_top":"ep2.hole_top","hole_bottom":"ep2.hole_bottom"}},"holes":[{"x":"ep2.hole1.x","y":"ep2.hole1.y"}],"bolt":"ep2.bolt","slot":"ep2.slot","mating":{"hole":"mt.hole","slot":"mt.slot","hole_top":"mt.hole_top","hole_bottom":"mt.hole_bottom"},"direction":"outward"}
  #|frame_member_turn {"type":"frame_member_turn","member":{"feature":7,"line":"l1"},"angle":"turn.angle"}
  #|form {"type":"form","definition":{"placement":{"origin":[2,3,4],"axes":[[1,0,0],[0,1,0],[0,0,1]]},"cage":{"points":[[0,0,0],[10,0,0],[10,10,0],[0,10,0]],"faces":[[0,1,2,3]]},"parameters":{"kind":"face","dimensions":[10,10,10],"segments":[1,1,1]}},"tolerance":"form.tolerance","targets":["B"]}
  #|surface_tspline {"type":"surface_tspline","definition":{"placement":{"origin":[2,3,4],"axes":[[1,0,0],[0,1,0],[0,0,1]]},"degree":[1,1],"s":[0,1],"t":[0,1],"runs":[{"column":[0,0,1]},{"column":[1,0,1]},{"row":[0,0,1]},{"row":[1,0,1]}],"points":[[0,0,0],[10,0,0],[0,10,0],[10,10,0]],"weights":[1,1,1,1]}}
  #|dogbone {"type":"dogbone","edges":[[0,0,0]],"faces":[[0,0,0]],"diameter":"dogbone.diameter","style":"minimal","gap":"dogbone.gap","max_angle":"dogbone.max_angle","along":[0,0,1]}
  #|frame_gusset {"type":"frame_gusset","supports":[{"plane":{"type":"at_angle","angle":"gusset1.angle","axis_origin":[0,0,0],"axis_dir":[1,0,0],"base":{"type":"offset","distance":"gusset1.offset","base":{"type":"construction","feature":8}}},"member":{"feature":7,"line":"l1"}},{"plane":{"type":"at_angle","angle":"gusset2.angle","axis_origin":[0,0,0],"axis_dir":[1,0,0],"base":{"type":"offset","distance":"gusset2.offset","base":{"type":"construction","feature":8}}},"member":null}],"leg1":"gusset.leg1","leg2":"gusset.leg2","thickness":"gusset.thickness","relief":"gusset.relief","clip":"gusset.clip","offset":"gusset.offset","placement":"center"}
  #|frame_joint_plate {"type":"frame_joint_plate","joints":[{"plane":{"type":"at_angle","angle":"jp1.angle","axis_origin":[0,0,0],"axis_dir":[1,0,0],"base":{"type":"offset","distance":"jp1.offset","base":{"type":"construction","feature":8}}},"members":[{"member":{"feature":7,"line":"l1"},"reach":"jp.member_reach"},{"member":{"feature":7,"line":"l2"}}]}],"reach":"jp.reach","fit_holes":3,"edges":"straight","thickness":"jp.thickness","sides":"one","cutback":"jp.cutback","setback":"jp.setback","lines":"two","pattern":"staggered","hole_diameter":"jp.hole_diameter","edge_distance":"jp.edge_distance","pitch":"jp.pitch","gauge":"jp.gauge","end_clearance":"jp.end_clearance"}
  #|body_transfer {"type":"body_transfer","bodies":["B"],"from":0,"to":1,"transform":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[0,0,0,1]]}
  #|sketch {"type":"sketch","plane":{"type":"at_angle","angle":"sketch.angle","axis_origin":[0,0,0],"axis_dir":[1,0,0],"base":{"type":"offset","distance":"sketch.offset","base":{"type":"construction","feature":8}}},"sketch":{"points":[],"curves":[]}}
  #|sketch_along_path {"type":"sketch","plane":{"type":"along_path","path":{"type":"edge","at":[0,0,0]},"t":"sketch.t"},"sketch":{"points":[],"curves":[]}}
  #|extrude {"type":"extrude","sketch":1,"profiles":{"type":"all"},"extent":{"distance":"extrude.distance","distance2":"extrude.distance2","start_offset":"extrude.start_offset","taper":"extrude.taper","taper2":"extrude.taper2","to_offset":"extrude.to_offset"}}
  #|extrude_thin {"type":"extrude","sketch":1,"profiles":{"type":"all"},"extent":{"distance":"thin.distance","distance2":"thin.distance2","start_offset":"thin.start_offset","taper":"thin.taper","taper2":"thin.taper2","to_offset":"thin.to_offset"},"thin":{"curves":["c1"],"thickness":"thin.thickness","side":"two_sides","thickness2":"thin.thickness2"}}
  #|revolve {"type":"revolve","sketch":1,"profiles":{"type":"all"},"axis":{"type":"world","axis":"X"},"angle":"revolve.angle","angle2":"revolve.angle2"}
  #|fillet_constant {"type":"fillet","edges":[[0,0,0]],"radius":"fillet.radius","style":{"type":"constant"}}
  #|fillet_chord {"type":"fillet","edges":[[0,0,0]],"radius":"fillet.radius","style":{"type":"chord"}}
  #|fillet_curvature {"type":"fillet","edges":[[0,0,0]],"radius":"fillet.radius","style":{"type":"curvature"}}
  #|fillet_variable {"type":"fillet","edges":[[0,0,0]],"radius":"fillet.radius","style":{"type":"variable","radius2":"fillet.radius2","start":[0,0,0],"mid":[[0.5,"fillet.mid"]]}}
  #|fillet_spline {"type":"fillet","edges":[[0,0,0]],"radius":"fillet.radius","style":{"type":"spline","start":[0,0,0],"knots":[0.0,1.0],"radii":["fillet.r1","fillet.r2","fillet.r3"]}}
  #|chamfer {"type":"chamfer","edges":[[0,0,0]],"distance":"chamfer.distance","distance2":"chamfer.distance2","angle":"chamfer.angle"}
  #|vertex_chamfer {"type":"vertex_chamfer","vertices":[[0,0,0]],"distance":"vchamfer.distance","distance2":"vchamfer.distance2","distance3":"vchamfer.distance3"}
  #|box {"type":"box","corner":["box.x","box.y","box.z"],"length":"box.length","width":"box.width","height":"box.height"}
  #|cylinder {"type":"cylinder","base":["cyl.x","cyl.y","cyl.z"],"radius":"cyl.radius","height":"cyl.height"}
  #|cylinder_references {"type":"cylinder","base":[0,0,0],"radius":"cyl.radius","height":"cyl.height","references":[{"edge":[0,0,0],"distance":"cyl.reference1"},{"edge":[0,0,0],"distance":"cyl.reference2"}]}
  #|sphere {"type":"sphere","center":["sph.x","sph.y","sph.z"],"radius":"sph.radius"}
  #|torus {"type":"torus","center":["tor.x","tor.y","tor.z"],"major":"tor.major","minor":"tor.minor"}
  #|cone {"type":"cone","base":["cone.x","cone.y","cone.z"],"radius":"cone.radius","top_radius":"cone.top_radius","height":"cone.height"}
  #|cone_references {"type":"cone","base":[0,0,0],"radius":"cone.radius","top_radius":"cone.top_radius","height":"cone.height","references":[{"edge":[0,0,0],"distance":"cone.reference1"},{"edge":[0,0,0],"distance":"cone.reference2"}]}
  #|wedge {"type":"wedge","corner":["wdg.x","wdg.y","wdg.z"],"length":"wdg.length","width":"wdg.width","height":"wdg.height","top_x_min":"wdg.x0","top_x_max":"wdg.x1","top_z_min":"wdg.z0","top_z_max":"wdg.z1"}
  #|combine {"type":"combine","target":"A","tools":["B"],"operation":"join"}
  #|finger_joint {"type":"finger_joint","bodies":["A","B"],"count":4,"clearance":"joint.clearance","inverted":true,"edge_offset":"joint.edge_offset"}
  #|pattern_rectangular {"type":"pattern","features":[7],"pattern":{"type":"rectangular","dir1":[1,0,0],"count1":"rect.count1","spacing1":"rect.spacing1","dir2":[0,1,0],"count2":"rect.count2","spacing2":"rect.spacing2"}}
  #|pattern_circular {"type":"pattern","features":[7],"pattern":{"type":"circular","origin":[0,0,0],"axis":[0,0,1],"count":"circ.count","angle":"circ.angle"}}
  #|pattern_path {"type":"pattern","features":[7],"pattern":{"type":"path","path_sketch":1,"path":["l1"],"count":"path.count","spacing":"path.spacing"}}
  #|mirror {"type":"mirror","features":[7],"plane":{"type":"at_angle","angle":"mirror.angle","axis_origin":[0,0,0],"axis_dir":[1,0,0],"base":{"type":"offset","distance":"mirror.offset","base":{"type":"construction","feature":8}}}}
  #|hole_simple {"type":"hole","position":[0,0,0],"direction":[0,0,1],"diameter":"hole.diameter","depth":"hole.depth","hole":{"type":"simple"}}
  #|hole_drilled {"type":"hole","position":[0,0,0],"direction":[0,0,1],"diameter":"hole.diameter","depth":"hole.depth","hole":{"type":"drilled","tip_angle":"hole.tip_angle"}}
  #|hole_counterbore {"type":"hole","position":[0,0,0],"direction":[0,0,1],"diameter":"hole.diameter","depth":"hole.depth","hole":{"type":"counterbore","cb_diameter":"hole.cb_diameter","cb_depth":"hole.cb_depth"}}
  #|hole_countersink {"type":"hole","position":[0,0,0],"direction":[0,0,1],"diameter":"hole.diameter","depth":"hole.depth","hole":{"type":"countersink","cs_diameter":"hole.cs_diameter","cs_angle":"hole.cs_angle","head_clearance":"hole.head_clearance"}}
  #|hole_references {"type":"hole","position":[0,0,0],"direction":[0,0,1],"diameter":"hole.diameter","depth":"hole.depth","hole":{"type":"simple"},"references":[{"edge":[0,0,0],"distance":"hole.reference1"},{"edge":[0,0,0],"distance":"hole.reference2"}]}
  #|hole_hardware {"type":"hole","position":[0,0,0],"direction":[0,0,1],"diameter":"hole.diameter","depth":"hole.depth","hole":{"type":"simple"},"hardware":{"kind":"stud","thread":"M3","length":"hole.hardware_length","part":"stud.m3"}}
  #|thread {"type":"thread","face":[0,0,0],"length":"thread.length"}
  #|thread_with_clearance {"type":"thread","face":[0,0,0],"length":"thread.length","tip":"start","chamfer_angle":"thread.chamfer_angle","chamfer_depth":"thread.chamfer_depth","clearance":"thread.clearance"}
  #|shaft_spline {"type":"shaft_spline","shaft":[0,0,0],"shaft_start":[0,0,0],"bore":[0,0,0],"bore_start":[0,0,0],"form":"involute","teeth":"shaft_spline.teeth","length":"shaft_spline.length","module":"shaft_spline.module","pressure_angle":"shaft_spline.pressure_angle","addendum":"shaft_spline.addendum","dedendum":"shaft_spline.dedendum","root_fillet":"shaft_spline.root_fillet","profile_shift":"shaft_spline.profile_shift","thinning":"shaft_spline.thinning","hub_addendum":"shaft_spline.hub_addendum","tip_clearance":"shaft_spline.tip_clearance","form_clearance":"shaft_spline.form_clearance","major_diameter":"shaft_spline.major_diameter","minor_diameter":"shaft_spline.minor_diameter","tooth_width":"shaft_spline.tooth_width","flank_angle":"shaft_spline.flank_angle","root_round":"shaft_spline.root_round","tip_size":"shaft_spline.tip_size","major_clearance":"shaft_spline.major_clearance","minor_clearance":"shaft_spline.minor_clearance","hub_tip_round":"shaft_spline.hub_tip_round","side_clearance":"shaft_spline.side_clearance","hub_root_round":"shaft_spline.hub_root_round","hub_diameter":"shaft_spline.hub_diameter","master_angle":"shaft_spline.master_angle","cutter_diameter":"shaft_spline.cutter_diameter","end_chamfer":"shaft_spline.end_chamfer","entry_chamfer":"shaft_spline.entry_chamfer","end_chamfer_distance2":"shaft_spline.end_chamfer_distance2","end_chamfer_angle":"shaft_spline.end_chamfer_angle","entry_chamfer_distance2":"shaft_spline.entry_chamfer_distance2","entry_chamfer_angle":"shaft_spline.entry_chamfer_angle"}
  #|loft {"type":"loft","sections":[]}
  #|sweep {"type":"sweep","sketch":1,"profiles":{"type":"all"},"path_sketch":2,"path":["l1"]}
  #|sweep_options {"type":"sweep","sketch":1,"profiles":{"type":"all"},"path_sketch":2,"path":["l1"],"orientation":{"direction":[0,1,0]},"twist":"sweep.twist","scale":"sweep.scale"}
  #|shell {"type":"shell","faces":[[0,0,0]],"thickness":"shell.thickness"}
  #|dome {"type":"dome","face":[0,0,0],"height":"dome.height"}
  #|draft {"type":"draft","faces":[[0,0,0]],"angle":"draft.angle","neutral":{"type":"at_angle","angle":"draft_neutral.angle","axis_origin":[0,0,0],"axis_dir":[1,0,0],"base":{"type":"offset","distance":"draft_neutral.offset","base":{"type":"construction","feature":8}}},"pull":[0,0,1]}
  #|parting_draft {"type":"parting_draft","plane":{"type":"at_angle","angle":"parting_plane.angle","axis_origin":[0,0,0],"axis_dir":[1,0,0],"base":{"type":"offset","distance":"parting_plane.offset","base":{"type":"construction","feature":8}}},"angle":"parting_draft.angle","normal":[0,0,1],"exclude":[[0,0,0]]}
  #|construction_plane {"type":"construction_plane","plane":{"type":"at_angle","angle":"cplane.angle","axis_origin":[0,0,0],"axis_dir":[1,0,0],"base":{"type":"offset","distance":"cplane.offset","base":{"type":"construction","feature":8}}}}
  #|construction_plane_square_to_line {"type":"construction_plane","plane":{"type":"square_to_line","line":{"type":"edge","at":[1.0,2.0,3.0]},"point":{"type":"point","p":[4.0,5.0,6.0]}}}
  #|split {"type":"split","body":"B","plane":{"type":"at_angle","angle":"split.angle","axis_origin":[0,0,0],"axis_dir":[1,0,0],"base":{"type":"offset","distance":"split.offset","base":{"type":"construction","feature":8}}}}
  #|split_line {"type":"split","body":"B","plane":{"type":"at_angle","angle":"split_line.angle","axis_origin":[0,0,0],"axis_dir":[1,0,0],"base":{"type":"offset","distance":"split_line.offset","base":{"type":"construction","feature":8}}}}
  #|construction_axis {"type":"construction_axis","def":{"type":"two_planes","a":{"type":"plane","plane":{"type":"at_angle","angle":"axis_a.angle","axis_origin":[0,0,0],"axis_dir":[1,0,0],"base":{"type":"offset","distance":"axis_a.offset","base":{"type":"construction","feature":8}}}},"b":{"type":"plane","plane":{"type":"at_angle","angle":"axis_b.angle","axis_origin":[0,0,0],"axis_dir":[1,0,0],"base":{"type":"offset","distance":"axis_b.offset","base":{"type":"construction","feature":8}}}}}}
  #|construction_point_planes {"type":"construction_point","def":{"type":"three_planes","a":{"type":"plane","plane":{"type":"at_angle","angle":"pt_a.angle","axis_origin":[0,0,0],"axis_dir":[1,0,0],"base":{"type":"offset","distance":"pt_a.offset","base":{"type":"construction","feature":8}}}},"b":{"type":"plane","plane":{"type":"at_angle","angle":"pt_b.angle","axis_origin":[0,0,0],"axis_dir":[1,0,0],"base":{"type":"offset","distance":"pt_b.offset","base":{"type":"construction","feature":8}}}},"c":{"type":"plane","plane":{"type":"at_angle","angle":"pt_c.angle","axis_origin":[0,0,0],"axis_dir":[1,0,0],"base":{"type":"offset","distance":"pt_c.offset","base":{"type":"construction","feature":8}}}}}}
  #|construction_point_along {"type":"construction_point","def":{"type":"along_path","path":{"type":"edge","at":[0,0,0]},"t":"pt.t"}}
  #|split_face {"type":"split_face","faces":[[0,0,0]],"plane":{"type":"at_angle","angle":"split_face.angle","axis_origin":[0,0,0],"axis_dir":[1,0,0],"base":{"type":"offset","distance":"split_face.offset","base":{"type":"construction","feature":8}}}}
  #|scale {"type":"scale","bodies":["B"],"factor":"scale.factor","factors":["scale.x","scale.y","scale.z"]}
  #|offset_face {"type":"offset_face","faces":[[0,0,0]],"distance":"offset_face.distance"}
  #|transform_face {"type":"transform_face","face":[0,0,0],"body":"B","translate":["tx","ty","tz"],"rotate_axis":[0,0,1],"origin":["ox","oy","oz"],"angle":"turn"}
  #|delete_face {"type":"delete_face","faces":[[0,0,0]]}
  #|bounding_solid {"type":"bounding_solid","bodies":["B"],"margin":"bounding.margin"}
  #|pipe {"type":"pipe","path_sketch":1,"path":["l1"],"diameter":"pipe.diameter","wall":"pipe.wall"}
  #|cable_body {"type":"cable_body","route":7}
  #|solid_sweep {"type":"solid_sweep","tool":"B","motion":"screw","path_sketch":1,"path":["l1"],"axis":["solid_sweep.ax","0","1"],"origin":["solid_sweep.x","solid_sweep.y","solid_sweep.z"],"distance":"solid_sweep.distance","angle":"solid_sweep.angle","pitch":"solid_sweep.pitch"}
  #|frame_member {"type":"frame_member","path_sketch":1,"lines":["l1"],"profile":{"source":"library","profile":{"kind":"rect_tube","width":40,"height":40,"wall":3}},"angle":"frame_member.angle","pairs":[{"id":"pair1","a":{"type":"construct_point","feature":3},"b":{"type":"vertex","at":[0,0,0]}}],"next_pair":2}
  #|frame_member_sketch {"type":"frame_member","path_sketch":1,"profile":{"source":"sketch","sketch":2,"profiles":{"type":"all"}},"anchor":"bottom_left","mirror":true}
  #|frame_cope {"type":"frame_cope","member":"B","tools":["B"],"end":"start"}
  #|frame_trim {"type":"frame_trim","members":[{"feature":3,"line":"l1"}],"to":[{"type":"member","member":{"feature":3,"line":"l2"},"side":"left"},{"type":"plane","plane":{"type":"at_angle","angle":"frame_trim.angle","axis_origin":[0,0,0],"axis_dir":[1,0,0],"base":{"type":"offset","distance":"frame_trim.offset","base":{"type":"construction","feature":8}}}}],"end":"start","gap":"frame_trim.gap"}
  #|frame_plate {"type":"frame_plate","member":{"feature":7,"line":"line1"},"plane":{"type":"at_angle","angle":"plate.angle","axis_origin":[0,0,0],"axis_dir":[1,0,0],"base":{"type":"offset","distance":"plate.offset","base":{"type":"construction","feature":8}}},"shape":{"shape":"rectangle","width":"plate.width","height":"plate.height"},"holes":{"pattern":"circle","diameter":"plate.hole","pitch_diameter":"plate.pitch","count":6,"angle":"plate.hole_angle"},"thickness":"plate.thickness","offset":"plate.offset","x_offset":"plate.x","y_offset":"plate.y","angle":"plate.angle"}
  #|emboss {"type":"emboss","sketch":1,"profiles":{"type":"all"},"depth":"emboss.depth"}
  #|rib {"type":"rib","sketch":1,"curves":["l1"],"thickness":"rib.thickness","depth":"rib.depth"}
  #|replace_face {"type":"replace_face","faces":[[0,0,0]],"target":{"type":"at_angle","angle":"replace_face.angle","axis_origin":[0,0,0],"axis_dir":[1,0,0],"base":{"type":"offset","distance":"replace_face.offset","base":{"type":"construction","feature":8}}}}
  #|align {"type":"align","bodies":["B"],"from":[0,0,0],"to":[0,0,0]}
  #|coil {"type":"coil","base":["coil.x","coil.y","coil.z"],"diameter":"coil.diameter","pitch":"coil.pitch","turns":"coil.turns","section_size":"coil.section_size","start_angle":"coil.start_angle"}
  #|coil_profile {"type":"coil","base":["coil_profile.x","coil_profile.y","coil_profile.z"],"sketch":1,"profiles":{"type":"indices","indices":[0]},"pitch":"coil_profile.pitch","turns":"coil_profile.turns"}
  #|cell_grid {"type":"cell_grid","sketch":1,"profiles":{"type":"indices","indices":[0]},"sides":"cell_grid.sides","size":"cell_grid.size","web":"cell_grid.web","angle":"cell_grid.angle","margin":"cell_grid.margin","anchor":["cell_grid.x","cell_grid.y","cell_grid.z"],"depth":"cell_grid.depth"}
  #|living_hinge {"type":"living_hinge","sketch":1,"profiles":{"type":"indices","indices":[0]},"slot_length":"living_hinge.slot_length","bridge":"living_hinge.bridge","row_spacing":"living_hinge.row_spacing","slot_width":"living_hinge.slot_width","angle":"living_hinge.angle","margin":"living_hinge.margin","anchor":["living_hinge.x","living_hinge.y","living_hinge.z"],"clip":"shorten"}
  #|tab_slot {"type":"tab_slot","tab_plates":[],"slot_plates":[],"next_plate_key":3,"count":"tab_slot.count","spacing":"tab_slot.spacing","tab_width":"tab_slot.tab_width","end_distance":"tab_slot.end_distance","clearance":"tab_slot.clearance","thickness_clearance":"tab_slot.thickness_clearance","protrusion":"tab_slot.protrusion","seed":"tab_slot.seed","width_jitter":"tab_slot.width_jitter","tip_chamfer":"tab_slot.tip_chamfer","relief":"dogbone","bit_diameter":"tab_slot.bit_diameter"}
  #|sheet_base {"type":"sheet_base","sketch":1,"profiles":{"type":"all"}}
  #|sheet_contour {"type":"sheet_contour","sketch":1,"curves":["l1"],"distance":"contour.distance"}
  #|sheet_flange {"type":"sheet_flange","edges":[{"point":[0,0,0],"angle":"flange.e1_angle","height":"flange.e1_height"},{"point":[0,0,0],"angle":null,"height":"flange.e2_height"}],"height":"flange.height","angle":"flange.angle","radius":"flange.radius","corner_relief_shape":"round","corner_relief":"flange.relief"}
  #|sheet_flange_with_corners {"type":"sheet_flange","body":"B","edges":[{"point":[0,0,0],"angle":"flange.e1_angle","height":"flange.e1_height"},{"point":[0,0,0],"angle":null,"height":"flange.e2_height"}],"height":"flange.height","angle":"flange.angle","radius":"flange.radius","corner_relief_shape":"round","corner_relief":"flange.relief","corners":[{"covering":"F7:cap.surface|F7:bend.inner","covered":"F8:cap.surface|F8:bend.inner","kind":"partial_overlap","overlap":"flange.corner_overlap","gap":"flange.corner_gap"},{"covering":"F12:tab(F7:cap.surface)|F12:bend.inner","covered":"F9:cap.surface|F9:bend.inner","kind":"full_overlap","overlap":"flange.inactive_overlap","gap":"flange.second_corner_gap"}]}
  #|sheet_corner_join {"type":"sheet_corner_join","body":"B","covering":"F7:cap.surface|F7:bend.inner","covered":"F8:cap.surface|F8:bend.inner","kind":"partial_overlap","overlap":"corner.overlap","gap":"corner.gap"}
  #|sheet_hem {"type":"sheet_hem","edges":[[0,0,0]],"length":"hem.length","gap":"hem.gap"}
  #|sheet_perforate {"type":"sheet_perforate","diameter":"perforate.diameter","pitch":"perforate.pitch","margin":"perforate.margin","sketch":1,"profiles":{"type":"all"}}
  #|sheet_fold {"type":"sheet_fold","a":[0,0,0],"b":[1,0,0],"angle":"fold.angle","radius":"fold.radius","position":"centerline"}
  #|sheet_path {"type":"sheet_path","edge":[0,0,0],"sketch":1,"curves":["l1"],"radius":"path.radius"}
  #|sheet_jog {"type":"sheet_jog","a":[0,0,0],"b":[1,0,0],"offset":"jog.offset","measure":"outside","angle":"jog.angle","radius":"jog.radius","position":"start"}
  #|sheet_tab {"type":"sheet_tab","sketch":1,"profiles":{"type":"all"}}
  #|sheet_bead {"type":"sheet_bead","sketch":1,"curves":["l1"],"depth":"bead.depth","width":"bead.width","angle":"bead.angle","crown_width":"bead.crown","base_radius":"bead.rb","crown_radius":"bead.rc","end_length":"bead.end","margin":"bead.margin"}
  #|sheet_unfold {"type":"sheet_unfold"}
  #|sheet_convert {"type":"sheet_convert","body":"B","face":[0,0,0],"engrave":[[0,0,0]]}
  #|sheet_surface_convert {"type":"sheet_surface_convert","body":"B","skip":[[0,0,0]],"engrave":[[0,0,0]]}
  #|sheet_recognize {"type":"sheet_recognize","body":"B","face":[0,0,0],"skip":[[0,0,0]]}
  #|boss {"type":"boss","position":[0,0,0],"diameter":"boss.diameter","height":"boss.height","hole_diameter":"boss.hole_diameter","hole_depth":"boss.hole_depth","draft":"boss.draft","fillet":"boss.fillet","ribs":"boss.ribs","rib_thickness":"boss.rib_thickness","rib_length":"boss.rib_length","rib_offset":"boss.rib_offset"}
  #|lip {"type":"lip","face":[0,0,0],"width":"lip.width","height":"lip.height","gap":"lip.gap"}
  #|snap_fit {"type":"snap_fit","position":[0,0,0],"hook":[1,0,0],"length":"snap.length","thickness":"snap.thickness","width":"snap.width","catch_depth":"snap.catch_depth","catch_length":"snap.catch_length"}
  #|rest {"type":"rest","position":[0,0,0],"width":"rest.width","length":"rest.length","height":"rest.height","draft":"rest.draft","thickness":"rest.thickness"}
  #|boundary_fill {"type":"boundary_fill","tools":["B"],"cells":[[0,0,0]]}
  #|remove {"type":"remove","bodies":["B"]}
  #|patch {"type":"patch"}
  #|stitch {"type":"stitch","bodies":["B"],"tolerance":"stitch.tolerance"}
  #|thicken {"type":"thicken","bodies":["B"],"thickness":"thicken.thickness","operation":"new_body"}
  #|surface_extrude {"type":"surface_extrude","sketch":1,"extent":{"distance":"surface_extrude.distance","distance2":"surface_extrude.distance2","start_offset":"surface_extrude.start_offset","taper":"surface_extrude.taper","taper2":"surface_extrude.taper2","to_offset":"surface_extrude.to_offset"}}
  #|surface_revolve {"type":"surface_revolve","sketch":1,"axis":{"type":"world","axis":"X"},"angle":"srev.angle","angle2":"srev.angle2"}
  #|surface_sweep {"type":"surface_sweep","sketch":1,"path_sketch":2,"path":["l1"]}
  #|surface_sweep_options {"type":"surface_sweep","sketch":1,"path_sketch":2,"path":["l1"],"orientation":"parallel","twist":"surface_sweep.twist","scale":"surface_sweep.scale"}
  #|surface_loft {"type":"surface_loft","sections":[]}
  #|surface_blend {"type":"surface_blend","from":{"body":"B","edges":[[0,0,0]]},"to":{"body":"C","edges":[[0,0,0]]},"align":[[0,0,0],[0,0,0]],"seam":[[0,0,0],[0,0,0]]}
  #|surface_offset {"type":"surface_offset","faces":[[0,0,0]],"distance":"soff.distance","tolerance":"soff.tolerance"}
  #|surface_midsurface {"type":"surface_midsurface","faces":[[0,0,0],[0,0,0]],"max_thickness":"smid.max_thickness","min_thickness":"smid.min_thickness","suppress_holes_below":"smid.suppress_holes_below"}
  #|surface_fillet {"type":"surface_fillet","a":{"body":"B","point":[0,0,0]},"b":{"body":"B","point":[0,0,0]},"radius":"sfil.radius"}
  #|surface_chamfer {"type":"surface_chamfer","a":{"body":"B","point":[0,0,0]},"b":{"body":"B","point":[0,0,0]},"distance":"schm.distance","distance2":"schm.distance2","angle":"schm.angle"}
  #|surface_blend {"type":"surface_blend","from":{"body":"B","edges":[[0,0,0]]},"to":{"body":"C","edges":[[0,0,0]]},"align":[[0,0,0],[0,0,0]],"seam":[[0,0,0],[0,0,0]]}
  #|surface_boundary {"type":"surface_boundary","sketch":1,"curves":["l1","l2"]}
  #|surface_network {"type":"surface_network","u":[{"sketch":1,"curves":["l1"]},{"body":"B","edges":[[0,0,0]],"continuity":"g1"}],"v":[{"sketch":2,"curves":["l1"]},{"point":[0,0,0]}],"operation":"join"}
  #|surface_match {"type":"surface_match","body":"B","faces":[[0,0,0]],"target":"C","edges":[[0,0,0]]}
  #|surface_fair {"type":"surface_fair","body":"B","faces":[[0,0,0]],"tolerance":"sfair.tolerance"}
  #|surface_rebuild {"type":"surface_rebuild","body":"B","faces":[[0,0,0]],"degree":{"u":3,"v":3},"spans":{"u":4,"v":4},"tolerance":"srebuild.tolerance"}
  #|surface_from_net {"type":"surface_from_net","net":{"degree":{"u":1,"v":1},"control_points":[[[1.0,2.0,3.0],[4.0,5.0,6.0]],[[7.0,8.0,9.0],[10.0,11.0,12.0]]]}}
  #|edit_face {"type":"edit_face","body":"B","face":[0,0,0],"field":{"degree":{"u":1,"v":1},"count":{"u":2,"v":2},"knots":{"u":[0.0,0.0,1.0,1.0],"v":[0.0,0.0,1.0,1.0]},"vectors":[[0.0,0.0,0.0],[0.0,0.0,0.0],[0.0,0.0,1.0],[0.0,0.0,1.0]]},"made_on":{"degree":{"u":3,"v":3},"count":{"u":4,"v":4},"same_sense":true},"freeform":true}
  #|surface_morph {"type":"surface_morph","body":"B","faces":[[0,0,0]],"base":"B","base_face":[0,0,0],"control":"B","control_face":[0,0,0],"projection":{"kind":"direction","dir":[1.0,0.0,0.0]},"scale":"smorph.scale","tolerance":"smorph.tolerance"}
  #|unstitch {"type":"unstitch","body":"B"}
  #|reverse_normal {"type":"reverse_normal","body":"B"}
  #|surface_untrim {"type":"surface_untrim","face":{"body":"B","point":[0,0,0]},"holes":[[0,0,0]],"outer":true}
  #|surface_extend {"type":"surface_extend","body":"B","edges":[[0,0,0]],"distance":"extend.distance"}
  #|surface_extend_to_plane {"type":"surface_extend","body":"B","edges":[[0,0,0]],"distance":"extend.distance","mode":"curvature","up_to":{"plane":{"type":"at_angle","angle":"extend.angle","axis_origin":[0,0,0],"axis_dir":[1,0,0],"base":{"type":"offset","distance":"extend.offset","base":{"type":"construction","feature":8}}}}}
  #|surface_extend_to_face {"type":"surface_extend","body":"B","edges":[[0,0,0]],"distance":"extend.distance","up_to":{"face":{"body":"B","point":[0,0,0]}},"neighbours":false}
  #|surface_extend_law {"type":"surface_extend","body":"B","edges":[[0,0,0]],"distance":"extend.distance","mode":"law","angle":"extend.law_angle"}
  #|surface_ruled {"type":"surface_ruled","body":"B","edges":[[0,0,0]],"distance":"ruled.distance","mode":"angle","angle":"ruled.angle","direction":[0,0,1],"face":[1,0,0]}
  #|surface_trim {"type":"surface_trim","body":"B","plane":{"type":"at_angle","angle":"trim.angle","axis_origin":[0,0,0],"axis_dir":[1,0,0],"base":{"type":"offset","distance":"trim.offset","base":{"type":"construction","feature":8}}},"keep":[0,0,0]}
  #|surface_trim_curves {"type":"surface_trim","body":"B","plane":{"type":"at_angle","angle":"trim.angle","axis_origin":[0,0,0],"axis_dir":[1,0,0],"base":{"type":"offset","distance":"trim.offset","base":{"type":"construction","feature":8}}},"keep":[0,0,0],"keep_more":[[0,0,0]],"curves":{"sketch":1,"curves":["l1"],"direction":[0,0,1]}}
  #|surface_trim_mutual {"type":"surface_trim","body":"B","plane":{"type":"at_angle","angle":"trim.angle","axis_origin":[0,0,0],"axis_dir":[1,0,0],"base":{"type":"offset","distance":"trim.offset","base":{"type":"construction","feature":8}}},"keep":[0,0,0],"with":"B","keep_with":[[0,0,0],[0,0,0]],"stitch":true,"extend":true}
  #|move {"type":"move","bodies":["B"],"translate":["move.x","move.y","move.z"],"angle":"move.angle"}
  #|capture_position {"type":"capture_position","moves":[{"occurrence":1,"space":"local","translate":["capture.x","capture.y","capture.z"],"origin":["capture.ox","capture.oy","capture.oz"],"rotate_axis":[0.0,1.0,0.0],"angle":"capture.angle"}],"joints":[{"joint":2,"values":[0.5]}]}
  #|import {"type":"import","file":"a.step","step":""}
  #|mesh_convert {"type":"mesh_convert","body":"B","tolerance":"mesh_convert.tolerance"}
  #|mesh_reduce {"type":"mesh_reduce","body":"B","triangle_count":10}
  #|mesh_import {"type":"mesh_import","file":"a.stl","meshes":[]}
  #|repair {"type":"repair","body":"B","gap":"repair.gap","patch_holes":true}

///|
let golden : String =
  #|newer_file_feature
  #|frame_end_cap
  #|  inputs:
  #|    Angle = cap1.angle (Angle)
  #|    Offset = cap1.offset (Length)
  #|    Thickness = cap.thickness (Length)
  #|    Inset Ratio = cap.ratio (Unitless)
  #|    Corner Chamfer = cap.chamfer (Length)
  #|  expressions: cap1.angle, cap1.offset, cap.thickness, cap.ratio, cap.chamfer, 0, 0, 0
  #|frame_end_plate
  #|  inputs:
  #|    Angle = ep1.angle (Angle)
  #|    Offset = ep1.offset (Length)
  #|    X0 = ep.x0 (Length)
  #|    X1 = ep.x1 (Length)
  #|    Y0 = ep.y0 (Length)
  #|    Y1 = ep.y1 (Length)
  #|    Thickness = ep.thickness (Length)
  #|    Hole Diameter = ep.hole (Length)
  #|    Hole Edge Limit = ep.edge_limit (Length)
  #|    Corner Chamfer = ep.corner (Length)
  #|    Bottom Chamfer = ep.top (Length)
  #|    Top Chamfer = ep.bottom (Length)
  #|    Hole Bottom Chamfer = ep.hole_top (Length)
  #|    Hole Top Chamfer = ep.hole_bottom (Length)
  #|    Hole X = ep.hole1.x (Length)
  #|    Hole Y = ep.hole1.y (Length)
  #|    Hole X = ep.hole2.x (Length)
  #|    Hole Y = ep.hole2.y (Length)
  #|    Bolt = ep.bolt (Length)
  #|    Slot = ep.slot (Length)
  #|    X0 = fp.x0 (Length)
  #|    X1 = fp.x1 (Length)
  #|    Y0 = fp.y0 (Length)
  #|    Y1 = fp.y1 (Length)
  #|    Thickness = fp.thickness (Length)
  #|    Hole Diameter = fp.hole (Length)
  #|    Hole Edge Limit = fp.edge_limit (Length)
  #|    Corner Chamfer = fp.corner (Length)
  #|    Bottom Chamfer = fp.top (Length)
  #|    Top Chamfer = fp.bottom (Length)
  #|    Hole Bottom Chamfer = fp.hole_top (Length)
  #|    Hole Top Chamfer = fp.hole_bottom (Length)
  #|    Slot = fp.slot (Length)
  #|  expressions: ep1.angle, ep1.offset, ep.x0, ep.x1, ep.y0, ep.y1, ep.thickness, ep.hole, ep.edge_limit, ep.corner, ep.top, ep.bottom, ep.hole_top, ep.hole_bottom, ep.hole1.x, ep.hole1.y, ep.hole2.x, ep.hole2.y, ep.bolt, ep.slot, fp.x0, fp.x1, fp.y0, fp.y1, fp.thickness, fp.hole, fp.edge_limit, fp.corner, fp.top, fp.bottom, fp.hole_top, fp.hole_bottom, fp.slot, 0, 0, 0
  #|frame_end_plate_mating
  #|  inputs:
  #|    Angle = ep2.angle (Angle)
  #|    Offset = ep2.offset (Length)
  #|    X0 = ep2.x0 (Length)
  #|    X1 = ep2.x1 (Length)
  #|    Y0 = ep2.y0 (Length)
  #|    Y1 = ep2.y1 (Length)
  #|    Thickness = ep2.thickness (Length)
  #|    Corner Chamfer = ep2.corner (Length)
  #|    Bottom Chamfer = ep2.top (Length)
  #|    Top Chamfer = ep2.bottom (Length)
  #|    Hole Bottom Chamfer = ep2.hole_top (Length)
  #|    Hole Top Chamfer = ep2.hole_bottom (Length)
  #|    Hole X = ep2.hole1.x (Length)
  #|    Hole Y = ep2.hole1.y (Length)
  #|    Bolt = ep2.bolt (Length)
  #|    Slot = ep2.slot (Length)
  #|    Hole Diameter = mt.hole (Length)
  #|    Slot = mt.slot (Length)
  #|    Hole Top Chamfer = mt.hole_top (Length)
  #|    Hole Bottom Chamfer = mt.hole_bottom (Length)
  #|  expressions: ep2.angle, ep2.offset, ep2.x0, ep2.x1, ep2.y0, ep2.y1, ep2.thickness, ep2.corner, ep2.top, ep2.bottom, ep2.hole_top, ep2.hole_bottom, ep2.hole1.x, ep2.hole1.y, ep2.bolt, ep2.slot, mt.hole, mt.slot, mt.hole_top, mt.hole_bottom, 0, 0, 0
  #|frame_member_turn
  #|  inputs:
  #|    Angle = turn.angle (Angle)
  #|  expressions: turn.angle
  #|form
  #|  inputs:
  #|    Fit tolerance = form.tolerance (Length)
  #|  expressions: form.tolerance
  #|surface_tspline
  #|dogbone
  #|  inputs:
  #|    Bit Diameter = dogbone.diameter (Length)
  #|    Gap = dogbone.gap (Length)
  #|    Largest Angle = dogbone.max_angle (Angle)
  #|  expressions: dogbone.diameter, dogbone.gap, dogbone.max_angle
  #|frame_gusset
  #|  inputs:
  #|    Angle = gusset1.angle (Angle)
  #|    Offset = gusset1.offset (Length)
  #|    Angle = gusset2.angle (Angle)
  #|    Offset = gusset2.offset (Length)
  #|    First Leg = gusset.leg1 (Length)
  #|    Second Leg = gusset.leg2 (Length)
  #|    Thickness = gusset.thickness (Length)
  #|    Corner Relief = gusset.relief (Length)
  #|    Outer Tip Clip = gusset.clip (Length)
  #|    Joint Offset = gusset.offset (Length)
  #|  expressions: gusset1.angle, gusset1.offset, gusset2.angle, gusset2.offset, gusset.leg1, gusset.leg2, gusset.thickness, gusset.relief, gusset.clip, gusset.offset, 0, 0, 0, 0, 0, 0
  #|frame_joint_plate
  #|  inputs:
  #|    Angle = jp1.angle (Angle)
  #|    Offset = jp1.offset (Length)
  #|    Reach = jp.member_reach (Length)
  #|    Reach = jp.reach (Length)
  #|    Thickness = jp.thickness (Length)
  #|    Corner Cut-back = jp.cutback (Length)
  #|    Edge Set-back = jp.setback (Length)
  #|    Hole Diameter = jp.hole_diameter (Length)
  #|    Edge Distance = jp.edge_distance (Length)
  #|    Pitch = jp.pitch (Length)
  #|    Gauge = jp.gauge (Length)
  #|    End Clearance = jp.end_clearance (Length)
  #|  expressions: jp1.angle, jp1.offset, jp.member_reach, jp.reach, jp.thickness, jp.cutback, jp.setback, jp.hole_diameter, jp.edge_distance, jp.pitch, jp.gauge, jp.end_clearance, 0, 0, 0
  #|body_transfer
  #|sketch
  #|  inputs:
  #|    Angle = sketch.angle (Angle)
  #|    Offset = sketch.offset (Length)
  #|  expressions: sketch.angle, sketch.offset, 0, 0, 0
  #|sketch_along_path
  #|  inputs:
  #|    Distance (0 to 1) = sketch.t (Unitless)
  #|  expressions: sketch.t
  #|extrude
  #|  inputs:
  #|    Distance = extrude.distance (Length)
  #|    Distance 2 = extrude.distance2 (Length)
  #|    Start offset = extrude.start_offset (Length)
  #|    Taper angle = extrude.taper (Angle)
  #|    Taper angle 2 = extrude.taper2 (Angle)
  #|    To offset = extrude.to_offset (Length)
  #|  expressions: extrude.distance, extrude.distance2, extrude.start_offset, extrude.taper, extrude.taper2, extrude.to_offset
  #|extrude_thin
  #|  inputs:
  #|    Distance = thin.distance (Length)
  #|    Distance 2 = thin.distance2 (Length)
  #|    Start offset = thin.start_offset (Length)
  #|    Taper angle = thin.taper (Angle)
  #|    Taper angle 2 = thin.taper2 (Angle)
  #|    To offset = thin.to_offset (Length)
  #|    Thickness = thin.thickness (Length)
  #|    Thickness 2 = thin.thickness2 (Length)
  #|  expressions: thin.distance, thin.distance2, thin.start_offset, thin.taper, thin.taper2, thin.to_offset, thin.thickness, thin.thickness2
  #|revolve
  #|  inputs:
  #|    Angle = revolve.angle (Angle)
  #|    Angle 2 = revolve.angle2 (Angle)
  #|  expressions: revolve.angle, revolve.angle2
  #|fillet_constant
  #|  inputs:
  #|    Radius = fillet.radius (Length)
  #|  expressions: fillet.radius
  #|fillet_chord
  #|  inputs:
  #|    Chord length = fillet.radius (Length)
  #|  expressions: fillet.radius
  #|fillet_curvature
  #|  inputs:
  #|    Equivalent radius = fillet.radius (Length)
  #|  expressions: fillet.radius
  #|fillet_variable
  #|  inputs:
  #|    Start radius = fillet.radius (Length)
  #|    End radius = fillet.radius2 (Length)
  #|    Mid radius = fillet.mid (Length)
  #|  expressions: fillet.radius, fillet.radius2, fillet.mid
  #|fillet_spline
  #|  inputs:
  #|    Start radius = fillet.radius (Length)
  #|    Control radius = fillet.r1 (Length)
  #|    Control radius = fillet.r2 (Length)
  #|    End radius = fillet.r3 (Length)
  #|  expressions: fillet.radius, fillet.r1, fillet.r2, fillet.r3
  #|chamfer
  #|  inputs:
  #|    Distance = chamfer.distance (Length)
  #|    Distance 2 = chamfer.distance2 (Length)
  #|    Angle = chamfer.angle (Angle)
  #|  expressions: chamfer.distance, chamfer.distance2, chamfer.angle
  #|vertex_chamfer
  #|  inputs:
  #|    Distance = vchamfer.distance (Length)
  #|    Distance 2 = vchamfer.distance2 (Length)
  #|    Distance 3 = vchamfer.distance3 (Length)
  #|  expressions: vchamfer.distance, vchamfer.distance2, vchamfer.distance3
  #|box
  #|  inputs:
  #|    Length = box.length (Length)
  #|    Width = box.width (Length)
  #|    Height = box.height (Length)
  #|  expressions: box.length, box.width, box.height, box.x, box.y, box.z
  #|cylinder
  #|  inputs:
  #|    Radius = cyl.radius (Length)
  #|    Height = cyl.height (Length)
  #|  expressions: cyl.radius, cyl.height, cyl.x, cyl.y, cyl.z, 0, 0, 1
  #|cylinder_references
  #|  inputs:
  #|    Radius = cyl.radius (Length)
  #|    Height = cyl.height (Length)
  #|    Reference distance = cyl.reference1 (Length)
  #|    Reference distance = cyl.reference2 (Length)
  #|  expressions: cyl.radius, cyl.height, cyl.reference1, cyl.reference2, 0, 0, 0, 0, 0, 1
  #|sphere
  #|  inputs:
  #|    Radius = sph.radius (Length)
  #|  expressions: sph.radius, sph.x, sph.y, sph.z
  #|torus
  #|  inputs:
  #|    Major radius = tor.major (Length)
  #|    Minor radius = tor.minor (Length)
  #|  expressions: tor.major, tor.minor, tor.x, tor.y, tor.z
  #|cone
  #|  inputs:
  #|    Radius = cone.radius (Length)
  #|    Top radius = cone.top_radius (Length)
  #|    Height = cone.height (Length)
  #|  expressions: cone.radius, cone.top_radius, cone.height, cone.x, cone.y, cone.z, 0, 0, 1
  #|cone_references
  #|  inputs:
  #|    Radius = cone.radius (Length)
  #|    Top radius = cone.top_radius (Length)
  #|    Height = cone.height (Length)
  #|    Reference distance = cone.reference1 (Length)
  #|    Reference distance = cone.reference2 (Length)
  #|  expressions: cone.radius, cone.top_radius, cone.height, cone.reference1, cone.reference2, 0, 0, 0, 0, 0, 1
  #|wedge
  #|  inputs:
  #|    Length = wdg.length (Length)
  #|    Width = wdg.width (Length)
  #|    Height = wdg.height (Length)
  #|    Top x min = wdg.x0 (Length)
  #|    Top x max = wdg.x1 (Length)
  #|    Top z min = wdg.z0 (Length)
  #|    Top z max = wdg.z1 (Length)
  #|  expressions: wdg.length, wdg.width, wdg.height, wdg.x0, wdg.x1, wdg.z0, wdg.z1, wdg.x, wdg.y, wdg.z
  #|combine
  #|finger_joint
  #|  inputs:
  #|    Clearance = joint.clearance (Length)
  #|    Edge offset = joint.edge_offset (Length)
  #|  expressions: joint.clearance, joint.edge_offset
  #|pattern_rectangular
  #|  inputs:
  #|    Quantity = rect.count1 (Unitless)
  #|    Spacing = rect.spacing1 (Length)
  #|    Quantity 2 = rect.count2 (Unitless)
  #|    Spacing 2 = rect.spacing2 (Length)
  #|  expressions: rect.count1, rect.spacing1, rect.count2, rect.spacing2
  #|pattern_circular
  #|  inputs:
  #|    Quantity = circ.count (Unitless)
  #|    Total angle = circ.angle (Angle)
  #|  expressions: circ.count, circ.angle, 0, 0, 0
  #|pattern_path
  #|  inputs:
  #|    Quantity = path.count (Unitless)
  #|    Distance = path.spacing (Length)
  #|  expressions: path.count, path.spacing
  #|mirror
  #|  inputs:
  #|    Angle = mirror.angle (Angle)
  #|    Offset = mirror.offset (Length)
  #|  expressions: mirror.angle, mirror.offset, 0, 0, 0
  #|hole_simple
  #|  inputs:
  #|    Diameter = hole.diameter (Length)
  #|    Depth = hole.depth (Length)
  #|  expressions: hole.diameter, hole.depth, 0, 0, 1
  #|hole_drilled
  #|  inputs:
  #|    Diameter = hole.diameter (Length)
  #|    Depth = hole.depth (Length)
  #|    Tip angle = hole.tip_angle (Angle)
  #|  expressions: hole.diameter, hole.depth, hole.tip_angle, 0, 0, 1
  #|hole_counterbore
  #|  inputs:
  #|    Diameter = hole.diameter (Length)
  #|    Depth = hole.depth (Length)
  #|    Counterbore diameter = hole.cb_diameter (Length)
  #|    Counterbore depth = hole.cb_depth (Length)
  #|  expressions: hole.diameter, hole.depth, hole.cb_diameter, hole.cb_depth, 0, 0, 1
  #|hole_countersink
  #|  inputs:
  #|    Diameter = hole.diameter (Length)
  #|    Depth = hole.depth (Length)
  #|    Countersink diameter = hole.cs_diameter (Length)
  #|    Countersink angle = hole.cs_angle (Angle)
  #|    Head clearance = hole.head_clearance (Length)
  #|  expressions: hole.diameter, hole.depth, hole.cs_diameter, hole.cs_angle, hole.head_clearance, 0, 0, 1
  #|hole_references
  #|  inputs:
  #|    Diameter = hole.diameter (Length)
  #|    Depth = hole.depth (Length)
  #|    Reference distance = hole.reference1 (Length)
  #|    Reference distance = hole.reference2 (Length)
  #|  expressions: hole.diameter, hole.depth, hole.reference1, hole.reference2, 0, 0, 1
  #|hole_hardware
  #|  inputs:
  #|    Diameter = hole.diameter (Length)
  #|    Depth = hole.depth (Length)
  #|    Hardware length = hole.hardware_length (Length)
  #|  expressions: hole.diameter, hole.depth, hole.hardware_length, 0, 0, 1
  #|thread
  #|  inputs:
  #|    Length = thread.length (Length)
  #|  expressions: thread.length
  #|thread_with_clearance
  #|  inputs:
  #|    Length = thread.length (Length)
  #|    Chamfer angle = thread.chamfer_angle (Angle)
  #|    Chamfer depth = thread.chamfer_depth (Length)
  #|    Clearance = thread.clearance (Length)
  #|  expressions: thread.length, thread.chamfer_angle, thread.chamfer_depth, thread.clearance
  #|shaft_spline
  #|  inputs:
  #|    Teeth = shaft_spline.teeth (Unitless)
  #|    Length = shaft_spline.length (Length)
  #|    Module = shaft_spline.module (Length)
  #|    Pressure angle = shaft_spline.pressure_angle (Angle)
  #|    Addendum = shaft_spline.addendum (Unitless)
  #|    Dedendum = shaft_spline.dedendum (Unitless)
  #|    Root fillet = shaft_spline.root_fillet (Unitless)
  #|    Profile shift = shaft_spline.profile_shift (Unitless)
  #|    Thinning = shaft_spline.thinning (Length)
  #|    Hub addendum = shaft_spline.hub_addendum (Unitless)
  #|    Tip clearance = shaft_spline.tip_clearance (Length)
  #|    Form clearance = shaft_spline.form_clearance (Length)
  #|    Major diameter = shaft_spline.major_diameter (Length)
  #|    Minor diameter = shaft_spline.minor_diameter (Length)
  #|    Tooth width = shaft_spline.tooth_width (Length)
  #|    Flank angle = shaft_spline.flank_angle (Angle)
  #|    Root round = shaft_spline.root_round (Length)
  #|    Tip size = shaft_spline.tip_size (Length)
  #|    Major clearance = shaft_spline.major_clearance (Length)
  #|    Minor clearance = shaft_spline.minor_clearance (Length)
  #|    Hub tip round = shaft_spline.hub_tip_round (Length)
  #|    Side clearance = shaft_spline.side_clearance (Length)
  #|    Hub root round = shaft_spline.hub_root_round (Length)
  #|    Hub diameter = shaft_spline.hub_diameter (Length)
  #|    Master angle = shaft_spline.master_angle (Angle)
  #|    Cutter diameter = shaft_spline.cutter_diameter (Length)
  #|    End chamfer = shaft_spline.end_chamfer (Length)
  #|    Entry chamfer = shaft_spline.entry_chamfer (Length)
  #|    End chamfer distance 2 = shaft_spline.end_chamfer_distance2 (Length)
  #|    End chamfer angle = shaft_spline.end_chamfer_angle (Angle)
  #|    Entry chamfer distance 2 = shaft_spline.entry_chamfer_distance2 (Length)
  #|    Entry chamfer angle = shaft_spline.entry_chamfer_angle (Angle)
  #|  expressions: shaft_spline.teeth, shaft_spline.length, shaft_spline.module, shaft_spline.pressure_angle, shaft_spline.addendum, shaft_spline.dedendum, shaft_spline.root_fillet, shaft_spline.profile_shift, shaft_spline.thinning, shaft_spline.hub_addendum, shaft_spline.tip_clearance, shaft_spline.form_clearance, shaft_spline.major_diameter, shaft_spline.minor_diameter, shaft_spline.tooth_width, shaft_spline.flank_angle, shaft_spline.root_round, shaft_spline.tip_size, shaft_spline.major_clearance, shaft_spline.minor_clearance, shaft_spline.hub_tip_round, shaft_spline.side_clearance, shaft_spline.hub_root_round, shaft_spline.hub_diameter, shaft_spline.master_angle, shaft_spline.cutter_diameter, shaft_spline.end_chamfer, shaft_spline.entry_chamfer, shaft_spline.end_chamfer_distance2, shaft_spline.end_chamfer_angle, shaft_spline.entry_chamfer_distance2, shaft_spline.entry_chamfer_angle
  #|loft
  #|sweep
  #|sweep_options
  #|  inputs:
  #|    Twist = sweep.twist (Angle)
  #|    Scale = sweep.scale (Unitless)
  #|  expressions: sweep.twist, sweep.scale
  #|shell
  #|  inputs:
  #|    Thickness = shell.thickness (Length)
  #|  expressions: shell.thickness
  #|dome
  #|  inputs:
  #|    Height = dome.height (Length)
  #|  expressions: dome.height
  #|draft
  #|  inputs:
  #|    Angle = draft.angle (Angle)
  #|    Angle = draft_neutral.angle (Angle)
  #|    Offset = draft_neutral.offset (Length)
  #|  expressions: draft.angle, draft_neutral.angle, draft_neutral.offset, 0, 0, 0
  #|parting_draft
  #|  inputs:
  #|    Angle = parting_plane.angle (Angle)
  #|    Offset = parting_plane.offset (Length)
  #|    Angle = parting_draft.angle (Angle)
  #|  expressions: parting_plane.angle, parting_plane.offset, parting_draft.angle, 0, 0, 0
  #|construction_plane
  #|  inputs:
  #|    Angle = cplane.angle (Angle)
  #|    Offset = cplane.offset (Length)
  #|  expressions: cplane.angle, cplane.offset, 0, 0, 0
  #|construction_plane_square_to_line
  #|split
  #|  inputs:
  #|    Angle = split.angle (Angle)
  #|    Offset = split.offset (Length)
  #|  expressions: split.angle, split.offset, 0, 0, 0
  #|split_line
  #|  inputs:
  #|    Angle = split_line.angle (Angle)
  #|    Offset = split_line.offset (Length)
  #|  expressions: split_line.angle, split_line.offset, 0, 0, 0
  #|construction_axis
  #|  inputs:
  #|    Angle = axis_a.angle (Angle)
  #|    Offset = axis_a.offset (Length)
  #|    Angle = axis_b.angle (Angle)
  #|    Offset = axis_b.offset (Length)
  #|  expressions: axis_a.angle, axis_a.offset, axis_b.angle, axis_b.offset, 0, 0, 0, 0, 0, 0
  #|construction_point_planes
  #|  inputs:
  #|    Angle = pt_a.angle (Angle)
  #|    Offset = pt_a.offset (Length)
  #|    Angle = pt_b.angle (Angle)
  #|    Offset = pt_b.offset (Length)
  #|    Angle = pt_c.angle (Angle)
  #|    Offset = pt_c.offset (Length)
  #|  expressions: pt_a.angle, pt_a.offset, pt_b.angle, pt_b.offset, pt_c.angle, pt_c.offset, 0, 0, 0, 0, 0, 0, 0, 0, 0
  #|construction_point_along
  #|  inputs:
  #|    Distance (0 to 1) = pt.t (Unitless)
  #|  expressions: pt.t
  #|split_face
  #|  inputs:
  #|    Angle = split_face.angle (Angle)
  #|    Offset = split_face.offset (Length)
  #|  expressions: split_face.angle, split_face.offset, 0, 0, 0
  #|scale
  #|  inputs:
  #|    Scale factor = scale.factor (Unitless)
  #|    X scale = scale.x (Unitless)
  #|    Y scale = scale.y (Unitless)
  #|    Z scale = scale.z (Unitless)
  #|  expressions: scale.factor, scale.x, scale.y, scale.z
  #|offset_face
  #|  inputs:
  #|    Distance = offset_face.distance (Length)
  #|  expressions: offset_face.distance
  #|transform_face
  #|  inputs:
  #|    X distance = tx (Length)
  #|    Y distance = ty (Length)
  #|    Z distance = tz (Length)
  #|    Angle = turn (Angle)
  #|  expressions: tx, ty, tz, turn, ox, oy, oz
  #|delete_face
  #|bounding_solid
  #|  inputs:
  #|    Margin = bounding.margin (Length)
  #|  expressions: bounding.margin
  #|pipe
  #|  inputs:
  #|    Diameter = pipe.diameter (Length)
  #|    Wall = pipe.wall (Length)
  #|  expressions: pipe.diameter, pipe.wall
  #|cable_body
  #|solid_sweep
  #|  inputs:
  #|    Distance = solid_sweep.distance (Length)
  #|    Angle = solid_sweep.angle (Angle)
  #|    Pitch = solid_sweep.pitch (Length)
  #|  expressions: solid_sweep.distance, solid_sweep.angle, solid_sweep.pitch, solid_sweep.ax, 0, 1, solid_sweep.x, solid_sweep.y, solid_sweep.z
  #|frame_member
  #|  inputs:
  #|    Height = 40 (Length)
  #|    Wall = 3 (Length)
  #|    Width = 40 (Length)
  #|    Rotation = frame_member.angle (Angle)
  #|  expressions: 40, 3, 40, frame_member.angle
  #|frame_member_sketch
  #|frame_cope
  #|frame_trim
  #|  inputs:
  #|    Angle = frame_trim.angle (Angle)
  #|    Offset = frame_trim.offset (Length)
  #|    Gap = frame_trim.gap (Length)
  #|  expressions: frame_trim.angle, frame_trim.offset, frame_trim.gap, 0, 0, 0
  #|frame_plate
  #|  inputs:
  #|    Angle = plate.angle (Angle)
  #|    Offset = plate.offset (Length)
  #|    Width = plate.width (Length)
  #|    Height = plate.height (Length)
  #|    Hole Diameter = plate.hole (Length)
  #|    Bolt Circle Diameter = plate.pitch (Length)
  #|    Bolt Pattern Angle = plate.hole_angle (Angle)
  #|    Thickness = plate.thickness (Length)
  #|    Offset = plate.offset (Length)
  #|    X Offset = plate.x (Length)
  #|    Y Offset = plate.y (Length)
  #|    Rotation = plate.angle (Angle)
  #|  expressions: plate.angle, plate.offset, plate.width, plate.height, plate.hole, plate.pitch, plate.hole_angle, plate.thickness, plate.offset, plate.x, plate.y, plate.angle, 0, 0, 0
  #|emboss
  #|  inputs:
  #|    Depth = emboss.depth (Length)
  #|  expressions: emboss.depth
  #|rib
  #|  inputs:
  #|    Thickness = rib.thickness (Length)
  #|    Depth = rib.depth (Length)
  #|  expressions: rib.thickness, rib.depth
  #|replace_face
  #|  inputs:
  #|    Angle = replace_face.angle (Angle)
  #|    Offset = replace_face.offset (Length)
  #|  expressions: replace_face.angle, replace_face.offset, 0, 0, 0
  #|align
  #|coil
  #|  inputs:
  #|    Diameter = coil.diameter (Length)
  #|    Pitch = coil.pitch (Length)
  #|    Revolutions = coil.turns (Unitless)
  #|    Section size = coil.section_size (Length)
  #|    Start angle = coil.start_angle (Angle)
  #|  expressions: coil.diameter, coil.pitch, coil.turns, coil.section_size, coil.start_angle, coil.x, coil.y, coil.z, 0, 0, 1
  #|coil_profile
  #|  inputs:
  #|    Pitch = coil_profile.pitch (Length)
  #|    Revolutions = coil_profile.turns (Unitless)
  #|  expressions: coil_profile.pitch, coil_profile.turns, coil_profile.x, coil_profile.y, coil_profile.z, 0, 0, 1
  #|cell_grid
  #|  inputs:
  #|    Sides = cell_grid.sides (Unitless)
  #|    Cell size = cell_grid.size (Length)
  #|    Web = cell_grid.web (Length)
  #|    Angle = cell_grid.angle (Angle)
  #|    Margin = cell_grid.margin (Length)
  #|    Depth = cell_grid.depth (Length)
  #|  expressions: cell_grid.sides, cell_grid.size, cell_grid.web, cell_grid.angle, cell_grid.margin, cell_grid.depth, cell_grid.x, cell_grid.y, cell_grid.z
  #|living_hinge
  #|  inputs:
  #|    Slot length = living_hinge.slot_length (Length)
  #|    Bridge = living_hinge.bridge (Length)
  #|    Row spacing = living_hinge.row_spacing (Length)
  #|    Slot width = living_hinge.slot_width (Length)
  #|    Angle = living_hinge.angle (Angle)
  #|    Margin = living_hinge.margin (Length)
  #|  expressions: living_hinge.slot_length, living_hinge.bridge, living_hinge.row_spacing, living_hinge.slot_width, living_hinge.angle, living_hinge.margin, living_hinge.x, living_hinge.y, living_hinge.z
  #|tab_slot
  #|  inputs:
  #|    Tabs Per Stretch = tab_slot.count (Unitless)
  #|    Spacing = tab_slot.spacing (Length)
  #|    Tab Width = tab_slot.tab_width (Length)
  #|    End Distance = tab_slot.end_distance (Length)
  #|    Clearance = tab_slot.clearance (Length)
  #|    Thickness Clearance = tab_slot.thickness_clearance (Length)
  #|    Protrusion = tab_slot.protrusion (Length)
  #|    Seed = tab_slot.seed (Unitless)
  #|    Width Jitter = tab_slot.width_jitter (Length)
  #|    Tip Chamfer = tab_slot.tip_chamfer (Length)
  #|    Bit Diameter = tab_slot.bit_diameter (Length)
  #|  expressions: tab_slot.count, tab_slot.spacing, tab_slot.tab_width, tab_slot.end_distance, tab_slot.clearance, tab_slot.thickness_clearance, tab_slot.protrusion, tab_slot.seed, tab_slot.width_jitter, tab_slot.tip_chamfer, tab_slot.bit_diameter
  #|sheet_base
  #|sheet_contour
  #|  inputs:
  #|    Distance = contour.distance (Length)
  #|  expressions: contour.distance
  #|sheet_flange
  #|  inputs:
  #|    Height = flange.height (Length)
  #|    Angle = flange.angle (Angle)
  #|    Bend radius = flange.radius (Length)
  #|    Edge angle = flange.e1_angle (Angle)
  #|    Edge height = flange.e1_height (Length)
  #|    Edge height = flange.e2_height (Length)
  #|    Corner relief = flange.relief (Length)
  #|  expressions: flange.height, flange.angle, flange.radius, flange.e1_angle, flange.e1_height, flange.e2_height, flange.relief
  #|sheet_flange_with_corners
  #|  inputs:
  #|    Height = flange.height (Length)
  #|    Angle = flange.angle (Angle)
  #|    Bend radius = flange.radius (Length)
  #|    Edge angle = flange.e1_angle (Angle)
  #|    Edge height = flange.e1_height (Length)
  #|    Edge height = flange.e2_height (Length)
  #|    Corner relief = flange.relief (Length)
  #|    Overlap = flange.corner_overlap (Length)
  #|    Corner Gap = flange.corner_gap (Length)
  #|    Corner Gap = flange.second_corner_gap (Length)
  #|  expressions: flange.height, flange.angle, flange.radius, flange.e1_angle, flange.e1_height, flange.e2_height, flange.relief, flange.corner_overlap, flange.corner_gap, flange.second_corner_gap
  #|sheet_corner_join
  #|  inputs:
  #|    Overlap = corner.overlap (Length)
  #|    Corner Gap = corner.gap (Length)
  #|  expressions: corner.overlap, corner.gap
  #|sheet_hem
  #|  inputs:
  #|    Length = hem.length (Length)
  #|    Gap = hem.gap (Length)
  #|  expressions: hem.length, hem.gap
  #|sheet_perforate
  #|  inputs:
  #|    Diameter = perforate.diameter (Length)
  #|    Pitch = perforate.pitch (Length)
  #|    Margin = perforate.margin (Length)
  #|  expressions: perforate.diameter, perforate.pitch, perforate.margin
  #|sheet_fold
  #|  inputs:
  #|    Angle = fold.angle (Angle)
  #|    Bend radius = fold.radius (Length)
  #|  expressions: fold.angle, fold.radius
  #|sheet_path
  #|  inputs:
  #|    Bend radius = path.radius (Length)
  #|  expressions: path.radius
  #|sheet_jog
  #|  inputs:
  #|    Offset = jog.offset (Length)
  #|    Angle = jog.angle (Angle)
  #|    Bend radius = jog.radius (Length)
  #|  expressions: jog.offset, jog.angle, jog.radius
  #|sheet_tab
  #|sheet_bead
  #|  inputs:
  #|    Depth = bead.depth (Length)
  #|    Width = bead.width (Length)
  #|    Angle = bead.angle (Angle)
  #|    Crown width = bead.crown (Length)
  #|    Base radius = bead.rb (Length)
  #|    Crown radius = bead.rc (Length)
  #|    End length = bead.end (Length)
  #|    Margin = bead.margin (Length)
  #|  expressions: bead.depth, bead.width, bead.angle, bead.crown, bead.rb, bead.rc, bead.end, bead.margin
  #|sheet_unfold
  #|sheet_convert
  #|sheet_surface_convert
  #|sheet_recognize
  #|boss
  #|  inputs:
  #|    Diameter = boss.diameter (Length)
  #|    Height = boss.height (Length)
  #|    Hole diameter = boss.hole_diameter (Length)
  #|    Hole depth = boss.hole_depth (Length)
  #|    Draft angle = boss.draft (Angle)
  #|    Root fillet = boss.fillet (Length)
  #|    Ribs = boss.ribs (Unitless)
  #|    Rib thickness = boss.rib_thickness (Length)
  #|    Rib length = boss.rib_length (Length)
  #|    Rib offset = boss.rib_offset (Length)
  #|  expressions: boss.diameter, boss.height, boss.hole_diameter, boss.hole_depth, boss.draft, boss.fillet, boss.ribs, boss.rib_thickness, boss.rib_length, boss.rib_offset
  #|lip
  #|  inputs:
  #|    Width = lip.width (Length)
  #|    Height = lip.height (Length)
  #|    Gap = lip.gap (Length)
  #|  expressions: lip.width, lip.height, lip.gap
  #|snap_fit
  #|  inputs:
  #|    Length = snap.length (Length)
  #|    Thickness = snap.thickness (Length)
  #|    Width = snap.width (Length)
  #|    Catch depth = snap.catch_depth (Length)
  #|    Catch length = snap.catch_length (Length)
  #|  expressions: snap.length, snap.thickness, snap.width, snap.catch_depth, snap.catch_length
  #|rest
  #|  inputs:
  #|    Width = rest.width (Length)
  #|    Height = rest.height (Length)
  #|    Length = rest.length (Length)
  #|    Draft angle = rest.draft (Angle)
  #|    Wall thickness = rest.thickness (Length)
  #|  expressions: rest.width, rest.height, rest.length, rest.draft, rest.thickness
  #|boundary_fill
  #|remove
  #|patch
  #|stitch
  #|  inputs:
  #|    Tolerance = stitch.tolerance (Length)
  #|  expressions: stitch.tolerance
  #|thicken
  #|  inputs:
  #|    Thickness = thicken.thickness (Length)
  #|  expressions: thicken.thickness
  #|surface_extrude
  #|  inputs:
  #|    Distance = surface_extrude.distance (Length)
  #|    Distance 2 = surface_extrude.distance2 (Length)
  #|    Start offset = surface_extrude.start_offset (Length)
  #|    Taper angle = surface_extrude.taper (Angle)
  #|    Taper angle 2 = surface_extrude.taper2 (Angle)
  #|    To offset = surface_extrude.to_offset (Length)
  #|  expressions: surface_extrude.distance, surface_extrude.distance2, surface_extrude.start_offset, surface_extrude.taper, surface_extrude.taper2, surface_extrude.to_offset
  #|surface_revolve
  #|  inputs:
  #|    Angle = srev.angle (Angle)
  #|    Angle 2 = srev.angle2 (Angle)
  #|  expressions: srev.angle, srev.angle2
  #|surface_sweep
  #|surface_sweep_options
  #|  inputs:
  #|    Twist = surface_sweep.twist (Angle)
  #|    Scale = surface_sweep.scale (Unitless)
  #|  expressions: surface_sweep.twist, surface_sweep.scale
  #|surface_loft
  #|surface_blend
  #|surface_offset
  #|  inputs:
  #|    Distance = soff.distance (Length)
  #|    Tolerance = soff.tolerance (Length)
  #|  expressions: soff.distance, soff.tolerance
  #|surface_midsurface
  #|  inputs:
  #|    Max thickness = smid.max_thickness (Length)
  #|    Min thickness = smid.min_thickness (Length)
  #|    Fill holes below = smid.suppress_holes_below (Length)
  #|  expressions: smid.max_thickness, smid.min_thickness, smid.suppress_holes_below
  #|surface_fillet
  #|  inputs:
  #|    Radius = sfil.radius (Length)
  #|  expressions: sfil.radius
  #|surface_chamfer
  #|  inputs:
  #|    Distance = schm.distance (Length)
  #|    Distance 2 = schm.distance2 (Length)
  #|    Angle = schm.angle (Angle)
  #|  expressions: schm.distance, schm.distance2, schm.angle
  #|surface_blend
  #|surface_boundary
  #|surface_network
  #|surface_match
  #|surface_fair
  #|  inputs:
  #|    Tolerance = sfair.tolerance (Length)
  #|  expressions: sfair.tolerance
  #|surface_rebuild
  #|  inputs:
  #|    Tolerance = srebuild.tolerance (Length)
  #|  expressions: srebuild.tolerance
  #|surface_from_net
  #|edit_face
  #|surface_morph
  #|  inputs:
  #|    Scale factor = smorph.scale (Unitless)
  #|    Tolerance = smorph.tolerance (Length)
  #|  expressions: smorph.scale, smorph.tolerance
  #|unstitch
  #|reverse_normal
  #|surface_untrim
  #|surface_extend
  #|  inputs:
  #|    Distance = extend.distance (Length)
  #|  expressions: extend.distance
  #|surface_extend_to_plane
  #|  inputs:
  #|    Distance = extend.distance (Length)
  #|    Angle = extend.angle (Angle)
  #|    Offset = extend.offset (Length)
  #|  expressions: extend.distance, extend.angle, extend.offset, 0, 0, 0
  #|surface_extend_to_face
  #|  inputs:
  #|    Distance = extend.distance (Length)
  #|  expressions: extend.distance
  #|surface_extend_law
  #|  inputs:
  #|    Distance = extend.distance (Length)
  #|    Angle = extend.law_angle (Angle)
  #|  expressions: extend.distance, extend.law_angle
  #|surface_ruled
  #|  inputs:
  #|    Distance = ruled.distance (Length)
  #|    Angle = ruled.angle (Angle)
  #|  expressions: ruled.distance, ruled.angle
  #|surface_trim
  #|  inputs:
  #|    Angle = trim.angle (Angle)
  #|    Offset = trim.offset (Length)
  #|  expressions: trim.angle, trim.offset, 0, 0, 0
  #|surface_trim_curves
  #|  inputs:
  #|    Angle = trim.angle (Angle)
  #|    Offset = trim.offset (Length)
  #|  expressions: trim.angle, trim.offset, 0, 0, 0
  #|surface_trim_mutual
  #|  inputs:
  #|    Angle = trim.angle (Angle)
  #|    Offset = trim.offset (Length)
  #|  expressions: trim.angle, trim.offset, 0, 0, 0
  #|move
  #|  inputs:
  #|    X distance = move.x (Length)
  #|    Y distance = move.y (Length)
  #|    Z distance = move.z (Length)
  #|    Angle = move.angle (Angle)
  #|  expressions: move.x, move.y, move.z, move.angle
  #|capture_position
  #|  inputs:
  #|    X distance = capture.x (Length)
  #|    Y distance = capture.y (Length)
  #|    Z distance = capture.z (Length)
  #|    Angle = capture.angle (Angle)
  #|  expressions: capture.x, capture.y, capture.z, capture.angle, capture.ox, capture.oy, capture.oz
  #|import
  #|mesh_convert
  #|  inputs:
  #|    Tolerance = mesh_convert.tolerance (Length)
  #|  expressions: mesh_convert.tolerance
  #|mesh_reduce
  #|mesh_import
  #|repair
  #|  inputs:
  #|    Gap = repair.gap (Length)
  #|  expressions: repair.gap
