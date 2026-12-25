// Patterns along a path: where along a chain of sketch curves each copy goes, and how it
// turns with the path. Ported from the Path arm of `source_pattern_transforms`, `seg_at`,
// `path_station`, `path_station_beyond`, `chain_closed`, `wrap_along`, `nearest_along`,
// `path_tangent`, `least_turn`, `frame_to_frame`, `pattern_seed_center` and
// `path_pattern_seed` of `crates/doc/src/eval.rs`, and `nearest_piece` of
// `crates/kernel-solidcore/src/smlib_sweeps.rs`.

///|
/// The fields of a path pattern this package reads; any other lays it out differently.
let path_fields : Array[String] = [
  "type", "path_sketch", "path", "count", "spacing", "extent", "flip", "orient",
  "start", "start_fraction", "follow_frame", "from_seed", "skip", "skip_members",
]

///|
/// One stretch of the path: straight, or `angle` (positive) about `axis` from `a`.
priv enum Leg {
  Straight(a~ : @values.Vec3, b~ : @values.Vec3)
  Round(
    a~ : @values.Vec3,
    center~ : @values.Vec3,
    axis~ : @values.Vec3,
    angle~ : Double,
  )
}

///|
fn Leg::of(piece : @dress.PathPiece) -> Leg raise Failure {
  let at = p => piece.plane.to_world(p)
  match piece.seg {
    Line(a~, b~) => Straight(a=at(a), b=at(b))
    Arc(center~, radius~, start~, sweep~) => {
      let from = center +
        @values.vec2(radius * @det.cos(start), radius * @det.sin(start))
      let normal = piece.plane.normal()
      Round(
        a=at(from),
        center=at(center),
        axis=if sweep < 0.0 { -normal } else { normal },
        angle=sweep.abs(),
      )
    }
    _ => raise NotCovered("a pattern along a free-form curve")
  }
}

///|
fn Leg::length(self : Leg) -> Double {
  match self {
    Straight(a~, b~) => (b - a).len()
    Round(a~, center~, angle~, ..) => (a - center).len() * angle.abs()
  }
}

///|
/// Point and unit tangent `t` along (`seg_at`).
fn Leg::at(self : Leg, t : Double) -> (@values.Vec3, @values.Vec3) {
  match self {
    Straight(a~, b~) => {
      let d = (b - a).normalized().unwrap_or(@values.vec3(1.0, 0.0, 0.0))
      (a + d.scale(t), d)
    }
    Round(a~, center~, axis~, ..) => {
      let k = axis.normalized().unwrap_or(@values.vec3_z)
      let v = a - center
      let turn = t / fmax(v.len(), 1.0e-12)
      let (s, c) = @det.sin_cos(turn)
      // Rodrigues.
      let v = v.scale(c) + k.cross(v).scale(s) + k.scale(k.dot(v) * (1.0 - c))
      (
        center + v,
        k.cross(v).normalized().unwrap_or(@values.vec3(1.0, 0.0, 0.0)),
      )
    }
  }
}

///|
/// The least turn from unit direction `a` onto `b`, a half turn about `normal` (or a line
/// square to `a`) where they are opposite.
fn least_turn(
  a : @values.Vec3,
  b : @values.Vec3,
  normal : @values.Vec3,
) -> Placement {
  let zero = @values.vec3_zero
  let axis = a.cross(b)
  let (sin, cos) = (axis.len(), a.dot(b))
  if sin > 1.0e-12 {
    return Placement::rigid(zero, zero, axis, @det.atan2(sin, cos))
  }
  if cos >= 0.0 {
    return Placement::identity()
  }
  let k = [normal, @values.vec3_z, @values.vec3(1.0, 0.0, 0.0)]
    .iter()
    .find_first(k => k.cross(a).len() > 0.5)
    .unwrap_or(@values.vec3(0.0, 1.0, 0.0))
  Placement::rigid(zero, zero, k, @values.TAU / 2.0)
}

///|
/// Where the path is `d` along, kept to its ends, and how it has turned to get there.
fn path_station(
  legs : Array[Leg],
  d : Double,
  normal : @values.Vec3,
) -> (@values.Vec3, Placement) {
  let zero = @values.vec3_zero
  let mut turned = Placement::identity()
  let mut left = fmax(d, 0.0)
  let mut came : @values.Vec3? = None
  for i, leg in legs {
    let l = leg.length()
    let last = left <= l + 1.0e-9 || i + 1 == legs.length()
    if l <= 1.0e-9 {
      if last {
        return (leg.at(l).0, turned)
      }
      left -= l
      continue
    }
    if came is Some(t) {
      turned = least_turn(t, leg.at(0.0).1, normal).times(turned)
    }
    let along = if last { fmin(left, l) } else { l }
    if leg is Round(a~, center~, axis~, ..) {
      let turn = along / fmax((a - center).len(), 1.0e-12)
      turned = Placement::rigid(zero, zero, axis, turn).times(turned)
    }
    let (p, t) = leg.at(along)
    if last {
      return (p, turned)
    }
    came = Some(t)
    left -= l
  }
  (zero, turned)
}

///|
/// The path's direction `d` along.
fn path_tangent(legs : Array[Leg], d : Double) -> @values.Vec3 {
  let mut left = fmax(d, 0.0)
  for i, leg in legs {
    let l = leg.length()
    if left <= l + 1.0e-9 || i + 1 == legs.length() {
      return leg.at(fmin(left, l)).1
    }
    left -= l
  }
  @values.vec3(1.0, 0.0, 0.0)
}

///|
/// Points tried along each stretch for the one nearest a point.
const CROSSING_SAMPLES : Int32 = 32

///|
/// How far along the path the point nearest `q` is; `None` where two places are as near.
fn nearest_along(
  legs : Array[Leg],
  q : @values.Vec3,
  total : Double,
  closed : Bool,
) -> Double? {
  let found : Array[(Double, Double)] = []
  let mut before = 0.0
  for leg in legs {
    let len = leg.length()
    let dist = (f : Double) => (leg.at(f * len).0 - q).len()
    let n = CROSSING_SAMPLES.to_double()
    let mut best = 0
    let mut least = dist(0.0)
    for i in 1..<=CROSSING_SAMPLES {
      let d = dist(i.to_double() / n)
      if d < least {
        least = d
        best = i
      }
    }
    // Another dip of the same stretch: far samples as near as the best.
    for i in 0..<=CROSSING_SAMPLES {
      if (i - best).abs() > 1 && dist(i.to_double() / n) <= least + 1.0e-9 {
        found.push((dist(i.to_double() / n), before + i.to_double() / n * len))
      }
    }
    let mut lo = fmax(best.to_double() - 1.0, 0.0) / n
    let mut hi = fmin(best.to_double() + 1.0, n) / n
    for _ in 0..<60 {
      let (a, b) = (lo + (hi - lo) / 3.0, hi - (hi - lo) / 3.0)
      if dist(a) < dist(b) {
        hi = b
      } else {
        lo = a
      }
    }
    let f = 0.5 * (lo + hi)
    found.push((dist(f), before + f * len))
    before += len
  }
  let mut best : (Double, Double)? = None
  for one in found {
    if best is Some(b) && b.0 <= one.0 {
      continue
    }
    best = Some(one)
  }
  guard best is Some((d, at)) && @values.is_finite(d + at) else { return None }
  for one in found {
    let gap = (one.1 - at).abs()
    let apart = gap > 1.0e-5 && !(closed && total - gap <= 1.0e-5)
    if apart && one.0 <= d + 1.0e-7 {
      return None
    }
  }
  Some(at)
}

///|
/// `d` brought into the length of a closed path.
fn wrap_along(d : Double, total : Double) -> Double {
  if !(total > 1.0e-12) || !@values.is_finite(d) {
    return d
  }
  let x = d % total
  if x < 0.0 {
    x + total
  } else {
    x
  }
}

///|
/// The placement from the path's frame `from` at `p` to its frame `to` at `q`.
fn frame_to_frame(
  p : @values.Vec3,
  from : Placement,
  q : @values.Vec3,
  to : Placement,
) -> Placement {
  // The frames are turns, so the inverse is the transpose.
  let back = Placement::identity()
  for c in 0..<3 {
    for r in 0..<3 {
      back.columns[c][r] = from.columns[r][c]
    }
  }
  let m = to.times(back)
  let moved = q - m.vector(p)
  m.columns[3] = [moved.x, moved.y, moved.z, 1.0]
  m
}

///|
/// The box of a body, exact: flat, cylindrical and conical faces reach furthest on their
/// edges, straight or round. `None` for any other body but a whole ball.
fn tight_box(brep : @brep.Brep) -> Box? {
  let inf = @double.infinity
  let mut lo = @values.vec3(inf, inf, inf)
  let mut hi = @values.vec3(-inf, -inf, -inf)
  let add = (p : @values.Vec3) => {
    lo = @values.vec3(fmin(lo.x, p.x), fmin(lo.y, p.y), fmin(lo.z, p.z))
    hi = @values.vec3(fmax(hi.x, p.x), fmax(hi.y, p.y), fmax(hi.z, p.z))
  }
  let round = (
    f : @brep.Frame,
    a : Double,
    b : Double,
    interval : (Double, Double),
  ) => {
    let (t0, t1) = if interval.0 <= interval.1 {
      interval
    } else {
      (interval.1, interval.0)
    }
    let on = (t : Double) => {
      f.origin +
      f.x_axis.scale(a * @det.cos(t)) +
      f.y_axis.scale(b * @det.sin(t))
    }
    add(on(t0))
    add(on(t1))
    for
      pair in [
        (f.x_axis.x, f.y_axis.x),
        (f.x_axis.y, f.y_axis.y),
        (f.x_axis.z, f.y_axis.z),
      ] {
      let top = @det.atan2(b * pair.1, a * pair.0)
      for t in [top, top + @values.TAU / 2.0] {
        let t = t0 + wrap_along(t - t0, @values.TAU)
        if t <= t1 {
          add(on(t))
        }
      }
    }
  }
  if brep.faces.is_empty() {
    return None
  }
  let ball = brep.faces.get(0)
  if ball is Some({ surface: Sphere(frame~, radius~), .. }) {
    let whole = brep.faces.all(g => {
      g.surface is Sphere(frame=other, radius=r) &&
      r == radius &&
      (other.origin - frame.origin).len() == 0.0
    })
    if !whole {
      return None
    }
    let r = @values.vec3(radius, radius, radius)
    add(frame.origin - r)
    add(frame.origin + r)
    return Some({ lo, hi, })
  }
  if !brep.faces.all(g => g.surface is (Plane(..) | Cylinder(..) | Cone(..))) {
    return None
  }
  for v in brep.vertices {
    add(v.point)
  }
  for e in brep.edges {
    match e.curve {
      Line(..) => ()
      Circle(frame~, radius~) => round(frame, radius, radius, e.interval)
      Ellipse(frame~, radii~) => round(frame, radii.0, radii.1, e.interval)
      _ => return None
    }
  }
  if lo.x <= hi.x {
    Some({ lo, hi, })
  } else {
    None
  }
}

///|
/// Where what pattern `f` copies sits, `None` where it has no place of its own (a fillet).
fn Run::path_seed(
  self : Run,
  f : Feature,
  normal : @values.Vec3,
) -> @values.Vec3? raise Failure {
  let unknown = "a pattern along a path from where such a shape is"
  let bodies = f.names("bodies")
  if !bodies.is_empty() {
    let mut sum = @values.vec3_zero
    let mut n = 0.0
    for one in self.copied(f, bodies, said=false) {
      guard one is Some(one) else { continue }
      let shape = match one.from {
        Some(from) => one.body.shape.carried(from, one.body.shape.faces)
        None => one.body.shape
      }
      guard one.body.not_final.is_empty() &&
        shape.brep.bind(tight_box) is Some(box) else {
        raise NotCovered(unknown)
      }
      sum = sum + (box.lo + box.hi).scale(0.5)
      n += 1.0
    }
    return if n > 0.0 { Some(sum.scale(1.0 / n)) } else { None }
  }
  let within = self.document.index.get(f.id).unwrap_or(self.at)
  let points : Array[@values.Vec3] = []
  for source in self.copied_features(f) {
    if source.suppressed || source.kind is ("fillet" | "chamfer") {
      continue
    }
    guard self.document.index.get(source.id) is Some(at) &&
      source.component == f.component else {
      raise NotCovered(unknown)
    }
    let carried = self.motion_after(source, at, within)
    let own = match self.sources.get(source.id) {
      Some(Hole(hole)) => hole.spots.map(s => s.0)
      Some(Tools(tools, _, _, _)) => {
        // A tool that ends at the model is as long as the model is now, which leaves its
        // place along the path as it is only where it runs square to the path's plane.
        let ends = match source.fields.get("extent") {
          Some(Object(e)) =>
            is_on(e, "through_all") ||
            is_on(e, "through_all2") ||
            field(e, "to") is Some(_) ||
            field(e, "to2") is Some(_)
          _ => false
        }
        if ends {
          let square = field(source.fields, "taper") is None &&
            whole(source.fields.get("sketch")) is Some(id) &&
            self.sketch_for(f, id).plane.normal().cross(normal).len() <= 1.0e-12
          if !square {
            raise NotCovered(unknown)
          }
        }
        let corners = []
        let mut all : Box? = None
        for tool in tools {
          guard tight_box(tool.brep) is Some(box) else {
            raise NotCovered(unknown)
          }
          all = Some(
            match all {
              Some(b) =>
                {
                  lo: @values.vec3(
                    fmin(b.lo.x, box.lo.x),
                    fmin(b.lo.y, box.lo.y),
                    fmin(b.lo.z, box.lo.z),
                  ),
                  hi: @values.vec3(
                    fmax(b.hi.x, box.hi.x),
                    fmax(b.hi.y, box.hi.y),
                    fmax(b.hi.z, box.hi.z),
                  ),
                }
              None => box
            },
          )
        }
        if all is Some(b) {
          for x in [b.lo.x, b.hi.x] {
            for y in [b.lo.y, b.hi.y] {
              for z in [b.lo.z, b.hi.z] {
                corners.push(@values.vec3(x, y, z))
              }
            }
          }
        }
        corners
      }
      _ => raise NotCovered(unknown)
    }
    for p in own {
      points.push(
        match carried {
          Some(c) => c.point(p)
          None => p
        },
      )
    }
  }
  guard points.get(0) is Some(first) else { return None }
  let mut lo = first
  let mut hi = first
  for p in points {
    lo = @values.vec3(fmin(lo.x, p.x), fmin(lo.y, p.y), fmin(lo.z, p.z))
    hi = @values.vec3(fmax(hi.x, p.x), fmax(hi.y, p.y), fmax(hi.z, p.z))
  }
  Some((lo + hi).scale(0.5))
}

///|
/// The places along a path of pattern `f`'s copies, the original left out.
fn Run::path_places(
  self : Run,
  f : Feature,
  p : Map[String, Json],
) -> Array[Placement] raise Failure {
  if field(p, "path_body") is Some(_) || !list_in(p, "path_edges").is_empty() {
    raise NotCovered("a pattern along the edges of a body")
  }
  if is_on(p, "straight_spacing") {
    raise NotCovered("a pattern spaced straight from copy to copy")
  }
  for name, value in p {
    if !path_fields.contains(name) && !(value is (Null | False | Array([]))) {
      raise NotCovered("a pattern along a path with `\{name}`")
    }
  }
  let n = self.count_in(p, "count")
  let d = self.value_of(p, "spacing", Length)
  guard whole(p.get("path_sketch")) is Some(sketch) else {
    raise Invalid("damaged design: `path_sketch` is not a sketch")
  }
  let ss = self.sketch_for(f, sketch)
  let curves = list_in(p, "path").map(e => {
    guard e is String(id) else {
      raise Failure::Invalid("damaged design: `path` is not a list of curves")
    }
    path_curve(ss, id, round=true)
  })
  // No start given: as drawn.
  let nan = @double.not_a_number
  let pieces = @dress.chain_path(curves, @values.vec3(nan, nan, nan)) catch {
    e => raise dress_failure(e, "the pattern's path:")
  }
  let mut legs = pieces.map(piece => Leg::of(piece))
  if is_on(p, "flip") {
    legs = legs
      .rev()
      .map(leg => {
        match leg {
          Straight(a~, b~) => Leg::Straight(a=b, b=a)
          Round(center~, axis~, angle~, ..) =>
            Leg::Round(a=leg.at(leg.length()).0, center~, axis=-axis, angle~)
        }
      })
  }
  let normal = ss.plane.normal()
  let mut total = 0.0
  for leg in legs {
    total += leg.length()
  }
  let step = if !is_on(p, "extent") {
    d
  } else if n > 1 {
    d / (n - 1).to_double()
  } else {
    0.0
  }
  let gap = match (legs.get(0), legs.last()) {
    (Some(a), Some(b)) => (a.at(0.0).0 - b.at(b.length()).0).len()
    _ => @double.infinity
  }
  let tol = fmax(1.0e-4 * fmax(total, 1.0), 1.0e-6)
  let closed = total > tol && gap <= tol
  let given = if field(p, "start_fraction") is Some(_) {
    let f = self.value_of(p, "start_fraction", Unitless)
    if !(f >= 0.0 && f <= 1.0) {
      raise Invalid("the start point must be 0…1 of the path's length")
    }
    Some(f * total)
  } else if field(p, "start") is Some(_) {
    let s = self.value_of(p, "start", Length)
    if !@values.is_finite(s) ||
      s < -1.0e-6 ||
      s > total * (1.0 + 1.0e-5) + 1.0e-6 {
      raise Invalid(
        "the start point must lie on the path (0…\{fixed3(total)} mm)",
      )
    }
    Some(fmin(fmax(s, 0.0), total))
  } else {
    None
  }
  // Without a start point the copies are measured from where the original sits: always for
  // features, for bodies in the patterns that say so.
  let seed = if given is None &&
    (is_on(p, "from_seed") || f.names("bodies").is_empty()) {
    self.path_seed(f, normal)
  } else {
    None
  }
  let measured = seed is Some(_)
  let from = match (given, seed) {
    (Some(s), _) => s
    (None, Some(q)) => {
      guard nearest_along(legs, q, total, closed) is Some(at) else {
        raise NotCovered("a pattern along a path as near in two places")
      }
      at
    }
    _ => 0.0
  }
  let last = from + step * (n - 1).to_double()
  let length = fixed3(total)
  if !@values.is_finite(last) {
    raise Invalid(
      "the instances run past the end of the path (\{length} mm long)",
    )
  }
  if !closed && !measured {
    if last > total * (1.0 + 1.0e-5) + 1.0e-6 {
      raise Invalid(
        "the instances run past the end of the path (\{length} mm long)",
      )
    }
    if last < -1.0e-6 {
      raise Invalid(
        "the instances run past the start of the path (\{length} mm long)",
      )
    }
  }
  let station = (d : Double) => if closed { wrap_along(d, total) } else { d }
  let place = (d : Double) => {
    let end = fmin(fmax(d, 0.0), total)
    let (at, turned) = path_station(legs, end, normal)
    if measured && !closed && (d > total || d < 0.0) {
      // Past its ends the path goes on straight.
      (at + path_tangent(legs, end).scale(d - end), turned)
    } else {
      (at, turned)
    }
  }
  let from = station(from)
  let (p0, r0) = place(from)
  Array::makei(n - 1, i => {
    let at = station(from + step * (i + 1).to_double())
    let (pk, rk) = place(at)
    if !is_on(p, "orient") {
      Placement::translation(pk - p0)
    } else if is_on(p, "follow_frame") {
      frame_to_frame(p0, r0, pk, rk)
    } else {
      // An older pattern turns about the sketch's normal only.
      let (t0, tk) = (path_tangent(legs, from), path_tangent(legs, at))
      let turn = @det.atan2(t0.cross(tk).dot(normal), t0.dot(tk))
      Placement::rigid(pk - p0, p0, normal, turn)
    }
  })
}
