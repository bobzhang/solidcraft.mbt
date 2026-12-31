// Ported from `ordinate`, `Outline` and `crosses_inside` in
// crates/engine/src/drawing_dimension_paper.rs, `from_origin` of crates/doc/src/drawing/measure.rs,
// `spread_along` of line_maths.rs and `neighbours` of crates/engine/src/drawing_scene.rs: a set of
// distances from one origin, each a number at the end of a leader.

///|
/// How far short of the common line a leader whose number was moved turns towards it.
const JOG_MM : Double = 2.0

///|
const SHORTEST_SET_MM : Double = GAP_MM + JOG_MM + GAP_MM

///|
/// How much nearer a set that lies over another view is tried each time.
const SET_STEP_MM : Double = 1.0

///|
/// How far past the drawing space the boxes round it reach: further than any sheet.
const PAST_PAPER_MM : Double = 1.0e5

///|
/// Each target's distance from the first of `points` along the set's line, negative before it, and
/// the farthest.
fn measure_ordinate(
  basis : Plane,
  points : Array[Vec3],
  way : Way,
) -> (Array[Double], Double) raise DrawingError {
  require(points.length() >= 2, "a set has no targets")
  require(plane_is_valid(basis), "a view's basis is finite and orthonormal")
  require(
    points.all(point_of_model),
    "a model point is finite and within 1e12 mm of the origin",
  )
  let shown = points[1:].map(p => seen_on(basis, p - points[0]))
  let axis = way.axis(shown[shown.length() - 1])
  let line = match way {
    Horizontal | Vertical => LineCoords::turned(axis).unit
    Aligned => axis
    Along(_) => {
      let along = shown.map(s => s.dot(axis))
      let far = along.fold(init=0.0, (far, a) => {
        if a.abs() > far.abs() {
          a
        } else {
          far
        }
      })
      require(
        far.abs() > EPS,
        "a set's targets all lie in line with its origin along the line",
      )
      let last = along[along.length() - 1]
      let toward = if last.abs() > EPS { last } else { far }
      if toward < 0.0 {
        -axis
      } else {
        axis
      }
    }
  }
  let members = shown.map(s => {
    let value = s.dot(line)
    if value.abs() <= EPS {
      0.0
    } else {
      value
    }
  })
  let farthest = members.fold(init=0.0, (a, b) => {
    if b.abs() > a {
      b.abs()
    } else {
      a
    }
  })
  require(
    farthest > 0.0,
    "a set's targets all lie in line with its origin along the line",
  )
  (members, farthest)
}

///|
/// The places nearest to `ideal`, which come least first, that are at least `pitch` apart.
fn spread_along(ideal : Array[Double], pitch : Double) -> Array[Double]? {
  if !(finite(pitch) && pitch > 0.0) ||
    !ideal.all(finite) ||
    ideal.iter().fold(init=0.0, (m, x) => fmax(m, x.abs())) >=
    pitch * 1125899906842624.0 {
    return None
  }
  // Each block: the sum of its members' places less their spacing, and how many they are.
  let blocks : Array[(Double, Int32)] = []
  for i, x in ideal {
    blocks.push((x - pitch * i.to_double(), 1))
    while blocks is [.., (a, m), (b, k)] {
      if a / m.to_double() <= b / k.to_double() {
        break
      }
      ignore(blocks.pop())
      blocks[blocks.length() - 1] = (a + b, m + k)
    }
  }
  let out = []
  for block in blocks {
    for _ in 0..<block.1 {
      out.push(block.0 / block.1.to_double() + pitch * out.length().to_double())
    }
  }
  Some(out)
}

///|
/// Whether the piece of line from `a` to `b` passes inside `area`, not only along its edge.
fn crosses_inside(a : Vec2, b : Vec2, area : Aabb2) -> Bool {
  let inside = area.inflated(-EPS)
  if inside.is_empty() {
    return false
  }
  let d = b - a
  let mut from = 0.0
  let mut to = 1.0
  for
    one in [
      (-d.x, a.x - inside.min.x),
      (d.x, inside.max.x - a.x),
      (-d.y, a.y - inside.min.y),
      (d.y, inside.max.y - a.y),
    ] {
    let (towards, room) = one
    if towards == 0.0 {
      if room < 0.0 {
        return false
      }
    } else if towards < 0.0 {
      from = fmax(from, room / towards)
    } else {
      to = fmin(to, room / towards)
    }
  }
  from <= to
}

///|
/// What a set on the view at `centre` keeps off, from that centre: the other views' boxes, and
/// what lies outside the sheet's drawing space.
fn Drawing::neighbours(
  self : Drawing,
  sheet : Sheet,
  view : UInt64,
  centre : Vec2,
  shown : Array[ShownView],
) -> Array[Aabb2] {
  let out = []
  for one in shown {
    if one.id != view && one.boundary is Some(b) && !b.is_empty() {
      out.push(shifted(b, -centre))
    }
  }
  let room = self.room(sheet) catch { _ => return out }
  let (lo, hi, far) = (
    room.space.min - centre,
    room.space.max - centre,
    PAST_PAPER_MM,
  )
  out.append([
    { min: vec2(lo.x - far, lo.y - far), max: vec2(lo.x, hi.y + far), },
    { min: vec2(hi.x, lo.y - far), max: vec2(hi.x + far, hi.y + far), },
    { min: vec2(lo.x, lo.y - far), max: vec2(hi.x, lo.y), },
    { min: vec2(lo.x, hi.y), max: vec2(hi.x, hi.y + far), },
  ])
  if room.block is Some(block) {
    out.push(shifted(block, -centre))
  }
  out
}

///|
/// How far out `points` reach on `side` of the line, across it.
fn LineCoords::reach(
  self : LineCoords,
  points : Array[Vec2],
  side : Double,
) -> Double {
  side *
  points
  .iter()
  .fold(init=@double.neg_infinity, (far, p) => fmax(far, side * self.across(p)))
}

///|
/// The view's solid lines on its own axes, and the corners of the box round them.
fn outline_of(items : Array[Item], turn : Turn) -> (Array[Seg2], Array[Vec2]) {
  let lines : Array[Seg2] = []
  for item in items {
    if item is Stroke(path~, pattern=None, ..) {
      for seg in path {
        lines.push(@dims.turned_back(seg, turn.sin, turn.cos))
      }
    }
  }
  let mut b : Aabb2 = @geom.Aabb2::from_iter(Iter::empty())
  for seg in lines {
    b = b.union(seg.bounds())
  }
  if b.is_empty() {
    return (lines, [])
  }
  (lines, [b.min, vec2(b.max.x, b.min.y), b.max, vec2(b.min.x, b.max.y)])
}

///|
/// One number of a set: where its leader starts, turns and ends, and the number's middle.
priv struct OrdinateLeader {
  start : Vec2
  knee : Vec2?
  end : Vec2
  centre : Vec2
}

///|
/// An ordinate set: the origin's 0 and each target's distance, on leaders out to one line past the
/// outermost point, or past what the view draws. One that would lie over another view goes to the
/// other side or nearer.
fn OnView::ordinate(
  self : OnView,
  d : Dimension,
  way : Way,
  found : Measured,
  turn : Turn,
  points : Array[Vec2],
  cap : Double,
  each : (Int32) -> SetText raise DrawingError,
) -> Laid? raise DrawingError {
  guard points is [origin, .. targets] && targets is [.., last] else {
    return None
  }
  guard LineCoords::forward(way, last - origin) is Some(coords) else {
    return None
  }
  let places = [(origin, each(-1))]
  // The origin's 0 stands for the targets in line with it too.
  for i, target in targets {
    if found.members[i].abs() > EPS {
      places.push((target, each(i)))
    }
  }
  let order = Array::makei(places.length(), i => i)
  order.sort_by((i, j) => {
    let by = coords.along(places[i].0).compare(coords.along(places[j].0))
    if by != 0 {
      by
    } else {
      i.compare(j)
    }
  })
  let places = order.map(i => places[i])
  let pitch = places
    .iter()
    .fold(init=0.0, (most, p) => fmax(most, p.1.half.y * 2.0)) +
    GAP_MM
  let ideal = places.map(p => coords.along(p.0))
  guard spread_along(ideal, pitch) is Some(spread) &&
    LineCoords::forward(Aligned, coords.normal) is Some(reads) else {
    return None
  }
  let reading = reads.unit
  let at = (along : Double, across : Double) => {
    coords.unit.scale(along) + coords.normal.scale(across)
  }
  let (lines, corners) = outline_of(self.items, turn)
  let reach = [..points, ..corners]
  let moved = (i : Int32) => (spread[i] - ideal[i]).abs() > SAME_POINT_MM
  // Where each leader starts doesn't depend on how far out the set goes.
  let starts = (side : Double) => {
    let near = coords.reach(reach, side) + side * SHORTEST_SET_MM
    places.mapi((i, p) => {
      let knee = if moved(i) { near - side * JOG_MM } else { near }
      @dims.clear_start(
        p.0,
        coords.normal.scale(side),
        side * (knee - coords.across(p.0)),
        lines,
        GAP_MM,
      )
    })
  }
  let sides = [(1.0, starts(1.0)), (-1.0, starts(-1.0))]
  let lay = (side : Double, distance : Double) => {
    let starts = if side > 0.0 { sides[0].1 } else { sides[1].1 }
    let end = coords.reach(reach, side) + side * fmax(distance, SHORTEST_SET_MM)
    places.mapi((i, p) => {
      let (want, got) = (ideal[i], spread[i])
      let turned = moved(i)
      (
        {
          start: starts[i],
          knee: if turned {
            Some(at(want, end - side * JOG_MM))
          } else {
            None
          },
          end: at(if turned { got } else { want }, end),
          centre: at(got, end + side * (GAP_MM + p.1.half.x)),
        } : OrdinateLeader)
    })
  }
  let dir = turn.reading(reading)
  let keeps_off = (side : Double, distance : Double) => {
    let laid = lay(side, distance)
    for i, one in laid {
      let (start, end) = (turn.on(one.start), turn.on(one.end))
      let knee = one.knee.map(p => turn.on(p))
      let (a, b, c, e) = text_box(turn.on(one.centre), dir, places[i].1.half)
      let number : Aabb2 = @geom.Aabb2::from_iter([a, b, c, e].iter())
      for other in self.neighbours {
        if shares_area(number, other) ||
          crosses_inside(start, knee.unwrap_or(end), other) ||
          (knee is Some(knee) && crosses_inside(knee, end, other)) {
          return false
        }
      }
    }
    true
  }
  let side = if d.offset < 0.0 { -1.0 } else { 1.0 }
  let out = d.offset.abs()
  let nearest = STACK_MM * cap / TEXT_MM
  let chosen = if self.neighbours.is_empty() || keeps_off(side, out) {
    (side, out)
  } else {
    let nearer = []
    if out > nearest {
      let mut k = 1
      while out - SET_STEP_MM * k.to_double() > nearest {
        nearer.push(out - SET_STEP_MM * k.to_double())
        k += 1
      }
      nearer.push(nearest)
    }
    let tries = [
      (-side, out),
      ..nearer.map(at => (side, at)),
      ..nearer.map(at => (-side, at)),
    ]
    tries.iter().find_first(t => keeps_off(t.0, t.1)).unwrap_or((side, out))
  }
  let width = self.group.narrow()
  let items = []
  let boxes = []
  let texts = []
  let mut drawn : Array[Array[Vec2]] = []
  for i, one in lay(chosen.0, chosen.1) {
    let line = match one.knee {
      Some(knee) => [one.start, knee, one.end]
      None => [one.start, one.end]
    }
    let line = line.map(p => turn.on(p))
    if !drawn.iter().any(other => covers(line, other, SAME_POINT_MM)) {
      drawn = drawn.filter(other => !covers(other, line, SAME_POINT_MM))
      drawn.push(line)
    }
    let (_, text) = places[i]
    let centre = turn.on(one.centre)
    if !text.runs.is_empty() {
      boxes.push(text_box(centre, dir, text.half))
    }
    texts.append(text.placed(cap, centre, dir))
  }
  for line in drawn {
    if polyline(line, width) is Some(item) {
      items.push(item)
    }
  }
  items.append(texts)
  Some({
    items,
    lines: [],
    boxes,
    measured: [],
    extensions: [],
    by_size: found.by_size,
    by_place: false,
  })
}
