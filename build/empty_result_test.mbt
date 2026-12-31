// An intersection that leaves nothing because two round walls count as one. New in this port: SolidCraft
// keeps a sliver of 0.00012 mm3 here.

///|
test "an empty intersection says that two walls count as one" {
  let model = @build.Model::open(
    @utf8.encode(
      (
        #|{"format":"solidcraft/98","name":"h083","units":"mm","next_id":9,"params":[],"features":[
        #|{"id":1,"name":"box1","suppressed":false,"type":"box","corner":[-20,-20,0],"length":"40","width":"40","height":"5.1","operation":"new_body","body_names":["A"]},
        #|{"id":2,"name":"cylinder2","suppressed":false,"type":"cylinder","base":[0,0,-1],"axis":[0,0,1],"radius":"2.1","height":"7.1","operation":"cut"},
        #|{"id":3,"name":"cylinder3","suppressed":false,"type":"cylinder","base":[-4.340951149684269e-06,2.65806596537659e-22,-2.000004557988803],"axis":[2.170473101709325e-06,-1.329031468321876e-22,0.9999999999976446],"radius":"2.1","height":"9.1","operation":"new_body","body_names":["P"]},
        #|{"id":4,"name":"combine4","suppressed":false,"type":"combine","target":"A","tools":["P"],"keep_tools":false,"operation":"intersect","name_kept_by":[]}]}
      ),
    ),
  )
  guard! model.features() is [.., last]
  guard! last.reason() is Some(why)
  assert_true(
    why.has_prefix("the intersection is empty: nothing of `A` would remain"),
  )
  assert_true(why.contains("(two round walls here differ by less than the"))
}
