// A bead laid in passes: round beads stacked in its section, layer on layer out of the corner
// (`crates/feature-weld/src/weld_passes.rs`). Straight beads only.

///|
/// The most layers of a layout, and the most passes in a layer.
const MOST_LAYERS = 20

///|
/// What one pass may lay, in millimetres, and the table that says so (AWS D1.1:2025, 5.8.2).
priv struct PassLimits {
  /// The tallest groove laid in one pass.
  root : Double
  fill : Double
  /// The largest leg of a fillet laid in one pass.
  fillet : Double
  /// A wider layer is split.
  width : Double?
  table : String
}

///|
/// The limits for a fillet or a groove by a process in a position; `None` where no table has them.
fn pass_limits(
  process : String?,
  position : String?,
  fillet~ : Bool,
) -> PassLimits? {
  let named = match process {
    Some(p) if !p.trim().is_empty() => Some(p.trim().to_owned())
    _ => None
  }
  let whole = named.unwrap_or("135")
  let mut end = whole.length()
  for i in 0..<whole.length() {
    if whole[i] == '+' || whole[i] == '-' {
      end = i
      break
    }
  }
  let group = whole[:end].trim().to_owned()
  let at = match position.unwrap_or(if fillet { "PB" } else { "PA" }) {
    "PA" => 0
    "PB" | "PC" => 1
    "PF" | "PG" | "PH" | "PJ" => 2
    _ => 3
  }
  let root = match group {
    "121" | "122" | "123" | "124" | "125" | "12" => @double.infinity
    _ => [10.0, 8.0, 12.0, 8.0][at]
  }
  let (fill, single, width, table) = match group {
    "111" => (5.0, [10.0, 8.0, 12.0, 8.0][at], None, "5.1")
    "121" | "122" | "123" | "124" | "125" | "12" if at < 2 =>
      (6.0, 8.0, Some(16.0), "5.2")
    "131" | "135" =>
      (
        6.0,
        [12.0, 10.0, 12.0, 8.0][at],
        Some([16.0, 16.0, 25.0, 16.0][at]),
        "5.3",
      )
    "132" | "133" | "136" | "138" =>
      (
        6.0,
        [12.0, 10.0, 12.0, 8.0][at],
        Some([16.0, 25.0, 25.0, 25.0][at]),
        "5.4",
      )
    _ => return None
  }
  let table = if named is None {
    "AWS D1.1:2025 Table 5.3, no process set: 135 taken"
  } else {
    "AWS D1.1:2025 Table \{table}"
  }
  Some({ root, fill, fillet: single, width, table, })
}

///|
/// Passes per layer, from the root out, for a section so high, so wide and of this area. `leg`: a
/// fillet's, each of whose layers has a pass more than the one under it. A wide layer is split,
/// and there are as many passes as the area takes. `None` where one pass lays it.
fn pass_layout(
  height : Double,
  width : Double,
  area : Double,
  leg : Double?,
  limits : PassLimits?,
  pass_height : Double?,
) -> Array[UInt32]? {
  // a height read off a body may be rounding more than a whole number of layers
  let height = height * (1.0 - 1.0e-12)
  let layers = match (pass_height, limits) {
    (Some(h), _) if h > 0.0 && !h.is_inf() => (height / h).ceil()
    (_, Some(l)) =>
      match leg {
        Some(leg) => {
          if leg <= l.fillet {
            return None
          }
          (leg / l.fillet).ceil()
        }
        None => {
          if height <= l.root {
            return None
          }
          (height / l.fill).ceil()
        }
      }
    _ => return None
  }
  if layers.is_nan() || layers.is_inf() {
    return None
  }
  let layers = layers.clamp(min=1.0, max=MOST_LAYERS.to_double()).to_int()
  let most = MOST_LAYERS
  let layout = Array::makei(layers, j => {
    let split = match limits {
      Some({ width: Some(w), .. }) =>
        (width * (j + 1).to_double() / layers.to_double() / w)
        .ceil()
        .clamp(min=1.0, max=most.to_double())
        .to_int()
      _ => 1
    }
    split.max(if leg is Some(_) { j + 1 } else { 1 }).min(most)
  })
  let least = match limits {
    Some({ width: Some(w), fill, .. }) =>
      (area / (w * fill)).ceil().clamp(min=0.0, max=400.0).to_int()
    _ => 0
  }
  let total = () => layout.fold(init=0, (a, b) => a + b)
  let mut j = layers
  while total() < least && layout.iter().any(m => m < most) {
    j = if j == 0 { layers - 1 } else { j - 1 }
    if layout[j] < most {
      layout[j] += 1
    }
  }
  if total() > 1 {
    Some(layout.map(m => m.reinterpret_as_uint()))
  } else {
    None
  }
}

///|
/// A straight bead's section: a plane halfway along it, and how far the bead runs either way.
priv struct Section {
  plane : Plane
  regions : Array[Region2]
  from : Double
  to : Double
  /// Its ends aren't square: each pass is kept to the bead.
  trimmed : Bool
}

///|
/// Twice the signed area a stretch sweeps about the origin; for a conic that of 32 chords.
fn swept_area(seg : Seg2) -> Double {
  match seg {
    Line(a~, b~) => a.x * b.y - a.y * b.x
    Arc(center~, radius~, start~, sweep~) => {
      let (s0, c0) = @det.sin_cos(start)
      let (s1, c1) = @det.sin_cos(start + sweep)
      radius * (center.x * (s1 - s0) - center.y * (c1 - c0) + radius * sweep)
    }
    Conic(a~, apex~, b~, w~) => {
      let mut sum = 0.0
      let mut last = a
      for i in 1..<=32 {
        let next = conic_at(a, apex, b, w, i.to_double() / 32.0)
        sum += last.x * next.y - last.y * next.x
        last = next
      }
      sum
    }
    _ => 0.0
  }
}

///|
fn conic_at(a : Vec2, apex : Vec2, b : Vec2, w : Double, t : Double) -> Vec2 {
  let (i, j, k) = ((1.0 - t) * (1.0 - t), 2.0 * t * (1.0 - t) * w, t * t)
  let sum = i + j + k
  {
    x: (a.x * i + apex.x * j + b.x * k) / sum,
    y: (a.y * i + apex.y * j + b.y * k) / sum,
  }
}

///|
fn loop_area(l : @values.Loop2) -> Double {
  l.segs.fold(init=0.0, (sum, seg) => sum + swept_area(seg)) / 2.0
}

///|
/// The area of regions made of lines and arcs; with conics about that.
fn regions_area(regions : Array[Region2]) -> Double {
  let mut area = 0.0
  for r in regions {
    area += loop_area(r.outer).abs()
    for h in r.holes {
      area -= loop_area(h).abs()
    }
  }
  area
}

///|
/// The outlines of the body's flat faces that look along the plane's normal and lie `off` from
/// it, in the plane's coordinates. `None` where one is not of lines and arcs.
fn cap_at(
  body : Part,
  plane : Plane,
  off : Double,
) -> Array[Region2]? raise Refusal {
  let n = cross(plane.x, plane.y)
  let flat = (p : Vec3) => {
    let v = p - plane.origin
    ({ x: dot(v, plane.x), y: dot(v, plane.y), } : Vec2)
  }
  let out = []
  for i, face in body.brep.faces {
    guard body.plane(i) is Some(at) &&
      dot(at.normal, n) > 1.0 - 1.0e-9 &&
      (dot(at.point - plane.origin, n) - off).abs() <= 1.0e-6 else {
      continue
    }
    let loops = []
    for l in face.loops {
      guard l is Edges(edges~) else { return None }
      let segs = []
      for use_ in edges {
        let edge = body.brep.edges[use_.edge]
        let rim = body.rim(use_.edge)
        let rim = if use_.forward { rim } else { rim.rev() }
        let (a, b) = (flat(rim[0]), flat(rim[rim.length() - 1]))
        match edge.curve {
          Line(..) => segs.push(line(a, b))
          Circle(frame~, radius~) => {
            let center = flat(frame.origin)
            let angle = (p : Vec2) => @det.atan2(p.y - center.y, p.x - center.x)
            let mut sweep = 0.0
            for k in 1..<rim.length() {
              let d = angle(flat(rim[k])) - angle(flat(rim[k - 1]))
              sweep += if d > PI {
                d - 2.0 * PI
              } else if d < -PI {
                d + 2.0 * PI
              } else {
                d
              }
            }
            segs.push(Arc(center~, radius~, start=angle(a), sweep~))
          }
          _ => return None
        }
      }
      loops.push(({ segs, } : @values.Loop2))
    }
    // the outline is the loop round the others
    let mut outer = 0
    for k, l in loops {
      if loop_area(l).abs() > loop_area(loops[outer]).abs() {
        outer = k
      }
    }
    let outline = loops[outer]
    let holes = []
    for k, l in loops {
      if k != outer {
        holes.push(l)
      }
    }
    out.push(({ outer: outline, holes, } : Region2))
  }
  Some(out)
}

///|
/// The section of a bead cut across `off` from the plane.
fn cut_at(
  bead : Part,
  plane : Plane,
  off : Double,
) -> Array[Region2]? raise Refusal {
  let (lo, hi) = bead.bounds()
  let r = 2.0 * length(hi - lo) + 1.0
  let middle = (lo + hi).scale(0.5)
  let c = middle - plane.origin
  let (u, v) = (dot(c, plane.x), dot(c, plane.y))
  let behind = extruded(
    plane,
    rectangle(u - r, v - r, u + r, v + r),
    off - r,
    off,
  )
  guard combined(bead, behind, Intersection) is Some(half) else { return None }
  cap_at(half, plane, off)
}

///|
fn rectangle(x0 : Double, y0 : Double, x1 : Double, y1 : Double) -> Region2 {
  {
    outer: @values.Loop2::polygon([
      { x: x0, y: y0, },
      { x: x1, y: y0, },
      { x: x1, y: y1, },
      { x: x0, y: y1, },
    ]),
    holes: [],
  }
}

///|
/// The box round regions: the low corner, the high one.
fn reach_of(regions : Array[Region2]) -> (Vec2, Vec2)? {
  @frame.profile_bounds(regions)
}

///|
/// The section of a bead that runs straight along the normal of `frame`, its ends square or cut;
/// `None` for any other.
fn section_of(bead : Part, frame : Plane) -> Section? raise Refusal {
  let n = cross(frame.x, frame.y)
  let mut from = 1.0e300
  let mut to = -1.0e300
  for v in bead.brep.vertices {
    let t = dot(v.point - frame.origin, n)
    from = from.min(t)
    to = to.max(t)
  }
  if from >= to {
    return None
  }
  let middle = (from + to) / 2.0
  let plane = { ..frame, origin: frame.origin + n.scale(middle), }
  let half = to - middle
  let volume = bead.volume()
  // rounding of the measured volume, a share of it
  let slack = 1.0e-4 * volume.max(1.0e-9)
  if cap_at(bead, plane, half) is Some(regions) &&
    !regions.is_empty() &&
    (regions_area(regions) * 2.0 * half - volume).abs() <= slack {
    return Some({ plane, regions, from: -half, to: half, trimmed: false, })
  }
  guard cut_at(bead, plane, 0.0) is Some(regions) && !regions.is_empty() else {
    return None
  }
  let area = regions_area(regions)
  let whole = area * 2.0 * half
  if (whole - volume).abs() <= slack {
    return Some({ plane, regions, from: -half, to: half, trimmed: false, })
  }
  if volume > whole {
    return None
  }
  guard reach_of(regions) is Some(box) else { return None }
  for off in [-half / 2.0, half / 2.0] {
    guard cut_at(bead, plane, off) is Some(there) &&
      reach_of(there) is Some(other) &&
      (regions_area(there) - area).abs() <= 1.0e-4 * area &&
      len2(other.0 - box.0) <= 1.0e-4 &&
      len2(other.1 - box.1) <= 1.0e-4 else {
      return None
    }
  }
  Some({ plane, regions, from: -half - 1.0, to: half + 1.0, trimmed: true, })
}

///|
/// The ellipse about `c` with the half axes `rx` and `ry`, of four conic quarters.
fn ellipse(c : Vec2, rx : Double, ry : Double) -> Region2 {
  let ways : Array[Vec2] = [
    { x: 1.0, y: 0.0, },
    { x: 0.0, y: 1.0, },
    { x: -1.0, y: 0.0, },
    { x: 0.0, y: -1.0, },
  ]
  let at = (x : Double, y : Double) => {
    ({ x: c.x + rx * x, y: c.y + ry * y, } : Vec2)
  }
  let segs = []
  for k in 0..<4 {
    let (p, q) = (ways[k], ways[(k + 1) % 4])
    segs.push(
      Seg2::Conic(
        a=at(p.x, p.y),
        apex=at(p.x + q.x, p.y + q.y),
        b=at(q.x, q.y),
        w=SQRT_2 / 2.0,
      ),
    )
  }
  { outer: { segs, }, holes: [], }
}

///|
fn without(
  a : Array[Region2],
  b : Array[Region2],
) -> Array[Region2] raise Refusal {
  made(() => @sheetmetal.flat_combine(a, b, union=false))
}

///|
/// What `a` has in common with one region without holes.
fn within(a : Array[Region2], b : Region2) -> Array[Region2] raise Refusal {
  guard reach_of(a) is Some((lo, hi)) && reach_of([b]) is Some((lo2, hi2)) else {
    return []
  }
  let round = rectangle(
    lo.x.min(lo2.x) - 1.0,
    lo.y.min(lo2.y) - 1.0,
    hi.x.max(hi2.x) + 1.0,
    hi.y.max(hi2.y) + 1.0,
  )
  without(a, [{ ..round, holes: [b.outer], }])
}

///|
/// How much of a pass's section, a share of it, a part of it must be to count.
const SLIVER = 1.0e-4

///|
/// The passes of a section, `layout` passes in each layer from the root out: each the ellipse
/// through the corners of its cell, kept to the bead, less those laid after it.
fn passes_in(
  section : Section,
  layout : Array[UInt32],
  bead : Part,
) -> Array[Part]? raise Refusal {
  guard reach_of(section.regions) is Some((lo, hi)) else { return None }
  let height = (hi.y - lo.y) / layout.length().to_double()
  let beads = []
  for j, m in layout {
    let from = lo.y + j.to_double() * height
    let to = lo.y + (j + 1).to_double() * height
    let layer = within(
      section.regions,
      rectangle(lo.x - 1.0, from, hi.x + 1.0, to),
    )
    guard reach_of(layer) is Some((a, b)) else { return None }
    let width = (b.x - a.x) / m.to_double()
    for i in 0..<m.reinterpret_as_int() {
      let c : Vec2 = {
        x: a.x + (i.to_double() + 0.5) * width,
        y: (from + to) / 2.0,
      }
      let round = ellipse(c, SQRT_2 * width / 2.0, SQRT_2 * height / 2.0)
      let kept = within(section.regions, round)
      if kept.is_empty() {
        refuse(
          "pass \{beads.length() + 1} lies wholly under the passes laid after it",
        )
      }
      beads.push((j, kept, round))
    }
  }
  let out = []
  for k, one in beads {
    let mut left = one.1
    for i in (k + 1)..<beads.length() {
      let later = beads[i]
      if later.0 > one.0 + 1 {
        break
      }
      // its whole ellipse: what lies outside the bead isn't in `left` anyway
      left = without(left, [later.2])
      if left.is_empty() {
        refuse("pass \{k + 1} lies wholly under the passes laid after it")
      }
    }
    // a sliver that hangs on the rest by a point is no pass of its own
    let least = SLIVER * regions_area(left)
    for region in left {
      if regions_area([region]) < least {
        continue
      }
      let pass = extruded(
        section.plane,
        swept_as(region, section.plane),
        section.from,
        section.to,
      )
      if !section.trimmed {
        out.push(pass)
      } else if combined(pass, bead, Intersection) is Some(pass) {
        out.push(pass)
      }
    }
  }
  Some(out)
}

///|
/// The region as it is swept: the ends of its curves on each other, which a cut leaves up to
/// 1e-7 apart, and a piece of an ellipse that the sweep takes for one of a circle an arc.
fn swept_as(region : Region2, plane : Plane) -> Region2 {
  let far = (p : Vec2) => {
    let v = plane.origin + plane.x.scale(p.x) + plane.y.scale(p.y)
    v.x.abs().max(v.y.abs()).max(v.z.abs())
  }
  let as_swept = (l : @values.Loop2) => {
    let segs = l.segs.copy()
    let n = segs.length()
    for i in 0..<n {
      let k = (i + 1) % n
      match (segs[i], segs[k]) {
        (Conic(a~, apex~, w~, ..), Line(a=p, ..) | Conic(a=p, ..)) =>
          segs[i] = Conic(a~, apex~, b=p, w~)
        (Line(b=p, ..), Conic(apex~, b~, w~, ..)) =>
          segs[k] = Conic(a=p, apex~, b~, w~)
        _ => ()
      }
    }
    for i, seg in segs {
      if seg is Conic(a~, b~, ..) &&
        arc_through(seg, 1.0e-9 * (1.0 + far(a).max(far(b)))) is Some(arc) {
        segs[i] = arc
      }
    }
    ({ segs, } : @values.Loop2)
  }
  { outer: as_swept(region.outer), holes: region.holes.map(as_swept), }
}

///|
/// The arc a curve is within `tol`, by the circle through three of its points and eight others.
fn arc_through(seg : Seg2, tol : Double) -> Seg2? {
  guard seg is Conic(a~, apex~, b~, w~) else { return None }
  let at = (t : Double) => conic_at(a, apex, b, w, t)
  let p = at(0.0)
  let q = at(0.45)
  let r = at(0.9)
  let (bx, by) = (q.x - p.x, q.y - p.y)
  let (cx, cy) = (r.x - p.x, r.y - p.y)
  let den = 2.0 * (bx * cy - by * cx)
  let (bb, cc) = (bx * bx + by * by, cx * cx + cy * cy)
  if den.abs() <= 1.0e-24 {
    return None
  }
  let center : Vec2 = {
    x: p.x + (cy * bb - by * cc) / den,
    y: p.y + (bx * cc - cx * bb) / den,
  }
  let radius = len2(p - center)
  if radius > 1.0e6 * (bb.sqrt() + len2(r - q)) {
    return None
  }
  for i in 1..<=7 {
    if (len2(at(i.to_double() / 7.0) - center) - radius).abs() > tol {
      return None
    }
  }
  let angle = (p : Vec2) => @det.atan2(p.y - center.y, p.x - center.x)
  let start = angle(p)
  let turn = angle(at(1.0)) - start
  // the way round that the three points go
  let sweep = if den > 0.0 {
    if turn < 0.0 {
      turn + 2.0 * PI
    } else {
      turn
    }
  } else if turn > 0.0 {
    turn - 2.0 * PI
  } else {
    turn
  }
  Some(Arc(center~, radius~, start~, sweep~))
}

///|
/// The frame a fillet's passes are read in: up out of the corner between the faces, and across.
/// The joint's root is with it.
fn pass_frame(
  joint : Joint,
  parts : Array[Part],
) -> (Plane, Vec3)? raise Refusal {
  guard on_both(joint.pair, parts) is Some((a, b)) else { return None }
  let (n1, n2) = (a.normal, b.normal)
  guard unit(n2 - n1.scale(dot(n1, n2))) is Some(t) else { return None }
  let slope = dot(t, n2)
  if slope.abs() < 1.0e-6 {
    return None
  }
  let (p, q) = joint.pair
  let root = p + t.scale(dot(q - p, n2) / slope)
  guard unit(n1 - n2) is Some(x) && unit(n1 + n2) is Some(y) else {
    return None
  }
  Some(({ origin: vec3(0.0, 0.0, 0.0), x, y, }, root))
}

///|
/// How far outside its section's box a joint's root may lie.
const NEAR_ROOT = 0.6

///|
/// The beads of `made` laid in passes, as the weld asks or as a standard's limit on one pass does.
fn lay_passes(
  s : @weld.Settings,
  size : Size,
  joints : Array[Joint],
  parts : Array[Part],
  made : Making,
) -> Unit raise Refusal {
  let asked = s.passes_shown && !s.passes.is_empty()
  let limits = pass_limits(s.process, s.position, fillet=true)
  let frames = joints.filter_map(j => pass_frame(j, parts))
  let out = []
  let mut count = 0
  let tell = (n : Notice) => {
    if !made.notices.contains(n) {
      made.notices.push(n)
    }
  }
  for bead in made.beads {
    let lumps = made_lumps(bead)
    let laid = []
    let mut any = false
    for piece in lumps {
      let mut section = None
      let mut frame = None
      for one in frames {
        if section_of(piece, one.0) is Some(found) &&
          reach_of(found.regions) is Some((lo, hi)) {
          let v = one.1 - found.plane.origin
          let (x, y) = (dot(v, found.plane.x), dot(v, found.plane.y))
          if x >= lo.x - NEAR_ROOT &&
            x <= hi.x + NEAR_ROOT &&
            y >= lo.y - NEAR_ROOT &&
            y <= hi.y + NEAR_ROOT {
            section = Some(found)
            frame = Some(one.0)
            break
          }
        }
      }
      guard section is Some(section) && frame is Some(frame) else {
        uncovered("a fillet laid in passes that is not one straight bead")
      }
      // layers side by side: the frame turned by a quarter
      let section = if s.passes_vertical {
        guard section_of(piece, { ..frame, x: frame.y, y: -frame.x, })
          is Some(turned) else {
          uncovered("a fillet laid in passes that is not one straight bead")
        }
        turned
      } else {
        section
      }
      guard reach_of(section.regions) is Some((lo, hi)) else {
        uncovered("a fillet laid in passes that is not one straight bead")
      }
      let layout = if asked {
        s.passes
      } else {
        match
          pass_layout(
            hi.y - lo.y,
            hi.x - lo.x,
            regions_area(section.regions),
            Some(size.largest()),
            limits,
            s.pass_height,
          ) {
          Some(layout) => {
            if s.pass_height is None && limits is Some(l) {
              tell(
                PassesByThemselves(
                  passes=layout.fold(init=0, (a, b) => a + b),
                  limit=l.fillet,
                  table=l.table,
                ),
              )
            }
            layout
          }
          None => [1]
        }
      }
      if layout.fold(init=0U, (a, b) => a + b) <= 1 {
        laid.push(piece)
        continue
      }
      guard passes_in(section, layout, piece) is Some(passes) else {
        uncovered("passes in this bead")
      }
      tell(PassLayout(layout))
      any = true
      count += 1
      for pass in passes {
        pass.pass_of = count
      }
      laid.append(passes)
    }
    if any {
      out.append(laid)
    } else {
      out.push(bead)
    }
  }
  made.beads = out
}

///|
fn made_lumps(bead : Part) -> Array[Part] raise Refusal {
  made(() => @boolean.lumps(bead.brep)).map(l => {
    let lump = Part::new("", l.brep)
    lump.pass_of = bead.pass_of
    lump
  })
}

///|
/// A groove's bead laid in passes, up from the root along the frame's y; what there is to tell
/// goes to `told`. The bead itself where one pass lays it, and where the passes a standard asks
/// for can't be drawn.
fn lay_groove(
  s : @weld.Settings,
  bead : Part,
  frame : Plane,
  number : Int32,
  told : Array[Notice],
) -> Array[Part] raise Refusal {
  let asked = s.passes_shown && !s.passes.is_empty()
  let limits = pass_limits(s.process, s.position, fillet=false)
  let frame = if s.passes_vertical {
    { ..frame, x: frame.y, y: -frame.x, }
  } else {
    frame
  }
  let section = section_of(bead, frame)
  guard section is Some(section) && reach_of(section.regions) is Some((lo, hi)) else {
    if asked || s.pass_height is Some(_) || limits is Some(_) {
      told.push(PassesNotShown)
    }
    return [bead]
  }
  let layout = if asked {
    s.passes
  } else {
    guard pass_layout(
        hi.y - lo.y,
        hi.x - lo.x,
        regions_area(section.regions),
        None,
        limits,
        s.pass_height,
      )
      is Some(layout) else {
      return [bead]
    }
    if s.pass_height is None && limits is Some(l) {
      told.push(
        PassesByThemselves(
          passes=layout.fold(init=0, (a, b) => a + b),
          limit=l.root,
          table=l.table,
        ),
      )
    }
    layout
  }
  if layout.fold(init=0U, (a, b) => a + b) <= 1 {
    return [bead]
  }
  let made = passes_in(section, layout, bead) catch {
    Refused(_) as e => if asked { raise e } else { None }
    e => raise e
  }
  guard made is Some(passes) else {
    if asked {
      uncovered("passes in this bead")
    }
    told.push(PassesNotShown)
    return [bead]
  }
  told.push(PassLayout(layout))
  for pass in passes {
    pass.pass_of = number
  }
  passes
}
