// Ported from solidcore/crates/cad-geom/src/dimension_snap.rs and drawing.dimension.snaps of
// crates/engine/src/cmd/drawing_dimension.rs: where a dimension's text snaps while it is dragged.

///|
/// How far from parallel two unit directions may be, the sine of the angle between them.
const SLANT : Double = 1.0e-6

///|
/// The most lines beside the dragged one that give snaps, the nearest first.
const MAX_NEIGHBOURS : Int32 = 32

///|
/// The whole spacings each neighbour gives, on each side of it.
const SNAP_STEPS : Int32 = 3

///|
let snap_fractions : ReadOnlyArray[(Int32, Int32)] = [
  (1, 2),
  (1, 3),
  (2, 3),
  (1, 4),
  (3, 4),
]

///|
/// Two snaps closer than this are one.
const SAME_SNAP_MM : Double = 1.0e-6

///|
/// How closely the curved pieces of an outline are followed.
const OUTLINE_CHORD_MM : Double = 0.01

///|
/// Why a dimension snaps somewhere.
#derive(Eq, @debug.Debug)
pub(all) enum SnapKind {
  /// The drawing's dimension spacing past what stands farthest out on its side.
  PartOffset
  /// So many whole spacings from a parallel dimension beside it.
  Spacing(Int32)
  /// This fraction of the gap between two of them.
  Fraction(Int32, Int32)
  /// The middle between its extension lines.
  Centre
}

///|
/// Which of two at one place is kept: the lower.
fn SnapKind::order(self : SnapKind) -> (Int32, Int32, Int32) {
  match self {
    PartOffset => (0, 0, 0)
    Spacing(steps) => (1, steps, 0)
    Fraction(num, den) => (2, num, den)
    Centre => (3, 0, 0)
  }
}

///|
/// Where the middle of a dimension's text snaps, in millimetres of the sheet: `across` along `unit`
/// turned a quarter left, `along` along `unit`, both from the sheet's corner.
pub struct DimensionSnaps {
  /// The direction of its line.
  unit : Vec2
  across : Array[(Double, SnapKind)]
  along : Array[(Double, SnapKind)]
  /// The middle of its text now.
  text : Vec2
  /// The outermost point it measures on its line's side, across. Past it, on its other side, a line
  /// has other snaps: move the dimension there and ask again.
  reach : Double?
}

///|
/// A dimension on paper: its line, its extension lines, each from its end near what it measures, the
/// outline its view draws and the middle of its text.
priv struct Dragged {
  line : (Vec2, Vec2)
  extensions : Array[(Vec2, Vec2)]
  outline : Array[Seg2]
  text : Vec2
}

///|
fn turned_left(v : Vec2) -> Vec2 {
  vec2(-v.y, v.x)
}

///|
fn unit_of(v : Vec2) -> Vec2? {
  let len = v.len()
  if finite(len) && len > 0.0 {
    Some(v.over(len))
  } else {
    None
  }
}

///|
/// The snaps of `dragged` beside the lines `others`: none when its line has no direction or a number
/// isn't finite.
fn Dragged::snaps(
  self : Dragged,
  others : Array[(Vec2, Vec2)],
  part_offset~ : Double,
  spacing~ : Double,
  gap~ : Double,
) -> DimensionSnaps? {
  let (a, b) = self.line
  guard unit_of(b - a) is Some(unit) else { return None }
  let normal = turned_left(unit)
  let along = (p : Vec2) => p.dot(unit)
  let across = (p : Vec2) => p.dot(normal)
  let own = across(a)
  let lift = across(self.text) - own
  if !(finite(own) && finite(lift)) {
    return None
  }
  let mut lo = @double.infinity
  let mut hi = @double.neg_infinity
  let ends = if self.extensions.is_empty() {
    [self.line]
  } else {
    self.extensions
  }
  for end in ends {
    for p in [end.0, end.1] {
      lo = fmin(lo, along(p))
      hi = fmax(hi, along(p))
    }
  }
  if !(finite(lo) && finite(hi)) {
    return None
  }
  // An extension line starts a gap past its point, at its first end.
  let mut reach : Double? = None
  for extension in self.extensions {
    let foot = across(extension.0)
    let x = foot - sign_of(own - foot) * gap
    if !(reach is Some(best) && !((x - own).abs() < (best - own).abs())) {
      reach = Some(x)
    }
  }
  let side = match reach {
    Some(r) => if own >= r { 1.0 } else { -1.0 }
    None => 1.0
  }
  let clear = match reach {
    Some(r) =>
      match outline_reach(self.outline, unit, lo, hi, side) {
        Some(o) if side * o > side * r => Some(o)
        _ => Some(r)
      }
    None => None
  }
  let beside = others.filter_map(other => {
    let (p, q) = other
    guard unit_of(q - p) is Some(theirs) else { return None }
    let from = fmin(along(p), along(q))
    let to = fmax(along(p), along(q))
    let parallel = (unit.x * theirs.y - unit.y * theirs.x).abs() <= SLANT
    if parallel && from < hi && to > lo {
      Some(across(p))
    } else {
      None
    }
  })
  let across = across_snaps(clear, side, own, beside, part_offset, spacing).map(s => {
      (s.0 + lift, s.1)
    },
  )
  Some({
    unit,
    across,
    along: [((lo + hi) / 2.0, Centre)],
    text: self.text,
    reach,
  })
}

///|
/// The places across a dimension's line that it snaps to, in order, for the line itself.
fn across_snaps(
  reach : Double?,
  side : Double,
  own : Double,
  beside : Array[Double],
  part_offset : Double,
  spacing : Double,
) -> Array[(Double, SnapKind)] {
  let usable = (d : Double) => finite(d) && d > 0.0
  let out : Array[(Double, SnapKind)] = []
  if reach is Some(reach) && finite(reach) && usable(part_offset) {
    out.push((reach + side * part_offset, PartOffset))
  }
  let finite_ones = beside.filter(finite)
  let order = Array::makei(finite_ones.length(), i => i)
  order.sort_by((i, j) => {
    let by = (finite_ones[i] - own).abs().compare((finite_ones[j] - own).abs())
    if by != 0 {
      by
    } else {
      i.compare(j)
    }
  })
  let near = order.map(i => finite_ones[i])
  near.truncate(MAX_NEIGHBOURS)
  if usable(spacing) {
    for line in near {
      for steps in 1..<=SNAP_STEPS {
        let by = steps.to_double() * spacing
        out.push((line - by, Spacing(steps)))
        out.push((line + by, Spacing(steps)))
      }
    }
  }
  near.sort()
  let lines = []
  for line in near {
    if !(lines.last() is Some(last) && (line - last).abs() <= SAME_SNAP_MM) {
      lines.push(line)
    }
  }
  for i in 1..<lines.length() {
    let (low, high) = (lines[i - 1], lines[i])
    for fraction in snap_fractions {
      let (num, den) = fraction
      out.push(
        (
          low + (high - low) * num.to_double() / den.to_double(),
          Fraction(num, den),
        ),
      )
    }
  }
  // None where any line beside it already stands.
  let out = out.filter(s => {
    finite(s.0) &&
    !finite_ones
    .iter()
    .any(line => line >= s.0 - SAME_SNAP_MM && line <= s.0 + SAME_SNAP_MM)
  })
  out.sort_by((x, y) => {
    let by = x.0.compare(y.0)
    if by != 0 {
      by
    } else {
      x.1.order().compare(y.1.order())
    }
  })
  let kept = []
  for s in out {
    if !(kept.last() is Some((last, _)) && (s.0 - last).abs() <= SAME_SNAP_MM) {
      kept.push(s)
    }
  }
  kept
}

///|
/// How far across a line along `unit` the outline reaches on `side`, within `lo` to `hi` along it.
fn outline_reach(
  outline : Array[Seg2],
  unit : Vec2,
  lo : Double,
  hi : Double,
  side : Double,
) -> Double? {
  let normal = turned_left(unit)
  let mut best : Double? = None
  for seg in outline {
    let points = match seg {
      Line(a~, b~) => [a, b]
      _ => @geom.seg_polyline(seg, OUTLINE_CHORD_MM)
    }
    for i in 1..<points.length() {
      let (p, q) = (points[i - 1], points[i])
      if !(p.is_finite() && q.is_finite()) {
        continue
      }
      let (u, v) = (p.dot(unit), q.dot(unit))
      let (t0, t1) = if u == v {
        (0.0, if u >= lo && u <= hi { 1.0 } else { -1.0 })
      } else {
        let (x, y) = ((lo - u) / (v - u), (hi - u) / (v - u))
        (fmax(fmin(x, y), 0.0), fmin(fmax(x, y), 1.0))
      }
      if t0 > t1 {
        continue
      }
      for t in [t0, t1] {
        let x = (p + (q - p).scale(t)).dot(normal)
        if !(best is Some(b) && !(side * x > side * b)) {
          best = Some(x)
        }
      }
    }
  }
  best
}

///|
/// Where the text goes when it is dragged to `p`: onto the nearest snap within `zone_mm` across its
/// line, and along it, each on its own, with what it took.
pub fn DimensionSnaps::snapped(
  self : DimensionSnaps,
  p : Vec2,
  zone_mm : Double,
) -> (Vec2, SnapKind?, SnapKind?) {
  let normal = turned_left(self.unit)
  let near = (snaps : Array[(Double, SnapKind)], at : Double) => {
    let mut best : (Double, SnapKind)? = None
    if finite(zone_mm) && zone_mm > 0.0 && finite(at) {
      for s in snaps {
        let far = (s.0 - at).abs()
        if far <= zone_mm && !(best is Some((b, _)) && (b - at).abs() <= far) {
          best = Some(s)
        }
      }
    }
    best
  }
  let (x, y) = (p.dot(self.unit), p.dot(normal))
  let (across, along) = (near(self.across, y), near(self.along, x))
  let by = (snap : (Double, SnapKind)?, at : Double) => {
    match snap {
      Some((to, _)) => to - at
      None => 0.0
    }
  }
  (
    p + normal.scale(by(across, y)) + self.unit.scale(by(along, x)),
    across.map(s => s.1),
    along.map(s => s.1),
  )
}

///|
/// Whether the text of a dimension of this kind is dragged along a straight line.
fn Measures::runs_along(self : Measures) -> Bool {
  self
  is (Linear(_, _, _, ..)
  | Length(_, _, ..)
  | Cylinder(_, ..)
  | Outlines(_, _, _)
  | Faces(_, _, _)
  | FlatDistance(_, _, _, _)
  | FlatLength(_, _, _))
}

///|
/// Where the text of dimension `id` snaps while it is dragged over `picture`, its sheet as it is
/// shown; None for an angle, a radius, a set, and one that isn't drawn. Ask when a drag begins and
/// use `snapped` as the pointer moves, then `change_dimension` or `move_dimension` where it ends.
pub fn Drawing::dimension_snaps(
  self : Drawing,
  id : UInt64,
  picture : SheetPicture,
  bodies : Bodies,
  lettering : Lettering,
) -> DimensionSnaps? raise DrawingError {
  let read = self.stored("dimensions").map(Dimension::read)
  guard read.iter().find_first(d => d.id == id) is Some(own) else {
    raise Invalid("the drawing has no dimension \{encode_id(id)}")
  }
  if !own.kind.runs_along() {
    return None
  }
  let sheet = self.view(own.view).map(v => v.sheet)
  let others = []
  let mut mine : Dragged? = None
  for d in read {
    guard d.kind.runs_along() || d.kind is (Chain(_, _) | Baseline(_, _, _)) else {
      continue
    }
    if self.view(d.view).map(v => v.sheet) != sheet {
      continue
    }
    let laid = try {
      let view = self.resolve(d.view)
      let bodies = self.source_bodies(view, () => Ok(bodies))
      self.dimension_items(d, view, bodies, [], [], lettering, [])
    } catch {
      _ => continue
    }
    let centre = self.view_centre(d.view)
    let ends = (lines : Array[Array[Vec2]]) => {
      lines.filter_map(line => {
        match line {
          [a, b] => Some((a + centre, b + centre))
          _ => None
        }
      })
    }
    if d.id != id {
      others.append(ends(laid.measured))
      continue
    }
    guard ends(laid.measured) is [line, ..] && laid.boxes is [box, ..] else {
      return None
    }
    let (a, b, c, e) = box
    let outline = []
    for group in picture.scene.groups {
      if group.kind is View && group.object == d.view {
        for item in group.items {
          if item is Stroke(path~, pattern=None, ..) {
            outline.append(path)
          }
        }
      }
    }
    mine = Some({
      line,
      extensions: ends(laid.extensions),
      outline,
      text: (a + b + c + e).scale(0.25) + centre,
    })
  }
  guard mine is Some(mine) else { return None }
  let cap = match (own.text_height, given(self.record, "text_height")) {
    (Some(cap), _) => cap
    (None, Some(json)) => as_number(json, "the drawing's text height")
    (None, None) => TEXT_MM
  }
  mine.snaps(
    others,
    part_offset=self.dimension_spacing(),
    spacing=STACK_MM * cap / TEXT_MM,
    gap=GAP_MM,
  )
}
