// Parallel rays through the bodies a drawn feature is built against, met on the bodies'
// display meshes as the original's are (`MeshIndex::raycast`, `ray_entry` of
// `crates/doc/src/eval_more.rs`). All rays of one `Beams` run one way, so each triangle is
// looked at along that way once, and a side two triangles share is one's or the other's, never
// both's: whether a point is inside is then read off the same crossings.

///|
/// The triangles of the bodies' display meshes.
priv struct Supports {
  triangles : Array[(@values.Vec3, @values.Vec3, @values.Vec3)]
  /// The same, body by body.
  meshes : Array[Array[(@values.Vec3, @values.Vec3, @values.Vec3)]]
  breps : Array[@brep.Brep]
  /// The diagonal of the largest body's box.
  reach : Double
}

///|
/// A triangle seen along the rays: `x` and `y` across them, `h` along them.
priv struct SeenTriangle {
  a : (Double, Double)
  b : (Double, Double)
  c : (Double, Double)
  lo : (Double, Double)
  hi : (Double, Double)
  h : Double
  /// How `h` grows along `x` and `y` from `a`.
  slope : (Double, Double)
  /// 1 where a ray enters the material, −1 where it leaves it.
  turn : Int32
}

///|
priv struct Beams {
  dir : @values.Vec3
  u : @values.Vec3
  v : @values.Vec3
  triangles : Array[SeenTriangle]
  /// The triangles the rays run along, seen edge-on: from where to where.
  edge_on : Array[((Double, Double), (Double, Double))]
  slack : Double
  meshes : Array[Array[(@values.Vec3, @values.Vec3, @values.Vec3)]]
}

///|
/// The solids `f` is built against, as they stand where it is drawn.
fn Run::supports(self : Run, f : Feature) -> Supports raise Failure {
  let triangles = []
  let meshes = []
  let breps = []
  let mut reach = 0.0
  for body in self.bodies {
    guard body.shape.brep is Some(brep) else {
      raise NotCovered("`\{body.name}`, which this step works on,")
    }
    if body.is_surface() {
      raise NotCovered("a \{f.kind} beside the surface `\{body.name}`")
    }
    let by = self.seen_from(f, body)
    let brep = if by.is_identity() { brep } else { moved_brep(brep, by) }
    let mesh = @tess.tessellate(brep, Display(Normal)) catch {
      e => raise NotCovered("rays through `\{body.name}` (\{e.message()})")
    }
    breps.push(brep)
    let inf = @double.infinity
    let mut lo = @values.vec3(inf, inf, inf)
    let mut hi = @values.vec3(-inf, -inf, -inf)
    for p in mesh.positions {
      lo = @values.vec3(fmin(lo.x, p.x), fmin(lo.y, p.y), fmin(lo.z, p.z))
      hi = @values.vec3(fmax(hi.x, p.x), fmax(hi.y, p.y), fmax(hi.z, p.z))
    }
    if !mesh.positions.is_empty() {
      reach = fmax(reach, (hi - lo).len())
    }
    let own = []
    for t in mesh.triangles {
      guard mesh.positions.get(t.0) is Some(a) &&
        mesh.positions.get(t.1) is Some(b) &&
        mesh.positions.get(t.2) is Some(c) else {
        continue
      }
      triangles.push((a, b, c))
      own.push((a, b, c))
    }
    meshes.push(own)
  }
  { triangles, meshes, breps, reach, }
}

///|
/// The rays along the unit `dir`, none of them further from the plane through `at` across the
/// unit `side` (square to `dir`) than `within`.
fn Supports::beams(
  self : Supports,
  dir : @values.Vec3,
  side : @values.Vec3,
  at~ : @values.Vec3,
  within~ : Double,
) -> Beams {
  let v = side
  let u = v.cross(dir)
  let middle = at.dot(v)
  let slack = 1.0e-6 * (1.0 + self.reach)
  let triangles = []
  let edge_on = []
  for t in self.triangles {
    let a = (t.0.dot(u), t.0.dot(v))
    let b = (t.1.dot(u), t.1.dot(v))
    let c = (t.2.dot(u), t.2.dot(v))
    let lo = (fmin(a.0, fmin(b.0, c.0)), fmin(a.1, fmin(b.1, c.1)))
    let hi = (fmax(a.0, fmax(b.0, c.0)), fmax(a.1, fmax(b.1, c.1)))
    if lo.1 > middle + within + slack || hi.1 < middle - within - slack {
      continue
    }
    let (px, py) = (b.0 - a.0, b.1 - a.1)
    let (qx, qy) = (c.0 - a.0, c.1 - a.1)
    let det = px * qy - py * qx
    // Its sides seen as long as they are, but nothing between them.
    let flat = 1.0e-9 * (1.0 + self.reach)
    if det.abs() <= flat * fmax(hi.0 - lo.0, hi.1 - lo.1) {
      let mut ends = (a, b)
      for side in [(b, c), (c, a)] {
        if apart(side.0, side.1) > apart(ends.0, ends.1) {
          ends = side
        }
      }
      edge_on.push(ends)
    }
    if det == 0.0 {
      continue
    }
    let h = t.0.dot(dir)
    let (hp, hq) = (t.1.dot(dir) - h, t.2.dot(dir) - h)
    triangles.push({
      a,
      b,
      c,
      lo,
      hi,
      h,
      slope: ((hp * qy - hq * py) / det, (px * hq - qx * hp) / det),
      // (u, v, dir) is right-handed: an outward normal along the ray is a way out.
      turn: if det > 0.0 {
        -1
      } else {
        1
      },
    })
  }
  {
    dir,
    u,
    v,
    triangles,
    edge_on,
    slack: 1.0e-9 * (1.0 + self.reach),
    meshes: self.meshes,
  }
}

///|
fn apart(p : (Double, Double), q : (Double, Double)) -> Double {
  let (x, y) = (q.0 - p.0, q.1 - p.1)
  (x * x + y * y).sqrt()
}

///|
/// Whether the line through `q` runs in a face of a body.
fn Beams::runs_in_face(self : Beams, q : @values.Vec3) -> Bool {
  let at = (q.dot(self.u), q.dot(self.v))
  self.edge_on.any(side => {
    let (a, b) = side
    let (x, y) = (b.0 - a.0, b.1 - a.1)
    let long = x * x + y * y
    let k = if long > 0.0 {
      (((at.0 - a.0) * x + (at.1 - a.1) * y) / long).clamp(min=0.0, max=1.0)
    } else {
      0.0
    }
    apart(at, (a.0 + x * k, a.1 + y * k)) <= self.slack
  })
}

///|
/// Whether `q` lies in a body.
fn Beams::inside(self : Beams, q : @values.Vec3) -> Bool {
  if self.runs_in_face(q) {
    return in_meshes(self.meshes, q)
  }
  in_material(self.crossings(q), 0.0)
}

///|
/// Whether the side from `p` to `q` passes the point on its way across, read the same from
/// both triangles beside it.
fn side_passes(
  p : (Double, Double),
  q : (Double, Double),
  x : Double,
  y : Double,
) -> Bool {
  let (p, q) = if p.1 < q.1 || (p.1 == q.1 && p.0 < q.0) {
    (p, q)
  } else {
    (q, p)
  }
  p.1 <= y && y < q.1 && x < p.0 + (q.0 - p.0) * ((y - p.1) / (q.1 - p.1))
}

///|
/// Where the line through `q` crosses the bodies, as distances from `q`, in order, each with
/// whether it goes in or out.
fn Beams::crossings(self : Beams, q : @values.Vec3) -> Array[(Double, Int32)] {
  let (x, y, z) = (q.dot(self.u), q.dot(self.v), q.dot(self.dir))
  let found = []
  for t in self.triangles {
    if x < t.lo.0 || x > t.hi.0 || y < t.lo.1 || y > t.hi.1 {
      continue
    }
    let mut odd = false
    for side in [(t.a, t.b), (t.b, t.c), (t.c, t.a)] {
      if side_passes(side.0, side.1, x, y) {
        odd = !odd
      }
    }
    if odd {
      found.push(
        (t.h + t.slope.0 * (x - t.a.0) + t.slope.1 * (y - t.a.1) - z, t.turn),
      )
    }
  }
  found.sort_by((a, b) => a.0.compare(b.0))
  found
}

///|
/// Whether the point `s` along a line lies in a body.
fn in_material(crossings : Array[(Double, Int32)], s : Double) -> Bool {
  let mut depth = 0
  for c in crossings {
    if c.0 < s {
      depth += c.1
    }
  }
  depth > 0
}

///|
/// Where the material begins ahead of `q`, up to `limit`, and where it ends (`ray_entry`): the
/// first span between crossings whose middle is inside, starting at 0 when `q` is in the
/// material. Crossings within `tol` of each other are one.
fn Beams::entry(
  self : Beams,
  q : @values.Vec3,
  limit : Double,
  tol : Double,
) -> (Double, Double)? {
  if self.runs_in_face(q) {
    return mesh_entry(self.meshes, q, self.dir, limit, tol)
  }
  let crossings = self.crossings(q)
  let mut start = 0.0
  let mut last = None
  for c in crossings {
    if !(c.0 > 0.0) {
      continue
    }
    if last is Some(before) && c.0 - before <= tol {
      continue
    }
    last = Some(c.0)
    if c.0 - start > tol && in_material(crossings, 0.5 * (start + c.0)) {
      return if start <= limit { Some((start, c.0)) } else { None }
    }
    start = c.0
  }
  None
}

///|
/// What rays just beside the one from `q` meet: the first of those that meet a body when
/// `inside`, else `None` where one of them misses.
fn Beams::entry_beside(
  self : Beams,
  q : @values.Vec3,
  limit : Double,
  tol : Double,
  inside : Bool,
) -> (Double, Double)? {
  let by = 1.0e-5 * (1.0 + self.slack)
  let mut first : (Double, Double)? = None
  let mut last : (Double, Double)? = None
  let mut missed = false
  for k in [(1.0, 0.5), (-0.5, 1.0), (-1.0, -0.5), (0.5, -1.0)] {
    let p = q + (self.u.scale(k.0 * by) + self.v.scale(k.1 * by))
    match self.entry(p, limit, tol) {
      None => missed = true
      Some(met) => {
        if !(first is Some(f) && f.0 <= met.0) {
          first = Some(met)
        }
        if !(last is Some(l) && l.0 >= met.0) {
          last = Some(met)
        }
      }
    }
  }
  if inside {
    first
  } else if missed {
    None
  } else {
    last
  }
}
