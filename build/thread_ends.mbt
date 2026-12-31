// The chamfered ends of a thread (`tip_ends`, `TipEnd`, `tip_cones` of
// `crates/doc/src/eval_thread.rs`; `end_opening` of `crates/kernel-solidcore/src/topo.rs`;
// `RimCone` of `solidcore/crates/solidcore-blend/src/blend/rim_cone.rs`): each is a cut by a
// ring turned about the thread's axis.

///|
/// One chamfered end.
priv struct TipEnd {
  /// The middle of the end, and the way out of the part there.
  at : @values.Vec3
  out : @values.Vec3
  /// How far the wall goes on from the end.
  room : Double
  /// The radius of the chamfer's foot on the end's flat face.
  foot : Double
  major : Double
  minor : Double
  slope : Double
}

///|
/// The cone an end already runs out into.
priv struct EndOpening {
  rise : Double
  rim : Double
  slope : Double
  /// How far out the face around its rim is flat; `None` when that is no flat end.
  flat_to : Double?
}

///|
/// The ends a thread's `tip` names (`tip_ends`).
fn ThreadOn::tips(
  self : ThreadOn,
  ask : ThreadAsk,
) -> Array[TipEnd] raise Failure {
  let angle = ask.angle.unwrap_or(HALF_TURN / 4.0)
  if !(angle > HALF_TURN / 180.0 && angle < 89.0 * HALF_TURN / 180.0) {
    raise Invalid(
      "the chamfer's angle to the axis must be between 1° and 89°",
    )
  }
  let internal = self.wall.internal
  let major = self.thread.major
  let crest = if internal { major } else { major + 2.0 * self.shift }
  let g = self.groove
  let depth = match ask.depth {
    Some(d) => d
    None =>
      if !internal && self.thread.series.is_metric() {
        // ISO 4753: down to the root diameter of ISO 724.
        17.0 / 24.0 * self.thread.pitch * 3.0.sqrt() / 2.0
      } else {
        (g.root_r - g.crest_r).abs() * (17.0 / 15.0)
      }
  }
  if internal {
    if !(depth > 0.0) {
      raise Invalid("the chamfer's depth must be above 0 mm")
    }
  } else if !(depth > 0.0 && crest / 2.0 - depth > 1.0e-3) {
    raise Invalid(
      "the chamfer's depth must be between 0 and \{show_mm(crest / 2.0)} mm",
    )
  }
  let free = (side : Int32) => {
    (if side == 0 { self.ends.0 } else { self.ends.1 }) == FreeEnd
  }
  if ask.tip == "start" && !free(self.side) {
    raise Invalid(
      "the end the thread starts from is not a free end (material goes on past it, or the thread stops inside the face): chamfer it with `tip: both`, or start the thread from its free end",
    )
  }
  let out = []
  for side in [0, 1] {
    if !free(side) ||
      (ask.tip == "start" && side != self.side) ||
      (ask.tip == "end" && side == self.side) {
      continue
    }
    let at = if side == 0 { self.start } else { self.end }
    out.push(TipEnd::{
      at: self.wall.origin + self.wall.axis.scale(at),
      out: if side == 0 {
        -self.wall.axis
      } else {
        self.wall.axis
      },
      room: fmax(
        if side == 0 {
          self.wall.hi - at
        } else {
          at - self.wall.lo
        },
        0.0,
      ),
      foot: if internal {
        g.crest_r + depth
      } else {
        crest / 2.0 - depth
      },
      major: crest,
      minor: g.crest_r,
      slope: @det.tan(angle),
    })
  }
  if out.is_empty() {
    raise Invalid(
      if ask.tip == "end" {
        "the far end of the thread is not a free end: the thread stops inside the face or meets material beyond it"
      } else {
        "a chamfered tip needs a free end of the thread (one with no material past it)"
      },
    )
  }
  out
}

///|
/// The chamfer as a triangle turned about the axis: the wall's radius at the end, how far the
/// foot lies from it, and how deep the cone goes down the wall.
fn TipEnd::chamfer(
  self : TipEnd,
  radius : Double,
  internal : Bool,
  modelled : Bool,
) -> (Double, Double, Double)? {
  let gap = if internal {
    self.foot - (if modelled { fmax(radius, self.minor) } else { radius })
  } else {
    (if modelled { fmin(radius, self.major / 2.0) } else { radius }) - self.foot
  }
  if !(gap > 0.0) {
    return None
  }
  let depth = gap / self.slope
  let distance = depth * self.slope
  Some(
    (
      if internal {
        self.foot - distance
      } else {
        self.foot + distance
      },
      distance,
      depth,
    ),
  )
}

///|
/// How much of a turn an edge on a circle goes round, whatever its parameter is.
fn circle_span(
  edge : @brep.Edge,
  center : @values.Vec3,
) -> Double raise Failure {
  let (t0, t1) = edge.interval
  guard edge.nurbs is Some(_) else { return (t1 - t0).abs() }
  let at = (k : Int32) => {
    curve_motion(edge, t0 + (t1 - t0) * k.to_double() / 16.0).0 - center
  }
  let mut sum = 0.0
  for k in 0..<16 {
    let (a, b) = (at(k), at(k + 1))
    sum += @det.atan2(a.cross(b).len(), a.dot(b))
  }
  sum
}

///|
/// The cone the wall runs out into at this end (`end_opening`).
fn TipEnd::opening(
  self : TipEnd,
  brep : @brep.Brep,
  radius : Double,
  internal : Bool,
) -> EndOpening? raise Failure {
  let near = fmax(brep.tolerance, fmax(radius * 1.0e-4, 1.0e-6))
  let along = (p : @values.Vec3) => (p - self.at).dot(self.out)
  let on_axis = (p : @values.Vec3) => {
    (p - self.at - self.out.scale(along(p))).len() <= near
  }
  // The circles about the axis around a set of faces: how high, how wide, how much of a turn.
  let rings = (face : Int32) => {
    let found : Array[(Int32, Double, Double, Double)] = []
    for l in brep.faces[face].loops {
      guard l is Edges(edges~) else { continue }
      for u in edges {
        let edge = brep.edges[u.edge]
        if edge.curve is Circle(frame~, radius~) &&
          frame.x_axis.cross(frame.y_axis).cross(self.out).len() <= 1.0e-7 &&
          on_axis(frame.origin) &&
          !found.any(r => r.0 == u.edge) {
          found.push(
            (
              u.edge,
              along(frame.origin),
              radius,
              circle_span(edge, frame.origin),
            ),
          )
        }
      }
    }
    found
  }
  let cones : Array[(Int32, @values.Vec3)] = []
  for i, face in brep.faces {
    if analytic_of(face.surface) is Some(Pointed(apex, axis, _)) &&
      axis.cross(self.out).len() <= 1.0e-7 &&
      on_axis(apex) {
      cones.push((i, apex))
    }
  }
  let full = (rings : Array[(Int32, Double, Double, Double)], r : Double) => {
    let mut sum = 0.0
    let seen = []
    for ring in rings {
      if !seen.contains(ring.0) {
        seen.push(ring.0)
        sum += ring.3
      }
    }
    sum >= @values.TAU - 1.0e-6 - 4.0 * near / r
  }
  for cone in cones {
    let same = cones.filter(c => (along(c.1) - along(cone.1)).abs() <= near)
    let all = []
    for c in same {
      all.push_iter(rings(c.0).iter())
    }
    let here = all.filter(r => r.1.abs() <= near && (r.2 - radius).abs() <= near)
    guard full(here, radius) else { continue }
    let mut far = None
    for r in all {
      let opens = if internal {
        r.2 > radius + near
      } else {
        r.2 < radius - near
      }
      if r.1 > near && opens {
        far = Some((r.1, r.2))
      }
    }
    if far is None && !internal {
      // One that comes to a point.
      let tip = brep.vertices.iter().any(v => (v.point - cone.1).len() <= near)
      if tip && along(cone.1) > near {
        far = Some((along(cone.1), 0.0))
      }
    }
    guard far is Some((rise, rim)) else { continue }
    let outer = all.filter(r => {
      (r.1 - rise).abs() <= near && (r.2 - rim).abs() <= near
    })
    let mut flat_to = Some(@double.infinity)
    if outer.is_empty() || !full(outer, rim) {
      flat_to = None
    }
    let facing = BoneBody::of(brep)
    for ring in outer {
      let beside = used_faces(brep.edges[ring.0]).filter(g => {
        !same.any(c => c.0 == g)
      })
      match beside {
        [g] if facing.outward[g] is Some(n) && n.dot(self.out) > 1.0 - 1.0e-9 =>
          for r in rings(g) {
            if (r.1 - rise).abs() <= near && r.2 > rim + near {
              flat_to = flat_to.map(x => fmin(x, r.2))
            }
          }
        _ => flat_to = None
      }
    }
    return Some({ rise, rim, slope: (rim - radius).abs() / rise, flat_to, })
  }
  None
}

///|
/// The ring that cuts an end's cone: a triangle, an eighth larger than the chamfer in the air
/// around it (`RimCone::at_end`).
fn end_cone(
  brep : @brep.Brep,
  at : @values.Vec3,
  out : @values.Vec3,
  cone : (Double, Double, Double),
  internal : Bool,
  wall : Double,
) -> @brep.Brep raise Failure {
  let (r, d, depth) = cone
  let x = if out.x.abs() < 0.9 {
    @values.vec3(1.0, 0.0, 0.0)
  } else {
    @values.vec3(0.0, 1.0, 0.0)
  }
  // The flat face of the end, which the thread's end may be a hair off.
  let mut at = at
  let mut nearest = 0.5 * fmin(d, depth)
  let mut step = 0.0
  for face in brep.faces {
    if flat_side(face.surface) is Some((p, n)) && n.cross(out).len() <= 1.0e-9 {
      let off = (p - at).dot(out)
      if off.abs() <= nearest {
        nearest = off.abs()
        step = off
      }
    }
  }
  at = at + out.scale(step)
  let left = 0.5 * (wall - depth)
  let margin = if left > 2.0e-5 { fmin(0.125, left / depth) } else { 0.125 }
  let (m, up) = (margin * d, margin * depth)
  let s = if internal { 1.0 } else { -1.0 }
  let points = [
    @values.vec2(r - s * m, -(depth + up)),
    @values.vec2(r + s * (d + m), up),
    @values.vec2(r - s * m, up),
  ]
  if points.any(p => p.x <= 2.0e-5) {
    raise Invalid(
      "a chamfered end's radius, distance and depth must be positive",
    )
  }
  turned_ring(plastic_plane("thread", at, square_to(x, out), out), points)
}

///|
/// The unit direction of the part of `x` square to `axis`.
fn square_to(
  x : @values.Vec3,
  axis : @values.Vec3,
) -> @values.Vec3 raise Failure {
  guard (x - axis.scale(x.dot(axis))).normalized() is Some(u) else {
    raise Kernel("thread axis")
  }
  u
}

///|
fn turned_ring(
  plane : @values.Plane,
  points : Array[@values.Vec2],
) -> @brep.Brep raise Failure {
  let mut area = 0.0
  for i, p in points {
    let q = points[(i + 1) % points.length()]
    area += p.x * q.y - p.y * q.x
  }
  let points = if area < 0.0 { points.rev() } else { points }
  turned_region(
    plane,
    { outer: @values.Loop2::polygon(points), holes: [], },
    @values.TAU,
  )
}

///|
/// The ring an older design's thread cuts an end with (`tip_cones`), `None` where it takes
/// nothing.
fn TipEnd::ring(
  self : TipEnd,
  on : ThreadOn,
  radius : Double,
) -> @brep.Brep? raise Failure {
  let internal = on.wall.internal
  let e = 0.5 * on.thread.pitch
  let foot = self.foot
  if internal && foot <= radius {
    return None
  }
  let mut dr = on.groove.reach()
  let wall = if internal {
    dr = fmin(dr, 0.5 * radius)
    radius
  } else {
    fmax(radius, self.major / 2.0)
  }
  let high = if internal {
    (foot - radius) / self.slope
  } else {
    fmax(wall - foot, 0.0) / self.slope
  }
  if high < self.room {
    let most = 0.5 * (self.room - high) * self.slope
    if most > 1.0e-5 {
      dr = fmin(dr, most)
    }
  }
  let side = if internal { radius - dr } else { wall + dr }
  let points = [
    @values.vec2(foot, 0.0),
    @values.vec2(side, -(side - foot).abs() / self.slope),
    @values.vec2(side, e),
    @values.vec2(foot, e),
  ]
  let k = on.wall.axis
  let u = k.cross(
    if k.x.abs() < 0.9 {
      @values.vec3(1.0, 0.0, 0.0)
    } else {
      @values.vec3(0.0, 1.0, 0.0)
    },
  )
  let u = square_to(u, self.out)
  Some(turned_ring(plastic_plane("thread", self.at, u, self.out), points))
}

///|
/// The rings that chamfer a thread's ends, and what to say of an end left as it is
/// (`chamfer_ends`, `legacy_chamfer_ends`).
fn ThreadOn::end_rings(
  self : ThreadOn,
  brep : @brep.Brep,
  ask : ThreadAsk,
  radius : Double,
) -> (Array[@brep.Brep], String?) raise Failure {
  let internal = self.wall.internal
  let tips = self.tips(ask)
  let rings = []
  let mut kept = None
  for tip in tips {
    if !ask.cone_tip {
      if tip.ring(self, radius) is Some(ring) {
        rings.push(ring)
      }
      continue
    }
    let at_wall = {
      ..tip,
      at: self.wall.origin +
      self.wall.axis.scale(
        if tip.out.dot(self.wall.axis) < 0.0 {
          self.wall.lo
        } else {
          self.wall.hi
        },
      ),
    }
    match at_wall.opening(brep, self.wall.radius, internal) {
      None =>
        if tip.chamfer(radius, internal, ask.modeled) is Some(cone) {
          rings.push(end_cone(brep, tip.at, tip.out, cone, internal, tip.room))
        }
      Some(open) => {
        let moved = { ..tip, room: fmax(tip.room + open.rise, 0.0), }
        guard moved.chamfer(radius, internal, ask.modeled) is Some(cone) else {
          continue
        }
        let s = if internal { 1.0 } else { -1.0 }
        let wide = cone.0 + s * cone.1
        let own = (h : Double) => wide - s * tip.slope * (open.rise - h)
        let there = (h : Double) => {
          if h >= 0.0 {
            open.rim - s * open.slope * (open.rise - h)
          } else {
            radius
          }
        }
        let eps = 1.0e-6 * (1.0 + radius)
        let lowest = fmax(open.rise - cone.2, 0.0)
        let cuts = [open.rise, lowest].any(h => s * (own(h) - there(h)) > eps)
        // SolidCraft 0.70.0 takes no chamfer deeper than half of its own for the break of an edge:
        // it cuts another where the thread's wall starts. Its tests leave a noted thread's end
        // alone that is chamfered wider already.
        if 2.0 * open.rise > cone.2 {
          if cuts || ask.modeled {
            if tip.chamfer(radius, internal, ask.modeled) is Some(cone) {
              rings.push(
                end_cone(brep, tip.at, tip.out, cone, internal, tip.room),
              )
            }
          } else {
            kept = Some(
              "the \{self.spelled(ask)} thread's chamfer was not cut at an end that has a wider one already: SolidCraft 0.70 cuts it again behind that one",
            )
          }
          continue
        }
        if !cuts {
          continue
        }
        match open.flat_to {
          Some(reach) if !internal || wide + 0.25 * cone.1 <= reach =>
            rings.push(
              end_cone(
                brep,
                tip.at + tip.out.scale(open.rise),
                tip.out,
                cone,
                internal,
                moved.room,
              ),
            )
          _ =>
            kept = Some(
              "the \{self.spelled(ask)} thread's chamfer was not cut at an end that already opens into a cone whose outer rim is not on a flat end: that cone stays as the entry",
            )
        }
      }
    }
  }
  (rings, kept)
}

///|
/// The thread's name as the original keeps it: with its class and hand where they are written
/// in it.
fn ThreadOn::spelled(self : ThreadOn, ask : ThreadAsk) -> String {
  let given = ask.designation.map(text => {
    text
    .split(" ")
    .filter(w => !w.is_empty())
    .map(w => w.to_owned())
    .collect()
    .join(" ")
  })
  match given {
    Some(given) if !self.thread.series.is_metric() => given.to_upper()
    Some(given) if self.thread.starts > 1 => given
    _ => {
      let class = self.thread.class.map_or("", c => "-\{c}")
      let hand = if self.thread.left_hand { "-LH" } else { "" }
      "\{self.thread.designation}\{class}\{hand}"
    }
  }
}

///|
/// Cuts the chamfered ends of a thread that is only noted (`cut_tip`).
fn Run::cut_thread_ends(
  self : Run,
  f : Feature,
  on : ThreadOn,
  ask : ThreadAsk,
) -> Unit raise Failure {
  let body = self.bodies[on.body]
  guard body.shape.brep is Some(brep) else {
    raise NotCovered("`\{body.name}`, which this step works on,")
  }
  let (rings, kept) = on.end_rings(brep, ask, on.wall.radius)
  let mut shape = body.shape
  for k, ring in rings {
    shape = self.after_boolean(
      f,
      body.name,
      shape,
      {
        brep: ring,
        names: made_names(ring.faces.map(_ => []), f.id),
        key: "tip|\{f.id}|\{k}|\{ask.cone_tip}|\{on.key()}|\{ask.tip}|\{ask.angle.map_or("", bits)}|\{ask.depth.map_or("", bits)}",
        trace: None,
      },
      Cut,
    )
    if shape.brep is None {
      raise Invalid("the chamfer removed everything")
    }
  }
  if kept is Some(note) {
    self.notes.push(note)
  }
  if !rings.is_empty() {
    self.change(on.body, shape)
  }
}

///|
/// What tells a thread on its wall from any other.
fn ThreadOn::key(self : ThreadOn) -> String {
  let g = self.groove
  "\{vec_key(self.wall.origin)}|\{vec_key(self.wall.axis)}|\{bits(self.wall.radius)}|\{bits(self.start)}|\{bits(self.end)}|\{bits(self.cut_r)}|\{bits(g.crest_r)}|\{bits(g.root_r)}|\{bits(g.crest_flat)}|\{bits(g.pitch)}|\{bits(self.thread.major)}|\{self.starts}|\{self.left}|\{self.side}"
}
