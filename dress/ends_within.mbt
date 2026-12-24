// New in this port, not ported: which G2 and chord rounds SolidCraft refuses where one ends within
// a boss or a hole beside its edge, found by asking its app. The words and the size they name are
// ported: `SmError::TooLarge` of crates/kernel-solidcore/src/blend_smlib.rs, `blend_impl_tried`
// of solidcore-ops/src/blend.rs, and crease_trim.rs of solidcore-kernel.

///|
/// What the kernel takes off its bound for the size it names (at the default tolerance).
const FIT_MARGIN : Double = 0.01

///|
/// What `past_or` hands on of these, whatever else could be tried.
fn ends_within(why : String) -> Bool {
  why.contains("the blend runs off a face into the material") ||
  why.contains("lies on the body's boundary away from its creases")
}

///|
/// The original's refusal of a G2 or a chord round along a ridge that ends within one of
/// `islands`, or None where it makes the round. `blend` makes the round of the sizes given.
fn Draft::refused_within(
  self : Draft,
  body : @brep.Brep,
  cuts : Array[(Int32, Int32, Cut)],
  islands : Array[Beside],
  style : String,
  crossing : Bool,
  blend : (@brep.Brep, Array[(Int32, Int32, Cut)]) -> Dressed raise DressError,
) -> DressError? raise DressError {
  let is_chord = style == "chord fillet"
  guard is_chord || style == "G2 fillet" else { return None }
  let ended : Array[Beside] = []
  let mut boss = false
  for i in islands {
    if i.reach is Over {
      ended.push(i)
      boss = boss || self.island_body(i.island, true).measure().0 > 0.0
    }
  }
  if ended.is_empty() || (is_chord && !boss) {
    return None
  }
  let other = Some(NotCovered("a \{style} that ends within a hole or a boss"))
  guard cuts is [(pick, e, Round(r))] else { return other }
  let edge = at(self.edges, e)
  let straight = edge.curve is Line(..)
  guard straight || is_chord else { return other }
  let place = (p : @values.Vec3) => {
    "(\{decimals(p.x, 3)}, \{decimals(p.y, 3)}, \{decimals(p.z, 3)})"
  }
  // (on a whole circle the original names a point this package can't tell)
  let mut where_ = if edge.ends.0 == edge.ends.1 {
    ""
  } else {
    ", at the edge at \{place(edge.middle())}"
  }
  if !boss {
    let why = "a blend past its faces lies on the body's boundary away from its creases"
    return Some(
      Refused(
        "SMLib \{style}: operation: the blend failed (status 1001): unsupported: \{why}: \{why}\{where_}",
      ),
    )
  }
  // the nearest of them, and how large a blend that comes to it is
  let mut size = @double.infinity
  let mut face : @values.Vec3? = None
  for i in ended {
    for rim in i.island.rims {
      let (f, k) = rim
      let ring = at(at(self.faces, f).loops, k)
      let (near, point) = self.nearest_of(ring, edge)
      // a blend's width goes with its size
      let s = r * near / i.width
      if s < size {
        size = s
        face = point
      }
    }
  }
  if face is Some(p) {
    where_ += ", limited by the face containing \{place(p)}"
  }
  let per = if is_chord { 1.0 / self.chord_radius(e, 1.0) } else { 1.0 }
  // named only where it builds
  let named = size * per - FIT_MARGIN
  let mut fits = ""
  if named > 0.0 && named < r * per {
    let less : Array[(Int32, Int32, Cut)] = [(pick, e, Round(named / per))]
    let made = Some(blend(body, less)) catch {
      _ =>
        Some(blend_past_islands(body, less, style, crossing, blend)) catch {
          _ => None
        }
    }
    if made is Some(_) {
      let what = if is_chord { "chord width" } else { "radius" }
      fits = "; it builds at a \{what} of \{micrometres(named)} mm"
    }
  }
  Some(
    Refused(
      "the \{style} is larger than the faces beside its edges allow\{where_}: the blend runs off a face into the material\{fits}",
    ),
  )
}

///|
/// `trimmed_mm` of crates/kernel-api/src/fit.rs.
fn micrometres(v : Double) -> String {
  let mut s = decimals(v, 6)
  while s.has_suffix("0") {
    s = s[:s.length() - 1].to_owned()
  }
  if s.has_suffix(".") {
    s[:s.length() - 1].to_owned()
  } else {
    s
  }
}

///|
/// How near the loop comes to the edge, and where, if at one point only (of a wall along the
/// edge the original names either end).
fn Draft::nearest_of(
  self : Draft,
  ring : Array[DUse],
  edge : DEdge,
) -> (Double, @values.Vec3?) raise DressError {
  let mut near = @double.infinity
  let at_ : Array[@values.Vec3] = []
  for q in ring {
    let e = at(self.edges, q.edge)
    let curve = e.nurbs.unwrap_or(e.curve)
    let (t0, t1) = e.interval
    let far = (t : Double) => edge.nearest(curve_at(curve, t).0)
    let n = 32
    let mut best = 0
    let mut least = @double.infinity
    for k in 0..<=n {
      let d = far(t0 + (t1 - t0) * (k.to_double() / n.to_double()))
      if d < least {
        least = d
        best = k
      }
    }
    let step = (t1 - t0) / n.to_double()
    let mut a = t0 + step * fmax(0.0, best.to_double() - 1.0)
    let mut b = t0 + step * fmin(n.to_double(), best.to_double() + 1.0)
    for _ in 0..<60 {
      let c = a + (b - a) / 3.0
      let d = b - (b - a) / 3.0
      if far(c) <= far(d) {
        b = d
      } else {
        a = c
      }
    }
    for t in [t0, t1, 0.5 * (a + b)] {
      let d = far(t)
      let p = curve_at(curve, t).0
      if d < near - 1.0e-9 {
        at_.clear()
      }
      if d <= near + 1.0e-9 && !at_.iter().any(o => (o - p).len() < 1.0e-5) {
        at_.push(p)
      }
      near = fmin(near, d)
    }
  }
  (near, if at_ is [p] { Some(p) } else { None })
}
