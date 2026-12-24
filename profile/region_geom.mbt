// `profile.rs`: the geometry of a profile region (`@values.Region2`).

///|
/// The geometry of a profile region: area, containment, inradius and triangles.
pub trait Region2Geom {
  /// The area inside the outer loop less the holes'.
  fn area(Self) -> Double
  /// A point strictly inside the region (for picking and labels).
  fn interior_point(Self) -> @values.Vec2
  /// Whether `p` lies inside the region.
  fn contains(Self, @values.Vec2) -> Bool
  /// The region ready to test many points: `contains` makes its loops' polylines
  /// again for each.
  fn prepared(Self) -> PreparedRegion2
  /// The radius of the largest circle inside the region: how far its sides can
  /// move inwards before they meet (a taper going in closes it there). Found by a
  /// grid search refined around the best point, to about `tol`.
  fn inradius(Self, Double) -> Double
  /// Triangles covering the region (for filled display), by slabs between the
  /// vertex heights: inside each slab the boundary edges don't cross, so
  /// consecutive crossings pair up into trapezoids.
  fn triangulate(Self, Double) -> Array[
    (@values.Vec2, @values.Vec2, @values.Vec2),
  ]
  /// The region's centre of area.
  fn centroid(Self) -> @values.Vec2
  /// The smallest box round the region: its pieces' boxes (`Seg2Geom::bounds`)
  /// together, so it follows a curve, not its control points (holes included,
  /// though they lie inside). Empty for a region with no pieces.
  fn bounds(Self) -> @geom.Aabb2
}

///|
/// A hole of a `PreparedRegion2` with its polyline once made.
priv struct PreparedHole {
  hole : @values.Loop2
  mut poly : @geom.Ring[@values.Vec2]?
}

///|
/// A region ready to test many points (`Region2Geom::prepared`): each loop's
/// polyline is made once, a hole's when a point inside the outer loop first needs
/// it.
struct PreparedRegion2 {
  outer : @geom.Ring[@values.Vec2]
  holes : Array[PreparedHole]
}

///|
/// Whether `p` lies inside the region.
pub fn PreparedRegion2::contains(
  self : PreparedRegion2,
  p : @values.Vec2,
) -> Bool {
  self.outer.contains(p) &&
  !self.holes.any(h => {
    let poly = match h.poly {
      Some(poly) => poly
      None => {
        let poly = h.hole.polyline(CONTAINS_TOL)
        h.poly = Some(poly)
        poly
      }
    }
    poly.contains(p)
  })
}

///|
pub impl Region2Geom for @values.Region2 with fn area(self) {
  // Rust's `sum` of floats starts from -0.0.
  let mut holes = -0.0
  for h in self.holes {
    holes += h.signed_area().abs()
  }
  self.outer.signed_area().abs() - holes
}

///|
pub impl Region2Geom for @values.Region2 with fn interior_point(self) {
  let c = self.centroid()
  if self.contains(c) {
    return c
  }
  // Scan a few horizontal lines for the midpoint of the widest inside span.
  let mut y0 = @double.infinity
  let mut y1 = @double.neg_infinity
  for p in self.outer.polyline(1.0e-2).items {
    y0 = y0.fmin(p.y)
    y1 = y1.fmax(p.y)
  }
  for k in 1..<16 {
    let y = y0 + (y1 - y0) * k.to_double() / 16.0
    let xs = []
    for l in self.loops() {
      for edge in l.polyline(1.0e-2).edges() {
        let (a, b) = edge
        if (a.y > y) != (b.y > y) {
          xs.push(a.x + (y - a.y) / (b.y - a.y) * (b.x - a.x))
        }
      }
    }
    xs.sort_by(total_cmp)
    for i in 0..<(xs.length() / 2) {
      let p = @values.vec2((xs[2 * i] + xs[2 * i + 1]) * 0.5, y)
      if self.contains(p) {
        return p
      }
    }
  }
  c
}

///|
pub impl Region2Geom for @values.Region2 with fn contains(self, p) {
  self.prepared().contains(p)
}

///|
pub impl Region2Geom for @values.Region2 with fn prepared(self) {
  {
    outer: self.outer.polyline(CONTAINS_TOL),
    holes: self.holes.map(hole => { hole, poly: None, }),
  }
}

///|
pub impl Region2Geom for @values.Region2 with fn inradius(self, tol) {
  max_clearance(self.loops().map(l => l.polyline(tol)))
}

///|
/// Where the edge `e` (its lower end first) is at height `y`.
fn x_at(e : (@values.Vec2, @values.Vec2), y : Double) -> Double {
  e.0.x + (y - e.0.y) / (e.1.y - e.0.y) * (e.1.x - e.0.x)
}

///|
pub impl Region2Geom for @values.Region2 with fn triangulate(self, tol) {
  let edges = []
  for l in self.loops() {
    for edge in l.polyline(tol).edges() {
      let (a, b) = edge
      if (a.y - b.y).abs() > 1.0e-12 {
        edges.push(if a.y < b.y { (a, b) } else { (b, a) })
      }
    }
  }
  if edges.length() > 20000 {
    return []
  }
  let heights = []
  for e in edges {
    heights.push(e.0.y)
    heights.push(e.1.y)
  }
  heights.sort_by(total_cmp)
  // Each height within 1e-12 of the last one kept is that one.
  let ys : Array[Double] = []
  for y in heights {
    if !(ys.last() is Some(last) && (y - last).abs() < 1.0e-12) {
      ys.push(y)
    }
  }
  // Sweep upward: an edge joins the slabs once its lower end is passed and leaves
  // after its upper end, so each slab sorts only the edges crossing it (a finely
  // sampled ring has hundreds of slabs and edges, but four edges in each slab).
  stable_sort(edges, (a, b) => total_cmp(a.0.y, b.0.y))
  let mut next = 0
  let span : Array[(@values.Vec2, @values.Vec2)] = []
  let out = []
  for i in 1..<ys.length() {
    let (y0, y1) = (ys[i - 1], ys[i])
    let ym = (y0 + y1) * 0.5
    while next < edges.length() && edges[next].0.y <= ym {
      span.push(edges[next])
      next += 1
    }
    span.retain(e => e.1.y >= ym)
    stable_sort(span, (a, b) => total_cmp(x_at(a, ym), x_at(b, ym)))
    for k in 0..<(span.length() / 2) {
      let (l, r) = (span[2 * k], span[2 * k + 1])
      let a = @values.vec2(x_at(l, y0), y0)
      let b = @values.vec2(x_at(r, y0), y0)
      let c = @values.vec2(x_at(r, y1), y1)
      let d = @values.vec2(x_at(l, y1), y1)
      out.push((a, b, c))
      out.push((a, c, d))
    }
  }
  out
}

///|
pub impl Region2Geom for @values.Region2 with fn centroid(self) {
  // Moments about the outer loop's first point, so that they keep their digits far
  // from the origin.
  let o = if self.outer.segs is [first, ..] {
    first.start()
  } else {
    @values.vec2_zero
  }
  let ao = self.outer.signed_area().abs()
  let mut c = (self.outer.centroid() - o).scale(ao)
  let mut a = ao
  for h in self.holes {
    let ah = h.signed_area().abs()
    c = c - (h.centroid() - o).scale(ah)
    a -= ah
  }
  if a.abs() < 1.0e-15 {
    self.outer.centroid()
  } else {
    o + c.over(a)
  }
}

///|
pub impl Region2Geom for @values.Region2 with fn bounds(self) {
  let mut b = @geom.aabb2_empty
  for l in self.loops() {
    for s in l.segs {
      b = b.union(s.bounds())
    }
  }
  b
}
