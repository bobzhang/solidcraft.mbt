///|
test "a mirror image and a part moved by an expression are marked after a change" {
  let model = @build.Model::open(
    @utf8.encode(
      "{\"format\":\"solidcraft/99\",\"name\":\"m\",\"units\":\"mm\",\"next_id\":301,\"params\":[{\"name\":\"w\",\"expr\":\"6 mm\",\"unit\":\"mm\"}],\"components\":[{\"id\":3,\"name\":\"Lid\"}],\"occurrences\":[{\"id\":30,\"component\":3,\"parent\":0,\"name\":\"Lid:1\",\"expressed_moves\":[{\"translate\":[\"w\",null,null],\"at\":[6,0,0]}],\"transform\":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[20,3,0,1]]},{\"id\":300,\"component\":3,\"parent\":0,\"name\":\"Lid:2\",\"transform\":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[-26,3,0,1]]}],\"assembly\":{\"mirrors\":[{\"occurrence\":300,\"source\":30,\"plane\":{\"type\":\"origin\",\"name\":\"YZ\"},\"frame\":0,\"local\":[[-1,0,0,0],[0,1,0,0],[0,0,1,0],[6,0,0,1]]}]},\"features\":[{\"id\":2,\"name\":\"Lid\",\"type\":\"box\",\"component\":3,\"corner\":[0,0,0],\"length\":\"w\",\"width\":\"4\",\"height\":\"5\",\"operation\":\"new_body\",\"body_names\":[\"Lid\"]}]}",
    ),
  )
  let notes = () => model.bodies().map(b => (b.name, b.not_final))
  debug_inspect(
    notes(),
    content=(
      #|[("Lid", None), ("Lid", None)]
    ),
  )
  model.set_parameter("w", "10 mm") |> ignore
  debug_inspect(
    notes(),
    content=(
      #|[
      #|  (
      #|    "Lid",
      #|    Some("It may stand elsewhere: it was moved by an expression, and following that after a change can't be done yet."),
      #|  ),
      #|  (
      #|    "Lid",
      #|    Some("It may stand elsewhere: it is the mirror image of another part, and following that after a change can't be done yet."),
      #|  ),
      #|]

    ),
  )
}
