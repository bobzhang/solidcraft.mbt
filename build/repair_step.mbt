// The holes of an open part patched. Ported from `crates/kernel-solidcore/src/repair.rs`
// (`free_edges`, `pair_up`, `loops_of`, `hole`, `patch_holes`), `holed_loops` of `fill.rs` beside
// it, `holed_outlines` of `solidcore/crates/cad-geom/src/flat_loop.rs` and the `Repair` arm of
// `crates/doc/src/eval.rs`.
//
// Only what flat faces close is done. Sewing gaps, patches that meet curved faces and what
// SMLib's checks heal are `NotCovered`.

///|
/// A closed loop of free edges in one plane.
priv struct FlatHole {
  edges : Array[(Int32, Bool)]
  origin : @values.Vec3
  normal : @values.Vec3
  drawn : Array[@values.Vec3]
}

///|
fn Run::repair_step(self : Run, f : Feature) -> Unit raise Failure {
  let gap = self.length_of(f, "gap")
  let name = f.text("body", "")
  guard self.find(name) is Some(i) else { raise Unknown("body `\{name}`") }
  let body = self.bodies[i]
  guard body.shape.brep is Some(brep) else {
    raise NotCovered("`\{name}`, which this step works on,")
  }
  if !(gap > 0.0 && gap <= 1.0) {
    raise Kernel("the gap to sew must be more than 0 and at most 1 mm")
  }
  let patch_holes = is_on(f.fields, "patch_holes")
  let free = []
  for e in 0..<brep.edges.length() {
    if brep.edges[e].uses.length() == 1 {
      free.push(e)
    }
  }
  if free.is_empty() {
    raise NotCovered("checking a part without gaps or holes")
  }
  if free.length() > 2000 {
    raise NotCovered("repairing a part with so many free edges")
  }
  if gap_within(brep, free, gap) {
    raise NotCovered("sewing a gap")
  }
  let loops = edge_groups(brep, free)
  if !patch_holes {
    let holes = loops
      .map(l => "a loop of \{l.length()} edges around faces \{around(brep, l)}")
      .join("; ")
    raise Kernel(
      "nothing sewn: the free edges bound holes (\{holes}); patch them to close the part",
    )
  }
  let key = "repair|\{f.id}|\{body.shape.revision}|\{bits(gap)}"
  let shape = self.one(key, () => {
    let patches = hole_patches(brep, loops).map(p => {
      @surfaces.patch(p.0, p.1).body catch {
        e => raise sheet_failure(e, "patching a hole")
      }
    })
    let mut tolerance = brep.tolerance
    for e in free {
      tolerance = fmax(tolerance, brep.edges[e].tolerance)
    }
    for p in patches {
      tolerance = fmax(tolerance, p.tolerance)
    }
    let made = @surfaces.stitch([brep, ..patches], tolerance * 2.0) catch {
      e => raise sheet_failure(e, "patching holes")
    }
    if @surfaces.boundary_edges(made.body) > 0 {
      raise NotCovered("a hole its patch doesn't close")
    }
    // The original keeps no history of a repair.
    let names = Array::makei(made.body.faces.length(), k => {
      FaceName::unverified("F\{f.id}:face:\{k}")
    })
    Shape::new(Some(made.body), names)
  })
  self.change(i, shape)
  self.bodies[i] = { ..self.bodies[i], sheet: false, }
}

///|
/// The faces around a loop, numbered from one.
fn around(brep : @brep.Brep, edges : Array[Int32]) -> String {
  let faces = []
  for e in edges {
    for i in used_faces(brep.edges[e]) {
      if !faces.contains(i) {
        faces.push(i)
      }
    }
  }
  faces.sort()
  faces.map(i => (i + 1).to_string()).join(", ")
}

///|
/// Whether two of the free edges, of different faces, lie within the gap of each other from
/// end to end.
fn gap_within(brep : @brep.Brep, free : Array[Int32], gap : Double) -> Bool {
  let samples = free.map(e => {
    let edge = brep.edges[e]
    let (a, b) = edge.interval
    Array::makei(17, k => curve_point(edge, a + (b - a) * k.to_double() / 16.0))
  })
  let near = (points : Array[@values.Vec3], e : Int32) => {
    points.all(p => edge_distance(brep.edges[e], p) <= gap * 1.000001)
  }
  for a in 0..<free.length() {
    for b in (a + 1)..<free.length() {
      // The middle first: it tells most of them apart.
      if used_faces(brep.edges[free[a]]) != used_faces(brep.edges[free[b]]) &&
        near([samples[a][8]], free[b]) &&
        near(samples[a], free[b]) &&
        near(samples[b], free[a]) {
        return true
      }
    }
  }
  false
}

///|
/// The edges in groups joined at their vertices.
fn edge_groups(brep : @brep.Brep, edges : Array[Int32]) -> Array[Array[Int32]] {
  let out = []
  let left = Set::from_iter(edges.iter())
  for start in edges {
    if !left.contains(start) {
      continue
    }
    left.remove(start)
    let group = [start]
    let mut k = 0
    while k < group.length() {
      let (a, b) = brep.edges[group[k]].vertices
      for e in edges {
        let (c, d) = brep.edges[e].vertices
        if left.contains(e) && (c == a || c == b || d == a || d == b) {
          left.remove(e)
          group.push(e)
        }
      }
      k = k + 1
    }
    out.push(group)
  }
  out
}

///|
/// The edges end to end, each with whether it is run forwards.
fn closed_chain(
  brep : @brep.Brep,
  edges : Array[Int32],
) -> Array[(Int32, Bool)]? {
  let left = edges.copy()
  guard left.pop() is Some(first) else { return None }
  let (start, end) = brep.edges[first].vertices
  let out = [(first, true)]
  let mut at = end
  while at != start {
    let next = left.search_by(e => {
      let (a, b) = brep.edges[e].vertices
      a == at || b == at
    })
    guard next is Some(k) else { return None }
    let e = left.remove(k)
    let (a, b) = brep.edges[e].vertices
    let forward = a == at
    at = if forward { b } else { a }
    out.push((e, forward))
  }
  if left.is_empty() {
    Some(out)
  } else {
    None
  }
}

///|
fn FlatHole::of(brep : @brep.Brep, edges : Array[Int32]) -> FlatHole? {
  guard closed_chain(brep, edges) is Some(chain) else { return None }
  let drawn = []
  for link in chain {
    let edge = brep.edges[link.0]
    let (a, b) = if link.1 {
      edge.interval
    } else {
      (edge.interval.1, edge.interval.0)
    }
    let steps = if edge.curve is Line(..) { 1 } else { 64 }
    for k in 0..<steps {
      drawn.push(
        curve_point(edge, a + (b - a) * k.to_double() / steps.to_double()),
      )
    }
  }
  let mut mean = @values.vec3_zero
  for p in drawn {
    mean = mean + p
  }
  mean = mean.scale(1.0 / drawn.length().to_double())
  let mut normal = @values.vec3_zero
  for k, p in drawn {
    let q = drawn[(k + 1) % drawn.length()]
    normal = normal + (p - mean).cross(q - mean)
  }
  guard normal.normalized() is Some(normal) else { return None }
  let hole : FlatHole = { edges: chain, origin: mean, normal, drawn, }
  if hole.holds(brep, drawn) {
    Some(hole)
  } else {
    None
  }
}

///|
/// Whether the points lie in the hole's plane.
fn FlatHole::holds(
  self : FlatHole,
  brep : @brep.Brep,
  points : Array[@values.Vec3],
) -> Bool {
  let reach = fmax(brep.tolerance, 1.0e-6)
  points.all(p => (p - self.origin).dot(self.normal).abs() <= reach)
}

///|
/// The faces that fill the holes, each a region on a plane.
fn hole_patches(
  brep : @brep.Brep,
  loops : Array[Array[Int32]],
) -> Array[(@values.Plane, @values.Region2)] raise Failure {
  let flat = loops.map(l => {
    match FlatHole::of(brep, l) {
      Some(hole) => hole
      None => raise Failure::NotCovered("patching a hole that is not flat")
    }
  })
  let n = flat.length()
  // The loops around each, in its plane.
  let outside = Array::makei(n, i => {
    let out = []
    for j in 0..<n {
      if i != j &&
        flat[j].holds(brep, flat[i].drawn) &&
        flat[j].encloses(flat[i].drawn) {
        out.push(j)
      }
    }
    out
  })
  let out = []
  for i in 0..<n {
    if outside[i].length() % 2 == 1 {
      continue
    }
    let hole = flat[i]
    let holes = []
    for j in 0..<n {
      if outside[j].length() == outside[i].length() + 1 &&
        outside[j].contains(i) {
        holes.push(flat[j])
      }
    }
    // A hole on its own is flat only between flat faces; else its patch runs on from them.
    if holes.is_empty() &&
      outside[i].is_empty() &&
      !hole.edges.all(l => {
        used_faces(brep.edges[l.0]).all(k => {
          brep.faces[k].surface is (Plane(..) | PlaneThrough(..))
        })
      }) {
      raise NotCovered("a patch that meets curved faces")
    }
    guard plane_from_normal(hole.origin, hole.normal) is Some(plane) else {
      raise NotCovered("patching a hole that is not flat")
    }
    let region : @values.Region2 = {
      outer: hole.region_loop(brep, plane),
      holes: holes.map(h => h.region_loop(brep, plane)),
    }
    out.push((plane, region))
  }
  out
}

///|
/// Whether the drawn loop lies inside: by its points, by most of them where some touch.
fn FlatHole::encloses(self : FlatHole, inner : Array[@values.Vec3]) -> Bool {
  let x = @geom.Vec3Geom::any_perp(self.normal)
  let y = self.normal.cross(x)
  let flat = (p : @values.Vec3) => {
    ((p - self.origin).dot(x), (p - self.origin).dot(y))
  }
  let outer = self.drawn.map(flat)
  let mut inside = 0
  for p in inner {
    let (px, py) = flat(p)
    let mut odd = false
    for k, a in outer {
      let b = outer[(k + 1) % outer.length()]
      let above = a.1 > py
      let next = b.1 > py
      if above != next && px < a.0 + (b.0 - a.0) * (py - a.1) / (b.1 - a.1) {
        odd = !odd
      }
    }
    if odd {
      inside = inside + 1
    }
  }
  inside * 2 > inner.length()
}

///|
/// The loop on a plane, of lines and arcs.
fn FlatHole::region_loop(
  self : FlatHole,
  brep : @brep.Brep,
  plane : @values.Plane,
  curved~ : Bool = false,
) -> @values.Loop2 raise Failure {
  let flat = (p : @values.Vec3) => {
    let d = p - plane.origin
    @values.vec2(d.dot(plane.x), d.dot(plane.y))
  }
  let segs = []
  for link in self.edges {
    let edge = brep.edges[link.0]
    let (a, b) = if link.1 {
      edge.interval
    } else {
      (edge.interval.1, edge.interval.0)
    }
    match edge.curve {
      Line(..) =>
        segs.push(
          @values.Seg2::Line(
            a=flat(curve_point(edge, a)),
            b=flat(curve_point(edge, b)),
          ),
        )
      Circle(frame~, radius~) => {
        let center = flat(frame.origin)
        let angle = (p : @values.Vec3) => {
          let p = flat(p)
          @det.atan2(p.y - center.y, p.x - center.x)
        }
        let (from, along) = curve_motion(edge, a)
        let along = if link.1 { along } else { -along }
        let out = flat(from) - center
        let left = out.x * along.dot(plane.y) - out.y * along.dot(plane.x) > 0.0
        let start = angle(from)
        let whole = @values.TAU
        let mut sweep = angle(curve_point(edge, b)) - start
        if edge.vertices.0 == edge.vertices.1 {
          sweep = if left { whole } else { -whole }
        } else if left && sweep <= 0.0 {
          sweep = sweep + whole
        } else if !left && sweep >= 0.0 {
          sweep = sweep - whole
        }
        segs.push(Arc(center~, radius~, start~, sweep~))
      }
      _ if curved => segs.append(flat_pieces(edge, a, b, flat))
      _ => raise NotCovered("patching a hole with an edge like this")
    }
  }
  { segs, }
}
