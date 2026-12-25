// New in this port, not ported: the end of a straight blend on a sphere, a cone or a cylinder
// that its edge runs through aslant. Each line of the blend, side by side with the edge, ends
// where it meets that wall. The original's engine (solidcore-ops/src/blend.rs over solidcore-blend)
// traces this curve with its surface intersector; here it is fitted to its closed form.

///|
/// Whether a wall is round and stands on neither of the strip's two faces.
fn Strip::across_wall(self : Strip, wall : @brep.Surface) -> Bool {
  match wall {
    Sphere(..) => true
    Cylinder(frame~, ..) => {
      let axis = frame.x_axis.cross(frame.y_axis)
      self.normals.0.cross(axis).len() >= 1.0e-9 &&
      self.normals.1.cross(axis).len() >= 1.0e-9
    }
    _ => false
  }
}

///|
/// The end of a straight strip at the vertex `v` on the round wall `face`.
fn Draft::end_across(
  self : Draft,
  strip : Strip,
  corners : Array[(Int32, Int32, Int32)],
  face : Int32,
  v : Int32,
) -> StripEnd raise DressError {
  let no = () => NotCovered(BESIDE_CURVED)
  guard strip.bent is None else { raise no() }
  let d = strip.d
  // the wall as the places where a square less another is 0: the way off its axis (or centre) and
  // its radius there. Of `p` and the direction `d`: the two's products
  let (center, axis, radius, slope) = match at(self.faces, face).surface {
    Sphere(frame~, radius~) => (frame.origin, None, radius, 0.0)
    Cylinder(frame~, radius~) =>
      (frame.origin, Some(frame.x_axis.cross(frame.y_axis)), radius, 0.0)
    Cone(frame~, radius_at_origin~, half_angle~) =>
      (
        frame.origin,
        Some(frame.x_axis.cross(frame.y_axis)),
        radius_at_origin,
        @det.sin(half_angle) / @det.cos(half_angle),
      )
    _ => raise no()
  }
  // (a s^2 + 2 b s + c = 0 where the line through `p` meets it, and the radius at `p`)
  let meets = (p : @values.Vec3) => {
    let r = p - center
    match axis {
      None => (1.0, r.dot(d), r.dot(r) - radius * radius, radius)
      Some(axis) => {
        let up = r.dot(axis)
        let rise = d.dot(axis)
        let wide = radius + slope * up
        (
          d.dot(d) - rise * rise * (1.0 + slope * slope),
          r.dot(d) - up * rise - slope * rise * wide,
          r.dot(r) - up * up - wide * wide,
          wide,
        )
      }
    }
  }
  let vertex = at(self.vertices, v).point
  let (_, b0, c0, wide0) = meets(vertex)
  // the edge runs through the wall, not along it
  guard wide0 > 1.0e-6 &&
    b0.abs() > 0.02 * wide0 &&
    c0.abs() < 1.0e-6 * wide0 * wide0 else {
    raise no()
  }
  let flat = 0
  let (_, into, back) = strip.side_values(0)
  let (_, down, deep) = strip.side_values(2)
  let under = (t : Double, h : Double) => {
    let q = vertex + into.scale(t) + down.scale(h)
    let (a, b, c, _) = meets(q)
    let inside = b * b - a * c
    // (where it leaves the wall sideways)
    guard b * b0 > 0.0 && inside > 1.0e-4 * b0 * b0 else { raise no() }
    let root = inside.sqrt()
    let s = -c / (b + (if b < 0.0 { -root } else { root }))
    guard meets(q + d.scale(s)).3 > 0.0 else { raise no() }
    vertex + into.scale(t) + d.scale(s)
  }
  self.on_the_edges_beside(
    strip,
    corners,
    face,
    v,
    (under(back, 0.0), under(0.0, deep) + down.scale(deep)),
  )
  let along = (t : Double, h : Double) => (under(t, h) - strip.start).dot(d)
  {
    how: Face(face~),
    normal: d,
    point: vertex,
    reach: (along(back, 0.0), (vertex - strip.start).dot(d), along(0.0, deep)),
    vertices: (-1, -1),
    edge: -1,
    outward: true,
    level: Some({
      flat,
      track: t => under(t, 0.0),
      under: Some(under),
      grazes: false,
      close: None,
    }),
  }
}

///|
/// Whether a refusal is one of `on_the_edges_beside`.
fn past_the_seam(why : String) -> Bool {
  why.contains("the chamfer's contact line leaves the face it runs along") ||
  why.contains("the blend runs off a face into the material")
}

///|
/// Whether the blend ends, at `ends` on its two faces, on the edges those have with the wall. A
/// blend that takes all there is of such an edge up to the wall's seam is refused by the original
/// as larger than the faces beside it, although the edge runs on past the seam.
fn Draft::on_the_edges_beside(
  self : Draft,
  strip : Strip,
  corners : Array[(Int32, Int32, Int32)],
  face : Int32,
  v : Int32,
  ends : (@values.Vec3, @values.Vec3),
) -> Unit raise DressError {
  // (what stands on the wall may part its seam in two)
  let seen : Array[Int32] = []
  let seams : Array[Int32] = []
  for l in at(self.faces, face).loops {
    for q in l {
      if seen.contains(q.edge) {
        seams.push(q.start(self))
        seams.push(q.end(self))
      }
      seen.push(q.edge)
    }
  }
  for c in corners {
    let place = if c.0 == strip.faces.0 {
      ends.0
    } else if c.0 == strip.faces.1 {
      ends.1
    } else {
      continue
    }
    let next = if c.1 == strip.edge { c.2 } else { c.1 }
    let e = at(self.edges, next)
    if e.distance_to(place) < 1.0e-5 {
      continue
    }
    let other = if e.ends.0 == v { e.ends.1 } else { e.ends.0 }
    guard seams.contains(other) else { raise NotCovered(BESIDE_CURVED) }
    // (some valleys it builds past the seam)
    guard !strip.concave else { raise too_large() }
    let p = at(self.edges, strip.edge).middle()
    let place = "(\{decimals(p.x, 3)}, \{decimals(p.y, 3)}, \{decimals(p.z, 3)})"
    match strip.cut {
      Flat(_, _) =>
        raise Refused(
          "the chamfer is larger than the faces beside its edges allow, at the edge at \{place}: the chamfer's contact line leaves the face it runs along",
        )
      Round(_) =>
        raise Refused(
          "the fillet is larger than the faces beside its edges allow, at the edge at \{place}: the blend runs off a face into the material",
        )
    }
  }
}

///|
/// By how much the volume may differ where such ends cut the body's own curves short, which lie
/// on their wall to 1e-6 mm.
fn Strip::slack_across(self : Strip) -> Double raise DressError {
  let mut slack = 0.0
  for e in self.ends {
    if e.level is Some({ under: Some(_), .. }) {
      slack += 1.0e-6 *
        (self.back.0 + self.back.1) *
        (at(self.ends, 1).reach.1 - at(self.ends, 0).reach.1).abs()
    }
  }
  slack
}
