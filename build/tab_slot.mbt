// Tab and Slot: tabs on flat plates that fit slots cut in the flat plates they stand on. Ported
// from `crates/doc/src/eval_tab_slot.rs`, `crates/feature-fabrication/src/plate_contact.rs`
// (where two plates meet) and `ops/plate_contact.rs` beside it (the joints and their cuts). Where
// tabs go is `tab_slot_plan.mbt`'s.
//
// A plate cut by a plane is read from the boolean with the space below it. A tab plate that
// stands on several feet is `NotCovered`: the original takes the first, in its own order.

///|
/// A plane with its way out: the points `p` with `normal · p = offset`.
priv struct PlatePlane {
  normal : @values.Vec3
  offset : Double
}

///|
/// Its own frame, from the point next the origin (`frame_of`).
fn PlatePlane::frame(self : PlatePlane, level~ : Double = 0.0) -> @values.Plane {
  let n = self.normal
  let (ax, ay, az) = (n.x.abs(), n.y.abs(), n.z.abs())
  let e = if ax <= ay && ax <= az {
    @values.vec3_x
  } else if ay <= az {
    @values.vec3_y
  } else {
    @values.vec3_z
  }
  let x = (e - n.scale(e.dot(n))).normalized().unwrap_or(e)
  { origin: n.scale(self.offset + level), x, y: n.cross(x), }
}

///|
/// How two ways stand to each other (`bearing`).
priv enum Bearing {
  Same
  Opposite
  Square
  Oblique(Double)
}

///|
fn bearing(a : @values.Vec3, b : @values.Vec3) -> Bearing {
  let slack = 1.0e-6
  let angle = @det.atan2(a.cross(b).len(), a.dot(b))
  if angle <= slack {
    Same
  } else if HALF_TURN - angle <= slack {
    Opposite
  } else if (angle - HALF_TURN / 2.0).abs() <= slack {
    Square
  } else {
    Oblique(angle * 180.0 / HALF_TURN)
  }
}

///|
/// A plate as the joints read it: each face's plane, where it is flat, and its corners.
priv struct Plate {
  brep : @brep.Brep
  planes : Array[PlatePlane?]
  corners : Array[Array[@values.Vec3]]
  box : Box
}

///|
fn Plate::of(brep : @brep.Brep) -> Plate raise Failure {
  let outward = BoneBody::of(brep).outward
  let corners = brep.faces.map(face => {
    let out = []
    for l in face.loops {
      if l is Edges(edges=uses) {
        for u in uses {
          let (a, b) = brep.edges[u.edge].vertices
          for v in [a, b] {
            if brep.vertices.get(v) is Some(vertex) {
              out.push(vertex.point)
            }
          }
        }
      }
    }
    out
  })
  let planes = outward.mapi((i, n) => {
    match (n, corners[i]) {
      (Some(normal), [p, ..]) =>
        Some(({ normal, offset: normal.dot(p), } : PlatePlane))
      _ => None
    }
  })
  { brep, planes, corners, box: exact_box(brep), }
}

///|
fn Plate::flats(self : Plate) -> Array[PlatePlane] {
  self.planes.filter_map(p => p)
}

///|
/// How high over the plane a face's corners lie: the least and the greatest.
fn Plate::heights(
  self : Plate,
  face : Int32,
  p : PlatePlane,
) -> (Double, Double) {
  let mut lo = @double.infinity
  let mut hi = @double.neg_infinity
  for c in self.corners[face] {
    let h = c.dot(p.normal) - p.offset
    lo = fmin(lo, h)
    hi = fmax(hi, h)
  }
  (lo, hi)
}

///|
/// Its faces in the plane that face its way, or against it, as regions of the plane.
fn Plate::regions_on(
  self : Plate,
  p : PlatePlane,
  against~ : Bool,
) -> Array[@values.Region2] raise Failure {
  let out = []
  for i, own in self.planes {
    guard own is Some(own) else { continue }
    let way = bearing(p.normal, own.normal)
    if !(if against { way is Opposite } else { way is Same }) {
      continue
    }
    let (lo, hi) = self.heights(i, p)
    if lo.abs() <= JOINT_NEAR && hi.abs() <= JOINT_NEAR {
      out.push(flat_region(self.brep, i, p.frame()))
    }
  }
  out
}

///|
/// How far its box reaches along a way.
fn Plate::span(self : Plate, n : @values.Vec3) -> (Double, Double) {
  let part = (way : Double, lo : Double, hi : Double) => {
    if way < 0.0 {
      (way * hi, way * lo)
    } else {
      (way * lo, way * hi)
    }
  }
  let x = part(n.x, self.box.lo.x, self.box.hi.x)
  let y = part(n.y, self.box.lo.y, self.box.hi.y)
  let z = part(n.z, self.box.lo.z, self.box.hi.z)
  (x.0 + y.0 + z.0, x.1 + y.1 + z.1)
}

///|
/// All of space under the plane that the plate can reach.
fn Plate::under(self : Plate, p : PlatePlane) -> @brep.Brep raise Failure {
  let mut reach = 0.0
  for v in [self.box.lo, self.box.hi] {
    reach = fmax(reach, fmax(v.x.abs(), fmax(v.y.abs(), v.z.abs())))
  }
  let r = 4.0 * (reach + p.offset.abs() + 1.0)
  plate_prism(p.frame(), rectangle((-r, -r), (r, r)), -2.0 * r, 0.0)
}

///|
/// The plate cut by the plane (`plane_section_regions`).
fn Plate::section(
  self : Plate,
  p : PlatePlane,
) -> Array[@values.Region2] raise Failure {
  let (lo, hi) = self.span(p.normal)
  let slack = 1.0e-9 * (1.0 + p.offset.abs())
  if lo >= p.offset - slack || hi <= p.offset + slack {
    return []
  }
  guard boolean_brep(self.brep, self.under(p), Cut) is Some((above, _)) else {
    return []
  }
  Plate::of(above).regions_on(p, against=true)
}

///|
fn plate_prism(
  plane : @values.Plane,
  region : @values.Region2,
  from : Double,
  to : Double,
) -> @brep.Brep raise Failure {
  let made = @extrude.extrude_region(plane, region, from, to) catch {
    e => raise extrude_failure(e)
  }
  made.brep
}

///|
/// Two flat faces of a plate either side of its material, `b`'s way out the plate's.
priv struct PlateFaces {
  a : PlatePlane
  b : PlatePlane
  thickness : Double
}

///|
/// How a tab plate stands on a plane: the strip it stands on, its level over the plane, whether
/// it runs into the plate, and its two faces.
priv struct PlateJoint {
  strip : @values.Region2
  level : Double
  sunk : Bool
  faces : PlateFaces
}

///|
/// What stops a pair of plates (`PairSkip`).
priv enum PairSkip {
  Apart(Double)
  EndNotFlat
  NoFaces
  NotSquare(Double?)
  PassesThrough
  SeveralContacts
  CornerOverlap
}

///|
fn PairSkip::told(self : PairSkip) -> TabSkip {
  let (id, words) = match self {
    Apart(d) => ("no_contact", "does not meet it (\{fixed(d, 2)} mm apart)")
    EndNotFlat => ("end_not_flat", "meets it only along a line or at a point")
    NoFaces =>
      (
        "not_a_plate", "is not a plate where they meet (no two parallel flat faces)",
      )
    NotSquare(Some(angle)) =>
      ("not_square", "is not at 90° to it (\{fixed(angle, 1)}°)")
    NotSquare(None) => ("not_square", "lies face to face on it")
    PassesThrough => ("passes_through", "runs out past its far face")
    SeveralContacts =>
      ("several_contacts", "meets it in several places: pick the face")
    CornerOverlap =>
      (
        "corner_overlap", "overlaps it edge to edge at a corner: a slot would open its edge. For an edge-to-edge corner use Finger Joint",
      )
  }
  { id, words, }
}

///|
/// How far two boxes are apart.
fn boxes_apart_by(a : Box, b : Box) -> Double {
  let along = (al : Double, ah : Double, bl : Double, bh : Double) => {
    fmax(fmax(bl - ah, al - bh), 0.0)
  }
  let x = along(a.lo.x, a.hi.x, b.lo.x, b.hi.x)
  let y = along(a.lo.y, a.hi.y, b.lo.y, b.hi.y)
  let z = along(a.lo.z, a.hi.z, b.lo.z, b.hi.z)
  @det.hypot(@det.hypot(@det.hypot(0.0, x), y), z)
}

///|
/// Whether two plates overlap edge to edge, as at a box's corner (`corner_overlap`).
fn corner_overlap(t : Box, s : Box) -> Bool {
  let sides = (b : Box) => {
    [(b.lo.x, b.hi.x), (b.lo.y, b.hi.y), (b.lo.z, b.hi.z)]
  }
  let (t, s) = (sides(t), sides(s))
  let both = t.mapi((i, a) => (fmax(a.0, s[i].0), fmin(a.1, s[i].1)))
  if both.any(b => b.1 - b.0 <= JOINT_NEAR) {
    return false
  }
  let ends = (
    a : Array[(Double, Double)],
    b : Array[(Double, Double)],
    i : Int32,
  ) => {
    let (lo, hi) = both[i]
    (a[i].0 - lo).abs() <= JOINT_NEAR &&
    (a[i].1 - hi).abs() <= JOINT_NEAR &&
    (
      ((b[i].0 - lo).abs() <= JOINT_NEAR && b[i].1 > hi + JOINT_NEAR) ||
      ((b[i].1 - hi).abs() <= JOINT_NEAR && b[i].0 < lo - JOINT_NEAR)
    )
  }
  for i in 0..<3 {
    for j in 0..<3 {
      if i != j && ends(t, s, i) && ends(s, t, j) {
        return true
      }
    }
  }
  false
}

///|
/// A tab plate and the plate it stands on.
priv struct PlatePair {
  tab : Plate
  slot : Plate
  mut apart : Double?
}

///|
/// How far the plates are apart, worked out when it is first asked for.
fn PlatePair::distance(self : PlatePair) -> Double raise Failure {
  if self.apart is Some(d) {
    return d
  }
  let failed = (why : String) => {
    Failure::NotCovered("the distance between these plates (\{why})")
  }
  let mut best = @double.infinity
  for i in 0..<self.tab.brep.faces.length() {
    for j in 0..<self.slot.brep.faces.length() {
      let found = @between.between(
        (self.tab.brep, Face(i)),
        (self.slot.brep, Face(j)),
      ) catch {
        MeasureError(why) => raise failed(why)
      }
      best = fmin(best, found.distance)
    }
  }
  self.apart = Some(best)
  best
}

///|
/// The regions of `found` that share an area with the slot plate's faces in the plane: the one.
fn PlatePair::standing(
  self : PlatePair,
  p : PlatePlane,
  found : Array[@values.Region2],
) -> @values.Region2? raise Failure {
  if found.is_empty() {
    return None
  }
  let faces = self.slot.regions_on(p, against=false)
  match found.filter(r => faces.any(s => regions_share(r, s))) {
    [] => None
    [one] => Some(one)
    _ => raise NotCovered("a tab plate that stands on several feet")
  }
}

///|
/// Whether the tab plate runs out of the slot plate again (`passes_through`).
fn PlatePair::passes_through(
  self : PlatePair,
  p : PlatePlane,
) -> Bool raise Failure {
  for i, own in self.slot.planes {
    guard own is Some(own) && bearing(p.normal, own.normal) is Opposite else {
      continue
    }
    let (level, _) = self.slot.heights(i, p)
    if level >= -JOINT_NEAR {
      continue
    }
    let past : PlatePlane = { ..p, offset: p.offset + level - JOINT_NEAR, }
    // An end flush with the far face is `JOINT_NEAR` from that plane but for the last bits, and
    // the original's section takes it for lying in the plane when they come out under: a plate
    // of 3 mm is refused there and one of 6 mm is not. The sums are the original's.
    let origin = p.normal.scale(p.offset) + p.normal.scale(level - JOINT_NEAR)
    let section = self.tab.section(past)
    for k, face in self.tab.planes {
      if face is Some(_) &&
        !self.tab.corners[k].is_empty() &&
        self.tab.corners[k]
        .iter()
        .all(c => (c - origin).dot(p.normal).abs() <= JOINT_NEAR) {
        section.push(flat_region(self.tab.brep, k, past.frame()))
      }
    }
    if section.is_empty() {
      continue
    }
    let face = flat_region(self.slot.brep, i, past.frame())
    if section.any(r => regions_share(r, face)) {
      return true
    }
  }
  false
}

///|
/// How the tab plate stands on the plane, or why it doesn't (`pair_at`).
fn PlatePair::at(
  self : PlatePair,
  p : PlatePlane,
) -> Result[PlateJoint, PairSkip] raise Failure {
  let n = p.normal
  let mut level : Double? = None
  for q in self.tab.flats() {
    if bearing(n, q.normal) is Opposite {
      let over = -q.offset - p.offset
      if over.abs() <= JOINT_NEAR {
        level = Some(over)
        break
      }
    }
  }
  let on = self.standing(p, self.tab.regions_on(p, against=true))
  let (strip, sunk) = match (on, level) {
    (Some(strip), Some(_)) => (strip, false)
    _ =>
      match self.standing(p, self.tab.section(p)) {
        Some(strip) => (strip, true)
        None => {
          let d = self.distance()
          return Err(if d <= JOINT_NEAR { EndNotFlat } else { Apart(d) })
        }
      }
  }
  if sunk && self.passes_through(p) {
    return Err(PassesThrough)
  }
  let flats = self.tab.flats()
  match plate_faces(flats, p, strip) {
    Some(faces) => {
      let mut rise = @double.neg_infinity
      for i in 0..<self.tab.corners.length() {
        rise = fmax(rise, self.tab.heights(i, p).1)
      }
      if faces.thickness >= rise - JOINT_NEAR {
        return Err(NotSquare(None))
      }
      let level = if sunk { 0.0 } else { level.unwrap_or(0.0) }
      Ok({ strip, level, sunk, faces, })
    }
    None => {
      // A post as wide as it is thick is no plate, whatever leans beside it.
      if square_post(flats, p, strip) {
        return Err(NoFaces)
      }
      for q in flats {
        if bearing(n, q.normal) is Oblique(angle) {
          return Err(NotSquare(Some(angle)))
        }
      }
      Err(NoFaces)
    }
  }
}

///|
/// The pairs of faces that bound the strip and are no farther apart than it is wide.
fn plate_sides(
  flats : Array[PlatePlane],
  p : PlatePlane,
  strip : @values.Region2,
) -> Array[PlateFaces] {
  let n = p.normal
  let frame = p.frame()
  let reach = (m : @values.Vec3) => {
    let d = @values.vec2(m.dot(frame.x), m.dot(frame.y))
    let d = d.normalized().unwrap_or(d)
    let (lo, hi) = extent_along(strip.outer.segs, d)
    let base = m.dot(frame.origin)
    (base + lo, base + hi)
  }
  let out = []
  for i, a in flats {
    if !(bearing(n, a.normal) is Square) {
      continue
    }
    for b in flats[i + 1:] {
      if !(bearing(a.normal, b.normal) is Opposite) {
        continue
      }
      let (low, high) = if leads(b.normal) { (a, b) } else { (b, a) }
      let m = high.normal
      let (lo, hi) = (-low.offset, high.offset)
      let thickness = hi - lo
      if thickness <= JOINT_NEAR {
        continue
      }
      let along = reach(m)
      if (along.0 - lo).abs() > JOINT_NEAR || (along.1 - hi).abs() > JOINT_NEAR {
        continue
      }
      let wide = reach(n.cross(m))
      if thickness > wide.1 - wide.0 + JOINT_NEAR {
        continue
      }
      out.push(({ a: low, b: high, thickness, } : PlateFaces))
    }
  }
  out
}

///|
/// The tab plate's two faces at the strip: the nearest pair, `None` when there is none or two
/// are as near (`plate_faces`).
fn plate_faces(
  flats : Array[PlatePlane],
  p : PlatePlane,
  strip : @values.Region2,
) -> PlateFaces? {
  let mut best : PlateFaces? = None
  let mut tied = false
  for pair in plate_sides(flats, p, strip) {
    match best {
      Some(now) if (now.thickness - pair.thickness).abs() <= JOINT_NEAR =>
        tied = true
      Some(now) if now.thickness < pair.thickness => ()
      _ => {
        best = Some(pair)
        tied = false
      }
    }
  }
  if tied {
    None
  } else {
    best
  }
}

///|
fn square_post(
  flats : Array[PlatePlane],
  p : PlatePlane,
  strip : @values.Region2,
) -> Bool {
  !plate_sides(flats, p, strip).is_empty()
}

///|
/// Which of two opposite ways is a plate's.
fn leads(v : @values.Vec3) -> Bool {
  for c in [v.x, v.y, v.z] {
    if c.abs() > 1.0e-6 {
      return c > 0.0
    }
  }
  false
}

///|
/// The plane of the slot plate the tab plate stands on (`joint_plane`, `plate_pair_near`).
fn PlatePair::find(
  self : PlatePair,
  near : @values.Vec3?,
) -> Result[(PlatePlane, PlateJoint), PairSkip] raise Failure {
  let planes : Array[PlatePlane] = []
  for p in self.slot.flats() {
    if !planes.any(q => {
        q.normal.dot(p.normal) > 1.0 - 1.0e-9 &&
        (q.offset - p.offset).abs() <= JOINT_NEAR
      }) {
      planes.push(p)
    }
  }
  if planes.is_empty() {
    raise NotCovered("a slot plate without a flat face")
  }
  if self.apart_by_box() is Some(skip) {
    return Err(skip)
  }
  let corner = corner_overlap(self.tab.box, self.slot.box)
  let joints = []
  let mut first : PairSkip? = None
  let mut met = false
  for p in planes {
    match self.at(p) {
      Ok(joint) => joints.push((p, joint))
      Err(why) => {
        met = met || !(why is Apart(_))
        if first is None {
          first = Some(why)
        }
      }
    }
  }
  match joints {
    [] =>
      if met && corner {
        Err(CornerOverlap)
      } else {
        Err(first.unwrap_or(SeveralContacts))
      }
    [one] => Ok(one)
    _ => {
      guard near is Some(near) else { return Err(SeveralContacts) }
      let far = joints.map(j => {
        let (p, joint) = j
        let frame = p.frame()
        let d = near - frame.origin
        let q = @values.vec2(d.dot(frame.x), d.dot(frame.y))
        let mut within = @double.infinity
        for face in self.slot.regions_on(p, against=false) {
          within = fmin(within, shared_far(joint.strip, face, q))
        }
        @det.hypot(d.dot(p.normal), within)
      })
      let mut best = 0
      for i, d in far {
        if d < far[best] {
          best = i
        }
      }
      for i, d in far {
        if i != best && !(d - far[best] > JOINT_NEAR) {
          return Err(SeveralContacts)
        }
      }
      Ok(joints[best])
    }
  }
}

///|
/// Plates whose boxes are apart meet nowhere.
fn PlatePair::apart_by_box(self : PlatePair) -> PairSkip? {
  let gap = boxes_apart_by(self.tab.box, self.slot.box)
  if gap > JOINT_NEAR {
    Some(Apart(self.distance())) catch {
      _ => Some(Apart(gap))
    }
  } else {
    None
  }
}

///|
/// What the slot plate has under a slot (`slot_thickness_under`).
priv enum FarSide {
  Thick(Double)
  Uneven
  Missing
}

///|
fn Plate::far_side(
  self : Plate,
  p : PlatePlane,
  slot : @values.Loop2,
) -> FarSide raise Failure {
  let far = []
  for i, own in self.planes {
    if own is Some(own) && bearing(p.normal, own.normal) is Opposite {
      let (_, high) = self.heights(i, p)
      if high < -JOINT_NEAR {
        far.push((i, high))
      }
    }
  }
  far.sort_by((a, b) => total_cmp(b.1, a.1))
  for f in far {
    let region = flat_region(self.brep, f.0, p.frame())
    match loop_place(slot, region.outer) {
      Outside => continue
      Crossing => return Uneven
      Within => ()
    }
    let mut in_hole = false
    for hole in region.holes {
      match loop_place(slot, hole) {
        Within => {
          in_hole = true
          break
        }
        Crossing => return Uneven
        Outside => if loop_holds(slot, hole.segs[0].start()) { return Uneven }
      }
    }
    if !in_hole {
      return Thick(-f.1)
    }
  }
  Missing
}

///|
/// The slot plate's thickness under the plane, wherever it is thinnest (`slot_thickness`).
fn Plate::thickness(self : Plate, p : PlatePlane) -> Double? {
  let mut least : Double? = None
  for i, own in self.planes {
    if own is Some(own) && bearing(p.normal, own.normal) is Opposite {
      let (_, high) = self.heights(i, p)
      if high < -JOINT_NEAR && (least is None || -high < least.unwrap_or(0.0)) {
        least = Some(-high)
      }
    }
  }
  least
}

///|
/// One tab with its slot, or what is in the way of either.
priv struct TabPlan {
  start : Double
  width : Double
  slot : @values.Region2
  tab : @values.Region2?
  thick : Double
  skip : TabSkip?
}

///|
priv struct StretchPlan {
  stretch : (Double, Double)
  tabs : Array[TabPlan]
  skip : TabSkip?
}

///|
/// The tabs of a joint: the way they run, their two sides across, and each stretch.
priv struct JointPlan {
  d : @values.Vec2
  faces : (Double, Double)
  stretches : Array[StretchPlan]
}

///|
/// Where the joint's tabs go (`tab_slot_plan_for`).
fn PlatePair::plan(
  self : PlatePair,
  p : PlatePlane,
  joint : PlateJoint,
  spec : TabSpec,
) -> JointPlan raise Failure {
  let frame = p.frame()
  let m = joint.faces.a.normal
  let (mu, mw) = (m.dot(frame.x), m.dot(frame.y))
  let l = @det.hypot(mu, mw)
  let d = @values.vec2(-mw / l, mu / l)
  let faces = extent_along(joint.strip.outer.segs, d.perp())
  let ground = self.slot.regions_on(p, against=false)
  let thinnest = self.slot.thickness(p)
  let gap = spec.least_space(faces)
  let stretches = []
  for index, stretch in stretches_of(joint.strip, d) {
    let starts = match spec.place(stretch, gap) {
      Ok(starts) => starts
      Err(skip) => {
        stretches.push({ stretch, tabs: [], skip: Some(skip), })
        continue
      }
    }
    let seed = stretch_seed(spec.seed, index.to_uint64())
    let sized = spec.vary(stretch, starts, gap, seed)
    let lands = tab_lands(stretch, sized)
    let tabs = sized.mapi((k, tab) => {
      let (start, width) = tab
      let square = spec.square(start, width, faces)
      let mut skip : TabSkip? = None
      let slot = match spec.relief {
        None => square
        Some(relief) =>
          match spec.relieved(relief, start, width, faces) {
            Ok(made) => made
            Err(why) => {
              skip = Some(why)
              square
            }
          }
      }
      let slot = turn_along(slot, d)
      if skip is None {
        let found = ground.map(face => check_slot(slot, face))
        skip = if found.any(s => s is None) {
          None
        } else {
          found.get(0).unwrap_or(None)
        }
      }
      let thick = match self.slot.far_side(p, slot.outer) {
        Thick(t) => Some(t)
        far => {
          if skip is None {
            skip = Some(
              if far is Uneven {
                {
                  id: "uneven_far_side",
                  words: "the slot plate steps under its slot",
                }
              } else {
                {
                  id: "no_far_side",
                  words: "no flat far face of the slot plate lies under its slot",
                }
              },
            )
          }
          thinnest
        }
      }
      let made = match spec.tab(start, width, thick, joint.level) {
        Ok(made) => Some(made)
        Err(why) => {
          if skip is None {
            skip = Some(why)
          }
          None
        }
      }
      let thick = thick.unwrap_or(0.0)
      if skip is None && spec.relief is Some(relief) && relief.roots {
        let tall = thick + spec.protrusion
        let circles = relief.root_circles(tab, tall, joint.level, lands[k])
        if roots_meet(tab, circles, relief.bone.radius) {
          skip = Some({
            id: "roots_meet",
            words: "its two root reliefs would meet across the tab and cut it off; try a smaller bit, a wider tab or root reliefs off",
          })
        }
      }
      ({ start, width, slot, tab: made, thick, skip, } : TabPlan)
    })
    stretches.push({ stretch, tabs, skip: None, })
  }
  { d, faces, stretches, }
}

///|
/// The tabs that are made.
fn JointPlan::made(self : JointPlan) -> Array[TabPlan] {
  self.stretches
  .iter()
  .flat_map(s => s.tabs.iter())
  .filter(t => t.skip is None)
  .collect()
}

///|
/// What is left out, in order.
fn JointPlan::left_out(self : JointPlan) -> Array[TabSkip] {
  let out = []
  for s in self.stretches {
    if s.skip is Some(skip) {
      out.push(skip)
    }
    for t in s.tabs {
      if t.skip is Some(skip) {
        out.push({
          ..skip,
          words: "the tab at \{fixed(t.start, 1)} mm: \{skip.words}",
        })
      }
    }
  }
  out
}

///|
/// The prisms of a joint: the tabs, the roots' reliefs and the slots.
priv struct JointTools {
  tabs : Array[@brep.Brep]
  roots : Array[@brep.Brep]
  slots : Array[@brep.Brep]
}

///|
fn JointPlan::tools(
  self : JointPlan,
  p : PlatePlane,
  level : Double,
  spec : TabSpec,
) -> JointTools raise Failure {
  let frame = p.frame()
  // In the tab plate's own plane, seen against the way across.
  let side : @values.Plane = {
    origin: frame.origin,
    x: frame.x.scale(self.d.x) + frame.y.scale(self.d.y),
    y: p.normal,
  }
  let (from, to) = (-self.faces.1, -self.faces.0)
  let tools : JointTools = { tabs: [], roots: [], slots: [], }
  for s in self.stretches {
    let made = s.tabs.filter(t => t.skip is None)
    for t in made {
      guard t.tab is Some(tab) else { continue }
      tools.tabs.push(plate_prism(side, tab, from, to))
      tools.slots.push(
        plate_prism(frame, t.slot, -t.thick - spec.overshoot, spec.overshoot),
      )
    }
    guard spec.relief is Some(relief) && relief.roots else { continue }
    let r = relief.bone.radius
    let spans = made.map(t => (t.start, t.width))
    let lands = tab_lands(s.stretch, spans)
    for k, t in made {
      let tall = t.thick + spec.protrusion
      let circles = relief.root_circles(spans[k], tall, level, lands[k])
      if roots_meet(spans[k], circles, r) {
        continue
      }
      for c in circles {
        tools.roots.push(
          plate_prism(
            side,
            { outer: @values.Loop2::circle(c, r), holes: [], },
            from,
            to,
          ),
        )
      }
    }
  }
  tools
}

///|
/// The picks of the plates with their keys, those without one given the next
/// (`mint_plate_keys`, `bad_plate_key`).
fn plate_picks(
  f : Feature,
) -> (Array[(String, UInt64, @values.Vec3?)], Int32) raise Failure {
  let picks = []
  let mut next = whole(f.fields.get("next_plate_key")).unwrap_or(0UL)
  let lists = ["tab_plates", "slot_plates"].map(name => list_in(f.fields, name))
  for list in lists {
    for json in list {
      guard json is Object(own) && own.get("body") is Some(String(body)) else {
        raise Invalid("damaged design: a plate pick is not whole")
      }
      let near = if field(own, "near") is Some(_) {
        Some(vector_in(own, "near"))
      } else {
        None
      }
      let key = whole(field(own, "key"))
      if key is Some(k) && k + 1UL > next {
        next = k + 1UL
      }
      picks.push((body, key, near))
    }
  }
  if next == 0UL {
    next = 1UL
  }
  let seen = Set([])
  let out = picks.map(pick => {
    let key = match pick.1 {
      Some(k) => k
      None => {
        next += 1UL
        next - 1UL
      }
    }
    if seen.contains(key) {
      raise Failure::Invalid("tab and slot: two plate picks share key \{key}")
    }
    seen.insert(key)
    (pick.0, key, pick.2)
  })
  (out, lists[0].length())
}

///|
/// A length the feature takes: at least 0, or more than it.
fn Run::tab_length(
  self : Run,
  f : Feature,
  name : String,
  what : String,
  positive~ : Bool,
) -> Double raise Failure {
  let v = self.length_of(f, name)
  if v > 100_000.0 {
    raise Invalid("the \{what} must be at most 100000 mm, not \{shown(v)}")
  }
  if positive && !(v > 0.0) {
    raise Invalid("the \{what} must be more than 0, not \{shown(v)}")
  }
  if !(v >= 0.0) {
    raise Invalid("the \{what} must be 0 or more, not \{shown(v)}")
  }
  v
}

///|
/// The settings of a pair of plates so thick (`spec_of`, `slot_relief`).
fn Run::tab_spec(
  self : Run,
  f : Feature,
  thick : Double,
  deep : Double,
  keys : (UInt64, UInt64),
) -> TabSpec raise Failure {
  let has = (name : String) => field(f.fields, name) is Some(_)
  let layout : TabLayout = match (has("count"), has("spacing")) {
    (true, true) =>
      raise Invalid(
        "tabs per stretch and spacing are two ways to lay out the tabs: give one",
      )
    (true, false) => {
      let n = self.value_of(f.fields, "count", Unitless)
      if !(n.floor() == n && n >= 1.0 && n <= 10_000.0) {
        raise Invalid(
          "tabs per stretch is a whole number from 1 to 10000, not \{shown(n)}",
        )
      }
      Count(n.to_int())
    }
    (false, true) =>
      Spacing(self.tab_length(f, "spacing", "spacing", positive=true))
    _ => Auto
  }
  let given = (name : String, what : String, positive : Bool, other : Double) => {
    if has(name) {
      self.tab_length(f, name, what, positive~)
    } else {
      other
    }
  }
  let width = given("tab_width", "tab width", true, 3.0 * thick)
  let end_distance = given("end_distance", "end distance", false, width)
  let protrusion = if has("protrusion") {
    let v = self.length_of(f, "protrusion")
    if v.is_nan() || v.is_inf() {
      raise Invalid("the protrusion must be a length, not \{shown(v)}")
    }
    if v.abs() > 100_000.0 {
      raise Invalid(
        "the protrusion must be from -100000 to 100000 mm, not \{shown(v)}",
      )
    }
    v
  } else {
    0.0
  }
  let seed = if has("seed") {
    let v = self.value_of(f.fields, "seed", Unitless)
    if !(v.floor() == v && v >= 0.0 && v <= 9007199254740992.0) {
      raise Invalid(
        "the seed is a whole number from 0 to 9007199254740992, not \{shown(v)}",
      )
    }
    v.to_uint64()
  } else {
    1000UL
  }
  let jitter = given("width_jitter", "width jitter", false, 0.0)
  let chamfer = given("tip_chamfer", "tip chamfer", false, 0.0)
  let clearance = self.tab_length(f, "clearance", "clearance", positive=false)
  let across = given(
    "thickness_clearance", "thickness clearance", false, clearance,
  )
  let relief = if has("relief") {
    if !has("bit_diameter") {
      raise Invalid("the router bit's diameter is needed for slot reliefs")
    }
    let style : BoneStyle = match f.text("relief", "") {
      "dogbone" => Bisector(0.0)
      "tbone" =>
        TBone(
          if f.text("relief_side", "longer") == "shorter" {
            Shorter
          } else {
            Longer
          },
        )
      _ => raise Invalid("damaged design: `relief` is not a slot relief")
    }
    let d = self.tab_length(f, "bit_diameter", "bit diameter", positive=true)
    let bone : BoneOptions = {
      radius: d / 2.0,
      style,
      max_angle: HALF_TURN / 2.0,
    }
    let roots = !(f.fields.get("relief_tab_roots") is Some(False))
    Some(({ bone, roots, } : SlotRelief))
  } else {
    None
  }
  let own = (keys.0 << 32) | keys.1
  {
    layout,
    width,
    end_distance,
    clearance,
    across,
    protrusion,
    overshoot: 0.5 * deep,
    seed: stretch_seed(seed ^ own, 0x5EEDUL),
    jitter,
    chamfer,
    relief,
  }
}

///|
/// The first six of them, and how many more there are (`named_items`).
fn first_six(items : Array[String], between : String) -> String {
  if items.length() <= 6 {
    items.join(between)
  } else {
    let named = items[:6].to_owned().join(between)
    "\{named} and \{items.length() - 6} more"
  }
}

///|
/// What became of a pair of plates (`TabSlotJoint`).
priv struct TabReport {
  pair : String
  skipped : TabSkip?
  left_out : Array[TabSkip]
}

///|
fn no_plate_joint(skipped : Array[TabReport]) -> Failure {
  let items = skipped.map(j => {
    "\{j.pair} \{j.skipped.map(s => s.words).unwrap_or("")}"
  })
  if items.is_empty() {
    Invalid(
      "tab and slot: no tab plate stands on a slot plate (no_plate_joint)",
    )
  } else {
    Invalid(
      "tab and slot: no plate joint to make (\{first_six(items, "; ")}) (no_plate_joint)",
    )
  }
}

///|
/// What the feature says of the joints it left out, all or in part (`skipped_note`).
fn joints_note(joints : Array[TabReport]) -> String? {
  let skipped = []
  let partial = []
  for j in joints {
    match j.skipped {
      Some(s) =>
        if s.id != "no_contact" {
          skipped.push("\{j.pair} \{s.words}")
        }
      None =>
        if !j.left_out.is_empty() {
          let texts = j.left_out.map(l => l.words)
          partial.push("\{j.pair} \{first_six(texts, "; ")}")
        }
    }
  }
  let parts = []
  for part in [("skipped", skipped), ("left out in", partial)] {
    let (what, list) = part
    let n = list.length()
    if n > 0 {
      parts.push(
        "\{what} \{n} plate joint\{plural(n)}: \{first_six(list, ", ")}",
      )
    }
  }
  if parts.is_empty() {
    None
  } else {
    Some("tab and slot: \{parts.join("; ")}")
  }
}

///|
/// The joints' own state: the plates as they are now.
priv struct JointWork {
  names : Array[String]
  shapes : Array[Shape]
  plates : Array[Plate]
}

///|
fn JointWork::pair(self : JointWork, t : Int32, s : Int32) -> PlatePair {
  { tab: self.plates[t], slot: self.plates[s], apart: None, }
}

///|
/// A joint to make: its two plates, the plane and the settings.
priv struct JointAsked {
  tab : Int32
  slot : Int32
  at : PlatePlane
  spec : TabSpec
}

///|
/// Which joints are left out for others, and the faces of the tools each plate takes
/// (`plan_joints`).
fn JointWork::sorted_out(
  self : JointWork,
  asked : Array[JointAsked],
) -> (Array[TabSkip?], Array[Int32]) raise Failure {
  let cuts : Array[(Int32, Int32, PlatePlane, @values.Loop2)] = []
  let ways : Array[(@values.Vec3, Int32)?] = Array::make(
    self.names.length(),
    None,
  )
  let faces = Array::make(self.names.length(), 0)
  let named = (j : Int32) => {
    "\{self.names[asked[j].tab]} → \{self.names[asked[j].slot]}"
  }
  let skips = asked.mapi((j, a) => {
    let pair = self.pair(a.tab, a.slot)
    let p = a.at
    let joint = match pair.at(p) {
      Ok(joint) => joint
      Err(skip) => return Some(skip.told())
    }
    let plan = pair.plan(p, joint, a.spec)
    let own = [(a.slot, p.normal), (a.tab, joint.faces.b.normal)]
    for o in own {
      if ways[o.0] is Some((had, by)) &&
        !(bearing(had, o.1) is (Same | Opposite)) {
        return Some({
          id: "other_direction",
          words: "a plate already takes \{named(by)} in another direction",
        })
      }
    }
    let made = plan.made()
    for cut in cuts {
      let (by, slot, q, outline) = cut
      if slot != a.slot {
        continue
      }
      let outline = match bearing(q.normal, p.normal) {
        Same => outline
        Opposite => flipped(outline)
        _ => continue
      }
      if made.any(t => !outlines_apart(outline, t.slot.outer)) {
        return Some({
          id: "meets_other_plate_joint",
          words: "its slots come too close to those of \{named(by)}",
        })
      }
    }
    if !made.is_empty() {
      for o in own {
        if ways[o.0] is None {
          ways[o.0] = Some((o.1, j))
        }
      }
    }
    let roots = if a.spec.relief is Some(relief) && relief.roots {
      8
    } else {
      0
    }
    for t in made {
      cuts.push((j, a.slot, p, t.slot.outer))
      let sides = t.tab.map(r => r.outer.segs.length()).unwrap_or(0)
      faces[a.tab] += sides + 2 + roots
      faces[a.slot] += t.slot.outer.segs.length() + 2
    }
    None
  })
  (skips, faces)
}

///|
/// The outline seen from the other side of its plane, turned about its x (`flip_y`).
fn flipped(l : @values.Loop2) -> @values.Loop2 {
  let turn = (p : @values.Vec2) => @values.vec2(p.x, -p.y)
  let segs = l.segs.map(s => {
    match s {
      Line(a~, b~) => @values.Seg2::Line(a=turn(a), b=turn(b))
      Arc(center~, radius~, start~, sweep~) =>
        Arc(center=turn(center), radius~, start=-start, sweep=-sweep)
      s => s
    }
  })
  let out : @values.Loop2 = { segs, }
  out.reversed()
}

///|
/// Tools whose faces have no name of their own, as one (`union_all`).
fn Run::plate_tool(
  self : Run,
  f : Feature,
  key : String,
  parts : Array[@brep.Brep],
) -> Operand raise Failure {
  self.united(
    f,
    parts.mapi((k, brep) => {
      brep,
      names: made_names(brep.faces.map(_ => []), f.id),
      key: "\{key}|\{k}",
      trace: None,
    }),
  )
}

///|
/// The joint cut into its plates (`tab_slot_cut`): what is left out, or why there is none.
fn Run::cut_joint(
  self : Run,
  f : Feature,
  work : JointWork,
  a : JointAsked,
) -> Result[(Int32, Array[TabSkip]), PairSkip] raise Failure {
  let pair = work.pair(a.tab, a.slot)
  let joint = match pair.at(a.at) {
    Ok(joint) => joint
    Err(skip) => return Err(skip)
  }
  let plan = pair.plan(a.at, joint, a.spec)
  let tools = plan.tools(a.at, joint.level, a.spec)
  let made = tools.slots.length()
  if made > 0 {
    let (tab, slot) = (work.shapes[a.tab], work.shapes[a.slot])
    let place = vec_key(a.at.normal.scale(a.at.offset))
    let key = "tab_slot|\{f.id}|\{tab.revision}|\{slot.revision}|\{place}|\{plan.key()}"
    let step = (
      shape : Shape,
      name : String,
      what : String,
      parts : Array[@brep.Brep],
      kind : BooleanKind,
    ) => {
      let tool = self.plate_tool(f, "\{key}|\{what}", parts)
      self.after_boolean(f, name, shape, tool, kind)
    }
    let name = work.names[a.tab]
    let mut now = tab
    if joint.sunk {
      now = step(now, name, "trim", [pair.tab.under(a.at)], Cut)
    }
    now = step(now, name, "tabs", tools.tabs, Join)
    if !tools.roots.is_empty() {
      now = step(now, name, "roots", tools.roots, Cut)
    }
    let cut = step(slot, work.names[a.slot], "slots", tools.slots, Cut)
    guard now.brep is Some(tab) && cut.brep is Some(slot) else {
      raise Failure::Kernel("tab and slot: nothing is left of a plate")
    }
    work.shapes[a.tab] = now
    work.shapes[a.slot] = cut
    work.plates[a.tab] = Plate::of(tab)
    work.plates[a.slot] = Plate::of(slot)
  }
  Ok((made, plan.left_out()))
}

///|
/// What tells the plan's tools from any others.
fn JointPlan::key(self : JointPlan) -> String {
  let out = [bits(self.faces.0), bits(self.faces.1)]
  for t in self.made() {
    let loops = [t.slot.outer]
    if t.tab is Some(tab) {
      loops.push(tab.outer)
    }
    for l in loops {
      for s in l.segs {
        let p = s.start()
        out.push("\{bits(p.x)},\{bits(p.y)}")
      }
    }
  }
  out.join(";")
}

///|
/// Tabs on every tab plate that stands on a slot plate, and their slots.
fn Run::tab_slot_step(self : Run, f : Feature) -> Unit raise Failure {
  let (picks, count) = plate_picks(f)
  if self.document.root.get("body_offsets") is Some(Object(offsets)) {
    for pick in picks {
      let name = pick.0
      if offsets.contains(name) {
        raise Invalid(
          "\{name} has a body offset: not supported yet by tab and slot (the joints are found in the plates' own geometry, so they would land away from where \{name} is shown); remove the offset or build the plate in place (offset_plate)",
        )
      }
    }
  }
  let work : JointWork = { names: [], shapes: [], plates: [], }
  let mut home : Placement? = None
  for pick in picks {
    let name = pick.0
    guard !work.names.contains(name) && self.find(name) is Some(i) else {
      continue
    }
    let body = self.bodies[i]
    guard body.shape.brep is Some(brep) && !body.is_surface() else {
      raise NotCovered("`\{name}`, which this step works on,")
    }
    // The joints are found in the plates' own geometry.
    let world = self.world(body)
    if home is Some(home) && home != world {
      raise NotCovered("plates in components placed apart")
    }
    home = Some(world)
    work.names.push(name)
    work.shapes.push(body.shape)
    work.plates.push(Plate::of(brep))
  }
  let index = (name : String) => work.names.search(name)
  let reports : Array[TabReport] = []
  let asked = []
  for t in picks[:count] {
    for s in picks[count:] {
      if t.0 == s.0 {
        continue
      }
      let pair = "\{t.0} → \{s.0}"
      let skipped = (id : String, words : String) => {
        reports.push({ pair, skipped: Some({ id, words, }), left_out: [], })
      }
      guard index(t.0) is Some(ti) && index(s.0) is Some(si) else {
        if self.unsure {
          raise NotCovered("what it needs from an earlier step")
        }
        let gone = if index(t.0) is None { t.0 } else { s.0 }
        skipped("plate_missing", "cannot be cut: \{gone} is gone")
        continue
      }
      let sheet = [ti, si].filter(i => work.shapes[i].metal is Some(_))
      if sheet is [i, ..] {
        skipped(
          "sheet_route_not_built",
          "needs the sheet metal route, not built yet: \{work.names[i]} is sheet metal",
        )
        continue
      }
      let near = if s.2 is None { t.2 } else { s.2 }
      match work.pair(ti, si).find(near) {
        Ok((at, joint)) => {
          let slot = work.plates[si].box
          let n = at.normal
          let size = slot.hi - slot.lo
          let deep = n.x.abs() * size.x +
            n.y.abs() * size.y +
            n.z.abs() * size.z
          let spec = self.tab_spec(f, joint.faces.thickness, deep, (t.1, s.1))
          asked.push(({ tab: ti, slot: si, at, spec, } : JointAsked))
        }
        Err(skip) => {
          let told = skip.told()
          skipped(told.id, told.words)
        }
      }
    }
  }
  let notes = []
  let sheets = list_in(f.fields, "sheet_picks").length()
  if sheets > 0 {
    let note = "tab and slot: \{sheets} sheet metal joint\{plural(sheets)} skipped: the sheet metal route is not built yet (sheet_route_not_built)"
    if asked.is_empty() && reports.is_empty() {
      raise Invalid(note)
    }
    notes.push(note)
  }
  if asked.is_empty() {
    raise no_plate_joint(reports)
  }
  let (skips, faces) = work.sorted_out(asked)
  let mut most = 0
  for i, n in faces {
    if n > faces[most] {
      most = i
    }
  }
  if faces[most] > 2000 {
    raise Invalid(
      "tab and slot: \{work.names[most]} would take \{faces[most]} tool faces, more than 2000: use fewer or wider tabs (too_many_tool_faces)",
    )
  }
  if faces[most] > 800 {
    notes.push(
      "tab and slot: \{work.names[most]} takes \{faces[most]} tool faces and may be slow (slow)",
    )
  }
  let before = work.shapes.copy()
  for j, a in asked {
    let pair = "\{work.names[a.tab]} → \{work.names[a.slot]}"
    if skips[j] is Some(skip) {
      reports.push({ pair, skipped: Some(skip), left_out: [], })
      continue
    }
    match self.cut_joint(f, work, a) {
      Ok((made, left_out)) => {
        let skipped : TabSkip? = if made == 0 && left_out is [first, ..] {
          let texts = first_six(left_out.map(l => l.words), "; ")
          Some({ id: first.id, words: "made no tab: \{texts}", })
        } else {
          None
        }
        reports.push({ pair, skipped, left_out, })
      }
      Err(skip) =>
        reports.push({ pair, skipped: Some(skip.told()), left_out: [], })
    }
  }
  if reports.all(j => j.skipped is Some(_)) {
    raise no_plate_joint(reports)
  }
  if joints_note(reports) is Some(note) {
    notes.push(note)
  }
  self.notes.append(notes)
  let missing = []
  for name in work.names {
    if self.find(name) is Some(i) {
      missing.append(self.bodies[i].missing())
    }
  }
  let history = is_on(f.fields, "plate_face_history")
  for k, name in work.names {
    guard self.find(name) is Some(i) &&
      !physical_equal(before[k], work.shapes[k]) else {
      continue
    }
    let shape = work.shapes[k]
    let shape = if history {
      shape
    } else {
      self.one(
        "tab_slot|\{f.id}|by place|\{shape.revision}\{self.naming_key(name)}",
        () => {
          let names = shape.faces.map(n => { ..n, verified: false, })
          Shape::new(shape.brep, self.names_in(name, names))
        },
      )
    }
    self.change(i, shape)
    for why in missing {
      self.leave(i, why)
    }
  }
}
