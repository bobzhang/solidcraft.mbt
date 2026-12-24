// Trimming with sketch curves: `SplitTool::Curves` of
// crates/kernel-solidcore/src/splitface.rs (`sweep_of`, `curve_patches`) and what
// surface_trim.rs keeps of a cut by them (`keep_pieces`, `side_kept`), with their messages.

///|
/// `MAX_SEGMENTS`.
const MOST_SEGMENTS : Int32 = 10_000

///|
/// `sweep_of`: the unit direction the curves are swept along, on the side of the plane's normal.
fn sweep_of(
  plane : @values.Plane,
  along : @values.Vec3?,
) -> @values.Vec3 raise SurfacesError {
  let n = unit_of(plane.normal())
  guard along is Some(d) else { return n }
  guard d.is_finite() && d.len() > 0.0 else {
    raise Refused("the projection direction must be a nonzero vector")
  }
  let d = unit_of(d)
  if d.dot(n).abs() < 1.0e-6 {
    raise Refused("the projection direction runs along the sketch plane")
  }
  if d.dot(n) < 0.0 {
    -d
  } else {
    d
  }
}

///|
/// A chain with its open ends carried straight on by `far`.
fn carried_on(
  chain : Array[@values.Seg2],
  far : Double,
) -> Array[@values.Seg2] raise SurfacesError {
  guard (chain.get(0), chain.last()) is (Some(first), Some(last)) else {
    raise Refused("an empty split curve")
  }
  for s in chain {
    if !(s.start().is_finite() && s.end().is_finite()) {
      raise Refused("split curves need finite segments")
    }
  }
  if last.end().dist2(first.start()) <= 1.0e-6 {
    return chain
  }
  let tangent = (d : @values.Vec2) => {
    let l = @det.hypot(d.x, d.y)
    guard l > 0.0 else { raise Refused("a split curve with no tangent") }
    d.scale(1.0 / l)
  }
  let head = first.start() -
    tangent(@profile.Seg2Geom::start_tangent(first)).scale(far)
  let tail = last.end() +
    tangent(@profile.Seg2Geom::end_tangent(last)).scale(far)
  let out = chain.copy()
  match first {
    Line(b~, ..) => out[0] = Line(a=head, b~)
    _ => out.insert(0, Line(a=head, b=first.start()))
  }
  match out.last() {
    Some(Line(a~, ..)) => out[out.length() - 1] = Line(a~, b=tail)
    _ => out.push(Line(a=last.end(), b=tail))
  }
  out
}

///|
/// Points along a chain, close together where it bends.
fn chain_ring(chain : Array[@values.Seg2]) -> Array[@values.Vec2] {
  let out = []
  for s in chain {
    let steps = if s is Line(..) { 1 } else { 512 }
    for i in 0..<steps {
      out.push(
        @profile.Seg2Geom::point_at(s, i.to_double() / steps.to_double()),
      )
    }
  }
  if chain.last() is Some(s) {
    out.push(s.end())
  }
  out
}

///|
/// Whether `p` and `q` lie on one side of a chain: the straight way between them crosses it an
/// even number of times.
fn one_side(
  ring : Array[@values.Vec2],
  p : @values.Vec2,
  q : @values.Vec2,
) -> Bool {
  let mut same = true
  let d = q - p
  let above = (x : @values.Vec2) => d.cross2(x - p) >= 0.0
  for i in 1..<ring.length() {
    let a = ring[i - 1]
    let b = ring[i]
    if above(a) == above(b) {
      continue
    }
    let e = b - a
    let left = e.cross2(p - a) >= 0.0
    if left != (e.cross2(q - a) >= 0.0) {
      same = !same
    }
  }
  same
}

///|
/// How far `p` is from the chords of a chain.
fn ring_far(ring : Array[@values.Vec2], p : @values.Vec2) -> Double {
  let mut best = @double.infinity
  for i in 1..<ring.length() {
    let a = ring[i - 1]
    let b = ring[i]
    let d = b - a
    let l = d.x * d.x + d.y * d.y
    let s = if l > 0.0 {
      fmin(fmax(((p - a).x * d.x + (p - a).y * d.y) / l, 0.0), 1.0)
    } else {
      0.0
    }
    best = fmin(best, p.dist2(a + d.scale(s)))
  }
  best
}

///|
/// Sketch curves made ready to cut with: the plane square to the sweep, and for each curve its
/// points there and the walls it sweeps.
priv struct SweptCurves {
  square : @values.Plane
  curves : Array[(Array[@values.Vec2], Array[ToolFace])]
}

///|
fn Net::swept_curves(
  self : Net,
  plane : @values.Plane,
  chains : Array[Array[@values.Seg2]],
  along : @values.Vec3?,
) -> SweptCurves raise SurfacesError {
  guard frame_ok(plane) else {
    raise NotCovered("a cutting plane whose axes are not square units")
  }
  if chains.iter().fold(init=0, (n, c) => n + c.length()) > MOST_SEGMENTS {
    raise Refused("too many split curves")
  }
  let sweep = sweep_of(plane, along)
  // past the sheet: along the sketch, and up and down the sweep
  let mut far = 0.0
  let mut low = @double.infinity
  let mut high = -low
  let take = (p : @values.Vec3) => {
    let d = p - plane.origin
    far = fmax(far, d.len())
    low = fmin(low, d.dot(sweep))
    high = fmax(high, d.dot(sweep))
  }
  for e in self.edges {
    for s in e.samples(16) {
      take(s.1)
    }
  }
  for f in self.faces {
    control_points(f.parameters()).each(take)
  }
  let past = 1.0 + 0.1 * (high - low)
  let (low, high) = (low - past, high + past)
  let lean = 1.0 / sweep.dot(unit_of(plane.normal()))
  let far = 4.0 * (far + 1.0) * lean
  // the plane square to the sweep, and the curves as they show on it
  let square : @values.Plane = if sweep.cross(unit_of(plane.normal())).len() <=
    1.0e-12 {
    plane
  } else {
    let x = unit_of(plane.x - sweep.scale(plane.x.dot(sweep)))
    { origin: plane.origin, x, y: sweep.cross(x), }
  }
  let curves = []
  for chain in chains {
    let chain = carried_on(chain, far)
    let shown = if square == plane {
      chain
    } else {
      let out = []
      for s in chain {
        out.append(seen_on(s, plane, square))
      }
      out
    }
    let ring = chain_ring(shown)
    if ring_crosses(ring) {
      raise NotCovered("a cutting curve that crosses itself")
    }
    curves.push(
      (ring, sheet_tools(extrude_sheet(square, [shown], low, high).body)),
    )
  }
  { square, curves, }
}

///|
/// The place of `p` on the plane the curves are seen on.
fn SweptCurves::flat(self : SweptCurves, p : @values.Vec3) -> @values.Vec2 {
  let d = p - self.square.origin
  v2(d.dot(self.square.x), d.dot(self.square.y))
}

///|
/// Which side of curve `k` `p` is on: 1 its left, −1 its right, 0 on it.
fn SweptCurves::side(
  self : SweptCurves,
  k : Int32,
  p : @values.Vec3,
) -> Int32 raise SurfacesError {
  let ring = at(self.curves, k).0
  let q = self.flat(p)
  let mut size = 0.0
  for x in ring {
    size = fmax(size, x.dist2(at(ring, 0)))
  }
  // the chords leave an arc by a little
  if ring_far(ring, q) <=
    1.0e-9 +
    (if ring.length() > 512 { 2.0e-5 } else { 0.0 }) * fmin(size, 1.0e3) {
    return 0
  }
  let (a, b) = (at(ring, 0), at(ring, 1))
  let d = b - a
  let l = @det.hypot(d.x, d.y)
  let left = (a + b).scale(0.5) +
    v2(-d.y, d.x).scale(1.0e-9 * fmax(size, 1.0) / l)
  if one_side(ring, left, q) {
    1
  } else {
    -1
  }
}

///|
/// Whether a line of points runs through itself.
fn ring_crosses(ring : Array[@values.Vec2]) -> Bool {
  // a bent piece has 512 chords: every sixteenth point will do
  let line = if ring.length() <= 512 {
    ring
  } else {
    let out = []
    for i, p in ring {
      let turn = i > 0 &&
        i + 1 < ring.length() &&
        ({
          let (before, after) = (ring[i - 1].dist2(p), ring[i + 1].dist2(p))
          before > 4.0 * after || after > 4.0 * before
        })
      if i % 16 == 0 || turn || i + 1 == ring.length() {
        out.push(p)
      }
    }
    out
  }
  let n = line.length()
  for i in 1..<n {
    let (a, b) = (line[i - 1], line[i])
    let d = b - a
    for j in (i + 2)..<n {
      let (p, q) = (line[j - 1], line[j])
      if i == 1 && j == n - 1 && q.dist2(a) <= 1.0e-6 {
        continue
      }
      let e = q - p
      if d.cross2(p - a) * d.cross2(q - a) < 0.0 &&
        e.cross2(a - p) * e.cross2(b - p) < 0.0 {
        return true
      }
    }
  }
  false
}

///|
/// The coarsest tolerance of a net's edges.
fn Net::edge_tol(self : Net, own : Double) -> Double {
  self.edges.fold(init=own, (t, e) => fmax(t, e.tolerance))
}

///|
/// The sheet cut where the swept curves cross it, keeping what `keep` says: with one curve the
/// side its point is on, with several the regions nearest its points.
fn Net::cut_by_curves(
  self : Net,
  plane : @values.Plane,
  chains : Array[Array[@values.Seg2]],
  along : @values.Vec3?,
  keep : Keep,
  tolerance : Double,
) -> Made raise SurfacesError {
  let tools = self.swept_curves(plane, chains, along)
  let tol = self.edge_tol(tolerance)
  let mut parted : Parted? = None
  // one curve after the other, so that they may cross
  for c in tools.curves {
    parted = Some(self.cut_by(c.1, tol, after?=parted))
  }
  guard parted is Some(parted) else { raise Refused("an empty split curve") }
  if parted.cut == 0 {
    raise Refused(NOT_CROSSED)
  }
  let kept = match keep {
    Side(p) if tools.curves.length() == 1 => {
      let want = tools.side(0, p)
      let sides = self.faces.map(f => tools.side(0, self.inner_point(f)))
      if want == 0 || sides.contains(0) {
        raise NotCovered("a point to keep this near a cutting curve")
      }
      sides.map(s => s == want)
    }
    _ => self.kept(parted, None, keep)
  }
  self.take(parted, kept)
  self.made()
}

///|
const NOT_CROSSED : String = "the tool does not cross the selected faces"

///|
/// A segment of `from` as it shows along the sweep on the plane square to it, `to`.
fn seen_on(
  s : @values.Seg2,
  from : @values.Plane,
  to : @values.Plane,
) -> Array[@values.Seg2] raise SurfacesError {
  let carried = (p : @values.Vec2) => {
    let d = from.x.scale(p.x) + from.y.scale(p.y)
    v2(d.dot(to.x), d.dot(to.y))
  }
  match s {
    Line(a~, b~) => [Line(a=carried(a), b=carried(b))]
    Cubic(p0~, p1~, p2~, p3~) =>
      [Cubic(p0=carried(p0), p1=carried(p1), p2=carried(p2), p3=carried(p3))]
    Conic(a~, apex~, b~, w~) =>
      [Conic(a=carried(a), apex=carried(apex), b=carried(b), w~)]
    Bezier(points) => [Bezier(points.map(carried))]
    // an arc shows as a piece of an ellipse, in conics of a quarter turn at most
    Arc(center~, radius~, start~, sweep~) => {
      if !(radius.is_finite() &&
        radius > 0.0 &&
        sweep.is_finite() &&
        sweep.abs() <= 2.0 * PI &&
        sweep != 0.0) {
        raise Refused(
          "a split arc needs a positive radius and a turn of at most one revolution",
        )
      }
      let n = fmax((sweep.abs() / (PI / 2.0)).ceil(), 1.0).to_int()
      let h = sweep / (2 * n).to_double()
      let w = @det.cos(h)
      let on = (t : Double, r : Double) => {
        carried(center + v2(@det.cos(t), @det.sin(t)).scale(r))
      }
      Array::makei(n, i => {
        let t = start + h * (2 * i).to_double()
        Conic(
          a=on(t, radius),
          apex=on(t + h, radius / w),
          b=on(t + 2.0 * h, radius),
          w~,
        )
      })
    }
  }
}
