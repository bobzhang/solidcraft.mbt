// Thin walls: the regions a wall of constant thickness covers along sketch curves. Ported from
// `crates/sketch/src/thin.rs`, this file its entry points and `union_wall`.
//
// Curves that meet end to end are walked as one chain. The wall runs `inside` to the left of
// each chain and `outside` to its right. A closed chain runs counter-clockwise, an open one so
// that it bends to the left, a straight one the way its first listed curve was drawn. A chain
// that no other curve meets is built from its own two sides where that outline is clean; every
// other one is built as the union of a band along every segment and a mitre at every corner.

///|
/// Most curve segments one wall is built along.
pub const MAX_THIN_SEGMENTS : Int32 = 2000

///|
/// End points closer than this are one vertex of the curves (mm).
const MERGE_TOL : Double = 1.0e-6

///|
/// A mitre longer than this many wall thicknesses is cut off square (a bevel).
const MITRE_LIMIT : Double = 4.0

///|
/// The line a band ends on at a corner is drawn at most this many wall thicknesses long.
const MAX_CORNER_CUT : Double = 64.0

///|
/// Free-form offsets are approximated by cubics within this distance (mm).
const FIT_TOL : Double = 1.0e-4

///|
/// Most cubic pieces the offset of one free-form segment is approximated with.
const MAX_FIT_PIECES : Int32 = 256

///|
/// Parts of a wall's outline closer than this (mm), and separate walls closer than this, are
/// built by the union.
const CLEAR_GAP : Double = 1.0e-3

///|
/// Parts of an outline closer than this along it (mm) may come close, but not cross.
const CLEAR_SKIP : Double = 1.0e-2

///|
/// Most chord pairs the checks of one outline compare before they give up.
const MAX_CHECK_WORK : Int32 = 4000000

///|
/// Chords for finding where two pieces of an outline cross lie this close to them (mm).
const CROSS_TOL : Double = 1.0e-5

///|
fn bad(message : String) -> @sketch.SketchError {
  Invalid(message)
}

///|
/// A region of a wall.
pub struct ThinRegion {
  region : @values.Region2
  /// It is the wall of one closed chain that no other curve meets: its outline is the chain's
  /// outer side and its one hole the inner side.
  closed : Bool
}

///|
/// Each segment of a wall's `region` (outline, then holes), for a free-form one with the curve
/// of `curves` it is an offset of and the side, true for the left of the curve as drawn.
pub fn offset_owners(
  curves : Array[Array[@values.Seg2]],
  region : @values.Region2,
  left : Double,
  right : Double,
) -> Array[(@values.Seg2, (Int32, Bool)?)] {
  let close = fmax(1.0e-3, fmax(left, right) * 1.0e-6)
  let owner = (s : @values.Seg2) => {
    if s is (Line(..) | Arc(..)) {
      return None
    }
    let m = s.point_at(0.5)
    let mut found = None
    for k, pieces in curves {
      let near = pieces.map(p => {
        let u = p.closest_param(m)
        (p.point_at(u).dist(m), p, u)
      })
      guard least_by(near, x => x.0) is Some((d, p, u)) else { continue }
      if (d - left).abs() <= close || (d - right).abs() <= close {
        if found is Some(_) {
          return None
        }
        found = Some((k, p.derivative(u).cross(m - p.point_at(u)) > 0.0))
      }
    }
    found
  }
  let out = []
  for l in region.loops() {
    for s in l.segs {
      out.push((s, owner(s)))
    }
  }
  out
}

///|
/// The regions of a wall `inside` thick to the left of the curves and `outside` to their right.
/// `curves` holds each selected curve's exact segments in its drawn direction, in the order the
/// curves were listed (`thin_wall_regions_closed`).
pub fn thin_wall_regions(
  curves : Array[Array[@values.Seg2]],
  inside : Double,
  outside : Double,
) -> Array[ThinRegion] raise @sketch.SketchError {
  let finite = (x : Double) => !x.is_nan() && !x.is_inf()
  if !(finite(inside) && finite(outside)) || inside < 0.0 || outside < 0.0 {
    raise bad("the wall thickness must be a positive length")
  }
  if inside + outside <= 1.0e-6 {
    raise bad("the wall thickness must be positive")
  }
  if fmax(inside, outside) > @sketch.MAX_COORD {
    raise bad("the wall thickness is too large")
  }
  // Every segment with the index of the curve it belongs to.
  let segs = []
  for k, curve in curves {
    for s in curve {
      if !seg_is_finite(s) {
        raise bad("a wall curve is not finite")
      }
      if s.length() > 1.0e-9 {
        segs.push((k, s))
      }
      if segs.length() > MAX_THIN_SEGMENTS {
        raise TooLarge
      }
    }
  }
  if segs.is_empty() {
    raise bad("a thin wall needs at least one curve")
  }
  let chains = chains(segs)
  // Every segment's offsets, both sides: a wall thicker than a free-form curve bends is
  // refused here, whichever way its chain is then built.
  let direct = []
  for chain in chains {
    let left = []
    let right = []
    for s in chain.segs {
      left.push(offset_seg(s, inside))
      right.push(offset_seg(s, -outside))
    }
    direct.push((left, right))
  }
  // Each chain's wall from its own two sides where that gives a clean outline.
  let direct = direct.mapi((k, sides) => {
    chain_wall(chains[k], sides.0, sides.1, inside, outside)
  })
  keep_walls_apart(chains, direct, fmax(inside, outside))
  let rest = []
  let regions = []
  for k, made in direct {
    match made {
      None => rest.push((k, chains[k]))
      Some(region) => {
        let chain = chains[k]
        let closed = chain.closed && chain.alone && region.holes.length() == 1
        regions.push((k, { region, closed, }))
      }
    }
  }
  if !rest.is_empty() {
    let alone = regions.is_empty()
    let built = union_wall(rest, inside, outside, !alone)
    if alone {
      return built.map(b => { region: b.1, closed: false, })
    }
    // The union's regions keep their own order.
    let mut after = 0
    for b in built {
      if b.0 > after {
        after = b.0
      }
      regions.push((after, { region: b.1, closed: false, }))
    }
    stable_sort(regions, (a, b) => a.0.compare(b.0))
  }
  regions.map(r => r.1)
}

///|
/// A segment's end at a vertex.
priv struct End {
  vertex : Int32
  at : @values.Vec2
  /// The direction away from the vertex, and the wall's thickness to its left and right.
  way : @values.Vec2
  left : Double
  right : Double
  band : Int32
  start : Bool
}

///|
/// `ends` by vertex and then by angle, cut into the ends of each vertex.
fn at_vertices(ends : Array[End]) -> Array[Array[End]] {
  stable_sort(ends, (a, b) => {
    let c = a.vertex.compare(b.vertex)
    if c != 0 {
      c
    } else {
      total_cmp(a.way.angle(), b.way.angle())
    }
  })
  let out : Array[Array[End]] = []
  for e in ends {
    match out {
      [.., last] if last[0].vertex == e.vertex => last.push(e)
      _ => out.push([e])
    }
  }
  out
}

///|
/// The wall along `chains` as the union of a band along every segment and a mitred piece at
/// every corner. Each chain comes with its place among all the wall's chains, and (when
/// `placed`) each region with the place of the chain that decides where it stands.
fn union_wall(
  chains : Array[(Int32, Chain)],
  inside : Double,
  outside : Double,
  placed : Bool,
) -> Array[(Int32, @values.Region2)] raise @sketch.SketchError {
  let bands : Array[Band] = []
  let boundary : Array[@values.Seg2] = []
  // The chain each outline segment was laid out for.
  let owners = []
  let ends : Array[End] = []
  for entry in chains {
    let (place, chain) = entry
    for k, s in chain.segs {
      guard chain.vertices.get(k) is Some((start_v, end_v)) else {
        raise bad("wall chain")
      }
      for side in [inside, -outside] {
        boundary.append(offset_seg(s, side))
      }
      for
        end in [
          (s.start(), s.start_tangent().perp()),
          (s.end(), s.end_tangent().perp()),
        ] {
        let (p, n) = end
        boundary.push(Line(a=p + n.scale(inside), b=p - n.scale(outside)))
      }
      while owners.length() < boundary.length() {
        owners.push(place)
      }
      ends.push({
        vertex: start_v,
        at: s.start(),
        way: s.start_tangent(),
        left: inside,
        right: outside,
        band: bands.length(),
        start: true,
      })
      ends.push({
        vertex: end_v,
        at: s.end(),
        way: -s.end_tangent(),
        left: outside,
        right: inside,
        band: bands.length(),
        start: false,
      })
      bands.push({ seg: s, left: inside, right: outside, cuts: [], })
    }
  }
  // Where exactly two segments meet at an angle, each band ends on the line from the vertex to
  // where the two walls' inner sides cross, so the two meet in a mitre.
  let groups = at_vertices(ends)
  for group in groups {
    guard group is [a, b] else { continue }
    guard a.way.normalized() is Some(ea) && b.way.normalized() is Some(eb) else {
      continue
    }
    let gap = rem_euclid(eb.angle() - ea.angle(), TAU)
    if (gap - PI).abs() <= 1.0e-7 {
      continue
    }
    // The inner side is the narrower angle between the two directions; `first` turns
    // counter-clockwise into it, `second` clockwise.
    let (first, second, efirst, esecond) = if gap < PI {
      (a, b, ea, eb)
    } else {
      (b, a, eb, ea)
    }
    let thickness = first.left
    if thickness <= 1.0e-12 {
      continue
    }
    guard bands.get(first.band) is Some(fb) &&
      bands.get(second.band) is Some(sb) else {
      continue
    }
    let vertex = first.at
    guard (efirst + esecond).normalized() is Some(bisector) else { continue }
    let half = 0.5 * (if gap < PI { gap } else { TAU - gap })
    let along_bisector = vertex +
      bisector.scale(thickness / fmax(@det.sin(half), 1.0e-9))
    // The walls' inner sides: left of `first`'s direction, right of `second`'s.
    let inner = (band : Band, at_start : Bool, left_of_direction : Bool) => {
      offset_shape(
        band.seg,
        if at_start == left_of_direction {
          thickness
        } else {
          -thickness
        },
      )
    }
    let crossing = match
      (inner(fb, first.start, true), inner(sb, second.start, false)) {
      (Some(x), Some(y)) =>
        least_by(
          @sketch.intersections(x, y).filter(p => {
            (p - vertex).dot(bisector) > 0.0 &&
            p.dist(vertex) <= 2.0 * along_bisector.dist(vertex) + thickness
          }),
          p => p.dist(vertex),
        )
      _ => None
    }
    let corner = crossing.unwrap_or(along_bisector)
    guard (corner - vertex).normalized() is Some(dir) else { continue }
    let corner = vertex +
      dir.scale(fmin(corner.dist(vertex), MAX_CORNER_CUT * thickness))
    for pair in [(first, efirst), (second, esecond)] {
      let (end, e) = pair
      if bands.get(end.band) is Some(band) {
        band.cuts.push({
          vertex,
          dir,
          keep: signum(dir.cross(e)),
          reach: corner.dist(vertex),
        })
      }
    }
    boundary.push(Line(a=vertex, b=corner))
  }
  // Close the outer side of every corner with a mitre (or a bevel where the mitre would run
  // far out).
  let fills : Array[@values.Loop2] = []
  for group in groups {
    if group.length() < 2 {
      continue
    }
    for i, a in group {
      let b = group[(i + 1) % group.length()]
      let gap = rem_euclid(b.way.angle() - a.way.angle(), TAU)
      if gap <= PI + 1.0e-7 {
        continue
      }
      let vertex = a.at
      let ui = a.way
      let uj = b.way
      let ti = a.left
      let tj = b.right
      if fmax(ti, tj) <= 0.0 {
        continue
      }
      let pi = vertex + ui.perp().scale(ti)
      let pj = b.at - uj.perp().scale(tj)
      let den = ui.cross(uj)
      let mut points = [vertex, pi, pj]
      if den.abs() > 1.0e-9 {
        let s = (pj - pi).cross(uj) / den
        let r = (pj - pi).cross(ui) / den
        let m = pi + ui.scale(s)
        if s <= 1.0e-12 &&
          r <= 1.0e-12 &&
          m.dist(vertex) <= MITRE_LIMIT * fmax(ti, tj) {
          points = [vertex, pi, m, pj]
        }
      }
      let fill = @values.Loop2::polygon(points)
      if fill.signed_area().abs() < 1.0e-10 {
        continue
      }
      for k in 1..<(points.length() - 1) {
        boundary.push(Line(a=points[k], b=points[k + 1]))
      }
      fills.push(fill)
    }
  }
  let inside_wall = (q : @values.Vec2) => {
    bands.any(b => b.contains(q)) || fills.any(f => f.contains(q))
  }
  // Lay the outlines out as a sketch, read its regions, and keep the ones in the wall.
  let (sketch, laid) = outline_sketch(boundary)
  // Each face in the wall with the chain of the first outline curve around it.
  let mut after_all = 0
  for entry in chains {
    if entry.0 + 1 > after_all {
      after_all = entry.0 + 1
    }
  }
  let index : Map[String, Int32] = Map([])
  for k, c in sketch.curves {
    index[c.id] = k
  }
  let place_of = (ids : Array[String]) => {
    let mut first : Int32? = None
    for id in ids {
      if index.get(id) is Some(k) && !(first is Some(f) && f <= k) {
        first = Some(k)
      }
    }
    if first is Some(k) &&
      laid.get(k) is Some(at) &&
      owners.get(at) is Some(place) {
      place
    } else {
      after_all
    }
  }
  let kept = []
  for p in @regions.find_profiles(sketch) {
    if inside_wall(p.region.interior_point()) {
      kept.push((place_of(p.outer_curves), p.region))
    }
  }
  if kept.is_empty() {
    raise bad("the wall has no area")
  }
  let merged = @regions.merge_regions(kept.map(k => k.1))
  if !placed || chains.length() < 2 {
    let place = match chains {
      [(place, _), ..] => place
      _ => 0
    }
    return merged.map(region => (place, region))
  }
  // The merge walks the faces' sides in order and starts a region at the first one left on its
  // outline, so a region stands where the first face with a side on its outline does.
  let outlines = merged.map(r => {
    r.outer.segs.map(s => (s, s.bounds().inflated(MERGE_TOL)))
  })
  let places : Array[Int32?] = Array::make(merged.length(), None)
  let mut left = merged.length()
  for entry in kept {
    if left == 0 {
      break
    }
    let (place, face) = entry
    for k, outline in outlines {
      if places[k] is Some(_) {
        continue
      }
      let on = (p : @values.Vec2) => {
        outline.any(side => {
          let (s, bounds) = side
          bounds.contains(p) &&
          s.point_at(s.closest_param(p)).dist(p) <= MERGE_TOL
        })
      }
      if face.outer.segs.any(s => on(s.mid())) {
        places[k] = Some(place)
        left -= 1
        break
      }
    }
  }
  merged.mapi((k, region) => (places[k].unwrap_or(after_all), region))
}

///|
fn seg_is_finite(s : @values.Seg2) -> Bool {
  let finite = (x : Double) => !x.is_nan() && !x.is_inf()
  let radius_ok = match s {
    Arc(radius~, start~, sweep~, ..) =>
      finite(radius) && finite(start) && finite(sweep)
    _ => true
  }
  radius_ok &&
  s.start().is_finite() &&
  s.end().is_finite() &&
  s.mid().is_finite()
}

///|
/// The outline segments as the curves of a sketch (duplicate lines once), and for each curve of
/// the sketch the outline segment it was made from.
fn outline_sketch(
  boundary : Array[@values.Seg2],
) -> (@sketch.Sketch, Array[Int32]) raise @sketch.SketchError {
  let sk = @sketch.Sketch::new()
  let lines : Array[(@values.Vec2, @values.Vec2)] = []
  let laid = []
  for at, s in boundary {
    match s {
      Line(a~, b~) => {
        if a.dist(b) <= 1.0e-9 {
          continue
        }
        if lines.any(l => {
            (l.0.dist(a) <= 1.0e-9 && l.1.dist(b) <= 1.0e-9) ||
            (l.0.dist(b) <= 1.0e-9 && l.1.dist(a) <= 1.0e-9)
          }) {
          continue
        }
        lines.push((a, b))
        sk.add_line(a, b) |> ignore
      }
      Arc(center~, sweep~, ..) => {
        let (p0, p1) = if sweep > 0.0 {
          (s.start(), s.end())
        } else {
          (s.end(), s.start())
        }
        sk.add_arc(center, p0, p1) |> ignore
      }
      Cubic(p0~, p1~, p2~, p3~) => {
        let pts = []
        for p in [p0, p1, p2, p3] {
          pts.push(sk.add_point(p))
        }
        sk.add_curve(@sketch.CurveKind::spline(pts, control=true, degree=3))
        |> ignore
      }
      _ => raise bad("not supported yet: this kind of wall curve")
    }
    while laid.length() < sk.curves.length() {
      laid.push(at)
    }
  }
  (sk, laid)
}
