// Ported from solidcore/crates/cad-geom/src/drawing_break/mod.rs and placed.rs: a view shortened
// between pairs of parallel lines. Bands are millimetres of the model on the view's plane, along
// the normal of the break lines; gaps are millimetres of paper along the shortening axis.
// Dimensions measure the model, never the shortened picture.

///|
const MAX_BREAKS : Int32 = 64

///|
const MAX_BREAK_MODEL_MM : Double = 1.0e9

///|
const BREAK_EPS : Double = 1.0e-9

///|
/// How near, in paper millimetres, an end must be to a break line to be on it.
const ON_BREAK_MM : Double = 1.0e-7

///|
/// How many pieces one view's breaks may work through.
const MAX_CUT_WORK : Int32 = 400_000

///|
const DOUBLE_EPSILON : Double = 2.220446049250313e-16

///|
/// What is left out between two parallel lines, and the gap left on paper.
pub(all) struct Band {
  start : Double
  end : Double
  gap : Double
}

///|
/// The breaks a view stores.
pub(all) struct ViewBreaks {
  /// The lines' angle on the view's plane, in radians.
  angle : Double
  /// Along what the picture is shortened.
  axis : Vec2
  bands : Array[Band]
}

///|
priv struct BreakMap {
  normal : Vec2
  axis : Vec2
  projection : Double
  factor : Double
  bands : Array[Band]
  paper_tolerance : Double
}

///|
fn break_error(why : String) -> DrawingError {
  Invalid("view break: \{why}")
}

///|
fn[T] no_break(why : String) -> T raise DrawingError {
  raise break_error(why)
}

///|
fn within_limit(p : Vec2, limit : Double) -> Bool {
  p.is_finite() && p.x.abs() <= limit && p.y.abs() <= limit
}

///|
fn at_break(value : Double, line : Double, tolerance : Double) -> Bool {
  let own = 16.0 * DOUBLE_EPSILON * fmax(fmax(value.abs(), line.abs()), 1.0)
  (value - line).abs() <= fmax(tolerance, own)
}

///|
fn between_breaks(
  value : Double,
  low : Double,
  high : Double,
  tolerance : Double,
) -> Bool {
  value > low &&
  value < high &&
  !at_break(value, low, tolerance) &&
  !at_break(value, high, tolerance)
}

///|
fn ViewBreaks::read(json : Json) -> ViewBreaks raise DrawingError {
  let fields = fields_of(json, "a view's breaks", [
    "line_angle", "shortening_axis", "bands",
  ])
  guard needed(fields, "bands") is Array(items) else {
    damaged("a view's break bands are a list")
  }
  if items.length() > MAX_BREAKS {
    damaged("a view has at most 64 break bands")
  }
  let axis = as_numbers(needed(fields, "shortening_axis"), 2, "shortening_axis")
  {
    angle: as_number(needed(fields, "line_angle"), "line_angle"),
    axis: vec2(axis[0], axis[1]),
    bands: items.map(item => {
      let band = fields_of(item, "a break band", ["start", "end", "gap_mm"])
      {
        start: as_number(needed(band, "start"), "start"),
        end: as_number(needed(band, "end"), "end"),
        gap: as_number(needed(band, "gap_mm"), "gap_mm"),
      }
    }),
  }
}

///|
fn ViewBreaks::to_json(self : ViewBreaks) -> Json {
  {
    "line_angle": number(self.angle),
    "shortening_axis": [number(self.axis.x), number(self.axis.y)],
    "bands": Json::array(
      self.bands.map(band => {
        "start": number(band.start),
        "end": number(band.end),
        "gap_mm": number(band.gap),
      }),
    ),
  }
}

///|
/// The breaks at a view's scale, checked and in order.
fn ViewBreaks::map(
  self : ViewBreaks,
  scale : Scale,
) -> BreakMap raise DrawingError {
  if self.bands.is_empty() {
    raise Invalid("a broken view has at least one break band")
  }
  let factor = scale.factor()
  let limit = MAX_COORDINATE_MM
  if !finite(factor) || factor <= 0.0 {
    no_break("scale and paper coordinate limit must be finite and positive")
  }
  if !finite(self.angle) || self.angle.abs() > 1.0e6 {
    no_break("line angle must be finite and within 1e6 radians")
  }
  if self.bands.length() > MAX_BREAKS {
    no_break("more than 64 breaks")
  }
  let length = self.axis.len()
  if !self.axis.is_finite() || !finite(length) || length <= BREAK_EPS {
    no_break("shortening axis must have finite magnitude greater than 1e-9")
  }
  let axis = self.axis.scale(1.0 / length)
  let (sin, cos) = @det.sin_cos(self.angle)
  let normal = vec2(-sin, cos)
  let projection = normal.dot(axis)
  if projection.abs() < 1.0e-6 {
    no_break(
      "break lines must cross the shortening axis, not run parallel to it",
    )
  }
  let bands : Array[Band] = []
  for band in self.bands {
    let (start, end) = (fmin(band.start, band.end), fmax(band.start, band.end))
    if !(finite(band.start) &&
      finite(band.end) &&
      band.start.abs() <= MAX_BREAK_MODEL_MM &&
      band.end.abs() <= MAX_BREAK_MODEL_MM) ||
      end - start <= BREAK_EPS ||
      !finite(band.gap) ||
      band.gap <= BREAK_EPS ||
      band.gap > limit ||
      band.gap * projection.abs() >= (end - start) * factor {
      no_break(
        "finite, distinct break lines must remove more paper than the positive gap",
      )
    }
    bands.push({ start, end, gap: band.gap, })
  }
  bands.sort_by((a, b) => a.start.compare(b.start))
  let shortening = bands
    .iter()
    .fold(init=0.0, (sum, b) => {
      sum + ((b.end - b.start) * factor - b.gap * projection.abs())
    }) /
    projection.abs()
  let extent = bands
    .iter()
    .fold(init=limit, (extent, b) => {
      fmax(fmax(extent, b.start.abs() * factor), b.end.abs() * factor)
    })
  let paper_tolerance = 16.0 * DOUBLE_EPSILON * (extent + shortening)
  let model_tolerance = paper_tolerance / factor
  if bands.iter().any(b => b.end - b.start <= 4.0 * model_tolerance) {
    no_break("break span is numerically indistinguishable")
  }
  for i in 1..<bands.length() {
    if bands[i].start - bands[i - 1].end <= 4.0 * model_tolerance {
      no_break(
        "breaks overlap, touch or have an indistinguishable retained span",
      )
    }
  }
  if bands.iter().any(b => b.gap * projection.abs() <= 4.0 * paper_tolerance) {
    no_break("paper gap is indistinguishable at these coordinates")
  }
  { normal, axis, projection, factor, bands, paper_tolerance, }
}

///|
fn BreakMap::removed(self : BreakMap, band : Band) -> Double {
  (band.end - band.start) * self.factor - band.gap * self.projection.abs()
}

///|
/// How much shorter the picture is along its axis, on paper.
fn BreakMap::shortening(self : BreakMap) -> Double {
  self.bands.iter().fold(init=0.0, (sum, b) => sum + self.removed(b)) /
  self.projection.abs()
}

///|
/// Where the two lines of each band stand on paper, along the normal.
fn BreakMap::paper_gaps(self : BreakMap) -> Array[(Double, Double)] {
  let mut shift = 0.0
  self.bands.map(b => {
    let low = b.start * self.factor - shift
    shift += self.removed(b)
    (low, low + b.gap * self.projection.abs())
  })
}

///|
/// How far what is at `coordinate` of the model moves; none inside a band.
fn BreakMap::shift_at(self : BreakMap, coordinate : Double) -> Double? {
  let mut shift = 0.0
  let tolerance = self.paper_tolerance / self.factor
  for band in self.bands {
    if between_breaks(coordinate, band.start, band.end, tolerance) {
      return None
    }
    if coordinate >= band.end || at_break(coordinate, band.end, tolerance) {
      shift += self.removed(band)
    } else {
      break
    }
  }
  Some(shift)
}

///|
fn BreakMap::translated(
  self : BreakMap,
  p : Vec2,
  shift : Double,
) -> Vec2 raise DrawingError {
  let moved = p.scale(self.factor) - self.axis.scale(shift / self.projection)
  if !within_limit(moved, MAX_COORDINATE_MM) {
    no_break("mapped point exceeds paper coordinate limits")
  }
  moved
}

///|
/// A point of the model's plane on paper; none inside a band.
fn BreakMap::on_paper(self : BreakMap, p : Vec2) -> Vec2? raise DrawingError {
  if !within_limit(p, MAX_BREAK_MODEL_MM) {
    no_break("model point is non-finite or exceeds 1e9 mm")
  }
  match self.shift_at(p.dot(self.normal)) {
    Some(shift) => Some(self.translated(p, shift))
    None => None
  }
}

///|
/// The point of the model's plane drawn at `paper`; none in a gap.
fn BreakMap::on_model(
  self : BreakMap,
  paper : Vec2,
) -> Vec2? raise DrawingError {
  if !within_limit(paper, MAX_COORDINATE_MM) {
    no_break("paper point is non-finite or excessive")
  }
  let coordinate = paper.dot(self.normal)
  let mut shift = 0.0
  for band in self.bands {
    let low = band.start * self.factor - shift
    let high = low + band.gap * self.projection.abs()
    if between_breaks(coordinate, low, high, self.paper_tolerance) {
      return None
    }
    if coordinate >= high || at_break(coordinate, high, self.paper_tolerance) {
      shift += self.removed(band)
    } else {
      break
    }
  }
  let model = (paper + self.axis.scale(shift / self.projection)).scale(
    1.0 / self.factor,
  )
  if !within_limit(model, MAX_BREAK_MODEL_MM) {
    no_break("inverse point exceeds model coordinate limits")
  }
  Some(model)
}

///|
/// Whether the line through `a` and `b` of the model shows on paper in its own direction.
fn BreakMap::keeps_direction(
  self : BreakMap,
  a : Vec2,
  b : Vec2,
) -> Bool raise DrawingError {
  guard (self.on_paper(a), self.on_paper(b)) is (Some(p), Some(q)) else {
    return false
  }
  guard ((b - a).normalized(), (q - p).normalized())
    is (Some(model), Some(paper)) else {
    return false
  }
  model.dot(paper) > 0.0 && cross2(model, paper).abs() <= 1.0e-9
}

///|
/// Where along a step from `from` by `delta` the break lines cross it, its ends included.
fn BreakMap::crossings(
  self : BreakMap,
  from : Vec2,
  delta : Vec2,
) -> (Double, Double, Array[Double]) {
  let (origin, step) = (from.dot(self.normal), delta.dot(self.normal))
  let at = [0.0, 1.0]
  if step != 0.0 {
    for band in self.bands {
      for line in [band.start, band.end] {
        let t = (line - origin) / step
        if t > 0.0 && t < 1.0 {
          at.push(t)
        }
      }
    }
  }
  at.sort()
  at.dedup()
  (origin, step, at)
}

///|
/// The pieces of a straight line of the model that stay, on paper.
fn BreakMap::line(
  self : BreakMap,
  a : Vec2,
  b : Vec2,
) -> Array[(Vec2, Vec2)] raise DrawingError {
  if !within_limit(a, MAX_BREAK_MODEL_MM) ||
    !within_limit(b, MAX_BREAK_MODEL_MM) {
    no_break("line endpoint is non-finite or exceeds 1e9 mm")
  }
  let delta = b - a
  if delta.len() <= BREAK_EPS {
    no_break("line endpoints coincide")
  }
  let (origin, step, cuts) = self.crossings(a, delta)
  let pieces = []
  for i in 1..<cuts.length() {
    let (start, end) = (cuts[i - 1], cuts[i])
    if self.shift_at(origin + step * (start + (end - start) * 0.5))
      is Some(shift) {
      pieces.push(
        (
          self.translated(a + delta.scale(start), shift),
          self.translated(a + delta.scale(end), shift),
        ),
      )
    }
  }
  pieces
}

///|
/// A view's breaks with where its plane's origin is on paper.
priv struct Broken {
  map : BreakMap
  origin : Vec2
}

///|
/// The breaks of a view drawn through `frame`.
fn Broken::of(frame : ViewFrame, map : BreakMap) -> Broken {
  { map, origin: frame.map.apply(vec2(0.0, 0.0)), }
}

///|
fn Broken::model(self : Broken, paper : Vec2) -> Vec2 {
  (paper - self.origin).over(self.map.factor)
}

///|
/// A point of the unbroken picture where it is shown; none when it is left out.
fn Broken::point(self : Broken, paper : Vec2) -> Vec2? raise DrawingError {
  self.map.on_paper(self.model(paper)).map(p => p + self.origin)
}

///|
/// A point shown, where it is in the unbroken picture; none in a gap.
fn Broken::unbroken(self : Broken, shown : Vec2) -> Vec2? raise DrawingError {
  self.map
  .on_model(shown - self.origin)
  .map(p => p.scale(self.map.factor) + self.origin)
}

///|
/// The pieces of a straight line of the unbroken picture that stay.
fn Broken::line(
  self : Broken,
  a : Vec2,
  b : Vec2,
) -> Array[(Vec2, Vec2)] raise DrawingError {
  if a == b {
    return []
  }
  self.map
  .line(self.model(a), self.model(b))
  .map(p => (p.0 + self.origin, p.1 + self.origin))
}

///|
/// Where a part left out meets a break line, as shown: `model` is that part's end.
fn Broken::cut_point(self : Broken, model : Vec2) -> Vec2? raise DrawingError {
  let coordinate = model.dot(self.map.normal)
  let mut nearest = @double.infinity
  let mut line = 0.0
  for band in self.map.bands {
    for one in [band.start, band.end] {
      let away = (coordinate - one).abs()
      if away < nearest {
        nearest = away
        line = one
      }
    }
  }
  if !(nearest <= ON_BREAK_MM / self.map.factor) {
    return None
  }
  match self.map.shift_at(line) {
    Some(shift) => Some(self.map.translated(model, shift) + self.origin)
    None => None
  }
}

///|
/// One stroke after the breaks: the runs that stay, their outline as straight pieces, and the
/// places where a part left out met a break line.
priv struct CutStroke {
  runs : Array[Array[Seg2]]
  outline : Array[(Vec2, Vec2)]
  cuts : Array[Vec2]
  mut closed : Bool
}

///|
fn CutStroke::push(
  self : CutStroke,
  piece : Seg2,
  inside : Vec2?,
  left : Ref[Int32],
) -> Unit raise DrawingError {
  spend(left)
  let (from, to) = (piece.start(), piece.end())
  match inside {
    None => self.outline.push((from, to))
    Some(inside) => {
      self.outline.push((from, inside))
      self.outline.push((inside, to))
    }
  }
  if self.runs.last() is Some(run) &&
    run.last() is Some(last) &&
    last.end().dist(from) <= BREAK_EPS {
    run.push(piece)
  } else {
    self.runs.push([piece])
  }
}

///|
fn spend(left : Ref[Int32]) -> Unit raise DrawingError {
  if left.val <= 0 {
    no_break("a broken view has too many lines to cut")
  }
  left.val -= 1
}

///|
/// A straight step cut at the breaks, added to `out`.
fn Broken::straight(
  self : Broken,
  a : Vec2,
  b : Vec2,
  out : CutStroke,
  left : Ref[Int32],
) -> Unit raise DrawingError {
  spend(left)
  if a == b {
    return
  }
  let map = self.map
  let (from, to) = (self.model(a), self.model(b))
  if !from.is_finite() || !to.is_finite() {
    no_break("a line of a broken view is not finite")
  }
  let delta = to - from
  let cut = (p : Vec2) => if self.cut_point(p) is Some(p) { out.cuts.push(p) }
  // Too short to have a direction: it stays or goes whole.
  if delta.len() <= BREAK_EPS {
    match map.shift_at((from + delta.scale(0.5)).dot(map.normal)) {
      Some(shift) => {
        let moved = map.axis.scale(shift / map.projection)
        out.push(Line(a=a - moved, b=b - moved), None, left)
      }
      None => {
        cut(from)
        cut(to)
      }
    }
    return
  }
  let (origin, step, at) = map.crossings(from, delta)
  for i in 1..<at.length() {
    let (t0, t1) = (at[i - 1], at[i])
    if map.shift_at(origin + step * (t0 + (t1 - t0) * 0.5)) is None {
      cut(from + delta.scale(t0))
      cut(from + delta.scale(t1))
    }
  }
  for piece in self.line(a, b) {
    out.push(Line(a=piece.0, b=piece.1), None, left)
  }
}

///|
/// An arc of the unbroken picture cut exactly at the break lines, added to `out`.
fn Broken::arc(
  self : Broken,
  center : Vec2,
  radius : Double,
  start : Double,
  sweep : Double,
  out : CutStroke,
  left : Ref[Int32],
) -> Unit raise DrawingError {
  spend(left)
  let checked = (seg : Seg2) => {
    seg.check(MAX_COORDINATE_MM) catch {
      _ => no_break("an arc of a broken view can't be drawn")
    }
  }
  checked(Arc(center~, radius~, start~, sweep~))
  let map = self.map
  let middle = self.model(center)
  let size = radius / map.factor
  let towards = @det.atan2(map.normal.y, map.normal.x)
  let turn = sweep.abs()
  let direction = if sweep < 0.0 { -1.0 } else { 1.0 }
  let tolerance = fmax(
    map.paper_tolerance / map.factor / size,
    64.0 * DOUBLE_EPSILON * (1.0 + start.abs()),
  )
  let inner = []
  for band in map.bands {
    for line in [band.start, band.end] {
      let reach = (line - middle.dot(map.normal)) / size
      if !finite(reach) || reach.abs() >= 1.0 {
        continue
      }
      let half = @det.acos(reach)
      for crossing in [towards + half, towards - half] {
        let along = rem_euclid((crossing - start) * direction, 2.0 * PI)
        if along > tolerance && along < turn - tolerance {
          inner.push(along)
        }
      }
    }
  }
  inner.sort()
  let cuts = [0.0]
  for along in inner {
    // The first of its own is never dropped for the arc's start.
    if cuts.length() == 1 || along - cuts[cuts.length() - 1] > tolerance {
      cuts.push(along)
    }
  }
  cuts.push(turn)
  let model_at = (along : Double) => {
    let (sin, cos) = @det.sin_cos(start + direction * along)
    middle + vec2(cos, sin).scale(size)
  }
  for i in 1..<cuts.length() {
    let (from, to) = (cuts[i - 1], cuts[i])
    let side = (part : Double) => {
      map.shift_at(model_at(from + (to - from) * part).dot(map.normal))
    }
    guard (side(1.0 / 3.0), side(2.0 / 3.0)) is (Some(shift), Some(_)) else {
      for end in [from, to] {
        if self.cut_point(model_at(end)) is Some(p) {
          out.cuts.push(p)
        }
      }
      continue
    }
    let center = center - map.axis.scale(shift / map.projection)
    let mut piece_start = start + direction * from
    if piece_start.abs() > 1.0e6 {
      piece_start = rem_euclid(piece_start, 2.0 * PI)
    }
    let piece : Seg2 = Arc(
      center~,
      radius~,
      start=piece_start,
      sweep=direction * (to - from),
    )
    checked(piece)
    // A point of the piece as far from every break line as its middle and thirds have one.
    let mut best = (@double.neg_infinity, center)
    for part in [0.5, 1.0 / 3.0, 2.0 / 3.0] {
      let (sin, cos) = @det.sin_cos(
        start + direction * (from + (to - from) * part),
      )
      let coordinate = (middle + vec2(cos, sin).scale(size)).dot(map.normal)
      let mut room = @double.infinity
      for band in map.bands {
        room = fmin(room, (coordinate - band.start).abs())
        room = fmin(room, (coordinate - band.end).abs())
      }
      if room > best.0 {
        best = (room, center + vec2(cos, sin).scale(radius))
      }
    }
    out.push(piece, Some(best.1), left)
  }
}

///|
/// A stroke of the unbroken picture cut at the breaks: lines and arcs exactly, other curves as
/// chords of `chord` millimetres.
fn Broken::stroke(
  self : Broken,
  path : Array[Seg2],
  chord : Double,
  left : Ref[Int32],
) -> CutStroke raise DrawingError {
  if !finite(chord) || chord <= 0.0 {
    no_break("a curve's chord must be finite and positive")
  }
  let out : CutStroke = { runs: [], outline: [], cuts: [], closed: false, }
  for seg in path {
    match seg {
      Line(a~, b~) => self.straight(a, b, out, left)
      Arc(center~, radius~, start~, sweep~) =>
        self.arc(center, radius, start, sweep, out, left)
      _ => {
        let points = seg.polyline(chord)
        for i in 1..<points.length() {
          self.straight(points[i - 1], points[i], out, left)
        }
      }
    }
  }
  let ends = () => {
    match (out.runs.get(0), out.runs.last()) {
      (Some([first, ..]), Some([.., last])) =>
        last.end().dist(first.start()) <= BREAK_EPS
      _ => false
    }
  }
  // A closed stroke cut elsewhere than where it starts: its last run carries on into its first.
  if out.runs.length() > 1 && ends() && out.runs.pop() is Some(last) {
    last.append(out.runs[0])
    out.runs[0] = last
  }
  out.closed = out.runs.length() == 1 && ends()
  out
}

///|
/// The box round what stays of a box of the unbroken picture.
fn Broken::boundary(self : Broken, box : Aabb2) -> Aabb2 raise DrawingError {
  let corners = [
    box.min,
    vec2(box.max.x, box.min.y),
    box.max,
    vec2(box.min.x, box.max.y),
  ]
  let points = []
  for i, a in corners {
    for piece in self.line(a, corners[(i + 1) % 4]) {
      points.push(piece.0)
      points.push(piece.1)
    }
  }
  if points.is_empty() {
    no_break("the breaks remove the whole view")
  }
  Aabb2::from_iter(points.iter())
}

///|
/// The break lines across what stays: from one side of the outline to the other. Each must
/// cross the outline twice.
fn Broken::markers(
  self : Broken,
  outline : Array[(Vec2, Vec2)],
  cuts : Array[Vec2],
) -> Array[(Vec2, Vec2)] raise DrawingError {
  let normal = self.map.normal
  let tangent = normal.perp()
  let out = []
  for gap in self.map.paper_gaps() {
    for side, coordinate in [gap.0, gap.1] {
      let along_line = cuts.filter_map(p => {
        let p = p - self.origin
        if (p.dot(normal) - coordinate).abs() <= ON_BREAK_MM {
          Some(p.dot(tangent))
        } else {
          None
        }
      })
      along_line.sort()
      let crossings : Array[Double] = []
      for part in outline {
        for pair in [(part.0, part.1), (part.1, part.0)] {
          let (p, other) = (pair.0 - self.origin, pair.1 - self.origin)
          if !((p.dot(normal) - coordinate).abs() <= 1.0e-7) {
            continue
          }
          // Only an end whose line goes on into the side that stays.
          let reach = (other - p).dot(normal)
          let tolerance = 32.0 *
            DOUBLE_EPSILON *
            fmax(p.len() + other.len(), 1.0)
          if !(if side == 0 { reach < -tolerance } else { reach > tolerance }) {
            continue
          }
          let here = p.dot(tangent)
          guard along_line.iter().find_first(cut => !(cut < here - ON_BREAK_MM))
            is Some(cut) &&
            cut <= here + ON_BREAK_MM else {
            continue
          }
          if crossings.iter().all(other => (cut - other).abs() > 1.0e-9) {
            if crossings.length() == 2 {
              no_break(
                "not supported yet: a break line crosses more than two profile boundaries",
              )
            }
            crossings.push(cut)
          }
        }
      }
      guard crossings is [a, b] else {
        no_break("each break line must cross the view's retained profile")
      }
      let at = (along : Double) => {
        normal.scale(coordinate) + tangent.scale(along) + self.origin
      }
      out.push((at(fmin(a, b)), at(fmax(a, b))))
    }
  }
  out
}

///|
/// The zigzag a break line is drawn as.
fn zigzag(a : Vec2, b : Vec2) -> Array[Seg2] {
  let delta = b - a
  let length = delta.len()
  if !finite(length) || length <= 1.0e-9 {
    return []
  }
  let normal = delta.perp().over(length)
  let height = fmin(0.7, length / 24.0)
  let points = Array::makei(13, i => {
    let tooth = if i == 0 || i == 12 {
      0.0
    } else if i % 2 == 0 {
      -height
    } else {
      height
    }
    a + delta.scale(i.to_double() / 12.0) + normal.scale(tooth)
  })
  Array::makei(12, i => Line(a=points[i], b=points[i + 1]))
}

///|
/// The strokes of a view cut at its breaks, with the break lines.
fn Broken::items(
  self : Broken,
  items : Array[Item],
  wide : Double,
  chord : Double,
) -> Array[Item] raise DrawingError {
  let left = Ref(MAX_CUT_WORK)
  let (out, outline, cuts) = ([], [], [])
  let mut kept = 0
  for item in items {
    guard item is Stroke(path~, closed~, width~, pattern~) else {
      raise NotYet("a broken view with more than lines")
    }
    let cut = self.stroke(path, chord, left)
    // Only what is seen says where the break lines cross the outline.
    if pattern is None {
      outline.append(cut.outline)
      cuts.append(cut.cuts)
    }
    for run in cut.runs {
      kept += run.length()
      if kept > MAX_RECORDS {
        raise Invalid(
          "a broken view has more than \{MAX_RECORDS} retained segments",
        )
      }
      out.push(Stroke(path=run, closed=closed && cut.closed, width~, pattern~))
    }
  }
  if outline.is_empty() {
    raise Invalid("the breaks remove the whole view")
  }
  for marker in self.markers(outline, cuts) {
    out.push(
      Stroke(
        path=zigzag(marker.0, marker.1),
        closed=false,
        width=wide,
        pattern=None,
      ),
    )
  }
  out
}

///|
/// The view's breaks on what is drawn through `frame`, when it has some.
fn ResolvedView::broken(
  self : ResolvedView,
  frame : ViewFrame,
) -> Broken? raise DrawingError {
  match self.breaks {
    Some(breaks) => Some(Broken::of(frame, breaks.map(self.scale)))
    None => None
  }
}

///|
/// Where a dimension's points are shown on paper; none when the breaks leave one out.
fn ResolvedView::anchors(
  self : ResolvedView,
  frame : ViewFrame,
  found : Measured,
) -> Array[Vec2]? raise DrawingError {
  let points = found.points.map(p => frame.to_paper(p))
  guard self.broken(frame) is Some(broken) else { return Some(points) }
  let shown = []
  for p in points {
    guard broken.point(p) is Some(p) else { return None }
    shown.push(p)
  }
  Some(shown)
}

///|
/// Whether both edges of an angle show in their own directions.
fn Broken::keeps_edges(
  self : Broken,
  frame : ViewFrame,
  found : Measured,
) -> Bool raise DrawingError {
  for i in 0..<(found.points.length() / 2) {
    let a = self.model(frame.to_paper(found.points[2 * i]))
    let b = self.model(frame.to_paper(found.points[2 * i + 1]))
    if !self.map.keeps_direction(a, b) {
      return false
    }
  }
  true
}

///|
/// Refuses dimension `id` when the view's breaks leave it no place, or would turn its angle.
fn Bodies::check_anchors(
  self : Bodies,
  id : UInt64,
  kind : Measures,
  found : Measured,
  view : ResolvedView,
) -> Unit raise DrawingError {
  if view.breaks is None {
    return
  }
  let frame = self.view_frame(view, vec2(0.0, 0.0))
  if view.anchors(frame, found) is None {
    raise Invalid(
      "dimension \{encode_id(id)} has an anchor inside a removed break span",
    )
  }
  if kind is Angle(_, _, ..) &&
    view.broken(frame) is Some(broken) &&
    !broken.keeps_edges(frame, found) {
    raise Invalid(
      "angle dimension \{encode_id(id)} has an edge that crosses a break at a slant, so the view can't show the angle: move the break clear of the edge",
    )
  }
}

///|
/// The rules of broken views (`check_view_breaks`, `check_broken_view_contents`).
fn Drawing::check_breaks(self : Drawing) -> Unit raise DrawingError {
  let broken = self.views.filter(view => view.breaks is Some(_))
  if broken.is_empty() {
    return
  }
  for view in broken {
    guard view.breaks is Some(breaks) else { continue }
    require(
      view.kind is Base(_, _),
      "not supported yet: breaks on a view other than a base view",
    )
    require(view.rotation == 0.0, "not supported yet: breaks on a turned view")
    ignore(breaks.map(self.scale_of(view.id)))
    require(
      view.auto_marks is None,
      "not supported yet: automatic centre marks on a broken view",
    )
  }
  let ids = broken.map(view => view.id)
  require(
    !self.views
    .iter()
    .any(view => {
      view.kind is (Section(parent, _) | Detail(parent, _, _)) &&
      ids.contains(parent)
    }),
    "not supported yet: a section trace or detail marker on a broken parent view",
  )
  let names = ids.map(encode_id)
  for key, value in self.record {
    guard key != "views" && value is Array(items) else { continue }
    for item in items {
      if key == "dimensions" {
        guard item is Object({ "view": String(view), "kind": kind, .. }) &&
          names.contains(view) else {
          continue
        }
        require(
          kind
          is Object(
            { "linear": _, .. }
            | { "length": _, .. }
            | { "angle": _, .. }
            | { "faces": _, .. }
            | { "silhouettes": _, .. }
            | { "cylinder": _, .. },
          ),
          "not supported yet: a radial, sphere, cone, chain, baseline or ordinate dimension on a broken view",
        )
      } else {
        require(
          !(item is Object({ "view": String(view), .. }) && names.contains(view)) &&
          !(key == "notes" && mentions(item, names)),
          "not supported yet: annotations or sketches on a broken view, other than linear and angle dimensions",
        )
      }
    }
  }
}

///|
/// The drawing with view `id` broken as `breaks` says, or whole without them, and how much
/// shorter its picture is on paper.
pub fn Drawing::break_view(
  self : Drawing,
  id : UInt64,
  breaks : ViewBreaks?,
  bodies : Bodies,
) -> (Drawing, Double) raise DrawingError {
  guard self.view(id) is Some(_) else {
    raise Invalid("the drawing has no view \{encode_id(id)}")
  }
  let next = self.with_fields([
    (
      "views",
      self.changed_view(id, fields => {
        match breaks {
          Some(breaks) => fields["breaks"] = breaks.to_json()
          None => fields.remove("breaks")
        }
      }),
    ),
  ])
  guard breaks is Some(breaks) else { return (next, 0.0) }
  let view = next.resolve(id)
  let own = next.source_bodies(view, () => Ok(bodies))
  // Its picture and its box can be cut there.
  ignore(own.picture(view))
  for one in next.dimensions_on(next.view(id).unwrap().sheet) {
    if one.0 == id && one.1 is Ok(d) {
      // One whose edges are gone has no anchors.
      let found = own.measured(d, view) catch { _ => continue }
      own.check_anchors(d.id, d.kind, found, view)
    }
  }
  (next, breaks.map(view.scale).shortening())
}

///|
/// What two points on the sheet cut across view `id`, for a break between them: the lines stand
/// square on `axis`, `(1, 0)` or `(0, 1)` of the sheet, along which the view gets shorter.
pub fn Drawing::break_between(
  self : Drawing,
  id : UInt64,
  a : Vec2,
  b : Vec2,
  axis : Vec2,
  gap : Double,
  bodies : Bodies,
) -> ViewBreaks raise DrawingError {
  let view = self.resolve(id)
  let own = self.source_bodies(view, () => Ok(bodies))
  let frame = own.view_frame(view, self.view_centre(id))
  let old = view.broken(frame)
  let on_plane = (p : Vec2) => {
    let p = match old {
      Some(old) =>
        match old.unbroken(p) {
          Some(p) => p
          None => raise Invalid("that place is in the gap of a break")
        }
      None => p
    }
    (p - frame.map.apply(vec2(0.0, 0.0))).over(view.scale.factor())
  }
  guard axis.normalized() is Some(axis) else {
    raise Invalid("a break needs a direction")
  }
  let kept = match view.breaks {
    Some(old) if cross2(axis, old.axis).abs() <= 1.0e-12 * old.axis.len() => old
    Some(_) =>
      raise Invalid(
        "the breaks of one view are all in one direction: remove the others first",
      )
    None => { angle: @det.atan2(axis.y, axis.x) - PI / 2.0, axis, bands: [], }
  }
  let (sin, cos) = @det.sin_cos(kept.angle)
  let normal = vec2(-sin, cos)
  {
    ..kept,
    bands: [
      ..kept.bands,
      { start: on_plane(a).dot(normal), end: on_plane(b).dot(normal), gap, },
    ],
  }
}
