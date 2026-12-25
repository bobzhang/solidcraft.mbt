// Ported from crates/engine/src/cmd/clearance_tests.rs (Socket Reach).

///|
/// A bolt's head on a plate, a wall 2.5 mm clear of a 19 mm socket.
fn bolted() -> Steps {
  let s = steps()
  s.block("Plate", [100.0, 60.0, 5.0], [0.0, 0.0, 0.0])
  s.rod("Head", 6.5, 5.0, [30.0, 30.0, 5.0])
  s.block("Wall", [5.0, 60.0, 40.0], [42.0, 0.0, 5.0])
  s
}

///|
/// The socket over the top edge of the head.
fn over_head(
  model : @build.Model,
  flip? : Bool,
  ignore? : Array[String],
  diameter~ : Double = 19.0,
) -> @inspect.SocketReach raise {
  for edge in 0..<16 {
    let found = @inspect.socket_reach(
      model,
      body="Head",
      edge~,
      diameter~,
      length=30.0,
      flip?,
      ignore?,
    ) catch {
      _ => continue
    }
    if (found.origin - v3(30.0, 30.0, 10.0)).len() < 1.0e-9 {
      return found
    }
  }
  fail("no edge at the top")
}

///|
test "a socket over a bolt's head" {
  let s = bolted()
  let clear = over_head(s.model())
  assert_true(clear.clear && clear.blocked.is_empty())
  assert_true((clear.direction - v3(0.0, 0.0, 1.0)).len() < 1.0e-9)
  // A rib reaches 0.5 mm into its way.
  s.block("Rib", [3.0, 8.0, 40.0], [39.0, 26.0, 5.0])
  let model = s.model()
  let found = over_head(model)
  assert_eq(found.clear, false)
  guard! found.blocked is [rib]
  assert_eq(rib.body, "Rib")
  assert_true(rib.volume > 0.0 && rib.from.abs() < 1.0e-6)
  assert_true(over_head(model, ignore=["Rib"]).clear)
  // From the other side it runs down through the head and the plate.
  let down = over_head(model, flip=true)
  assert_true((down.direction + v3(0.0, 0.0, 1.0)).len() < 1.0e-9)
  let bodies = down.blocked.map(b => b.body)
  assert_true(bodies.contains("Plate") && bodies.contains("Head"))
}

///|
test "sockets that are refused" {
  let model = bolted().model()
  let refused = (
    body : String,
    edge : Int32,
    diameter : Double,
    length : Double,
    left_out : Array[String],
  ) => {
    try
      @inspect.socket_reach(
        model,
        body~,
        edge~,
        diameter~,
        length~,
        ignore=left_out,
      )
      |> ignore
    catch {
      _ => true
    } noraise {
      _ => false
    }
  }
  // Every edge of the plate is straight.
  for edge in -1..<13 {
    assert_true(refused("Plate", edge, 19.0, 30.0, []))
  }
  let rim = {
    let mut rim = -1
    for edge in 0..<16 {
      if !refused("Head", edge, 19.0, 30.0, []) {
        rim = edge
      }
    }
    rim
  }
  assert_true(rim >= 0)
  assert_true(refused("Head", rim, 0.0, 30.0, []))
  assert_true(refused("Head", rim, 19.0, -1.0, []))
  assert_true(refused("Head", rim, 0.0 / 0.0, 30.0, []))
  assert_true(refused("Head", rim, 19.0, 30.0, ["Nope"]))
  assert_true(refused("Nope", rim, 19.0, 30.0, []))
}
