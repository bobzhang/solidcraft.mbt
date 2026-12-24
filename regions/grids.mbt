// `crates/sketch/src/profiles.rs`: the grids that keep its searches from looking at
// every pair.

///|
/// The grid cell of `p` for cells `size` wide. Rust's cast saturates and gives 0 for
/// NaN; core's `to_int64` does the same.
fn cell_of(p : @values.Vec2, size : Double) -> (Int64, Int64) {
  ((p.x / size).floor().to_int64(), (p.y / size).floor().to_int64())
}

///|
/// Appends `item` to the list under `key`.
fn[K : Hash + Eq, V] Map::add_to(
  self : Map[K, Array[V]],
  key : K,
  item : V,
) -> Unit {
  match self.get(key) {
    Some(list) => list.push(item)
    None => self[key] = [item]
  }
}

///|
/// A uniform grid over a set of boxes (about one box per cell), for neighbour
/// queries.
priv struct Grid {
  lo : @values.Vec2
  size : Double
}

///|
fn Grid::new(boxes : Array[@geom.Aabb2]) -> Grid {
  let all = boxes.fold(init=@geom.aabb2_empty, (a, b) => a.union(b))
  let lo = all.min
  let hi = all.max
  if !(lo.is_finite() && hi.is_finite()) {
    return { lo: @values.vec2_zero, size: 1.0, }
  }
  let ext = (hi.x - lo.x).fmax(hi.y - lo.y).fmax(1.0e-9)
  let per_side = boxes.length().to_double().sqrt().ceil().fclamp(1.0, 512.0)
  { lo, size: ext / per_side, }
}

///|
fn Grid::cell(self : Grid, p : @values.Vec2) -> (Int64, Int64) {
  cell_of(p - self.lo, self.size)
}

///|
/// Cells a box covers; `None` for boxes spanning too many (they are checked against
/// all), including infinite or huge boxes whose cell span does not fit in an
/// `Int64`.
fn Grid::cells(self : Grid, b : @geom.Aabb2) -> Array[(Int64, Int64)]? {
  if !(b.min.is_finite() && b.max.is_finite()) {
    return None
  }
  let (x0, y0) = self.cell(b.min)
  let (x1, y1) = self.cell(b.max)
  // A span over the limit is refused on its own, so the product cannot overflow. (An
  // empty span, for a box turned inside out, covers no cell whatever the other is.)
  let span = (lo : Int64, hi : Int64) => {
    let d = hi - lo
    let wrapped = (hi >= lo) != (d >= 0L)
    if wrapped || d >= 2048L {
      None
    } else {
      Some(d + 1L)
    }
  }
  guard (span(x0, x1), span(y0, y1)) is (Some(w), Some(h)) else { return None }
  if w > 0L && h > 0L && w * h > 2048L {
    return None
  }
  let out = []
  for x in x0..<=x1 {
    for y in y0..<=y1 {
      out.push((x, y))
    }
  }
  Some(out)
}

///|
/// Spatial lookup for curve endpoints within `tol`, switching to a uniform
/// `tol`-sized grid once there are more than 16 endpoints so each query only checks
/// its 3x3 cell neighbourhood.
priv struct CurveEndIndex {
  ends : Array[@values.Vec2]
  tol : Double
  cell_size : Double
  grid : Map[(Int64, Int64), Array[@values.Vec2]]?
}

///|
fn CurveEndIndex::new(
  ends : Array[@values.Vec2],
  tol : Double,
) -> CurveEndIndex {
  let cell_size = tol.fmax(1.0e-12)
  let grid = if ends.length() > 16 {
    let map = Map([])
    for p in ends {
      if p.is_finite() {
        map.add_to(cell_of(p, cell_size), p)
      }
    }
    Some(map)
  } else {
    None
  }
  { ends, tol, cell_size, grid, }
}

///|
fn CurveEndIndex::contains(self : CurveEndIndex, q : @values.Vec2) -> Bool {
  if !q.is_finite() {
    return false
  }
  guard self.grid is Some(grid) else {
    return self.ends.any(e => e.dist(q) <= self.tol)
  }
  let (cx, cy) = cell_of(q, self.cell_size)
  for dx in -1L..<=1L {
    for dy in -1L..<=1L {
      if grid.get((cx + dx, cy + dy)) is Some(pts) &&
        pts.any(e => e.dist(q) <= self.tol) {
        return true
      }
    }
  }
  false
}

///|
/// Points numbered as they come, each within `tol` of an earlier one taking its
/// number: found through a grid of cells `tol` wide.
priv struct Nodes {
  points : Array[@values.Vec2]
  grid : Map[(Int64, Int64), Array[Int32]]
  tol : Double
}

///|
fn Nodes::new(tol : Double) -> Nodes {
  { points: [], grid: Map([]), tol, }
}

///|
fn Nodes::node(self : Nodes, p : @values.Vec2) -> Int32 {
  let (cx, cy) = cell_of(p, self.tol)
  for dx in -1L..<=1L {
    for dy in -1L..<=1L {
      if self.grid.get((cx + dx, cy + dy)) is Some(near) {
        for i in near {
          if self.points.get(i) is Some(q) && q.dist(p) <= self.tol {
            return i
          }
        }
      }
    }
  }
  let i = self.points.length()
  self.points.push(p)
  self.grid.add_to((cx, cy), i)
  i
}

///|
/// Spatial hash grid over 2D points for radius-`tol` neighborhood queries. Uses cell
/// step `2 * tol` so any two points within `tol` fall in adjacent cells (within ±1 in
/// each axis) without IEEE-754 floor-boundary misses. Non-finite or huge coordinates
/// stay in `fallback` and are always checked; huge query coordinates fall back to
/// scanning all entries.
priv struct PointGrid {
  cell_size : Double
  cells : Map[(Int64, Int64), Array[Int32]]
  fallback : Array[Int32]
}

///|
fn PointGrid::new(tol : Double) -> PointGrid {
  { cell_size: tol * 2.0, cells: Map([]), fallback: [], }
}

///|
fn PointGrid::cell(self : PointGrid, p : @values.Vec2) -> (Int64, Int64)? {
  if !(p.is_finite() && self.cell_size.is_finite() && self.cell_size > 0.0) {
    return None
  }
  let gx = (p.x / self.cell_size).floor()
  let gy = (p.y / self.cell_size).floor()
  let limit = 1.0e15
  // False for NaN and the infinities too.
  if gx.abs() < limit && gy.abs() < limit {
    Some((gx.to_int64(), gy.to_int64()))
  } else {
    None
  }
}

///|
fn PointGrid::insert(self : PointGrid, p : @values.Vec2, idx : Int32) -> Unit {
  match self.cell(p) {
    Some(c) => self.cells.add_to(c, idx)
    None => self.fallback.push(idx)
  }
}

///|
/// Whether `pred` holds for one of the points that may be near `p`.
fn PointGrid::any_near(
  self : PointGrid,
  p : @values.Vec2,
  pred : (Int32) -> Bool,
) -> Bool {
  if !p.is_finite() {
    return false
  }
  match self.cell(p) {
    None =>
      for _, bucket in self.cells {
        if bucket.any(pred) {
          return true
        }
      }
    Some((cx, cy)) =>
      for dx in -1L..<=1L {
        for dy in -1L..<=1L {
          if self.cells.get((cx + dx, cy + dy)) is Some(bucket) &&
            bucket.any(pred) {
            return true
          }
        }
      }
  }
  self.fallback.any(pred)
}

///|
fn PointGrid::for_each_near(
  self : PointGrid,
  p : @values.Vec2,
  f : (Int32) -> Unit,
) -> Unit {
  self.any_near(p, i => {
    f(i)
    false
  })
  |> ignore
}
