///|
fn lcg(seed : UInt64) -> () -> Double {
  let mut seed = seed
  () => {
    seed = seed * 6364136223846793005UL + 1442695040888963407UL
    (seed >> 11).to_double() / (1UL << 53).to_double()
  }
}

///|
/// A chain of unknowns, each tied to the next: tridiagonal, no fill.
test "chain has no fill and matches dense" {
  let n = 50
  let p = Pattern::new(n, Array::makei(n - 1, i => [i, i + 1]))
  assert_eq(p.fill, n - 1)
  let a = Mat::zeros(n, n)
  for i in 0..<n {
    a.set(i, i, 2.0)
    if i + 1 < n {
      a.set(i, i + 1, -1.0)
      a.set(i + 1, i, -1.0)
    }
  }
  let b = Array::makei(n, i => @det.sin(i.to_double()))
  let shift = Array::make(n, 1.0e-3)
  guard! p.solve((i, j) => a.get(i, j), shift, b) is Some(x)
  for i in 0..<n {
    a.add_at(i, i, 1.0e-3)
  }
  guard! solve(a, b) is Some(dense)
  for i, d in dense {
    assert_true((x[i] - d).abs() < 1.0e-10 * fmax(d.abs(), 1.0))
  }
}

///|
/// Random groups of three unknowns (a constraint between points): the same
/// answer as the dense elimination, to rounding.
test "random groups match dense" {
  let next = lcg(7UL)
  let n = 120
  let groups = []
  let j = Mat::zeros(200, n)
  for row in 0..<200 {
    let g = Array::makei(3, _ => (next() * n.to_double()).to_int() % n)
    for c in g {
      j.set(row, c, next() - 0.5)
    }
    groups.push(g)
  }
  let a = Mat::zeros(n, n)
  for row in 0..<j.rows {
    for c in 0..<n {
      for d in 0..<n {
        a.add_at(c, d, j.get(row, c) * j.get(row, d))
      }
    }
  }
  let p = Pattern::new(n, groups)
  let shift = Array::makei(n, i => 1.0e-2 * (1.0 + (i % 3).to_double()))
  let b = Array::makei(n, _ => next() - 0.5)
  guard! p.solve((r, c) => a.get(r, c), shift, b) is Some(x)
  for i, s in shift {
    a.add_at(i, i, s)
  }
  guard! solve(a, b) is Some(dense)
  for i, d in dense {
    assert_true((x[i] - d).abs() < 1.0e-9 * fmax(d.abs(), 1.0))
  }
}

///|
/// The matrix kept in a `Normal` and read at its bound slots solves to the same
/// bits as read entry by entry.
test "bound slots solve as entries" {
  let next = lcg(11UL)
  let n = 90
  let groups = Array::makei(150, _ => {
    Array::makei(3, _ => (next() * n.to_double()).to_int() % n)
  })
  let p = Pattern::new(n, groups)
  let normal = Normal::new(n, groups)
  for g in groups {
    let d = g.map(_ => next() - 0.5)
    for i, a in g {
      for k, b in g {
        if normal.slot(a, b) is Some(s) {
          normal.vals[s] += d[i] * d[k]
        }
      }
    }
  }
  let shift = Array::make(n, 1.0e-3)
  let b = Array::makei(n, _ => next() - 0.5)
  guard! p.solve_bound(normal, p.bind(normal), shift, b) is Some(bound)
  guard! p.solve((i, k) => normal.get(i, k), shift, b) is Some(entries)
  assert_eq(bits(bound), bits(entries))
  let dense = normal.dense()
  for i in 0..<n {
    for k in 0..<n {
      assert_eq(dense.get(i, k), normal.get(i, k))
    }
  }
  normal.clear()
  assert_true(normal.vals.iter().all(v => v == 0.0))
}

///|
/// A singular matrix with no shift has a zero pivot: no answer, for the dense
/// fallback. And the solve stops when asked to.
test "singular gives none, and stops when asked" {
  let p = Pattern::new(3, [[0, 1], [1, 2]])
  assert_true(p.solve((_, _) => 0.0, [0.0, 0.0, 0.0], [1.0, 2.0, 3.0]) is None)
  let p = Pattern::new(2, [[0, 1]])
  let eye = (r : Int32, c : Int32) => if r == c { 1.0 } else { 0.0 }
  assert_true(p.solve(eye, [0.0, 0.0], [1.0, 1.0]) is Some(_))
  assert_true(p.solve(eye, [0.0, 0.0], [1.0, 1.0], stop=() => true) is None)
}
