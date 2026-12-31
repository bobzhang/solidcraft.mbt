// Names that end caps keep when a cap before them is left out.

///|
/// SolidCraft 0.70.0 keeps the names of the caps of S4 and S5 with S3 left out.
test "end caps keep their names while a cap before them is left out" {
  let text =
    #|{"format":"solidcraft/99","name":"caps","units":"mm","next_id":6,"params":[],"features":[
    #|{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[0,1,0],"y_dir":[0,0,1]}},"sketch":{"constraints":[],"counters":{"p":3,"c":99,"l":99,"a":99},"curves":[{"id":"c1","construction":false,"type":"line","a":1,"b":2}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[0.0,0.0]},{"fixed":false,"id":"p2","pos":[200.0,20.0]}]},"suppressed":false,"name":"S1","id":1},
    #|{"type":"frame_member","path_sketch":1,"profile":{"source":"library","profile":{"kind":"bar","width":"21.6","height":"36.3"}},"corner":"auto","section_face_order":true,"suppressed":false,"name":"S2","id":2},
    #|{"type":"frame_end_cap","ends":[{"plane":{"type":"face","name":"F2:c1:face:4","at":[10.320191760493081,0.2955451263745901,-2.9554512637459007],"plane":{"origin":[10.320191760493081,0.2955451263745901,-2.9554512637459007],"x_dir":[1.0,0.0,0.0],"y_dir":[0.0,-0.09950371902099892,0.9950371902099892]},"anchor":{"author_path":[],"component":0,"coordinates":[0,0],"path":[],"x_axis":[1,0],"target":{"body":"Bar 21.6x36.3","certificate":{"kind":"lineage"},"name":"F2:c1:face:4","origin_feature":2,"point":[10.320191760493081,0.2955451263745901,-2.9554512637459007]}}},"member":{"feature":2,"line":"c1"}}],"thickness":"6","chamfer":"0 mm","ratio":"0","direction":"inward","id":3,"suppressed":false,"name":"S3"},
    #|{"type":"frame_end_cap","ends":[{"plane":{"type":"face","name":"F2:c1:face:4","at":[10.320191760493081,0.2955451263745901,-2.9554512637459007],"plane":{"origin":[10.320191760493081,0.2955451263745901,-2.9554512637459007],"x_dir":[1.0,0.0,0.0],"y_dir":[0.0,-0.09950371902099892,0.9950371902099892]},"anchor":{"author_path":[],"component":0,"coordinates":[0,0],"path":[],"x_axis":[1,0],"target":{"body":"Bar 21.6x36.3","certificate":{"kind":"lineage"},"name":"F2:c1:face:4","origin_feature":2,"point":[10.320191760493081,0.2955451263745901,-2.9554512637459007]}}},"member":{"feature":2,"line":"c1"}},{"plane":{"type":"face","name":"F2:c1:face:5","at":[-10.320191760493081,200.29554512637463,17.044548736254107],"plane":{"origin":[-10.320191760493081,200.29554512637463,17.044548736254107],"x_dir":[1.0,0.0,0.0],"y_dir":[0.0,0.09950371902099862,-0.9950371902099893]},"anchor":{"author_path":[],"component":0,"coordinates":[0,0],"path":[],"x_axis":[1,0],"target":{"body":"Bar 21.6x36.3","certificate":{"kind":"lineage"},"name":"F2:c1:face:5","origin_feature":2,"point":[-10.320191760493081,200.29554512637463,17.044548736254107]}}},"member":{"feature":2,"line":"c1"}}],"thickness":"4.5","chamfer":"0 mm","ratio":"0.25","id":4,"suppressed":false,"name":"S4"},
    #|{"type":"frame_end_cap","ends":[{"plane":{"type":"face","name":"F2:c1:face:4","at":[10.320191760493081,0.2955451263745901,-2.9554512637459007],"plane":{"origin":[10.320191760493081,0.2955451263745901,-2.9554512637459007],"x_dir":[1.0,0.0,0.0],"y_dir":[0.0,-0.09950371902099892,0.9950371902099892]},"anchor":{"author_path":[],"component":0,"coordinates":[0,0],"path":[],"x_axis":[1,0],"target":{"body":"Bar 21.6x36.3","certificate":{"kind":"lineage"},"name":"F2:c1:face:4","origin_feature":2,"point":[10.320191760493081,0.2955451263745901,-2.9554512637459007]}}},"member":{"feature":2,"line":"c1"}}],"thickness":"6","chamfer":"0 mm","ratio":"1","id":5,"suppressed":false,"name":"S5"}
    #|]}
  let model = @build.Model::open(@utf8.encode(text))
  let caps = () => {
    model
    .own_bodies()
    .iter()
    .map(b => b.name)
    .filter(n => n.contains("End Cap"))
    .collect()
  }
  @debug.assert_eq(caps(), ["Bar 21.6x36.3 End Cap"])
  assert_true(model.keep_names(leaving=[3]))
  model.design.suppress_feature(3, true)
  model.update()
  // the first cap's own is not given away
  @debug.assert_eq(caps(), [
    "Bar 21.6x36.3 End Cap (2)", "Bar 21.6x36.3 End Cap (3)", "Bar 21.6x36.3 End Cap (4)",
  ])
}
