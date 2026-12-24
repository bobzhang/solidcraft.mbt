///|
/// A body cut in two through the axis of a round face, both halves changed alike and joined: the
/// original keeps each surface's whole net, so the round face is one again.
test "halves of a hole and a post drafted alike join to the whole drafted" {
  for post in [false, true] {
    let plate = block((0.0, 0.0, 0.0), (40.0, 30.0, 10.0))
    let whole = if post {
      join(plate, rod((20.0, 15.0, 5.0), (1.0, 0.0, 0.0), 3.0, 32.0))
    } else {
      cut(plate, rod((-1.0, 15.0, 5.0), (1.0, 0.0, 0.0), 3.0, 42.0))
    }
    let lean = fn(b : @brep.Brep, z : Double) -> @brep.Brep raise {
      let origin = at3(0.0, 0.0, 5.0)
      @faces.draft_faces(b, [pick(b, 40.0, 1.0, z)], origin, up, up, PI / 60.0).body
    }
    let half = fn(low : Double) -> @brep.Brep raise {
      let away = block((-1.0, -1.0, low), (60.0, 40.0, low + 20.0))
      lean(cut(whole, away), if low > 0.0 { 1.0 } else { 9.0 })
    }
    let joined = join(half(5.0), half(-15.0))
    let once = lean(whole, 1.0)
    joined.validate()
    assert_eq(@counts.merged(joined), @counts.merged(once))
    let (a, b) = (@tess.measure(joined), @tess.measure(once))
    close_to(a.volume, b.volume, "volume")
    close_to(a.area, b.area, "area")
  }
}
