// Ported from crates/doc/src/drawing/flat_ref.rs and solidcore's
// crates/cad-geom/src/loop_lines.rs: what a dimension on a flat pattern view names on its body's
// flat, in the flat's own millimetres before the view turns it: a straight edge, a bend line, a
// corner of two straight edges or a round cut-out. It is saved where it lay and which way it faced,
// and a bend line and a cut-out with what made them.

///|
priv enum FlatRef {
  /// A point on a straight edge, and the way out of the material there.
  FlatEdge(Vec2, Vec2)
  /// A point on a bend line, its direction either way, how far its nearest neighbour was, and the
  /// key of the panel the bend makes.
  FlatBendLine(Vec2, Vec2, apart~ : Double?, made~ : String?)
  /// Where two straight edges meet, and the way out of the material of each.
  FlatCorner(Vec2, (Vec2, Vec2))
  /// The centre of a round cut-out, how far its nearest neighbour was, and what cut it.
  FlatHole(Vec2, apart~ : Double?, made~ : HoleMaker?)
}

///|
/// What cut a round cut-out: a cut's sketch curve, or a part of a hole tool.
priv struct HoleMaker {
  feature : UInt64
  drilled : Bool
  what : String
}

///|
/// The name of the wall along a cut-out so made.
fn HoleMaker::wall(self : HoleMaker) -> String {
  if self.drilled {
    "F\{self.feature}:\{self.what}"
  } else {
    "F\{self.feature}:side:\{self.what}"
  }
}

///|
/// How far, in sheet thicknesses, a bend line or a cut-out without a maker may have moved.
const REACH_THICKNESSES : Double = 5.0

///|
/// What two distances may differ by and still tie.
const TIE : Double = 1.0e-6

///|
/// How far apart the end of a piece and the start of the next may be and still be one point.
const MEET : Double = 1.0e-6

///|
fn read_flat_ref(json : Json) -> FlatRef raise DrawingError {
  let (kind, inner) = variant_of(json, "a place on a flat pattern")
  let pair = (json : Json) => {
    let v = as_numbers(json, 2, "a place on a flat pattern")
    vec2(v[0], v[1])
  }
  let real = (p : Vec2) => {
    require(
      p.x.abs() <= MAX_NUMBER && p.y.abs() <= MAX_NUMBER,
      "a place on a flat pattern is finite",
    )
    p
  }
  let unit = (p : Vec2) => {
    require(
      p.x.abs() <= 1.0 && p.y.abs() <= 1.0,
      "a direction on a flat pattern is at most 1 a component",
    )
    p
  }
  let apart = (f : Map[String, Json]) => {
    match given(f, "apart") {
      Some(json) => {
        let d = as_number(json, "a neighbour's distance")
        require(
          d > 0.0 && d <= MAX_NUMBER,
          "a neighbour's distance is positive",
        )
        Some(d)
      }
      None => None
    }
  }
  match kind {
    "edge" => {
      let f = fields_of(inner, "an edge of a flat pattern", ["at", "away"])
      FlatEdge(real(pair(needed(f, "at"))), unit(pair(needed(f, "away"))))
    }
    "bend" => {
      let f = fields_of(inner, "a bend of a flat pattern", [
        "at", "along", "apart", "made",
      ])
      FlatBendLine(
        real(pair(needed(f, "at"))),
        unit(pair(needed(f, "along"))),
        apart=apart(f),
        made=match given(f, "made") {
          Some(json) => Some(as_text(json, "what made a bend"))
          None => None
        },
      )
    }
    "corner" => {
      let f = fields_of(inner, "a corner of a flat pattern", ["at", "away"])
      guard as_list(needed(f, "away"), "a corner's edges") is [a, b] else {
        damaged("a corner of a flat pattern has two edges")
      }
      FlatCorner(real(pair(needed(f, "at"))), (unit(pair(a)), unit(pair(b))))
    }
    "hole" => {
      let f = fields_of(inner, "a hole of a flat pattern", [
        "at", "apart", "made",
      ])
      let made = match given(f, "made") {
        Some(json) => {
          let (kind, inner) = variant_of(json, "what made a cut-out")
          let (drilled, key) = match kind {
            "Hole" => (false, "curve")
            "Drill" => (true, "role")
            _ => damaged("a round cut-out isn't made by a `\{kind}`")
          }
          let f = fields_of(inner, "what made a cut-out", ["feature", key])
          Some({
            feature: read_number_id(needed(f, "feature")),
            drilled,
            what: as_text(needed(f, key), "what made a cut-out"),
          })
        }
        None => None
      }
      FlatHole(real(pair(needed(f, "at"))), apart=apart(f), made~)
    }
    _ => damaged("unknown place on a flat pattern `\{kind}`")
  }
}

///|
fn FlatRef::to_json(self : FlatRef) -> Json {
  let pair = (p : Vec2) => ([number(p.x), number(p.y)] : Json)
  let with_apart = (f : Map[String, Json], apart : Double?) => {
    if apart is Some(d) {
      f["apart"] = number(d)
    }
  }
  match self {
    FlatEdge(at, away) => { "edge": { "at": pair(at), "away": pair(away) } }
    FlatCorner(at, (a, b)) =>
      { "corner": { "at": pair(at), "away": [pair(a), pair(b)] } }
    FlatBendLine(at, along, apart~, made~) => {
      let f : Map[String, Json] = { "at": pair(at), "along": pair(along) }
      with_apart(f, apart)
      if made is Some(made) {
        f["made"] = Json::string(made)
      }
      { "bend": Json::object(f) }
    }
    FlatHole(at, apart~, made~) => {
      let f : Map[String, Json] = { "at": pair(at) }
      with_apart(f, apart)
      if made is Some({ feature, drilled, what, }) {
        f["made"] = if drilled {
          { "Drill": { "feature": number(feature.to_double()), "role": what } }
        } else {
          { "Hole": { "feature": number(feature.to_double()), "curve": what } }
        }
      }
      { "hole": Json::object(f) }
    }
  }
}

///|
/// A straight run of a loop, its consecutive lines along one line joined, and the way out of the
/// material.
priv struct StraightRun {
  a : Vec2
  b : Vec2
  away : Vec2
}

///|
fn same_way(a : Vec2, b : Vec2) -> Bool {
  a.dot(b) > SAME_WAY
}

///|
/// The straight runs of a loop and the corners where two of them meet, in the loop's order.
fn straight_runs(
  l : @values.Loop2,
  material_inside : Bool,
) -> (Array[StraightRun], Array[(Vec2, (Vec2, Vec2))]) {
  let material_left = (@profile.Loop2Geom::signed_area(l) > 0.0) ==
    material_inside
  let away = (dir : Vec2) => {
    if material_left {
      -dir.perp()
    } else {
      dir.perp()
    }
  }
  let pieces : Array[(Vec2, Vec2, Vec2)?] = []
  for seg in l.segs {
    guard seg is Line(a~, b~) else {
      pieces.push(None)
      continue
    }
    guard (b - a).normalized() is Some(dir) else { continue }
    match pieces.last() {
      Some(Some((start, end, way))) if end.dist(a) <= MEET && same_way(way, dir) =>
        pieces[pieces.length() - 1] = Some((start, b, way))
      _ => pieces.push(Some((a, b, dir)))
    }
  }
  if pieces is [Some((first_a, first_b, first_way)), .., Some((a, b, way))] &&
    b.dist(first_a) <= MEET &&
    same_way(way, first_way) {
    ignore(pieces.pop())
    pieces[0] = Some((a, first_b, first_way))
  }
  let runs = pieces.filter_map(p => {
    p.map(p => ({ a: p.0, b: p.1, away: away(p.2), } : StraightRun))
  })
  let corners = []
  let n = pieces.length()
  if n > 1 {
    for i in 0..<n {
      guard pieces[i] is Some((_, end, into)) &&
        pieces[(i + 1) % n] is Some((start, _, out)) else {
        continue
      }
      if end.dist(start) <= MEET && into.dot(out) <= SAME_WAY {
        corners.push((start, (away(into), away(out))))
      }
    }
  }
  (runs, corners)
}

///|
/// A loop that touches itself at a corner, parted there as the original has it: each part, and
/// whether the material is inside it. Any other loop is one part.
fn parted(
  l : @values.Loop2,
  material_inside : Bool,
) -> Array[(@values.Loop2, Bool)] {
  let left = (l : @values.Loop2) => @profile.Loop2Geom::signed_area(l) > 0.0
  let whole = left(l)
  let parts = []
  let path : Array[Seg2] = []
  for seg in l.segs {
    path.push(seg)
    let end = seg.end()
    let mut from : Int32? = None
    for i, s in path {
      if from is None && @profile.Seg2Geom::start(s).dist(end) <= MEET {
        from = Some(i)
      }
    }
    // The whole loop closes with its last piece.
    if from is Some(k) && (k > 0 || path.length() < l.segs.length()) {
      let segs = path[k:].to_owned()
      path.truncate(k)
      if segs.length() > 1 || segs[0] is Arc(..) {
        parts.push(({ segs, } : @values.Loop2))
      }
    }
  }
  if !path.is_empty() {
    parts.push({ segs: path, })
  }
  // The largest first, as the outline of what the others are cut from.
  parts.sort_by_key(l => -@profile.Loop2Geom::signed_area(l).abs())
  parts.map(l => (l, (left(l) == whole) == material_inside))
}

///|
/// The places of a flat a dimension can name.
priv struct FlatFeatures {
  edges : Array[StraightRun]
  corners : Array[(Vec2, (Vec2, Vec2))]
  /// Each round cut-out's centre and radius, and the names of the walls cuts left round it.
  holes : Array[(Vec2, Double, Array[String])]
  /// Each bend line, its bend's number, and the key of the panel the bend makes.
  bends : Array[(Int32, Vec2, Vec2, String?)]
  /// Whether the panel of every bend has the key the original gives it.
  bends_known : Bool
  thickness : Double
}

///|
/// Whether a place was found by nothing but where it was saved.
priv struct FlatSpot {
  line : (Vec2, Vec2)?
  point : Vec2
  by_place : Bool
}

///|
fn FlatFeatures::of(
  flat : @build.FlatDrawing,
  makers : @sheetmetal.FlatMakers,
) -> FlatFeatures {
  let edges = []
  let corners = []
  let holes = []
  let add = (found : (Array[StraightRun], Array[(Vec2, (Vec2, Vec2))])) => {
    edges.append(found.0)
    corners.append(found.1)
  }
  let small = fmax(flat.sheet.thickness * 1.0e-3, 1.0e-6)
  for region in flat.sheet.regions {
    for part in parted(region.outer, true) {
      add(straight_runs(part.0, part.1))
    }
    for hole in region.holes {
      match whole_circle(hole) {
        Some((centre, radius)) => {
          let walls = []
          for edge in makers.holes {
            let (seg, name) = edge
            if [0.0, 0.5, 1.0]
              .iter()
              .all(u => {
                (@profile.Seg2Geom::point_at(seg, u).dist(centre) - radius).abs() <=
                small
              }) &&
              !walls.contains(name) {
              walls.push(name)
            }
          }
          holes.push((centre, radius, walls))
        }
        None =>
          for part in parted(hole, false) {
            add(straight_runs(part.0, part.1))
          }
      }
    }
  }
  let bends = flat.sheet.bends.map(b => {
    (b.number, b.start, b.end, makers.bends.get(b.number - 1).bind(key => key))
  })
  {
    edges,
    corners,
    holes,
    bends,
    bends_known: makers.bends.all(key => key is Some(key) && plain_key(key)),
    thickness: flat.sheet.thickness,
  }
}

///|
fn off_line(p : Vec2, a : Vec2, b : Vec2) -> Double {
  @profile.Seg2Geom::distance_to(Seg2::Line(a~, b~), p)
}

///|
fn parallel(a : (Vec2, Vec2), b : (Vec2, Vec2)) -> Bool {
  (a.1 - a.0).normalized() is Some(u) &&
  (b.1 - b.0).normalized() is Some(v) &&
  u.dot(v).abs() > SAME_WAY
}

///|
/// The nearest of `found` within `reach`: lost when there is none, ambiguous when two tie.
fn[T] nearest_within(
  found : Array[(Double, T)],
  reach : Double,
  lost : String,
) -> (Double, T) raise DrawingError {
  let near = found.filter(f => f.0 <= reach)
  let order = Array::makei(near.length(), i => i)
  order.sort_by((i, j) => {
    match near[i].0.compare(near[j].0) {
      0 => i - j
      c => c
    }
  })
  match order {
    [] => raise Invalid(lost)
    [i, j, ..] if near[j].0 - near[i].0 <= TIE => raise Invalid(AMBIGUOUS)
    [i, ..] => near[i]
  }
}

///|
const AMBIGUOUS : String = "more than one place of the flat pattern may be the one it measures"

///|
/// The nearest of `found` within `reach`, while it lies less than half way to its nearest
/// neighbour, as that was saved and as it is now.
fn[T] clearly_one(
  found : Array[(Double, T)],
  reach : Double,
  apart : Double?,
  gap : (T) -> Double?,
  lost : String,
) -> T raise DrawingError {
  let (moved, place) = nearest_within(found, reach, lost)
  let half_way = fmin(
    apart.map(d => d / 2.0).unwrap_or(@double.infinity),
    gap(place).map(d => d / 2.0).unwrap_or(@double.infinity),
  )
  if moved < half_way {
    place
  } else {
    raise Invalid(AMBIGUOUS)
  }
}

///|
/// The one of `found`, all facing the saved way, that is meant: the only one however far it moved,
/// else the nearest within `reach`.
fn[T] followed(
  found : Array[(Double, T)],
  reach : Double,
  lost : String,
) -> T raise DrawingError {
  match found {
    [only] => only.1
    [] => raise Invalid(lost)
    _ => nearest_within(found, reach, AMBIGUOUS).1
  }
}

///|
fn FlatFeatures::hole_gap(self : FlatFeatures, centre : Vec2) -> Double? {
  least(self.holes.map(h => h.0.dist(centre)))
}

///|
fn FlatFeatures::bend_gap(self : FlatFeatures, line : (Vec2, Vec2)) -> Double? {
  let middle = line.0.lerp(line.1, 0.5)
  least(
    self.bends
    .filter(b => parallel((b.1, b.2), line))
    .map(b => off_line(middle, b.1, b.2)),
  )
}

///|
/// The least of distances that are more than a tie.
fn least(all : Array[Double]) -> Double? {
  let mut out = None
  for d in all {
    if d > TIE && !(out is Some(l) && l <= d) {
      out = Some(d)
    }
  }
  out
}

///|
/// Where a reference is on this flat.
fn FlatFeatures::find(
  self : FlatFeatures,
  r : FlatRef,
) -> FlatSpot raise DrawingError {
  let reach = REACH_THICKNESSES * self.thickness
  let gone = (what : String) => "the flat pattern has no \{what} now"
  let on_line = (line : (Vec2, Vec2), by_place : Bool) => {
    ({ line: Some(line), point: line.0, by_place, } : FlatSpot)
  }
  match r {
    FlatEdge(at, away) => {
      let found = self.edges
        .filter(e => same_way(e.away, away))
        .map(e => (off_line(at, e.a, e.b), (e.a, e.b)))
      on_line(
        followed(found, reach, gone("straight edge facing that way")),
        false,
      )
    }
    FlatBendLine(at, along, made=Some(made), ..) => {
      let way = (vec2(0.0, 0.0), along)
      let near = (found : Array[(Int32, Vec2, Vec2, String?)]) => {
        let mut best : (Double, (Vec2, Vec2))? = None
        for b in found {
          let d = off_line(at, b.1, b.2)
          if !(best is Some((least, _)) && least <= d) {
            best = Some((d, (b.1, b.2)))
          }
        }
        best
      }
      if near(self.bends.filter(b => b.3 == Some(made))) is Some((_, line)) {
        return on_line(line, false)
      }
      // The panel's key can read otherwise here: a bend line that lies where it was saved is taken,
      // and said to be told by its place.
      match near(self.bends.filter(b => parallel((b.1, b.2), way))) {
        Some((d, line)) if d <= TIE => on_line(line, true)
        _ =>
          if self.bends_known {
            raise Invalid(gone("bend making that flange"))
          } else {
            raise NotYet("finding the bend line of a dimension again")
          }
      }
    }
    FlatBendLine(at, along, apart~, made=None) => {
      let way = (vec2(0.0, 0.0), along)
      let found = self.bends
        .filter(b => parallel((b.1, b.2), way))
        .map(b => (off_line(at, b.1, b.2), (b.1, b.2)))
      on_line(
        clearly_one(
          found,
          reach,
          apart,
          line => self.bend_gap(line),
          gone("bend line there"),
        ),
        false,
      )
    }
    FlatCorner(at, (a, b)) => {
      let found = self.corners
        .filter(c => same_way(c.1.0, a) && same_way(c.1.1, b))
        .map(c => (c.0.dist(at), c.0))
      let point = followed(
        found,
        reach,
        gone("corner between edges facing those ways"),
      )
      { line: None, point, by_place: false, }
    }
    FlatHole(_, ..) => {
      let (point, _, by_place) = self.hole(r)
      { line: None, point, by_place, }
    }
  }
}

///|
/// The round cut-out a reference names: its centre and radius, and whether only its place told.
fn FlatFeatures::hole(
  self : FlatFeatures,
  r : FlatRef,
) -> (Vec2, Double, Bool) raise DrawingError {
  guard r is FlatHole(at, apart~, made~) else {
    raise Invalid("a flat pattern radius or diameter is a round cut-out's")
  }
  let one = (found : Array[(Vec2, Double, Array[String])]) => {
    clearly_one(
      found.map(h => (h.0.dist(at), (h.0, h.1))),
      REACH_THICKNESSES * self.thickness,
      apart,
      h => self.hole_gap(h.0),
      "the flat pattern has no round cut-out there now",
    )
  }
  guard made is Some(maker) else {
    let (centre, radius) = one(self.holes)
    return (centre, radius, false)
  }
  let wall = maker.wall()
  match self.holes.filter(h => h.2.contains(wall)) {
    [only] => (only.0, only.1, false)
    [] =>
      match self.holes.filter(h => h.0.dist(at) <= TIE) {
        [only] => (only.0, only.1, true)
        _ => raise Invalid("the cut that made the round cut-out has none now")
      }
    mine => {
      let (centre, radius) = one(mine)
      (centre, radius, false)
    }
  }
}

///|
/// The two points a distance between two places is measured between: from a point to its foot on a
/// line, and between two parallel lines where they face each other.
fn flat_span(a : FlatSpot, b : FlatSpot) -> (Vec2, Vec2) raise DrawingError {
  let foot = (p : Vec2, line : (Vec2, Vec2)) => {
    guard (line.1 - line.0).normalized() is Some(along) else {
      raise Invalid("a flat pattern edge or bend line has no length")
    }
    line.0 + along.scale((p - line.0).dot(along))
  }
  match (a.line, b.line) {
    (None, None) => (a.point, b.point)
    (None, Some(line)) => (a.point, foot(a.point, line))
    (Some(line), None) => (foot(b.point, line), b.point)
    (Some(l), Some(m)) => {
      guard parallel(l, m) && (l.1 - l.0).normalized() is Some(along) else {
        raise Invalid(
          "its two lines aren't parallel: dimension a corner or a hole to a line instead",
        )
      }
      let length = (l.1 - l.0).dot(along)
      let (t0, t1) = ((m.0 - l.0).dot(along), (m.1 - l.0).dot(along))
      let (low, high) = (fmax(fmin(t0, t1), 0.0), fmin(fmax(t0, t1), length))
      let t = if low <= high {
        (low + high) / 2.0
      } else if fmax(t0, t1) < 0.0 {
        0.0
      } else {
        length
      }
      let on = l.0 + along.scale(t)
      (on, foot(on, m))
    }
  }
}

///|
/// The places of body `name`'s flat a dimension can name, worked out once.
fn Bodies::flat_features(
  self : Bodies,
  name : String,
) -> FlatFeatures raise DrawingError {
  if self.flat_places.get(name) is Some(kept) {
    return kept
  }
  let flat = self.flat_drawing(name)
  let makers = match self.model.flat_makers(name) {
    Ok(makers) => makers
    Err(why) =>
      raise NotYet("dimensions of the flat pattern of `\{name}`: \{why}")
  }
  let made = FlatFeatures::of(flat, makers)
  self.flat_places[name] = made
  made
}

///|
/// The stretch of the line through `p` along `dir` that `lines` reach furthest from `p` each way.
fn span_through(
  lines : Array[(Vec2, Vec2)],
  p : Vec2,
  dir : Vec2,
) -> (Vec2, Vec2)? {
  let length = @det.hypot(dir.x, dir.y)
  if !(length > 0.0 && finite(length) && finite(p.x) && finite(p.y)) {
    return None
  }
  let (ux, uy) = (dir.x / length, dir.y / length)
  let mut low = 0.0
  let mut high = 0.0
  for line in lines {
    let (a, b) = line
    let (ex, ey) = (b.x - a.x, b.y - a.y)
    let across = ux * ey - uy * ex
    if across.abs() <= 1.0e-12 * @det.hypot(ex, ey) {
      continue
    }
    let (wx, wy) = (a.x - p.x, a.y - p.y)
    let t = (wx * ey - wy * ex) / across
    let s = (wx * uy - wy * ux) / across
    if finite(t) && s >= -1.0e-9 && s <= 1.0 + 1.0e-9 {
      low = fmin(low, t)
      high = fmax(high, t)
    }
  }
  Some(
    (
      vec2(p.x + ux * low, p.y + uy * low),
      vec2(p.x + ux * high, p.y + uy * high),
    ),
  )
}

///|
/// The places of `body`'s flat for a dimension on `view`, which must be a view of that flat.
fn Bodies::flat_of_view(
  self : Bodies,
  body : String,
  view : ResolvedView,
) -> FlatFeatures raise DrawingError {
  require(
    view.flat is Some(of) && of.body == body,
    "it measures the flat of `\{body}`, so it is on a flat pattern view of that body",
  )
  self.flat_features(body)
}
