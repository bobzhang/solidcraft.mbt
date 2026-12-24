///|
test "rows go in and come back out" {
  // rows[i][j]: two along u, three along v.
  let rows = [[(0, 0), (0, 1), (0, 2)], [(1, 0), (1, 1), (1, 2)]]
  guard! @nurbs.Grid::from_u_rows(rows) is Some(g)
  assert_eq(g.count(), (2, 3))
  assert_eq(g.cells().to_owned(), [
    (0, 0),
    (1, 0),
    (0, 1),
    (1, 1),
    (0, 2),
    (1, 2),
  ])
  assert_eq(g.get(1, 2), Some((1, 2)))
  assert_eq(g.get(2, 0), None)
  assert_eq(g.to_u_rows(), rows)
  assert_eq(@nurbs.Grid::row([1, 2, 3]).count(), (3, 1))
  guard! @nurbs.Grid::from_fn((3, 2), (i, j) => (i, j)) is Some(g)
  assert_eq(g.lines().map(l => l.to_owned()), [
    [(0, 0), (1, 0), (2, 0)],
    [(0, 1), (1, 1), (2, 1)],
  ])
  let t = g.transposed()
  assert_eq(t.count(), (2, 3))
  for i in 0..<3 {
    for j in 0..<2 {
      assert_eq(t.get(j, i), g.get(i, j))
    }
  }
  assert_true(@nurbs.Grid::from_fn((0x7fff_ffff, 2), (_, _) => 0) is None)
  assert_true(@nurbs.Grid::from_fn((-1, 2), (_, _) => 0) is None)
}

///|
test "only rectangles are grids" {
  assert_true(@nurbs.Grid::from_u_rows([[1, 2], [3]]) is None)
  let empty : Array[Array[Int32]] = []
  guard! @nurbs.Grid::from_u_rows(empty) is Some(g)
  assert_true(g.is_empty())
}

///|
suberror Negative {
  Negative(Int32)
}

///|
test "a map stops at the first failure" {
  let failed = try {
    @nurbs.Grid::row([1, -1, -2]).map(x => {
      if x > 0 {
        x
      } else {
        raise Negative(x)
      }
    })
    |> ignore
    0
  } catch {
    Negative(x) => x
  }
  assert_eq(failed, -1)
}
