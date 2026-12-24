// Living Hinge: staggered slots through a flat plate, so that it bends. Ported from
// `crates/doc/src/eval_living_hinge.rs`; the plate's outline is `living_hinge_plate_outline` of
// `crates/feature-cell-grid/src/route.rs`. Where the slots go is `hinge_plan.mbt`'s.
//
// Outlines are united as prisms on them.

///|
/// The most slots one hinge cuts.
const MAX_CUT_SLOTS : Int32 = 500

///|
/// Past this many slots the feature says that the cut takes a while.
const SLOW_CUT_SLOTS : Int32 = 200

///|
/// Whether a surface that is not flat runs along `n`, as the wall of a prism does.
fn runs_along(surface : @brep.Surface, n : @values.Vec3) -> Bool {
  let along = (d : @values.Vec3) => {
    d.cross(n).len() <= 1.0e-9 * fmax(d.len(), 1.0e-9)
  }
  let ruled = (points : Array[Array[@values.Vec3]]) => {
    let straight = (rows : Array[Array[@values.Vec3]]) => {
      rows.all(row => {
        for k in 1..<row.length() {
          if !along(row[k] - row[k - 1]) {
            return false
          }
        }
        true
      })
    }
    guard points is [first, ..] && points.all(r => r.length() == first.length()) else {
      return false
    }
    straight(points) ||
    straight(Array::makei(first.length(), k => points.map(r => r[k])))
  }
  match surface {
    Cylinder(frame~, ..) => along(frame.x_axis.cross(frame.y_axis))
    Spline(points~, ..) => ruled(points)
    RationalSpline(homogeneous~, ..) =>
      ruled(
        homogeneous.map(row => {
          row.map(h => @values.vec3(h.x / h.w, h.y / h.w, h.z / h.w))
        }),
      )
    _ => false
  }
}

///|
/// The outline of a plate seen along the plane's normal, and whether it has faces that are neither
/// flat to the plane nor walls.
fn plate_outline(
  brep : @brep.Brep,
  plane : @values.Plane,
) -> (Array[@values.Region2], Bool) raise Failure {
  let n = plane.normal()
  let mut other = false
  let faces = []
  for i, face in Plate::of(brep).planes {
    match face {
      Some(own) => {
        let up = own.normal.dot(n)
        if up >= 1.0 - 1.0e-9 {
          faces.push(flat_region(brep, i, plane, curved=true))
        } else if up.abs() > 1.0e-9 && up > -(1.0 - 1.0e-9) {
          other = true
        }
      }
      None => if !runs_along(brep.faces[i].surface, n) { other = true }
    }
  }
  (faces, other)
}

///|
/// An edge from `a` to `b` of its parameter as curves of a plane: an ellipse as conics, a spline
/// by its spans.
fn flat_pieces(
  edge : @brep.Edge,
  a : Double,
  b : Double,
  flat : (@values.Vec3) -> @values.Vec2,
) -> Array[@values.Seg2] raise Failure {
  let refused = Failure::NotCovered("a flat face with an edge like this")
  let spline = fn(
    knots : Array[Double],
    points : Array[@geom.HPoint],
  ) -> Array[@values.Seg2] raise Failure {
    let degree = knots.length() - points.length() - 1
    guard degree >= 1 && points.length() > degree else { raise refused }
    let (lo, hi) = (fmin(a, b), fmax(a, b))
    let (first, last) = (knots[degree], knots[points.length()])
    if !(lo < hi && lo >= first - 1.0e-9 && hi <= last + 1.0e-9) {
      raise refused
    }
    let (lo, hi) = (fmax(lo, first), fmin(hi, last))
    let cuts = [first, last, lo, hi, ..knots.filter(k => k > first && k < last)]
    cuts.sort()
    cuts.dedup()
    let (whole, all) = @nurbs.insert_to_multiplicity(
      degree, knots, points, cuts, degree,
    ) catch {
      _ => raise refused
    }
    let out = []
    for k in 0..<(cuts.length() - 1) {
      if cuts[k] < lo || cuts[k + 1] > hi {
        continue
      }
      let first = whole.filter(u => u <= cuts[k]).length() - degree - 1
      let points = []
      let mut even = true
      for i in 0..<=degree {
        guard all.get(first + i) is Some(h) && h.w > 0.0 else { raise refused }
        even = even && (h.w - all[first].w).abs() <= 1.0e-12 * h.w
        points.push((flat(@values.vec3(h.x / h.w, h.y / h.w, h.z / h.w)), h.w))
      }
      out.push(
        match points {
          [(p, _), (q, _)] => @values.Seg2::Line(a=p, b=q)
          [(p, v), (q, w), (r, u)] if !even =>
            Conic(a=p, apex=q, b=r, w=w / (u * v).sqrt())
          _ if even => Bezier(points.map(p => p.0))
          _ => raise refused
        },
      )
    }
    out
  }
  let pieces : Array[@values.Seg2] = match edge.parameters() {
    Line(..) =>
      [Line(a=flat(curve_point(edge, a)), b=flat(curve_point(edge, b)))]
    Ellipse(frame~, radii~) => {
      let at = (t : Double, out : Double) => {
        let (s, c) = @det.sin_cos(t)
        flat(
          frame.origin +
          frame.x_axis.scale(radii.0 * c * out) +
          frame.y_axis.scale(radii.1 * s * out),
        )
      }
      let (lo, hi) = (fmin(a, b), fmax(a, b))
      let n = ((hi - lo) / (HALF_TURN / 2.0) - 1.0e-9).ceil().to_int()
      guard n >= 1 && n <= 8 else { raise refused }
      let step = (hi - lo) / n.to_double()
      let w = @det.cos(step / 2.0)
      Array::makei(n, k => {
        let t = lo + step * k.to_double()
        Conic(
          a=at(t, 1.0),
          apex=at(t + step / 2.0, 1.0 / w),
          b=at(t + step, 1.0),
          w~,
        )
      })
    }
    Spline(knots~, points~) =>
      spline(
        knots,
        points.map(p => ({ x: p.x, y: p.y, z: p.z, w: 1.0, } : @geom.HPoint)),
      )
    RationalSpline(knots~, homogeneous~) => spline(knots, homogeneous)
    _ => raise refused
  }
  if a <= b {
    return pieces
  }
  pieces.rev_in_place()
  pieces.map(seg => {
    match seg {
      Line(a~, b~) => @values.Seg2::Line(a=b, b=a)
      Conic(a~, apex~, b~, w~) => Conic(a=b, apex~, b=a, w~)
      Bezier(points) => Bezier(points.rev())
      other => other
    }
  })
}

///|
/// Regions of a plane that may overlap as the regions they cover together.
fn united_outline(
  plane : @values.Plane,
  regions : Array[@values.Region2],
) -> Array[@values.Region2] raise Failure {
  guard regions is [first, _, ..] else { return regions }
  let mut all = plate_prism(plane, first, 0.0, 1.0)
  for region in regions[1:] {
    let more = plate_prism(plane, region, 0.0, 1.0)
    guard boolean_brep(all, more, Join) is Some((whole, _)) else {
      raise NotCovered("the outline of these plates")
    }
    all = whole
  }
  plate_outline(all, plane).0
}

///|
/// The outline of the bodies a hinge cuts, as loops of the sketch (`plate`).
fn Run::hinge_plate(
  self : Run,
  f : Feature,
  plane : @values.Plane,
  scope : Array[Int32],
) -> Array[@values.Loop2] raise Failure {
  if scope.is_empty() {
    raise Invalid("a living hinge needs a plate to cut")
  }
  let here = self.document.component_transform(f.component)
  let named = !f.names("targets").is_empty() ||
    !f.names("participants").is_empty()
  let regions = []
  for i in scope {
    let body = self.bodies[i]
    let world = self.world(body)
    let shape = if !named || world == here {
      body.shape
    } else {
      guard here.inverse() is Some(back) else {
        raise Invalid("the component has a singular placement")
      }
      body.shape.at(back.times(world))
    }
    guard shape.brep is Some(brep) else {
      raise NotCovered("`\{body.name}`, which this step works on,")
    }
    let (own, other) = plate_outline(brep, plane)
    if own.is_empty() {
      raise Invalid(
        "\{body.name} has no flat face parallel to the sketch: a living hinge cuts a flat plate",
      )
    }
    if other {
      self.notes.push(
        "\{body.name} has faces that are neither flat nor square to the sketch (a chamfer, a round edge): its outline is read from its flat faces only",
      )
    }
    regions.append(own)
  }
  let loops = []
  for r in united_outline(plane, regions) {
    loops.push(r.outer)
    loops.append(r.holes)
  }
  loops
}

///|
fn Run::living_hinge_step(self : Run, f : Feature) -> Unit raise Failure {
  let (targets, scope) = self.field_scope(f, "cut")
  if scope.any(i => self.bodies[i].shape.metal is Some(_)) {
    raise Invalid("not supported yet: a living hinge cannot cut sheet metal")
  }
  let ss = self.profile_sketch(f)
  let field = self.field_loops(f, ss)
  let spec : HingeSpec = {
    slot_length: self.length_of(f, "slot_length"),
    bridge: self.length_of(f, "bridge"),
    row_spacing: self.length_of(f, "row_spacing"),
    slot_width: self.value_or(f, "slot_width", Length, 0.2),
    margin: self.value_or(f, "margin", Length, 0.0),
    clip: match f.text("clip", "run_out") {
      "run_out" => RunOut
      "shorten" => Shorten
      "whole" => Whole
      name => raise Invalid("damaged design: `\{name}` is no way to clip slots")
    },
  }
  let angle = self.value_or(f, "angle", Angle, 0.0)
  let anchor = match set_in(f.fields, "anchor") {
    Some(json) =>
      Some(@geom.PlaneGeom::to_local(ss.plane, self.point(Some(json))))
    None => None
  }
  let plate = self.hinge_plate(f, ss.plane, scope)
  let plan = spec.plan_loops(field, plate, angle, anchor)
  if spec.slot_length <= spec.bridge {
    self.notes.push(
      "the slots are no longer than the bridges: neighbouring rows do not overlap, so the plate will hardly bend",
    )
  }
  let count = plan.slots.length()
  if count == 0 {
    raise Invalid(
      "no slot fits in the area: use shorter slots, a smaller bridge or margin, or a larger area",
    )
  }
  if count > MAX_CUT_SLOTS {
    raise Invalid(
      "the hinge has \{count} slots, more than the \{MAX_CUT_SLOTS} a living hinge cuts into a body: use longer slots, a wider row spacing or a smaller area",
    )
  }
  if spec.clip != RunOut {
    let run_out = { ..spec, clip: HingeClip::RunOut, }
      .plan_loops(field, plate, angle, anchor)
      .count(RunOut)
    if run_out > 0 {
      self.notes.push(
        "the slots stop short of the plate's edge where \{run_out} would run out: the uncut strip there keeps the plate from bending; Run out cuts through it",
      )
    }
  }
  if count > SLOW_CUT_SLOTS {
    self.notes.push(
      "\{count} slots: cutting more than \{SLOW_CUT_SLOTS} takes a while",
    )
  }
  let names = scope.map(i => self.bodies[i].name)
  let reach = self.through_all(f, ss.plane, 0.0, names)
  within_reach([-reach, reach])
  let (s, c) = @det.sin_cos(angle)
  let frame : @values.Plane = {
    origin: ss.plane.origin,
    x: ss.plane.x.scale(c) + ss.plane.y.scale(s),
    y: ss.plane.y.scale(c) - ss.plane.x.scale(s),
  }
  let key = [
    "living_hinge",
    f.id.to_string(),
    plane_key(frame),
    bits(reach),
    bits(spec.slot_width),
    plan.left_out.to_string(),
    ..plan.slots.map(s => "\{s.row},\{bits(s.v)},\{bits(s.a0)},\{bits(s.a1)}"),
    Json::object(f.fields).stringify(),
  ].join("|")
  guard self.keep(key, () => {
      let tools = []
      for slot in plan.slots {
        tools.push(
          field_prism(frame, slot.region(spec.slot_width), -reach, reach),
        )
      }
      Tools([packed_cells(tools)])
    })
    is Tools(tools) else {
    return
  }
  self.apply(f, key, tools, "cut", targets)
}
