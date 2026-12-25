// The mating surface of an Endplate Connector: per end, the member face its end plate bolts to, what
// the wall scan finds across that face, the ends grouped into kinds with their check lines, and the
// holes cut through each mating body. Ported from `crates/doc/src/end_plate_mating.rs`; what its editor
// asks for on demand (scan lines past the plate, clearances, the faces beside a plate) is left out.

///|
/// The farthest a plate stands off its mating face and still finds it, mm.
const MAX_MATING_GAP : Double = 10.0

///|
/// How far the hole tool reaches past the member's faces at either end, mm.
const OVERSHOOT : Double = 0.5

///|
/// How nearly a face's outward normal must point against the plate's to face it (cosine).
const FACING : Double = 1.0 - 1.0e-6

///|
/// How far past a face, into its own material, another body is asked whether the face lies inside it.
const INSIDE_MATE : Double = 0.05

///|
/// The face an end plate bolts to: its body, its faces, how far the plate stands off it, and whether the
/// body is an Endplate Connector's plate.
priv struct MatingFace {
  body : Body
  faces : Array[Int32]
  gap : Double
  plate_body : Bool
}

///|
/// What a mating hole meets.
#derive(Eq)
priv enum HoleState {
  Clear
  /// An existing hole of the face at least its size: one bolt through both.
  Shared
  OnRoot
  OnCorner
  /// Structure behind the wall (a web, a stiffener) or standing in front of it.
  Behind
  Off
  /// Plate to plate: the other plate has no hole here.
  NoPartner
  /// Partly over an existing hole of the face.
  Overlap
}

///|
/// One kind of mating face: the ends whose scans match, relative to the plate.
#warnings("-unused_field")
priv struct MatingKind {
  label : String
  ends : Array[Int32]
  thickness : Double
  tube : Bool
  taper : Bool
  /// The face's loops, outer first then its holes, per region.
  outline : Array[Array[@values.Vec2]]
  holes : Array[HoleState]
  /// The verdicts at a grid of points over the plate, and along its own lines.
  plate_on : Array[WallVerdict]
  plate_lines : Array[Array[WallVerdict]]
  gap : Double
  plate_to_plate : String?
}

///|
/// What a connector found of its mating faces: the kinds, most ends first, and the check lines.
#warnings("-unused_field")
priv struct MatingReport {
  kinds : Array[MatingKind]
  lines : Array[String]
}

///|
/// One end's scan, and where its holes lie.
priv struct MateRead {
  number : Int32
  frame : EndFrame
  face : MatingFace
  label : String
  outline : Array[Array[@values.Vec2]]
  scan : WallScan
  tol : Double
  /// The plate's outward normal, and each hole's slot ends, in the feature's frame.
  axis : @values.Vec3
  slots : Array[(@values.Vec3, @values.Vec3)]
  /// The end's origin moved onto its mating face, and how deep each hole's tool cuts from it.
  face_at : @values.Vec3
  depths : Array[Double]
  /// Per hole, whether an earlier end's hole through the same body lies on its axis.
  through : Array[Bool]
}

///|
/// A candidate mating face: how far it lies beyond the plate's outer face, and its overlap with the
/// plate as a slab 1 mm thick in plate coordinates.
priv struct MateFound {
  gap : Double
  area : Double
  overlap : @brep.Brep
  face : Int32
  body : Body
  brep : @brep.Brep
}

///|
/// The kernel's zone tolerance for a model of a size (`zone_tolerance_for_size`): its steps from 0.5 to
/// 5e6 mm.
fn zone_of_size(size : Double) -> Double {
  if size <= 0.5 {
    1.0e-6
  } else if size <= 500.0 {
    1.0e-5
  } else if size <= 50000.0 {
    1.0e-4
  } else {
    1.0e-3
  }
}

///|
fn box_size(b : Box) -> Double {
  (b.hi - b.lo).len()
}

///|
/// Whether a box lies wholly outside `from..to` along `d` from `origin` (`misses`).
fn box_misses(
  b : Box,
  origin : @values.Vec3,
  d : @values.Vec3,
  from : Double,
  to : Double,
) -> Bool {
  let mut a = @double.infinity
  let mut z = @double.neg_infinity
  for x in [b.lo.x, b.hi.x] {
    for y in [b.lo.y, b.hi.y] {
      for w in [b.lo.z, b.hi.z] {
        let t = (@values.vec3(x, y, w) - origin).dot(d)
        a = fmin(a, t)
        z = fmax(z, t)
      }
    }
  }
  a.is_finite() && z.is_finite() && (z < from || a > to)
}

///|
/// A flat face as a region in a plane's coordinates: lines and arcs as they are, any other edge as
/// points along it.
fn flat_face_region(
  brep : @brep.Brep,
  face : @brep.Face,
  plane : @values.Plane,
) -> @values.Region2 raise Failure {
  let flat = (p : @values.Vec3) => {
    let r = p - plane.origin
    @values.vec2(r.dot(plane.x), r.dot(plane.y))
  }
  let loops : Array[(@values.Loop2, Double)] = []
  for ring in face.loops {
    guard ring is Edges(edges~) else {
      raise NotCovered("a mating face that closes in a point")
    }
    let segs : Array[@values.Seg2] = []
    for u in edges {
      let e = brep.edges[u.edge]
      let (t0, t1) = if u.forward {
        e.interval
      } else {
        (e.interval.1, e.interval.0)
      }
      let at = (s : Double) => flat(curve_point(e, t0 + (t1 - t0) * s))
      match e.curve {
        Line(..) => segs.push(Line(a=at(0.0), b=at(1.0)))
        Circle(frame~, radius~) => {
          let center = flat(frame.origin)
          let angle = (p : @values.Vec2) => {
            @det.atan2(p.y - center.y, p.x - center.x)
          }
          // eighths turn far less than half round: their sum is the whole sweep
          let mut sweep = 0.0
          let mut last = angle(at(0.0))
          let start = last
          for k in 1..<=8 {
            let next = angle(at(k.to_double() / 8.0))
            let mut d = next - last
            if d > @values.TAU / 2.0 {
              d = d - @values.TAU
            } else if d < -@values.TAU / 2.0 {
              d = d + @values.TAU
            }
            sweep = sweep + d
            last = next
          }
          segs.push(Arc(center~, radius~, start~, sweep~))
        }
        _ => {
          let ps = edge_points(e, 1.0e-3).map(flat)
          if !u.forward {
            ps.rev_in_place()
          }
          for k in 1..<ps.length() {
            segs.push(Line(a=ps[k - 1], b=ps[k]))
          }
        }
      }
    }
    let ring : @values.Loop2 = { segs, }
    loops.push((ring, @profile.Loop2Geom::signed_area(ring)))
  }
  let mut widest = 0
  for i, l in loops {
    if l.1.abs() > loops[widest].1.abs() {
      widest = i
    }
  }
  if loops.is_empty() {
    raise NotCovered("a mating face without an outline")
  }
  let turned = (l : (@values.Loop2, Double), ccw : Bool) => {
    if (l.1 > 0.0) == ccw {
      l.0
    } else {
      @profile.Loop2Geom::reversed(l.0)
    }
  }
  let holes = []
  for i, l in loops {
    if i != widest {
      holes.push(turned(l, false))
    }
  }
  { outer: turned(loops[widest], true), holes, }
}

///|
/// A flat face's plane and its unit normal out of the body; `None` for one that isn't flat, or has
/// material on both sides.
fn outward_flat(
  brep : @brep.Brep,
  face : @brep.Face,
) -> (@values.Vec3, @values.Vec3)? {
  guard flat_side(face.surface) is Some((on, normal)) &&
    looks_out(brep, face) is Some(forward) else {
    return None
  }
  Some((on, if forward { normal } else { -normal }))
}

///|
/// The overlap of a face with the plate, and its area.
fn mate_overlap(
  brep : @brep.Brep,
  face : @brep.Face,
  outer : @values.Plane,
  gap : Double,
  plate : @brep.Brep,
) -> (@brep.Brep, Double)? raise Failure {
  let at = {
    ..outer,
    origin: outer.origin + outer.x.cross(outer.y).scale(gap),
  }
  let region = flat_face_region(brep, face, at)
  let slab = prism_of(@values.plane_xy, region, 0.0, 1.0).brep
  guard boolean_brep(slab, plate, Intersect) is Some((both, _)) else {
    return None
  }
  Some((both, stock_mass(both).0))
}

///|
/// Whether most of `a`'s overlap with the plate lies inside `b`'s body just past `a`, into `a`'s own
/// material (`inside`). The original intersects sections there; here it is a slab a hair thick.
fn mate_inside(
  a : MateFound,
  b : MateFound,
  outer : @values.Plane,
) -> Bool raise Failure {
  if a.body.name == b.body.name {
    return false
  }
  let n = outer.x.cross(outer.y)
  let hair = 0.01
  // the overlap, 1 mm thick, squeezed to the hair's thickness by a cut
  let near = @geom.Aabb2::from_iter(
    a.overlap.vertices.iter().map(v => @values.vec2(v.point.x, v.point.y)),
  )
  let m = 1.0 + (near.max - near.min).len2().sqrt()
  let cutter : @values.Region2 = {
    outer: @values.Loop2::polygon([
      near.min - @values.vec2(m, m),
      @values.vec2(near.max.x + m, near.min.y - m),
      near.max + @values.vec2(m, m),
      @values.vec2(near.min.x - m, near.max.y + m),
    ]),
    holes: [],
  }
  let thin = prism_of(@values.plane_xy, cutter, 0.5 - hair, 0.5 + hair).brep
  guard boolean_brep(a.overlap, thin, Intersect) is Some((slab, _)) else {
    return false
  }
  let o = outer.origin + n.scale(a.gap + INSIDE_MATE - 0.5)
  let (x, y) = (outer.x, outer.y)
  let placed = moved_brep(slab, {
    columns: [
      [x.x, x.y, x.z, 0.0],
      [y.x, y.y, y.z, 0.0],
      [n.x, n.y, n.z, 0.0],
      [o.x, o.y, o.z, 1.0],
    ],
  })
  guard boolean_brep(placed, b.brep, Intersect) is Some((both, _)) else {
    return false
  }
  stock_mass(both).0 / (2.0 * hair) >= a.area / 2.0
}

///|
/// The face the plate of `fr` bolts to (`mating_face`): a flat face of a body facing the plate and
/// overlapping its outline, lying in the plate's outer face or up to `max_gap` beyond it (the nearest,
/// then the largest overlap); or up to `into` behind it, in a body the plate runs into. The face behind
/// wins only when most of the face in front lies inside its body. The face takes with it every other
/// flat face of its body in its plane that faces the plate and overlaps it. `outer` is right-handed with
/// the plate's outward normal.
fn Run::mating_face(
  self : Run,
  f : Feature,
  fr : EndFrame,
  outer : @values.Plane,
  outline : Array[@values.Vec2],
  max_gap : Double,
  into : Double,
) -> MatingFace? raise Failure {
  let n = outer.x.cross(outer.y)
  let plate = prism_of(
      @values.plane_xy,
      { outer: @values.Loop2::polygon(outline), holes: [], },
      -1.0,
      2.0,
    ).brep
  let mut front : MateFound? = None
  let backs : Array[MateFound] = []
  let offsets = object_in(self.document.root.get("body_offsets"))
  let bounds = @geom.Aabb2::from_iter(outline.iter())
  for b in self.bodies {
    // Bodies placed in another component or with an offset are not candidates.
    if b.name == fr.body ||
      b.component != f.component ||
      offsets.contains(b.name) {
      continue
    }
    guard b.shape.brep is Some(brep) else { continue }
    let box = exact_box(brep)
    let tol = zone_of_size(box_size(box))
    // A body whose box misses the plate's prism has no face to find.
    if box_misses(box, outer.origin, n, -into - tol, max_gap + tol) ||
      box_misses(
        box,
        outer.origin,
        outer.x,
        bounds.min.x - tol,
        bounds.max.x + tol,
      ) ||
      box_misses(
        box,
        outer.origin,
        outer.y,
        bounds.min.y - tol,
        bounds.max.y + tol,
      ) {
      continue
    }
    if !b.missing().is_empty() {
      raise NotCovered("a mating surface on a body that lacks a step")
    }
    let own = b.feature == f.id
    let mut back : MateFound? = None
    for i, face in brep.faces {
      guard flat_side(face.surface) is Some((on, normal)) else { continue }
      let gap = (on - outer.origin).dot(n)
      let parallel = normal.dot(n).abs() > FACING
      let behind = gap <= -tol
      if !parallel ||
        gap > max_gap + tol ||
        (behind && (own || gap <= -into + tol)) {
        continue
      }
      // Nearest first either side: by distance from the outer face.
      let slot = if behind { back } else { front }
      if slot is Some(s) && gap.abs() > s.gap.abs() + tol {
        continue
      }
      guard outward_flat(brep, face) is Some((_, out)) && out.dot(n) < -FACING else {
        continue
      }
      guard mate_overlap(brep, face, outer, gap, plate) is Some((overlap, area)) else {
        continue
      }
      if area > tol &&
        (match slot {
          None => true
          Some(s) => gap.abs() < s.gap.abs() - tol || area > s.area
        }) {
        let found = Some({ gap, area, overlap, face: i, body: b, brep, })
        if behind {
          back = found
        } else {
          front = found
        }
      }
    }
    if back is Some(found) {
      backs.push(found)
    }
  }
  // Behind, the nearest face that lies inside no other body behind; the nearest when each lies inside
  // another.
  stable_by(backs, (a, b) => b.gap.compare(a.gap))
  let mut back = backs.get(0)
  for i, a in backs {
    let mut free = true
    for j, b in backs {
      if j != i && free && mate_inside(a, b, outer) {
        free = false
      }
    }
    if free {
      back = Some(backs[i])
      break
    }
  }
  let found = match (front, back) {
    (Some(a), Some(b)) => if mate_inside(a, b, outer) { b } else { a }
    (Some(a), None) | (None, Some(a)) => a
    (None, None) => return None
  }
  // Its coplanar siblings in its body that face the plate and overlap it.
  let tol = zone_of_size(box_size(exact_box(found.brep)))
  let faces = [found.face]
  for i, face in found.brep.faces {
    if faces.length() >= MAX_WALL_FACES {
      break
    }
    guard i != found.face &&
      outward_flat(found.brep, face) is Some((on, out)) &&
      out.dot(n) < -FACING &&
      ((on - outer.origin).dot(n) - found.gap).abs() <= tol else {
      continue
    }
    if mate_overlap(found.brep, face, outer, found.gap, plate)
      is Some((_, area)) &&
      area > tol {
      faces.push(i)
    }
  }
  Some({
    body: found.body,
    faces,
    gap: found.gap,
    plate_body: self.document.feature(found.body.feature)
    is Some({ kind: "frame_end_plate", .. }),
  })
}

///|
fn[T] stable_by(items : Array[T], by : (T, T) -> Int32) -> Unit {
  for i in 1..<items.length() {
    let mut j = i
    while j > 0 && by(items[j - 1], items[j]) > 0 {
      items.swap(j - 1, j)
      j -= 1
    }
  }
}

///|
/// How deep the tool of a hole cuts, mm from the face, and whether it leaves the member there
/// (`hole_depth`).
fn hole_depth(
  scan : WallScan,
  range : (Int32, Int32),
  tol : Double,
) -> (Double, Bool) {
  let mut out = 0.0
  for k in range.0..<range.1 {
    out = fmax(out, scan.exits[k])
  }
  if out > tol {
    (out, true)
  } else {
    (scan.thickness, false)
  }
}

///|
/// The kind's label: the mating body's library profile and the face's role, `, turned 90°` when the face
/// runs along the plate's x; else `face of <body>` (`label`).
fn Run::mating_label(
  self : Run,
  b : Body,
  thickness : Double,
  long_x : Bool,
) -> String raise Failure {
  let plain = "face of \{b.name}"
  guard self.document.feature(b.feature)
    is Some({ kind: "frame_member", fields, .. }) &&
    fields.get("profile")
    is Some(Object({ "source": String("library"), "profile"? : spec, .. })) else {
    return plain
  }
  let profile = self.library_profile(spec).0 catch {
      NotCovered(why) => raise NotCovered(why)
      _ => return plain
    }
  let role = match profile {
    IBeam(web~, flange~, ..) | Channel(web~, flange~, ..) =>
      if (thickness - flange).abs() < (thickness - web).abs() {
        "flange"
      } else {
        "web"
      }
    _ => "face"
  }
  let name = match spec {
    Some(Object({ "size": String(size), .. })) => size.trim().to_owned()
    _ => profile.description()
  }
  "\{name} \{role}\{if long_x { ", turned 90°" } else { "" }}"
}

///|
/// One end's mating face and its scan (`read_end`): `None` when no face lies behind its plate.
fn Run::read_mate(
  self : Run,
  f : Feature,
  number : Int32,
  fr : EndFrame,
  ep : @frame.PlateNums,
  ask : @frame.PlateSamples,
  capsules : Array[(@values.Vec2, @values.Vec2)],
  outer_z : Double,
  max_gap : Double,
) -> MateRead? raise Failure {
  let h = fr.hand
  let n = fr.normal()
  // The query's frame has its z into the face: the plate's x turned with the hand.
  let flip = (q : @values.Vec2) => @values.vec2(q.x * h, q.y)
  let outer : @values.Plane = {
    ..fr.plane,
    origin: fr.plane.origin + n.scale(outer_z),
    x: fr.plane.x.scale(h),
  }
  let outline = ask.outline.map(flip)
  guard self.mating_face(f, fr, outer, outline, max_gap, ep.t) is Some(face) else {
    return None
  }
  guard face.body.shape.brep is Some(brep) else { return None }
  let size = box_size(exact_box(brep))
  let tol = zone_of_size(size)
  let face_at = outer.origin + n.scale(face.gap)
  let regions = face.faces.map(i => {
    flat_face_region(brep, brep.faces[i], { ..outer, origin: face_at, })
  })
  let loops = []
  for r in regions {
    for ring in [r.outer, ..r.holes] {
      loops.push(@profile.Loop2Geom::polyline(ring, 0.05).items.map(flip))
    }
  }
  // The face's long way: the member's axis, across which the tube test looks.
  let all = @geom.Aabb2::from_iter(loops.iter().flat_map(l => l.iter()))
  let long_x = all.max.x - all.min.x > all.max.y - all.min.y
  let q : WallQuery = {
    faces: face.faces,
    origin: face_at,
    x: outer.x,
    y: outer.y,
    section_axis: if long_x {
      outer.x
    } else {
      outer.y
    },
    reach: fmin(fmax(size, 1.0), MAX_WALL_REACH),
    front: fmin(fmax(fmax(ep.x1 - ep.x0, ep.y1 - ep.y0), 1.0), MAX_WALL_REACH),
    points: ask.points.map(flip),
    lines: ask.lines.map(l => (flip(l.0), flip(l.1))),
  }
  guard wall_scan(brep, q, tol) is Some(scan) else {
    raise NotCovered("the wall behind an end plate, which can't be scanned")
  }
  // Plate coordinates have the hand applied: the hand's x and its mirrored holes cancel.
  let at = (v : @values.Vec2) => fr.plane.to_world(v)
  Some({
    number,
    frame: fr,
    face,
    label: self.mating_label(face.body, scan.thickness, long_x),
    outline: loops,
    scan,
    tol,
    axis: n,
    slots: capsules.map(c => (at(c.0), at(c.1))),
    face_at,
    depths: ask.holes.map(range => hole_depth(scan, range, tol).0),
    through: [],
  })
}

///|
/// Whether hole `h` of `later` lies on the axis of a hole of `earlier`, both through one body (not an
/// Endplate Connector's plate), and that hole's cut reaches `later`'s face (`through_earlier`).
fn through_earlier(earlier : MateRead, later : MateRead, h : Int32) -> Bool {
  let tol = 2.0 * fmax(earlier.tol, later.tol)
  let n = earlier.axis
  let on_axis = (p : @values.Vec3, q : @values.Vec3) => {
    let d = p - q
    (d - n.scale(d.dot(n))).len() <= tol
  }
  let deep = (later.face_at - earlier.face_at).dot(n)
  let (a, b) = later.slots[h]
  if earlier.face.body.name != later.face.body.name ||
    earlier.face.plate_body ||
    later.axis.dot(n).abs() <= FACING {
    return false
  }
  for k, ends in earlier.slots {
    let (p, q) = ends
    if deep > -tol &&
      deep <= earlier.depths[k] + tol &&
      ((on_axis(a, p) && on_axis(b, q)) || (on_axis(a, q) && on_axis(b, p))) {
      return true
    }
  }
  false
}

///|
/// The verdicts of each scan line's runs.
fn run_verdicts(s : WallScan) -> Array[Array[WallVerdict]] {
  s.lines.map(runs => runs.map(r => r.verdict))
}

///|
/// Whether two ends' scans match relative to the plate (`same`).
fn same_mate(a : MateRead, b : MateRead, ask : @frame.PlateSamples) -> Bool {
  let tol = 2.0 * fmax(a.tol, b.tol)
  let (s, t) = (a.scan, b.scan)
  (s.thickness - t.thickness).abs() <= tol &&
  s.tube == t.tube &&
  s.taper == t.taper &&
  (a.face.gap - b.face.gap).abs() <= tol &&
  a.face.plate_body == b.face.plate_body &&
  (!a.face.plate_body || a.face.body.name == b.face.body.name) &&
  s.points == t.points &&
  a.through == b.through &&
  ask.holes.all(range => {
    for k in range.0..<range.1 {
      if (s.exits[k] - t.exits[k]).abs() > tol {
        return false
      }
    }
    true
  }) &&
  run_verdicts(s) == run_verdicts(t)
}

///|
/// The kind `r` stands for, for `ends` (`kind_of`).
fn MateRead::kind(
  self : MateRead,
  ends : Array[Int32],
  ask : @frame.PlateSamples,
) -> MatingKind {
  let holes = ask.holes.mapi((i, range) => {
    let seen = self.scan.points[range.0:range.1].to_owned()
    // An existing hole of the face round all of ours, or an earlier end's on its axis: one bolt
    // through both. Plate to plate, the other plate's holes are the only place for one.
    let shared = self.through[i] ||
      (!seen.is_empty() && seen.all(v => v == Open))
    if shared {
      return HoleState::Shared
    }
    if self.face.plate_body {
      return NoPartner
    }
    for
      state in [
        (WallVerdict::RootRadius, HoleState::OnRoot),
        (CornerRadius, OnCorner),
        (Behind, Behind),
        (Proud, Behind),
        (Off, Off),
        // Partly over an existing hole.
        (Open, Overlap),
      ] {
      if seen.contains(state.0) {
        return state.1
      }
    }
    Clear
  })
  {
    label: self.label,
    ends,
    thickness: self.scan.thickness,
    tube: self.scan.tube,
    taper: self.scan.taper,
    outline: self.outline,
    holes,
    plate_on: self.scan.points[ask.plate.0:ask.plate.1].to_owned(),
    plate_lines: run_verdicts(self.scan),
    gap: fmax(self.face.gap, 0.0),
    plate_to_plate: if self.face.plate_body {
      Some(self.face.body.name)
    } else {
      None
    },
  }
}

///|
/// What the plate runs onto that stops it sitting flat, each once (`plate_conflicts`).
fn MatingKind::plate_conflicts(self : MatingKind) -> Array[String] {
  let out = []
  for
    pair in [
      (WallVerdict::RootRadius, "root radius"),
      (CornerRadius, "corner radius"),
      (Proud, "flange"),
    ] {
    if self.plate_on.contains(pair.0) ||
      self.plate_lines.any(l => l.contains(pair.0)) {
      out.push(pair.1)
    }
  }
  out
}

///|
/// The plate whose holes make a tool (`hole_tool_nums`): its holes' bounds grown past their chamfers. Its
/// z runs into the member, the face at z = 2 × `OVERSHOOT`; where the holes leave the member it ends
/// 2 × `OVERSHOOT` past it with the bottom chamfer, else `OVERSHOOT` past `depth` without one.
fn hole_tool_nums(
  mates : @frame.PlateNums,
  holes : Array[@frame.HoleAt],
  depth : Double,
  exit : Bool,
) -> @frame.PlateNums {
  let reach = 2.0 * OVERSHOOT
  let grow = (d : Double) => if d > 0.0 { d + reach } else { d }
  let (top, bottom) = (mates.hole_top, mates.hole_bottom)
  let margin = mates.hole / 2.0 +
    mates.slot / 2.0 +
    fmax(top, bottom) +
    2.0 * reach +
    1.0
  let near = @geom.Aabb2::from_iter(
    holes.iter().map(h => @values.vec2(h.x, h.y)),
  )
  {
    x0: near.min.x - margin,
    x1: near.max.x + margin,
    y0: near.min.y - margin,
    y1: near.max.y + margin,
    t: reach + depth + (if exit { reach } else { OVERSHOOT }),
    hole: mates.hole,
    slot: mates.slot,
    limit: 0.0,
    corner: 0.0,
    top: 0.0,
    bottom: 0.0,
    hole_top: if exit {
      grow(bottom)
    } else {
      0.0
    },
    hole_bottom: grow(top),
  }
}

///|
/// The mating holes as one solid in plate coordinates (`hole_tool`): a slab inside the plate of `p`,
/// `OVERSHOOT` short of its faces and outline, less that plate with its chamfered holes.
fn hole_tool(
  p : @frame.PlateNums,
  holes : Array[@frame.HoleAt],
) -> @brep.Brep raise Failure {
  let plate = end_plate_solid(p, holes)
  let (lo, hi) = (
    @values.vec2(p.x0 + OVERSHOOT, p.y0 + OVERSHOOT),
    @values.vec2(p.x1 - OVERSHOOT, p.y1 - OVERSHOOT),
  )
  let slab : @values.Region2 = {
    outer: @values.Loop2::polygon([
      lo,
      @values.vec2(hi.x, lo.y),
      hi,
      @values.vec2(lo.x, hi.y),
    ]),
    holes: [],
  }
  let slab = prism_of(@values.plane_xy, slab, OVERSHOOT, p.t - OVERSHOOT).brep
  guard boolean_brep(slab, plate, Cut) is Some((tool, _)) else {
    raise Invalid("the hole tool came out empty")
  }
  tool
}

///|
/// The mating holes of the ends fitted (their place among the feature's ends and their frame), cut into
/// the bodies: their plates placed and nothing cut for them yet (`mate`). Per kind one hole tool for
/// holes of one depth; nothing is cut into an Endplate Connector's plate, nor where a hole is shared
/// with an existing one.
fn Run::mate_plates(
  self : Run,
  f : Feature,
  mark : String,
  ep : @frame.PlateNums,
  holes : Array[@frame.HoleAt],
  inward : Bool,
  ends : Array[(Map[String, Json], EndFrame)],
) -> MatingReport raise Failure {
  guard field(f.fields, "mating") is Some(Object(m)) &&
    m.keys().all(k => k is ("hole" | "slot" | "hole_top" | "hole_bottom")) else {
    raise bad_frame("an end plate's `mating`")
  }
  let mates : @frame.PlateNums = {
    ..ep,
    hole: if field(m, "hole") is Some(_) {
      self.value_of(m, "hole", Length)
    } else {
      ep.hole
    },
    slot: self.value_of(m, "slot", Length),
    hole_top: self.value_of(m, "hole_top", Length),
    hole_bottom: self.value_of(m, "hole_bottom", Length),
  }
  let finite = [
      ep.x0,
      ep.x1,
      ep.y0,
      ep.y1,
      ep.t,
      mates.hole,
      mates.slot,
      mates.hole_top,
      mates.hole_bottom,
    ].all(v => v.is_finite()) &&
    holes.all(h => h.x.is_finite() && h.y.is_finite())
  let wrong = if !finite {
    Some("they must be finite numbers")
  } else if mates.hole <= 0.0 {
    Some("the hole must be more than 0 mm")
  } else if mates.slot < 0.0 || mates.hole_top < 0.0 || mates.hole_bottom < 0.0 {
    Some("the slot and chamfers must be 0 mm or more")
  } else if !(ep.x1 > ep.x0 && ep.y1 > ep.y0) {
    Some("the plate has no area")
  } else {
    None
  }
  if wrong is Some(why) {
    return {
      kinds: [],
      lines: ["\{mark}: the mating holes' sizes don't evaluate: \{why}"],
    }
  }
  let ask = @frame.plate_samples(mates, holes, MAX_WALL_POINTS)
  let refused = ask.points.length() > MAX_WALL_POINTS
  let capsules = holes.map(h => @frame.slot_ends(h, mates.slot))
  let outer_z = if inward { 0.0 } else { ep.t }
  let reads : Array[MateRead] = []
  let nothing : Array[Int32] = []
  let unread : Array[Int32] = []
  for end in ends {
    let (json, fr) = end
    let number = whole(json.get("number")).unwrap_or(0UL).to_int()
    let gap = match json.get("member") {
      Some(Object(member_)) =>
        match whole(member_.get("feature")) {
          Some(id) =>
            match self.document.feature(id) {
              Some({ kind: "frame_member", fields, .. }) if field(fields, "gap")
                is Some(_) =>
                self.value_of(fields, "gap", Length) catch {
                  _ => 0.0
                }
              _ => 0.0
            }
          None => 0.0
        }
      _ => 0.0
    }
    let gap = if gap.is_finite() && gap > 0.0 {
      fmin(gap, MAX_MATING_GAP)
    } else {
      0.0
    }
    match self.read_mate(f, number, fr, ep, ask, capsules, outer_z, gap) {
      None => nothing.push(number)
      Some(_) if refused => unread.push(number)
      Some(r) => {
        let through = Array::makei(holes.length(), h => {
          reads.any(e => through_earlier(e, r, h))
        })
        reads.push({ ..r, through, })
      }
    }
  }
  // Group the ends whose scans match; most ends first.
  let groups : Array[(Int32, Array[Int32])] = []
  for i, r in reads {
    match groups.search_by(g => same_mate(reads[g.0], r, ask)) {
      Some(k) => groups[k].1.push(i)
      None => groups.push((i, [i]))
    }
  }
  stable_by(groups, (a, b) => b.1.length().compare(a.1.length()))
  let names = (ends : Array[Int32]) => ends.map(n => "\{mark}.\{n}").join(", ")
  let lines : Array[String] = []
  let info : Array[String] = []
  let failed : Array[String] = []
  let kinds = []
  let tools : Map[String, Array[(Operand, String)]] = Map([])
  for group in groups {
    let r = reads[group.0]
    let members = group.1.map(i => reads[i])
    let kind = r.kind(members.map(e => e.number), ask)
    let who = names(kind.ends)
    for i, h in kind.holes {
      let what = match h {
        OnRoot => "sits on the root radius"
        OnCorner => "sits on the corner radius"
        Behind => "sits on structure behind"
        Off => "sits off the member"
        Overlap => "overlaps an existing hole"
        _ => continue
      }
      lines.push("\{who}: hole \{i + 1} \{what}")
    }
    if kind.plate_to_plate is Some(other) && kind.holes.contains(NoPartner) {
      lines.push("\{who}: \{other} has no hole here")
    }
    // Plate to plate nothing is cut. Holes of one depth share a tool.
    let depths : Array[(Double, Bool, Array[@frame.HoleAt])] = []
    if kind.plate_to_plate is None {
      for i, h in kind.holes {
        if h == Shared {
          continue
        }
        let (depth, exit) = hole_depth(r.scan, ask.holes[i], r.tol)
        if depth <= r.tol {
          continue
        }
        match
          depths.search_by(t => {
            t.1 == exit && (t.0 - depth).abs() <= 2.0 * r.tol
          }) {
          Some(k) => depths[k].2.push(holes[i])
          None => depths.push((depth, exit, [holes[i]]))
        }
      }
    }
    for t in depths {
      let (depth, exit, at) = t
      let nums = hole_tool_nums(mates, at, depth, exit)
      let solids = both_hands(
        f,
        nums,
        at,
        members.map(e => e.frame),
        make=hole_tool,
        what="mating holes",
      ) catch {
        NotCovered(why) => raise NotCovered(why)
        e => {
          failed.push("\{who}: couldn't cut the mating holes: \{e.message()}")
          continue
        }
      }
      for e in members {
        // The tool's z = 0 lies its reach in front of the face.
        let tool = e.frame.plated(
          solids,
          outer_z + e.face.gap - 2.0 * OVERSHOOT,
        )
        let name = "\{mark}.\{e.number}"
        match tools.get(e.face.body.name) {
          Some(on) => on.push((tool, name))
          None => tools[e.face.body.name] = [(tool, name)]
        }
      }
    }
    for on in kind.plate_conflicts() {
      lines.push("\{who}: the plate runs onto the \{on}, so it can't sit flat")
    }
    let tenth = (x : Double) => {
      @frame.short(@values.round_half_away(x * 10.0) / 10.0)
    }
    if kind.gap > r.tol {
      lines.push("\{who}: plate is \{tenth(kind.gap)} mm off the face")
    }
    if r.face.gap < -r.tol {
      lines.push(
        "\{who}: plate runs \{tenth(-r.face.gap)} mm into \{kind.label}; turn on Fit Ends",
      )
    }
    if kind.taper {
      info.push("\{who}: taper washers needed")
    }
    kinds.push(kind)
  }
  if !unread.is_empty() {
    lines.push("\{names(unread)}: couldn't check the mating face")
  }
  if !nothing.is_empty() {
    info.push("\{names(nothing)}: nothing behind this plate")
  }
  let bodies = tools.keys().to_array()
  bodies.sort()
  for body in bodies {
    guard self.find(body) is Some(i) && tools.get(body) is Some(on) else {
      continue
    }
    let mut shape = self.bodies[i].shape
    for tool in on {
      shape = self.after_boolean(f, body, shape, tool.0, Cut)
    }
    if shape.brep is None {
      failed.push(
        "\{on.map(t => t.1).join(", ")}: couldn't cut the mating holes: cutting the mating holes left nothing of the member",
      )
      continue
    }
    self.change(i, shape)
  }
  // Warnings come first, the info lines last.
  { kinds, lines: [..failed, ..lines, ..info], }
}
