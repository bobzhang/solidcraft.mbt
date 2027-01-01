///|
test "which bodies still have the round walls they were made with" {
  let model = Model::open(
    @utf8.encode(
      (
        #|{"format":"solidcraft/99","name":"w","units":"mm","params":[],"features":[{"id":1,"name":"A","type":"box","corner":[0,0,0],"length":"20","width":"20","height":"10","operation":"new_body","body_names":["A"]},{"id":2,"name":"B","type":"cylinder","base":[20,10,0],"axis":[0,0,1],"radius":"4","height":"10","operation":"cut","targets":["A"]},{"id":3,"name":"C","type":"box","corner":[50,0,0],"length":"10","width":"10","height":"10","operation":"new_body","body_names":["C"]},{"id":4,"name":"R","type":"fillet","edges":[[50,0,5]],"radius":"1"},{"id":5,"name":"D","type":"box","corner":[55,5,5],"length":"10","width":"10","height":"10","operation":"new_body","body_names":["D"]},{"id":6,"name":"J","type":"combine","target":"D","tools":["C"],"keep_tools":false,"operation":"join"},{"id":7,"name":"E","type":"box","corner":[90,0,0],"length":"10","width":"10","height":"10","operation":"new_body","body_names":["E"]}],"next_id":9}
      ),
    ),
  )
  for f in model.features() {
    assert_true(f.reason() is None)
  }
  let exact = (id : Int32, name : String) => {
    model.run.exact_walls({ ..frame_of(0), id: id.to_uint64(), }, name)
  }
  assert_true(exact(99, "A") && exact(99, "E"))
  assert_true(exact(4, "C") && !exact(5, "C"))
  assert_true(exact(6, "D") && !exact(7, "D"))
}
