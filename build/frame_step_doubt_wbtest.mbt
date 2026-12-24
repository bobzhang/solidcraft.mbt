// Rounding that decides where a member is cut off says so (new in this port).

///|
/// A member 17.4 x 28.9 turned 30° along y, and a post down its section's middle: the member's side that
/// lies at 60° to the post cuts the post's end, or doesn't, by the last digit.
fn leaning_post(angle : String) -> String {
  let point = (id : String, x : String, y : String) => {
    "{\"id\":\"\{id}\",\"pos\":[\{x},\{y}],\"fixed\":false}"
  }
  let points = [
    point("origin", "0.0", "0.0"),
    point("p1", "0.0", "0.0"),
    point("p2", "0.0", "180.0"),
  ].join(",")
  "{\"format\":\"solidcraft/99\",\"name\":\"t\",\"units\":\"mm\",\"next_id\":3,\"params\":[],\"features\":[{\"id\":1,\"name\":\"S1\",\"suppressed\":false,\"type\":\"sketch\",\"plane\":{\"type\":\"custom\",\"plane\":{\"origin\":[0,0,0],\"x_dir\":[1,0,0],\"y_dir\":[0,1,0]}},\"sketch\":{\"constraints\":[],\"counters\":{\"p\":9,\"c\":9,\"l\":9,\"a\":9},\"curves\":[{\"id\":\"c1\",\"construction\":false,\"type\":\"line\",\"a\":1,\"b\":2}],\"points\":[\{points}]}},{\"id\":2,\"name\":\"S2\",\"suppressed\":false,\"type\":\"frame_member\",\"path_sketch\":1,\"profile\":{\"source\":\"library\",\"profile\":{\"kind\":\"rect_tube\",\"width\":\"17.4\",\"height\":\"28.9\",\"wall\":\"2.7\"}},\"corner\":\"auto\",\"angle\":\"\{angle}\",\"body_name\":\"Rail\",\"pairs\":[{\"id\":\"pair1\",\"a\":{\"type\":\"point\",\"p\":[0,0,0]},\"b\":{\"type\":\"point\",\"p\":[0,0,120]}}],\"next_pair\":2}]}"
}

///|
test "a post fitted to a side at just 60 degrees says that rounding decides" {
  let doubts = (angle : String) => {
    Model::open(@utf8.encode(leaning_post(angle)))
    .own_bodies()
    .map(b => b.not_final)
  }
  assert_true(doubts("30 deg") == [[], [SIDE_HANGS_ON_ROUNDING]])
  assert_true(doubts("29 deg") == [[], []])
  assert_true(doubts("31 deg") == [[], []])
}
