// Rips along curved edges, as where a round wall meets its base: ported from `rip_bands` of
// crates/feature-sheet-metal/src/flat/layout.rs, and from where
// crates/doc/src/sheet_surface_convert.rs makes such a rip and `in_space` reads it.

///|
/// One side of a rip along a curve, in its panel's chart, the material on the left: the stretch of
/// the panel's outline along it, and the edge the panel gets in its place, none where it stays.
priv struct BowedSide {
  ends : (@values.Vec2, @values.Vec2)
  middle : @values.Vec2
  cut : Array[@values.Seg2]
}

///|
/// An end of such a rip in the first panel's folded frame: the point, the way the edge runs there
/// and the plane halfway between the panels, its normal toward the first.
priv struct BowedEnd {
  point : @values.Vec3
  way : @values.Vec3
  plane : @values.Vec3?
}

///|
priv struct Bowed {
  a : BowedSide
  b : BowedSide
  ends : (BowedEnd, BowedEnd)
}

///|
/// Where a point lies in the chart of a flat panel at `place`.
fn seen_on(place : @geom.Rigid3, p : @values.Vec3) -> @values.Vec2 {
  let q = p - place.shift
  v2(q.dot(place.x), q.dot(place.y))
}

///|
/// The way an edge given as points runs at its `k`th: `edge_way`.
fn course_at(points : Array[@values.Vec2], k : Int32) -> @values.Vec2 raise SheetError {
  let n = points.length()
  let p = (i : Int32) => at(points, i)
  if n < 2 {
    raise Broken("an edge of one point")
  } else if n == 2 {
    p(1) - p(0)
  } else if k == 0 {
    (p(1).scale(4.0) - p(0).scale(3.0) - p(2)).scale(0.5)
  } else if k == n - 1 {
    (p(k).scale(3.0) - p(k - 1).scale(4.0) + p(k - 2)).scale(0.5)
  } else {
    (p(k + 1) - p(k - 1)).scale(0.5)
  }
}

///|
/// Lines and arcs moved `d` to the left of their way: `moved`. None for another curve or an arc
/// that would turn inside out.
fn moved_curve(
  curve : Array[@values.Seg2],
  d : Double,
) -> Array[@values.Seg2]? {
  let out : Array[@values.Seg2] = []
  for s in curve {
    match s {
      Line(a~, b~) => {
        guard (b - a).unit2() is Some(u) else { return None }
        let off = u.left().scale(d)
        out.push(Line(a=a + off, b=b + off))
      }
      Arc(center~, radius~, start~, sweep~) => {
        let radius = radius - (if sweep < 0.0 { -d } else { d })
        guard radius > 0.0 else { return None }
        out.push(Arc(center~, radius~, start~, sweep~))
      }
      _ => return None
    }
  }
  if out.is_empty() {
    None
  } else {
    Some(out)
  }
}

///|
/// How a face lies as a panel for the rips along its edges.
priv struct Charted {
  /// The square of how long a step of 1 in the chart's second coordinate is at a point.
  round : (@values.Vec2) -> Double
  /// From the face's chart to the panel's.
  lay : (@values.Vec2) -> @values.Vec2
}

///|
/// The side of a rip along `points` of the face's chart, run with the material on the left, cut
/// back by `depths` square to the edge on the face. `exact`: the edge in a flat panel, where it is
/// made of lines and arcs.
fn Charted::side(
  self : Charted,
  points : Array[@values.Vec2],
  depths : Array[Double],
  exact : Array[@values.Seg2],
) -> BowedSide raise SheetError {
  let n = points.length()
  let lay = self.lay
  let round = self.round
  let (first, last) = (at(points, 0), at(points, n - 1))
  let middle = if n == 2 { first.lerp2(last, 0.5) } else { at(points, n / 2) }
  let side = (cut : Array[@values.Seg2]) => {
    ({ ends: (lay(first), lay(last)), middle: lay(middle), cut, } : BowedSide)
  }
  if depths.all(d => d == 0.0) {
    return side([])
  }
  let even = at(depths, 0)
  if depths.all(d => (d - even).abs() <= 1.0e-9) &&
    moved_curve(exact, even) is Some(cut) {
    return side(cut)
  }
  let inner = []
  for k, q in points {
    let way = course_at(points, k)
    let g = round(q)
    let dot = (x : @values.Vec2, y : @values.Vec2) => x.x * y.x + x.y * y.y * g
    let across = way.left()
    let square = across - way.scale(dot(across, way) / dot(way, way))
    let length = dot(square, square).sqrt()
    guard length > 0.0 else {
      raise Broken("a rip's edge that runs nowhere on its panel")
    }
    inner.push(lay(q + square.scale(at(depths, k) / length)))
  }
  side(curve_through(inner))
}

///|
/// The points of edge `e` in a rolled panel's chart, and whether its material is on their left.
fn Skins::on_rolled(
  self : Skins,
  f : Int32,
  e : Int32,
  roll : RolledPanel,
  points : Array[@values.Vec3],
) -> (Array[@values.Vec2], Bool) raise SheetError {
  let params = (p : @values.Vec3) => {
    match at(self.skins, f) {
      Round(c) => c.params(p)
      Taper(c) => c.params(p)
      _ => raise SheetError::Broken("a face that is no roll")
    }
  }
  let mut turn : Double? = None
  let run = points.map(p => {
    let c = params(p)
    let y = match turn {
      Some(a) => c.y + ((a - c.y) / TAU).round() * TAU
      None => c.y
    }
    turn = Some(y)
    v2(c.x, y)
  })
  let uses = roll.chart.filter(u => u.0 == e)
  guard uses is [(_, segs)] && segs is [head, ..] && segs is [.., tail] else {
    raise NotCovered("a sheet cut open along a curved edge")
  }
  let (from, to) = (head.start(), tail.end())
  let (first, last) = (at(run, 0), at(run, run.length() - 1))
  let fit = (p : @values.Vec2, q : @values.Vec2) => {
    let shift = ((from.y - p.y) / TAU).round() * TAU
    let by = v2(0.0, shift)
    ((p + by).dist2(from) + (q + by).dist2(to), by)
  }
  let (on, back) = (fit(first, last), fit(last, first))
  let (off, by) = if on.0 <= back.0 { on } else { back }
  guard off <= 1.0e-4 else {
    raise Broken("a rip's edge that is not on its panel's outline")
  }
  (run.map(p => p + by), on.0 <= back.0)
}

///|
/// A circle's edge in a flat panel at `place`, from its first end to its second.
fn Rim::arc_on(self : Rim, place : @geom.Rigid3) -> Array[@values.Seg2] {
  guard self.round is Some((c, axis, turn)) else { return [] }
  let z = place.x.cross(place.y)
  guard axis.cross(z).len() <= 1.0e-9 else { return [] }
  let center = seen_on(place, c)
  let from = seen_on(place, self.a) - center
  [
    Arc(
      center~,
      radius=@det.hypot(from.x, from.y),
      start=@det.atan2(from.y, from.x),
      sweep=if axis.dot(z) > 0.0 { turn } else { -turn },
    ),
  ]
}

///|
/// The rip of faces `fa` and `fb` along their edge `e`, whose panels lie at `pa` when folded.
/// `rolls`: the rolled panels by their faces; `flats`: a flat face's place and region.
fn Skins::bowed_rip(
  self : Skins,
  rule : Rule,
  e : Int32,
  fa : Int32,
  fb : Int32,
  rolls : Array[(Int32, RolledPanel)],
  flats : (Int32) -> (@geom.Rigid3, @values.Region2) raise SheetError,
) -> (Bowed, Array[Double]) raise SheetError {
  let sag = fmax(size_of_body(self.body) * 1.0e-4, 1.0e-4)
  let edge = at(self.body.edges, e)
  let read = rim_points(edge, sag)
  let points = read.map(p => p.1)
  let n = points.length()
  guard n >= 2 else { raise Broken("an edge of one point") }
  let ways = read.map(p => unit_of(edge_rate(edge, p.0)))
  // a face's side of it: the points in its chart, the material on their left or not, how the
  // face is laid, its exact edge, and where its panel lies
  let on = (f : Int32) => {
    match rolls.iter().find_first(r => r.0 == f) {
      Some((_, roll)) => {
        let (run, left) = self.on_rolled(f, e, roll, points)
        let none : Array[@values.Seg2] = []
        (run, left, roll.surface, none, roll.place)
      }
      None => {
        let (place, region) = flats(f)
        let run = points.map(p => seen_on(place, p))
        let (q0, q1, mid) = if n == 2 {
          (run[0], run[1], run[0].lerp2(run[1], 0.5))
        } else {
          (run[n / 2 - 1], run[n / 2 + 1], run[n / 2])
        }
        let left = (q1 - q0).unit2() is Some(d) &&
          region.holds(
            mid + d.left().scale(fmax(size_of(region), 1.0e-9) * 1.0e-4),
          )
        let flat : Charted = { round: _ => 1.0, lay: p => p, }
        (run, left, flat, at(self.rims, e).arc_on(place), place)
      }
    }
  }
  let (ra, left, la, xa, pa) = on(fa)
  let (rb, other, lb, xb, _) = on(fb)
  guard left != other else {
    raise Broken("a rip whose sides run the same way")
  }
  let sign = if left { 1.0 } else { -1.0 }
  let turns = points.mapi((i, p) => {
    let x = ways[i].scale(sign)
    let (y, into_b) = (-self.out_at(fa, p), self.out_at(fb, p).cross(x))
    @det.atan2(into_b.dot(y), into_b.dot(x.cross(y)))
  })
  let lap : Lap = Mitre(rule.gap)
  let cuts = turns.map(turn => lap.cuts(turn, rule.thickness))
  let ordered = (
    l : Charted,
    run : Array[@values.Vec2],
    depths : Array[Double],
    exact : Array[@values.Seg2],
    left : Bool,
  ) => {
    if left {
      l.side(run, depths, exact)
    } else {
      l.side(run.rev(), depths.rev(), exact.rev().map(s => s.turned_back()))
    }
  }
  let a = ordered(la, ra, cuts.map(c => c.0), xa, left)
  let b = ordered(lb, rb, cuts.map(c => c.1), xb, other)
  let back = pa.inverse()
  let end = (i : Int32) => {
    let p = points[i]
    let x = ways[i].scale(sign)
    let (na, nb) = (self.out_at(fa, p), self.out_at(fb, p))
    let (wx, wy) = (x.cross(na), nb.cross(x))
    let plane = match (wx - wy).normalized() {
      Some(m) if wx.dot(m) > 1.0e-9 => Some(back.vector(m))
      _ => None
    }
    ({ point: back.point(p), way: back.vector(x), plane, } : BowedEnd)
  }
  let ends = if left { (end(0), end(n - 1)) } else { (end(n - 1), end(0)) }
  ({ a, b, ends, }, if left { turns } else { turns.rev() })
}
