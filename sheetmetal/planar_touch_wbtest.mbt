///|
test "a hole that touches the line two parts of a flat meet in, or only just crosses it, is one hole" {
  let strip = (from : Double, to : Double) => {
    polygon([v2(from, 0.0), v2(to, 0.0), v2(to, 100.0), v2(from, 100.0)])
  }
  let (panel, bend) = (strip(0.0, 195.0), strip(195.0, 200.0))
  for start in [0.0, 1.0, 3.0] {
    for past in [0.0, 1.0e-10, -1.0e-8, 1.0e-6, -1.0e-6, 1.0e-5, 1.0e-3, 0.1] {
      let disc : @values.Region2 = {
        outer: {
          segs: [
            Arc(
              center=v2(192.0 + past, 50.0),
              radius=3.0,
              start~,
              sweep=2.0 * PI,
            ),
          ],
        },
        holes: [],
      }
      assert_eq(common(bend, disc).length(), if past >= 1.0e-6 { 1 } else { 0 })
      let apart = [..minus([panel], [disc]), ..minus([bend], [disc])]
      let ways = [union_all(apart), minus(union_all([panel, bend]), [disc])]
      if past <= 0.0 {
        ways.push(union_all([..minus([panel], [disc]), bend]))
      }
      for parts in ways {
        guard parts is [{ outer, holes: [_], }] else { fail("not one hole") }
        assert_eq(outer.segs.length(), 4)
      }
    }
  }
}
