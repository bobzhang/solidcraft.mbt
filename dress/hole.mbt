// Drilled holes. The tools (their order, frames, seam angles, run-on above the entry face and
// reach through the body) are ported from crates/doc/src/eval.rs (`hole_reach`,
// `hole_tools_reaching`, `hole_axis_size`); they are cut by this port's `boolean`.
// New here: how the start is found on the body's flat faces (`Draft::hole_start`), a compact
// form of the original's `hole_surface_start`.

///|
/// The shape of a hole below its opening.
#derive(Eq, @debug.Debug)
pub(all) enum HoleKind {
  Simple
  /// A drill point of this whole angle (radians) at the bottom of a blind hole.
  Drilled(tip_angle~ : Double)
  Counterbore(diameter~ : Double, depth~ : Double)
  Countersink(diameter~ : Double, angle~ : Double)
}

///|
#derive(Eq, @debug.Debug)
pub(all) struct HoleSpec {
  /// Where the hole's axis meets the face it is drilled in.
  position : @values.Vec3
  /// The drilling direction, into the material.
  direction : @values.Vec3
  diameter : Double
  /// `None` drills through all.
  depth : Double?
  kind : HoleKind
}

///|
/// As Rust's `{v:.6}` with trailing zeros and point dropped (`show_mm`).
fn show_mm(v : Double) -> String {
  guard v.is_finite() && v.abs() < 9.0e9 else { return v.to_string() }
  let n = @values.round_half_away(v.abs() * 1.0e6).to_int64()
  let whole = n / 1000000
  let sign = if v < 0.0 { "-" } else { "" }
  let digits = (n % 1000000).to_string().pad_start(6, '0')
  let digits = digits.trim_end(chars="0").to_owned()
  if digits == "" {
    "\{sign}\{whole}"
  } else {
    "\{sign}\{whole}.\{digits}"
  }
}

///|
/// Whether a point in a face's plane is in the outline of its outer loop, openings not taken off.
fn DFace::covers(self : DFace, uv : @values.Vec2) -> Bool raise DressError {
  match self.outlines() {
    [outer, ..] => inside_loops([outer], uv)
    [] => false
  }
}

///|
/// Where a hole placed at `p` starts, and whether it moved: at `p` when that is in the plane of
/// a flat face, inside its outer loop (over an opening too); else on the first flat face ahead;
/// else at `p`.
fn Draft::hole_start(
  self : Draft,
  p : @values.Vec3,
  dir : @values.Vec3,
) -> (@values.Vec3, Bool) raise DressError {
  let mut ahead : Double? = None
  for f in self.faces {
    guard f.surface is Plane(origin~, u_axis~, v_axis~) else { continue }
    let n = u_axis.cross(v_axis)
    let uv = (q : @values.Vec3) => {
      v2((q - origin).dot(u_axis), (q - origin).dot(v_axis))
    }
    let height = (p - origin).dot(n)
    if height.abs() <= 2.0 * self.tolerance {
      if f.covers(uv(p)) {
        return (p, false)
      }
      continue
    }
    let rate = dir.dot(n)
    if rate.abs() < 1.0e-9 {
      continue
    }
    let t = -height / rate
    let q = p + dir.scale(t)
    if t > 0.0 && inside_loops(f.outlines(), uv(q)) {
      ahead = Some(ahead.map_or(t, a => fmin(a, t)))
    }
  }
  match ahead {
    Some(t) => (p + dir.scale(t), true)
    None => (p, false)
  }
}

///|
/// Whether `p` is in the plane of a flat face, inside its outer loop: where `hole_start` stops
/// at once.
fn Draft::on_flat_face(self : Draft, p : @values.Vec3) -> Bool raise DressError {
  for f in self.faces {
    guard f.surface is Plane(origin~, u_axis~, v_axis~) else { continue }
    let r = p - origin
    let n = u_axis.cross(v_axis)
    if r.dot(n).abs() <= 2.0 * self.tolerance &&
      f.covers(v2(r.dot(u_axis), r.dot(v_axis))) {
      return true
    }
  }
  false
}

///|
/// How far `start` is from the nearest curved face the axis meets before it, so that a hole
/// entered through a curved face isn't taken for one started on the flat face behind it.
fn Draft::curved_entry(
  self : Draft,
  p : @values.Vec3,
  dir : @values.Vec3,
  reach : Double,
) -> Bool {
  self.faces.any(f => {
    guard f.surface is Cylinder(frame~, radius~) else {
      return !(f.surface is Plane(..))
    }
    let axis = frame.x_axis.cross(frame.y_axis)
    let flat = (a : @values.Vec3) => a - axis.scale(a.dot(axis))
    let d = flat(dir)
    let o = flat(p - frame.origin)
    let a = d.dot(d)
    if a < 1.0e-18 {
      return false
    }
    let b = o.dot(d)
    let c = o.dot(o) - radius * radius
    let disc = b * b - a * c
    if disc < 0.0 {
      return false
    }
    let first = (-b - disc.sqrt()) / a
    let last = (-b + disc.sqrt()) / a
    (first > -1.0e-3 && first < reach) || (last > -1.0e-3 && last < reach)
  })
}

///|
/// How far two lengths of a hole may differ, relative to their size, and still be the same.
const HOLE_ROUNDING = 1.0e-9

///|
/// Material of the body above the opening, in the run-on of the tools: the original then
/// shortens them or cuts that material out of them.
fn above_opening(
  body : @brep.Brep,
  p : @values.Vec3,
  plane : @values.Plane,
  dir : @values.Vec3,
  reach : Double,
  top : Double,
) -> Bool raise DressError {
  let probes = []
  for h in [top * 0.02, top * 0.5, top] {
    probes.push(p - dir.scale(h))
    for ring in [0.5, 1.0] {
      for k in 0..<16 {
        let a = 2.0 * PI * k.to_double() / 16.0
        probes.push(
          p -
          dir.scale(h) +
          plane.x.scale(reach * ring * @det.cos(a)) +
          plane.y.scale(reach * ring * @det.sin(a)),
        )
      }
    }
  }
  let inside = @boolean.contains(body, probes[:]) catch {
    e => raise NotCovered(e.message())
  }
  inside.contains(true)
}

///|
/// Every edge and vertex of the operand still there keeps the operand's tolerance.
fn Draft::keep_tolerances(
  self : Draft,
  operand : Draft,
) -> Unit raise DressError {
  let same = (a : @values.Vec3, b : @values.Vec3) => (a - b).len() <= 1.0e-9
  let was = self.vertices.map(v => {
    place_of(operand.vertices, w => same(v.point, w.point))
  })
  for i, v in self.vertices {
    if was[i] is Some(k) && operand.vertices.get(k) is Some(w) {
      self.vertices[i] = { ..v, tolerance: fmax(v.tolerance, w.tolerance), }
    }
  }
  for i, e in self.edges {
    guard was.get(e.ends.0) is Some(Some(a)) &&
      was.get(e.ends.1) is Some(Some(b)) else {
      continue
    }
    for w in operand.edges {
      if (w.ends == (a, b) || w.ends == (b, a)) && same(e.middle(), w.middle()) {
        self.edges[i] = { ..e, tolerance: fmax(e.tolerance, w.tolerance), }
        break
      }
    }
  }
}

///|
/// The body a tool has cut, with its new faces as the original has them: the floor before the
/// wall, and a whole wall's loop from its rim at the opening (at the exit of a through hole).
fn drilled_order(
  body : @brep.Brep,
  from : Array[FaceFrom],
  first : Int32,
  through : Bool,
  operand : Draft,
) -> Dressed raise DressError {
  let draft = Draft::hollow(body)
  draft.keep_tolerances(operand)
  let floors = []
  let walls = []
  let order = []
  for i, f in draft.faces {
    let from = at(from, i)
    let mut loops = f.loops
    if from is Hole(part~) && part >= first {
      if f.surface is Plane(..) {
        floors.push(i)
      } else {
        walls.push(i)
        if f.loops is [[_, _, _, _] as wall] {
          let ((_, _), (v0, v1)) = f.domain
          let want = if through { v0 } else { v1 }
          for k in 0..<4 {
            let q = at(wall, k)
            let e = at(draft.edges, q.edge)
            let (a, _) = pcurve_at(q.pcurve, e.interval.0)
            let (b, _) = pcurve_at(q.pcurve, e.interval.1)
            if e.ends.0 == e.ends.1 &&
              (a.y - want).abs() <= e.tolerance &&
              (b.y - want).abs() <= e.tolerance {
              loops = [rotated(wall, k)]
              break
            }
          }
        }
      }
    } else {
      order.push(i)
    }
    draft.faces[i] = { ..f, loops, from, }
  }
  order.append(floors)
  order.append(walls)
  draft.reordered(order).finish()
}

///|
/// The body with a hole drilled in it. `size` is that of the largest body the hole's axis
/// meets (its box's diagonal), this body's when left out: the original sizes the tools by it.
pub fn hole(
  body : @brep.Brep,
  spec : HoleSpec,
  size? : Double,
) -> Dressed raise DressError {
  let r = spec.diameter / 2.0
  guard r > 1.0e-6 else {
    raise Refused(
      "the hole diameter must be more than \{show_mm(2.0e-6)} mm, not \{2.0 * r} mm",
    )
  }
  guard r.is_finite() &&
    spec.position.x.is_finite() &&
    spec.position.y.is_finite() &&
    spec.position.z.is_finite() else {
    raise Refused("the hole's position and size must be finite")
  }
  let l = spec.direction.len()
  guard l > 1.0e-12 && l.is_finite() else { raise Refused("hole axis") }
  let dir = spec.direction.scale(1.0 / l)
  let bottom = match spec.depth {
    Some(d) => {
      guard d > 0.0 && d.is_finite() else {
        raise Refused("hole depth must be positive")
      }
      Some(-d)
    }
    None => None
  }
  let mut wide = r
  match spec.kind {
    Simple => ()
    Drilled(tip_angle~) =>
      if !tip_angle.is_finite() {
        raise Refused("the drill point's angle must be finite")
      }
    Countersink(diameter~, angle~) => {
      let rc = diameter / 2.0
      let least = 0.115
      guard angle > least * PI / 180.0 && angle / 2.0 < PI / 2.0 else {
        let degrees = @values.round_half_away(angle * 180.0 / PI * 1.0e6) /
          1.0e6
        raise Refused(
          "the countersink angle must be more than \{least}° and less than 180°, not \{degrees}°",
        )
      }
      guard rc.is_finite() && rc >= r - r * HOLE_ROUNDING else {
        raise Refused("the countersink must be at least as wide as the hole")
      }
      wide = fmax(rc, r)
    }
    Counterbore(diameter~, depth=dc) => {
      let rc = diameter / 2.0
      guard rc > r else {
        raise Refused(
          "the counterbore must be wider than the hole: its \{show_mm(2.0 * rc)} mm diameter is not wider than the hole's \{show_mm(2.0 * r)} mm",
        )
      }
      guard dc > 0.0 else {
        raise Refused(
          "the counterbore depth must be more than 0 mm, not \{show_mm(dc)} mm",
        )
      }
      if bottom is Some(b) && !(-dc > b) {
        raise Refused(
          "the counterbore must be shallower than the hole's \{show_mm(-b)} mm depth: its \{show_mm(dc)} mm depth reaches the end of it",
        )
      }
      wide = rc
    }
  }
  let draft = Draft::hollow(body)
  let size = match size {
    Some(s) => {
      guard s > 0.0 && s.is_finite() else {
        raise Refused("the size of the bodies must be positive")
      }
      s
    }
    None => {
      let (lo, hi) = bounds(draft)
      (hi - lo).len()
    }
  }
  let (start, moved) = draft.hole_start(spec.position, dir)
  // a point on a flat face has nothing curved between it and the start
  let curved = moved || !draft.on_flat_face(spec.position)
  if curved &&
    draft.curved_entry(
      spec.position,
      dir,
      (start - spec.position).len() + 1.0e-3,
    ) {
    raise NotCovered("a hole entered through a curved face")
  }
  guard @geom.plane_from_normal(start, -dir) is Some(plane) else {
    raise Refused("hole axis")
  }
  let run_on = fmax(size * 0.01, 0.1)
  // The original's tools start this far above the face, shortened or cut back where they would
  // take material of the body standing over it: from a flat face they take nothing above it
  // then, as tools that start on the face do.
  let top = if above_opening(body, start, plane, dir, wide, run_on) {
    0.0
  } else {
    run_on
  }
  let mut through = bottom is None
  let mut bottom = bottom.unwrap_or(-(size * 2.0 + 1.0))
  if !through {
    // a hole exactly as deep as the material is a through hole
    let eps = size * 1.0e-6
    let end = (h : Double) => start - dir.scale(bottom + h)
    let ends = @boolean.contains(body, [end(eps), end(-eps)][:]) catch {
      e => raise NotCovered(e.message())
    }
    if ends is [true, false] {
      let exit = end(0.0)
      guard @geom.plane_from_normal(exit, dir) is Some(beyond) else {
        raise Refused("hole axis")
      }
      if above_opening(body, exit, beyond, -dir, r, run_on) {
        raise NotCovered(
          "a hole exactly as deep as the body, with more behind it",
        )
      }
      bottom = bottom - run_on
      through = true
    }
  }
  let mut seam = 0.0
  let tool = (radius : Double, low : Double) => {
    seam += 0.613
    let disc : @values.Region2 = {
      outer: @values.Loop2::circle(@values.vec2_zero, radius, start=seam),
      holes: [],
    }
    @extrude.extrude_region(plane, disc, low, top).brep catch {
      Invalid(m) => raise Refused(m)
      Failed(m) => raise Broken(m)
    }
  }
  // A tool turned about the hole's axis: `profile` in (out from the axis, up from the face).
  let up = -dir
  let out = @geom.Vec3Geom::any_perp(up)
  let turned = (profile : Array[@values.Vec2]) => {
    @primitives.revolve_region(
      { origin: start, x: out, y: up, },
      { outer: @values.Loop2::polygon(profile), holes: [], },
      @values.vec2_zero,
      v2(0.0, 1.0),
      @values.TAU,
    ).brep catch {
      e => raise NotCovered(e.message())
    }
  }
  let mut most = PI * r * r * -bottom
  let tools = []
  match spec.kind {
    Counterbore(diameter~, depth=dc) => {
      let rc = diameter / 2.0
      tools.push((rc, tool(rc, -dc)))
      most += PI * (rc * rc - r * r) * dc
    }
    Countersink(diameter~, angle~) => {
      let rc = diameter / 2.0
      if rc > r + r * HOLE_ROUNDING {
        // the cone to just inside the bore, or to the hole's depth where that comes first
        let slope = @det.tan(angle / 2.0)
        let reach = (rc - r * 0.9) / slope
        let length = fmin(reach, -bottom)
        let last = rc - length * slope
        let profile = [v2(rc, 0.0), v2(last, -length), v2(0.0, -length)]
        profile.push(v2(0.0, top))
        if top > 0.0 {
          profile.push(v2(rc, top))
        }
        tools.push((rc, turned(profile)))
        most += PI * length / 3.0 * (rc * rc + rc * last + last * last)
        // the bore's circle starts where the cone's does
        let n = plane.x.cross(plane.y)
        seam = @det.atan2(n.dot(plane.x.cross(out)), plane.x.dot(out)) - 0.613
      }
    }
    _ => ()
  }
  match spec.kind {
    Drilled(tip_angle~) if !through &&
      tip_angle / 2.0 > 1.0e-3 &&
      tip_angle / 2.0 < PI / 2.0 => {
      let tip = r / @det.tan(tip_angle / 2.0)
      tools.push(
        (
          r,
          turned([
            v2(0.0, top),
            v2(r, top),
            v2(r, bottom),
            v2(0.0, bottom - tip),
          ]),
        ),
      )
      most += PI * r * r * tip / 3.0
    }
    _ => tools.push((r, tool(r, bottom)))
  }
  let mut solid = body
  let mut faces = draft.faces.map(f => f.from)
  let mut part = 0
  for made_tool in tools {
    let (radius, t) = made_tool
    let made = @boolean.boolean(solid, t, Difference) catch {
      e => raise NotCovered(e.message())
    }
    guard made.body is Some(next) else {
      raise NotCovered("a hole that leaves nothing of the body")
    }
    let from : Array[FaceFrom] = []
    let first = part
    for o in made.origins {
      match o.faces {
        [(0, i), ..] => from.push(at(faces, i))
        [(1, i), ..] => {
          from.push(Hole(part=first + i))
          part = part.max(first + i + 1)
        }
        _ => raise Broken("a face of no origin")
      }
    }
    guard from.length() == next.faces.length() else {
      raise Broken("faces of no origin")
    }
    let next = drilled_order(next, from, first, through && radius == r, draft)
    faces = next.faces
    solid = next.body
  }
  // What is taken off is no more than the tools below the opening.
  let (before, _) = draft.measure()
  let (after, _) = Draft::reading(solid).measure()
  let gone = before - after
  guard gone >= -1.0e-9 * before && gone <= most + 1.0e-9 * before else {
    raise Broken("a hole of \{gone} mm³")
  }
  { body: solid, faces, warning: "", }
}
