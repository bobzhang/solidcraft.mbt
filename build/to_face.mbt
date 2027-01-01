// Extrudes that end on a slanted or a round face. Ported from `object_face`, `face_at`,
// `nearest_object_face`, `height_at`, `curved_face`, `trim_to_face` and `trim_to_extended_face` of
// `crates/doc/src/eval.rs`, and `face_split_if_on_face`, `face_split_extended` and
// `split_at_facing_side` of `crates/kernel-solidcore/src/splitface.rs`.
//
// A tool is run past the face's body and cut at the face's plane or cylinder. Done are faces the
// whole profile lies over and faces carried on past their edges (Extend the To face); a tool cut
// back to the rest of the body, offsets from such a face, tapers, second sides and starts on
// such a face are refused.

///|
/// The slanted or round face an extrude ends on.
priv struct EndFace {
  body : Int32
  face : Int32
  /// Its body seen from the extrude's component.
  brep : @brep.Brep
  at : @values.Vec3
  extended : Bool
  /// What tells it from others, for keys.
  key : String
}

///|
/// The face a point without a name picks (`face_at`): of each body the nearest one, where it is no
/// farther than a twentieth of the body's size, a face square to the extrusion before others as
/// near; of these the nearest. `None` where that can't be told.
fn Run::nearest_pick(
  self : Run,
  p : @values.Vec3,
  back : Placement,
  n : @values.Vec3,
) -> (Int32, Int32)?? raise Failure {
  let picks : Array[(Double, Int32, Int32?)] = []
  for b, body in self.bodies {
    guard body.shape.brep is Some(brep) else {
      raise NotCovered("an extrude to a body not rebuilt")
    }
    let by = back.times(self.world(body))
    guard by.inverse() is Some(to_body) else {
      raise Invalid("the component has a singular placement")
    }
    let size = exact_size(brep)
    let far = face_distances(brep, to_body.point(p))
    let near = far.fold(init=@double.infinity, fmin)
    if near > size * 0.05 + 1.0e-6 {
      continue
    }
    let tie = fmax(size * 1.0e-9, 1.0e-7)
    let alike = []
    for i, d in far {
      if d <= near + tie {
        alike.push(i)
      }
    }
    let square = alike.filter(i => {
      flat_side(brep.faces[i].surface) is Some((_, m)) &&
      by.vector(m).cross(n).len() < 1.0e-6 * by.vector(m).len()
    })
    picks.push(
      match (alike, square) {
        ([one], _) | (_, [one]) => (near, b, Some(one))
        _ => (near, b, None)
      },
    )
  }
  let mut best : (Double, Int32, Int32?)? = None
  for pick in picks {
    match best {
      Some(old) if pick.0 >= old.0 => ()
      _ => best = Some(pick)
    }
  }
  match best {
    None => Some(None)
    // Two bodies that touch at the point: which is nearer is a matter of rounding.
    Some(best) if picks.any(x => {
        x.1 != best.1 && x.0 - best.0 <= 1.0e-10 && x.0 > 1.0e-9
      }) => None
    Some((_, b, Some(i))) => Some(Some((b, i)))
    Some(_) => None
  }
}

///|
/// The slanted or round face the extrude ends on; `None` when its end is a level.
fn Run::end_face(
  self : Run,
  f : Feature,
  extent : Extent,
  plane : @values.Plane,
) -> EndFace? raise Failure {
  guard extent.to is Some(object) else { return None }
  let n = plane.normal()
  let here = self.document.component_transform(f.component)
  guard here.inverse() is Some(back) else {
    raise Invalid("the component has a singular placement")
  }
  let name = f.names("face_names").get(object.name).unwrap_or("")
  let (body, face) = if name == "" {
    guard self.nearest_pick(object.point, back, n) is Some(Some(hit)) else {
      return None
    }
    hit
  } else {
    let found = []
    for b, body in self.bodies {
      guard EdgeTable::of(body.shape) is Some(table) else { return None }
      let p = into_body(back.times(self.world(body)), object.point)
      if table.only_side(name, p) is Some(only) {
        for i in only {
          found.push((b, i))
        }
        continue
      }
      for i in 0..<table.brep.faces.length() {
        if table.level(i, name) is Some(l) {
          if !l.exactly() {
            return None
          }
          found.push((b, i))
        }
      }
    }
    // `object_level` says what else is wrong.
    guard found is [hit] else { return None }
    hit
  }
  guard self.bodies[body].shape.brep is Some(brep) else { return None }
  let by = back.times(self.world(self.bodies[body]))
  if flat_side(brep.faces[face].surface) is Some((_, m)) {
    let m = by.vector(m)
    if m.cross(n).len() < 1.0e-9 * m.len() {
      return None
    }
  }
  if !by.is_identity() {
    raise NotCovered("an extrude to a slanted or round face of a placed body")
  }
  let fields = match f.fields.get("extent") {
    Some(Object(fields)) => fields
    _ => Map([])
  }
  // On an edge the pick may stand for its own level or for the face beyond.
  let reach = fmax(exact_size(brep) * 1.0e-3, 1.0e-3)
  for i, d in face_distances(brep, object.point) {
    if i != face && d <= reach {
      raise NotCovered(
        "an extrude to a slanted or round face picked on its edge",
      )
    }
  }
  Some({
    body,
    face,
    brep,
    at: object.point,
    extended: is_on(fields, "extend_to_face"),
    key: "to|\{self.bodies[body].shape.revision}|\{face}|\{vec_key(object.point)}|\{is_on(fields, "extend_to_face")}",
  })
}

///|
/// Where the line through `p` along `n` meets a plane or a cylinder, as distances from `p`; for
/// a cylinder it passes by, none.
fn surface_levels(
  surface : @brep.Surface,
  p : @values.Vec3,
  n : @values.Vec3,
) -> Array[Double] {
  if flat_side(surface) is Some((origin, m)) {
    let across = m.dot(n)
    if across.abs() <= 1.0e-6 * m.len() {
      return []
    }
    return [(origin - p).dot(m) / across]
  }
  guard surface is Cylinder(frame~, radius~) else { return [] }
  let axis = frame.x_axis.cross(frame.y_axis)
  let off = p - frame.origin
  let q = off - axis.scale(off.dot(axis))
  let w = n - axis.scale(n.dot(axis))
  let a = w.dot(w)
  if a <= 1.0e-12 {
    return []
  }
  let half = q.dot(w)
  let disc = half * half - a * (q.dot(q) - radius * radius)
  if disc < 0.0 {
    return []
  }
  let root = disc.sqrt()
  [(-half - root) / a, (-half + root) / a]
}

///|
/// The span of a tool that ends on `end`, from the start `off` to past the face's body, and
/// which way it runs.
fn Run::span_to(
  self : Run,
  end : EndFace,
  extent : Extent,
  regions : Array[@values.Region2],
  plane : @values.Plane,
) -> (Double, Double) raise Failure {
  let surface = end.brep.faces[end.face].surface
  let n = plane.normal()
  if !(surface is Cylinder(..)) && flat_side(surface) is None {
    raise NotCovered("an extrude to a face that is neither flat nor a cylinder")
  }
  let zero = (e : String?, kind : @expr.Kind) => {
    match e {
      Some(e) => self.document.val(e, kind).abs() <= 1.0e-9
      None => true
    }
  }
  if !zero(end_offset(extent), Length) {
    raise NotCovered("an extrude that stops off a slanted or round face")
  }
  if !zero(extent.taper, Angle) || !zero(extent.taper2, Angle) {
    raise NotCovered("a tapered extrude to a slanted or round face")
  }
  if extent.distance2 is Some(_) ||
    extent.to2 is Some(_) ||
    extent.through_all2 ||
    extent.through_all ||
    extent.from is Some(_) {
    raise NotCovered("an extrude between two ends to a slanted or round face")
  }
  let off = match extent.start_offset {
    Some(e) => self.document.val(e, Length)
    None => 0.0
  }
  // A face that runs along the extrusion never ends it.
  let along = match surface {
    Cylinder(frame~, ..) =>
      frame.x_axis.cross(frame.y_axis).cross(n).len() < 1.0e-6
    _ => flat_side(surface) is Some((_, m)) && m.dot(n).abs() < 1.0e-6 * m.len()
  }
  if along {
    raise NotCovered("an extrude to a face that runs along it")
  }
  let outline = []
  for r in regions {
    for s in r.outer.segs {
      outline.append(@geom.seg_polyline(s, 1.0e-2))
    }
  }
  if outline.is_empty() {
    raise Invalid("the sketch has no profile")
  }
  let mut sum = @values.vec2(0.0, 0.0)
  for p in outline {
    sum = sum + p
  }
  let centre = plane.to_world(sum.scale(1.0 / outline.length().to_double()))
  let level = (q : @values.Vec3) => (q - plane.origin).dot(n)
  // Where the line through the middle meets the face, nearest the pick's level.
  let pick = level(end.at)
  let mut h = pick
  let mut near = @double.infinity
  let tight = fmax(end.brep.tolerance, 1.0e-6)
  for t in surface_levels(surface, centre, n) {
    let q = centre + n.scale(t)
    if face_distances(end.brep, q)[end.face] <= tight &&
      (level(q) - pick).abs() < near {
      near = (level(q) - pick).abs()
      h = level(q)
    }
  }
  if (h - off).abs() < 1.0e-9 {
    raise Invalid("the To object is where the extrude starts")
  }
  let up = h > off
  // Past the body, and past the face's surface over the whole profile.
  let ends = []
  let box = finite_box(end.brep)
  for x in [box.lo.x, box.hi.x] {
    for y in [box.lo.y, box.hi.y] {
      for z in [box.lo.z, box.hi.z] {
        ends.push(level(@values.vec3(x, y, z)))
      }
    }
  }
  for p in outline {
    for t in surface_levels(surface, plane.to_world(p), n) {
      ends.push(t)
    }
  }
  let margin = exact_size(end.brep) * 0.05 + 1.0
  let far = if up {
    ends.fold(init=h, fmax) + margin
  } else {
    ends.fold(init=h, fmin) - margin
  }
  within_reach(if up { [off, far] } else { [far, off] })
  (off, far)
}

///|
fn end_offset(extent : Extent) -> String? {
  match extent.to {
    Some(object) => object.offset
    None => None
  }
}

///|
/// The solids behind the face's surface that a tool within `box` is cut at: each with whether the
/// tool is cut by it, or keeps what is in it.
fn EndFace::cutters(
  self : EndFace,
  box : Box,
  travel : @values.Vec3,
) -> Array[(@brep.Brep, BooleanKind)] raise Failure {
  let middle = (box.lo + box.hi).scale(0.5)
  let surface = self.brep.faces[self.face].surface
  if flat_side(surface) is Some((origin, m)) {
    let m = if m.dot(travel) < 0.0 { -m } else { m }
    guard m.normalized() is Some(m) else { raise Invalid("degenerate face") }
    let foot = middle - m.scale((middle - origin).dot(m))
    guard plane_from_normal(foot, m) is Some(plane) else {
      raise Invalid("degenerate face")
    }
    let reach = 2.0 * (box.size() + (middle - foot).len()) + 1.0
    let square : @values.Region2 = {
      outer: @values.Loop2::polygon([
        @values.vec2(-reach, -reach),
        @values.vec2(reach, -reach),
        @values.vec2(reach, reach),
        @values.vec2(-reach, reach),
      ]),
      holes: [],
    }
    return [(solid_over(plane, square, 0.0, reach), Cut)]
  }
  guard surface is Cylinder(frame~, radius~) else {
    raise NotCovered("an extrude to a face that is neither flat nor a cylinder")
  }
  let axis = frame.x_axis.cross(frame.y_axis)
  let along = (middle - frame.origin).dot(axis)
  let half = box.size() + radius
  if self.extended {
    let base = frame.origin + axis.scale(along - half)
    let whole = @primitives.make_cylinder(base, axis, radius, 2.0 * half) catch {
      _ => raise Failure::NotCovered("an extrude to a round face like this")
    }
    return [(whole.brep, Cut), (whole.brep, Intersect)]
  }
  // Only the half the pick is on ends the tool; its long edges are carried on along the travel.
  guard (travel - axis.scale(travel.dot(axis))).normalized() is Some(x) else {
    raise NotCovered("an extrude to a face that runs along it")
  }
  let y = axis.cross(x)
  let off = self.at - frame.origin
  let side = off.dot(x)
  if side.abs() <= 1.0e-6 * radius {
    raise NotCovered("an extrude to the edge of a round face as it is seen")
  }
  let plane : @values.Plane = {
    origin: frame.origin + axis.scale(along),
    x,
    y,
  }
  let reach = 2.0 *
    (box.size() + (middle - frame.origin - axis.scale(along)).len() + radius)
  let v = @values.vec2
  let quarter = HALF_TURN / 2.0
  let zero = v(0.0, 0.0)
  // Going in, what lies past the near half; coming out, what lies before the far half.
  let segs : Array[@values.Seg2] = if side < 0.0 {
    [
      Line(a=v(0.0, -radius), b=v(reach, -radius)),
      Line(a=v(reach, -radius), b=v(reach, radius)),
      Line(a=v(reach, radius), b=v(0.0, radius)),
      Arc(center=zero, radius~, start=quarter, sweep=HALF_TURN),
    ]
  } else {
    [
      Line(a=v(0.0, radius), b=v(-reach, radius)),
      Line(a=v(-reach, radius), b=v(-reach, -radius)),
      Line(a=v(-reach, -radius), b=v(0.0, -radius)),
      Arc(center=zero, radius~, start=-quarter, sweep=HALF_TURN),
    ]
  }
  [
    (
      solid_over(plane, { outer: { segs, }, holes: [], }, -half, half),
      if side < 0.0 {
        Cut
      } else {
        Intersect
      },
    ),
  ]
}

///|
fn solid_over(
  plane : @values.Plane,
  region : @values.Region2,
  lo : Double,
  hi : Double,
) -> @brep.Brep raise Failure {
  let made = @extrude.extrude_region(plane, region, lo, hi) catch {
    e => raise extrude_failure(e)
  }
  made.brep
}

///|
/// Whether the body has a flat face square to the plane's normal at `height`.
fn has_cap_at(
  brep : @brep.Brep,
  plane : @values.Plane,
  height : Double,
  span : Double,
) -> Bool {
  let tol = fmin(fmax(brep.tolerance, 1.0e-9), 0.25 * span.abs())
  let n = plane.normal()
  brep.faces.any(face => {
    flat_side(face.surface) is Some((origin, m)) &&
    m.cross(n).len() < 1.0e-9 * m.len() &&
    ((origin - plane.origin).dot(n) - height).abs() <= tol
  })
}

///|
/// `tool`, which runs from `start` to `far`, cut back to the face.
fn EndFace::trim(
  self : EndFace,
  tool : Tool,
  plane : @values.Plane,
  start : Double,
  far : Double,
) -> Array[Tool] raise Failure {
  let n = plane.normal()
  let travel = if far > start { n } else { -n }
  let out = []
  for cutter in self.cutters(outer_box(tool.brep), travel) {
    guard boolean_brep(tool.brep, cutter.0, cutter.1) is Some((cut, origins)) else {
      continue
    }
    for region in @boolean.material_regions(cut) {
      let lump = @boolean.part(cut, [region]) catch {
        _ => raise Failure::NotCovered("an extrude to a face like this")
      }
      if !has_cap_at(lump.brep, plane, start, far - start) {
        continue
      }
      if has_cap_at(lump.brep, plane, far, far - start) {
        if self.extended {
          raise Invalid(
            "the To face, extended, does not meet the whole profile: its surface never crosses the extrusion's path over part of it (the far side of a cone's apex, or a plane that runs along the extrusion)",
          )
        }
        raise NotCovered(
          "an extrude to a face that doesn't lie over the whole profile",
        )
      }
      let roles = []
      let seen : Set[Int32] = Set([])
      for i, at in lump.faces {
        match origins.get(at) {
          Some([(0, from), ..]) => {
            // A side in pieces would be named by its neighbours.
            if seen.contains(from) {
              raise NotCovered("an extrude to a face that divides its sides")
            }
            seen.insert(from)
            roles.push(tool.roles.get(from).unwrap_or([]))
          }
          _ => {
            if !self.extended && !self.holds(lump.brep, i) {
              raise NotCovered(
                "an extrude to a face that doesn't lie over the whole profile",
              )
            }
            roles.push([])
          }
        }
      }
      out.push({ brep: lump.brep, roles, prism: None, })
    }
  }
  if out.is_empty() {
    raise Invalid("nothing lies between the profile and the To object")
  }
  out
}

///|
/// Whether the edges of face `i` of a cut tool all lie on the face.
fn EndFace::holds(
  self : EndFace,
  brep : @brep.Brep,
  i : Int32,
) -> Bool raise Failure {
  let tol = fmax(fmax(brep.tolerance, self.brep.tolerance), 1.0e-6)
  for l in brep.faces[i].loops {
    guard l is Edges(edges~) else { continue }
    for one in edges {
      guard brep.edges.get(one.edge) is Some(edge) else { return false }
      let (from, to) = edge.interval
      for k in 0..<=16 {
        let p = curve_point(edge, from + (to - from) * k.to_double() / 16.0)
        if face_distances(self.brep, p)[self.face] > tol {
          return false
        }
      }
    }
  }
  true
}
