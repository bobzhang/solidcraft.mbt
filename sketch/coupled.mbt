// What a solve moves with what it holds. Ported from `Sketch::coupled` in
// `crates/sketch/src/model.rs`.

///|
/// What a solve that holds `points` and the radii of `radii` moves with them, per point and per
/// curve's radius: the held ones, and the free ones joined to them by curves and driving
/// constraints without passing anything that stays.
pub fn Sketch::coupled(
  self : Sketch,
  points : Array[Int32],
  radii : Array[Int32],
) -> (Array[Bool], Array[Bool]) {
  let n = self.points.length()
  let m = self.curves.length()
  // Points, then radii, then one place for all that is held.
  let held = n + m
  let root = Array::makei(held + 1, i => i)
  let seed = Array::make(held, false)
  for p in points {
    if p >= 0 && p < n {
      seed[p] = true
    }
  }
  for c in radii {
    if c >= 0 && c < m {
      seed[n + c] = true
    }
  }
  let locked = self.locked_points()
  let open = self.open_contents().map(o => o.1)
  let free = Array::makei(held, v => {
    if seed[v] {
      false
    } else if v < n {
      !locked[v]
    } else {
      let c = self.curves[v - n]
      (open is None || (open is Some(inside) && inside[v - n])) &&
      c.kind is (Circle(..) | Ellipse(..)) &&
      c.link is None &&
      !c.fixed
    }
  })
  fn join(nodes : Array[Int32]) {
    let mut first = if nodes.any(v => v >= 0 && v < held && seed[v]) {
      held
    } else {
      -1
    }
    for v in nodes {
      if v < 0 || v >= held || !free[v] {
        continue
      }
      if first < 0 {
        first = v
      } else {
        @union_find.union(root, first, v)
      }
    }
  }

  for c in self.curves {
    match c.kind {
      Arc(c~, a~, b~) => join([c, a, b])
      Spline(pts~, periodic=true, control=false, ..) if pts.length() > 1 =>
        join([pts[0], pts[pts.length() - 1]])
      _ => ()
    }
  }
  for f in self.frame_rows() {
    let nodes = [f.o, f.x]
    for p in f.points {
      nodes.push(p.0)
    }
    for r in f.radii {
      nodes.push(n + r.0)
    }
    join(nodes)
  }
  for c in self.constraints {
    if c.driven {
      continue
    }
    let nodes = self.constraint_points(c.kind)
    for curve in c.kind.indices().1 {
      nodes.push(n + curve)
    }
    join(nodes)
  }
  let r = @union_find.find(root, held)
  let of = (v : Int32) => seed[v] || (free[v] && @union_find.find(root, v) == r)
  (Array::makei(n, of), Array::makei(m, c => of(n + c)))
}
