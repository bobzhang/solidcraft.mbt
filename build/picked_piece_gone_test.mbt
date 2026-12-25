// A gusset picked on a piece of a face, after the step that parted that face is gone: the face is
// whole again and never stands for the piece. SolidCraft 0.70.0 refuses it too.

///|
test "gusset: a face that is whole again is not the picked piece of it" {
  let text =
    #|{"format":"solidcraft/99","name":"g081-round","units":"mm","next_id":5,"params":[],"features":[
    #|{"type":"box","body_names":["Post"],"corner":[-40,-30.0,-60],"length":"40","width":"60","height":"360","operation":"new_body","suppressed":false,"name":"S1","id":1},
    #|{"type":"box","body_names":["Rail"],"corner":[0,-20.0,0],"length":"300","width":"40","height":"40","operation":"new_body","suppressed":false,"name":"S2","id":2},
    #|{"type":"frame_gusset","supports":[{"plane":{"type":"face","name":"F1:+x","at":[0,0,299.7],"plane":{"origin":[0,0,299.7],"x_dir":[0.0,1.0,0.0],"y_dir":[0.0,0.0,1.0]},"anchor":{"author_path":[],"component":0,"coordinates":[0,0],"path":[],"x_axis":[1,0],"target":{"body":"Post","certificate":{"kind":"lineage"},"name":"F1:+x","origin_feature":1,"point":[0,0,299.7]}}},"member":null},{"plane":{"type":"face","name":"F2:+z#[F2:-x,F3:side]","at":[0.3,0,40],"plane":{"origin":[0.3,0,40],"x_dir":[1.0,0.0,0.0],"y_dir":[0.0,1.0,0.0]},"anchor":{"author_path":[],"component":0,"coordinates":[0,0],"path":[],"x_axis":[1,0],"target":{"body":"Rail","certificate":{"kind":"lineage"},"name":"F2:+z#[F2:-x,F3:side]","origin_feature":2,"point":[0.3,0,40]}}},"member":null}],"leg1":"100","leg2":"20","thickness":"10","relief":"10 mm","clip":"0 mm","offset":"0 mm","placement":"center","id":4,"suppressed":false,"name":"S4"}]}
  let model = @build.Model::open(@utf8.encode(text))
  guard! model.features()[2].reason() is Some(why)
  assert_true(
    why.contains("face `F2:+z#[F2:-x,F3:side]` on `Rail` no longer exists"),
  )
  assert_eq(model.bodies().length(), 2)
}
