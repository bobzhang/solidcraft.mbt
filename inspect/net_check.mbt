// What a control net shows of how well its surface is made. Ported from solidcore-kernel
// (nurbs/net_check.rs) and, of solidcore-ops, surface_cvs.rs (`face_net_check`).

///|
/// Points closer than this share of the net's typical spacing nearly coincide.
const NEAR_RATIO : Double = 0.05

///|
/// Neighbouring lines whose points are closer than this share of it run close: a crease.
const CREASE_RATIO : Double = 0.25

///|
/// The fewest points along two close lines that make a run.
const MIN_RUN : Int32 = 3

///|
/// The smallest change of gap that counts, as a share of the largest gap of a run.
const OUTLIER_FLOOR : Double = 0.1

///|
/// The most nearly coincident pairs that are listed.
const MAX_NEAR_PAIRS : Int32 = 1000

///|
/// Two control points that nearly coincide.
pub struct NearPair {
  a : (Int32, Int32)
  b : (Int32, Int32)
  distance : Double
  midpoint : @values.Vec3
  /// How far the surface moves at most when they are joined at their midpoint; none for a
  /// rational surface, whose weights scale a move.
  join_bound : Double?
}

///|
/// Which way the gaps of a run go, slips left out.
#derive(Eq, @debug.Debug)
pub(all) enum GapTrend {
  Steady
  Rising
  Falling
  /// They shrink and grow again: a crease that comes and goes.
  Turning
}

///|
/// What the gaps of a run keep to, slips left out.
pub struct GapLaw {
  trend : GapTrend
  start : Double
  end : Double
  /// The first and last index of the stretch at an end of the run where the lines all but meet.
  hard : (Int32, Int32)?
}

///|
/// A gap that is off its run's law.
pub struct GapOutlier {
  /// Along the run.
  index : Int32
  /// The one of the two points that is off its line's course.
  point : (Int32, Int32)
  gap : Double
  /// The gap that would be expected there.
  law_gap : Double
  off : Double
  /// The slip along the run and across it.
  along : Double
  across : Double
}

///|
/// Whether the point slipped along the run rather than across it.
pub fn GapOutlier::along_run(self : GapOutlier) -> Bool {
  self.along > self.across
}

///|
/// A stretch where two neighbouring lines of the net run close, but unevenly.
pub struct CreaseRun {
  /// Whether the lines are two places along u, so that the run goes along v.
  across_u : Bool
  lines : (Int32, Int32)
  run : (Int32, Int32)
  /// Each gap: its index, how far along the run it is and how wide.
  gaps : Array[(Int32, Double, Double)]
  law : GapLaw
  outliers : Array[GapOutlier]
  /// How often the gaps turn from shrinking to growing or back.
  turns : Int32
  /// The knot a sharp crease there would have, and how often.
  parameter : Double
  multiplicity : Int32
  midpoint : @values.Vec3
}

///|
/// Which knots of a net can go with the surface moving no more than the tolerance.
pub enum KnotCheck {
  /// The knots of u and of v with how often each goes, the points left along u and v, and how
  /// far the surface moves at most.
  Removable(
    Array[(Double, Int32)],
    Array[(Double, Int32)],
    (Int32, Int32),
    Double,
  )
  NoneRemovable
  /// Not checked: `rational`, `unclamped`, `tolerance`, `past_tolerance` or `failed`.
  Skipped(String)
}

///|
/// What is found on a face's control net.
pub struct NetCheck {
  net : ControlNet
  /// The median distance of neighbouring points; 0 when all are one.
  spacing : Double
  near_limit : Double
  crease_limit : Double
  near : Array[NearPair]
  /// Whether there are more pairs than are listed.
  near_truncated : Bool
  creases : Array[CreaseRun]
  knots : KnotCheck
}

///|
/// The findings on the net of the spline surface a face lies on; `tolerance` is how far the
/// surface may move for a knot to be removable.
pub fn check_net(
  body : @brep.Brep,
  face : Int32,
  tolerance : Double,
) -> NetCheck raise Refused {
  let net = control_net(body, face)
  findings(net, body.tolerance, knot_check(net, tolerance))
}

///|
/// The lines of a net across one direction.
priv struct NetLines {
  points : Array[Array[@values.Vec3]]
  across_u : Bool
}

///|
fn NetLines::count(self : NetLines) -> Int32 {
  if self.across_u {
    self.points.length()
  } else {
    self.points[0].length()
  }
}

///|
fn NetLines::along(self : NetLines) -> Int32 {
  if self.across_u {
    self.points[0].length()
  } else {
    self.points.length()
  }
}

///|
/// The place in the net of the point `k` of a line.
fn NetLines::index(self : NetLines, line : Int32, k : Int32) -> (Int32, Int32) {
  if self.across_u {
    (line, k)
  } else {
    (k, line)
  }
}

///|
fn NetLines::at(self : NetLines, line : Int32, k : Int32) -> @values.Vec3 {
  let (i, j) = self.index(line, k)
  self.points[i][j]
}

///|
/// `ties` in the net are points that are one, as are points no further apart than `coincident`.
fn findings(
  net : ControlNet,
  coincident : Double,
  knots : KnotCheck,
) -> NetCheck {
  let coincident = if coincident.is_finite() && coincident > 0.0 {
    coincident
  } else {
    0.0
  }
  let both = [
    { points: net.points, across_u: true, },
    NetLines::{ points: net.points, across_u: false, },
  ]
  let steps : Array[Double] = []
  for lines in both {
    for line in 0..<lines.count() {
      for k in 1..<lines.along() {
        let apart = (lines.at(line, k) - lines.at(line, k - 1)).len()
        if apart > coincident && apart.is_finite() {
          steps.push(apart)
        }
      }
    }
  }
  steps.sort()
  let half = steps.length() / 2
  let spacing = if steps.is_empty() {
    0.0
  } else if steps.length() % 2 == 1 {
    steps[half]
  } else {
    0.5 * (steps[half - 1] + steps[half])
  }
  let near_limit = NEAR_RATIO * spacing
  let crease_limit = CREASE_RATIO * spacing
  let creases : Array[CreaseRun] = []
  let mut near : Array[NearPair] = []
  let mut near_truncated = false
  if spacing > 0.0 && spacing.is_finite() {
    // The pairs across a run belong to it.
    let in_runs : Set[((Int32, Int32), (Int32, Int32))] = Set([])
    for lines in both {
      for run in stretches(lines, crease_limit) {
        let (line, first, last) = run
        for k in first..<=last {
          in_runs.insert((lines.index(line, k), lines.index(line + 1, k)))
        }
        if crease(net, lines, run, crease_limit, coincident) is Some(found) {
          creases.push(found)
        }
      }
    }
    if near_limit > coincident {
      let pairs = near_pairs(net, near_limit, coincident, in_runs)
      near = pairs.0
      near_truncated = pairs.1
    }
  }
  {
    net,
    spacing,
    near_limit,
    crease_limit,
    near,
    near_truncated,
    creases,
    knots,
  }
}

///|
/// The pairs of points that nearly coincide, and whether there are more than are given.
fn near_pairs(
  net : ControlNet,
  limit : Double,
  coincident : Double,
  in_runs : Set[((Int32, Int32), (Int32, Int32))],
) -> (Array[NearPair], Bool) {
  let group : Map[(Int32, Int32), Int32] = Map([])
  for n, members in net.ties {
    for m in members {
      group[m] = n
    }
  }
  let cell = (p : @values.Vec3) => {
    let side = (x : Double) => (x / limit).floor().to_int64()
    (side(p.x), side(p.y), side(p.z))
  }
  let cells : Map[(Int64, Int64, Int64), Array[((Int32, Int32), @values.Vec3)]] = Map([],
  )
  for i, row in net.points {
    for j, p in row {
      cells.get_or_init(cell(p), () => []).push(((i, j), p))
    }
  }
  let out : Array[NearPair] = []
  let mut more = false
  search~: for i, row in net.points {
    for j, p in row {
      let a = (i, j)
      let (cx, cy, cz) = cell(p)
      for dx in -1L..<=1L {
        for dy in -1L..<=1L {
          for dz in -1L..<=1L {
            guard cells.get((cx + dx, cy + dy, cz + dz)) is Some(there) else {
              continue
            }
            for other in there {
              let (b, q) = other
              if b <= a {
                continue
              }
              let distance = (q - p).len()
              if !(distance > coincident && distance <= limit) ||
                (group.get(a) is Some(x) && group.get(b) is Some(y) && x == y) ||
                in_runs.contains((a, b)) {
                continue
              }
              if out.length() >= MAX_NEAR_PAIRS {
                more = true
                break search~
              }
              out.push({
                a,
                b,
                distance,
                midpoint: (p + q).scale(0.5),
                join_bound: if net.weights is None {
                  Some(0.5 * distance)
                } else {
                  None
                },
              })
            }
          }
        }
      }
    }
  }
  out.sort_by((x, y) => (x.a, x.b).compare((y.a, y.b)))
  (out, more)
}

///|
/// Every stretch where two neighbouring lines run within `limit`: the first of the lines, and
/// the first and last index along them.
fn stretches(lines : NetLines, limit : Double) -> Array[(Int32, Int32, Int32)] {
  let out : Array[(Int32, Int32, Int32)] = []
  for line in 0..<(lines.count() - 1) {
    let mut start = 0
    for k in 0..<=lines.along() {
      if k < lines.along() &&
        (lines.at(line, k) - lines.at(line + 1, k)).len() <= limit {
        continue
      }
      if k - start >= MIN_RUN {
        out.push((line, start, k - 1))
      }
      start = k + 1
    }
  }
  out
}

///|
/// How far the point `k` of a line is off the course of the points beside it.
fn bend(lines : NetLines, line : Int32, k : Int32) -> Double {
  let along = lines.along()
  if along < 3 {
    return 0.0
  }
  let p = (k : Int32) => lines.at(line, k)
  if k == 0 {
    (p(0) - (p(1).scale(2.0) - p(2))).len()
  } else if k + 1 >= along {
    (p(k) - (p(k - 1).scale(2.0) - p(k - 2))).len()
  } else {
    (p(k) - (p(k - 1) + p(k + 1)).scale(0.5)).len()
  }
}

///|
/// Which way `g` first goes by more than `floor` (1 growing, -1 shrinking, 0 neither), and how
/// often it turns after: by coming back by more than `floor` from its furthest value.
fn course_of(g : Array[Double], floor : Double) -> (Int32, Int32) {
  guard g.get(0) is Some(first) else { return (0, 0) }
  let mut low = first
  let mut high = first
  let mut far = first
  let mut way = 0
  let mut began = 0
  let mut turns = 0
  for v in g {
    if way == 0 {
      if v - low > floor {
        way = 1
        far = v
      } else if high - v > floor {
        way = -1
        far = v
      } else {
        low = low.fmin(v)
        high = high.fmax(v)
      }
      began = way
    } else if (way == 1 && v >= far) || (way == -1 && v <= far) {
      far = v
    } else if (far - v).abs() > floor {
      way = -way
      far = v
      turns += 1
    }
  }
  (began, turns)
}

///|
/// The kept gaps of a run.
priv struct Gaps {
  gaps : Array[Double]
  used : Array[Bool]
  floor : Double
}

///|
/// The up to `n` nearest kept places before `x`, the nearest first.
fn Gaps::before(self : Gaps, x : Int32, n : Int32) -> Array[Int32] {
  let out : Array[Int32] = []
  for i = x - 1; i >= 0 && out.length() < n; i = i - 1 {
    if self.used[i] {
      out.push(i)
    }
  }
  out
}

///|
fn Gaps::after(self : Gaps, x : Int32, n : Int32) -> Array[Int32] {
  let out : Array[Int32] = []
  for i = x + 1; i < self.gaps.length() && out.length() < n; i = i + 1 {
    if self.used[i] {
      out.push(i)
    }
  }
  out
}

///|
/// How far the gap `x` lies outside what gaps that only grow or only shrink allow it.
fn Gaps::violation(self : Gaps, x : Int32) -> Double {
  let g = self.gaps[x]
  match (self.before(x, 2), self.after(x, 2)) {
    ([p, ..], [n, ..]) => {
      let (a, b) = (self.gaps[p], self.gaps[n])
      (g - a.fmax(b)).fmax(a.fmin(b) - g).fmax(0.0)
    }
    ([], [n, m, ..]) | ([n, m, ..], []) => {
      let step = self.gaps[m] - self.gaps[n]
      if step > self.floor {
        (g - self.gaps[n]).fmax(0.0)
      } else if step < -self.floor {
        (self.gaps[n] - g).fmax(0.0)
      } else {
        0.0
      }
    }
    _ => 0.0
  }
}

///|
/// Whether the gaps about `x` only grow or only shrink without it: it is a slip then, not a turn.
fn Gaps::even_without(self : Gaps, x : Int32) -> Bool {
  let around = self.before(x, 2)
  around.rev_in_place()
  around.append(self.after(x, 2))
  course_of(around.map(i => self.gaps[i]), self.floor).1 == 0
}

///|
/// Leaves slips out, one at a time and the largest first, while more than three gaps remain.
fn Gaps::leave_slips_out(self : Gaps) -> Unit {
  while self.used.iter().filter(u => u).count() > 3 {
    let mut worst : (Int32, Double)? = None
    for x in 0..<self.gaps.length() {
      if self.used[x] {
        let off = self.violation(x)
        if off > self.floor &&
          (worst is None || (worst is Some((_, most)) && off >= most)) &&
          self.even_without(x) {
          worst = Some((x, off))
        }
      }
    }
    guard worst is Some((x, _)) else { return }
    self.used[x] = false
  }
}

///|
/// The gap expected at `x`: between those of its kept neighbours by how far along it is, or that
/// of the nearest at an end.
fn Gaps::expected(self : Gaps, x : Int32, along : Array[Double]) -> Double {
  match (self.before(x, 1), self.after(x, 1)) {
    ([p], [n]) => {
      let t = if along[n] > along[p] {
        ((along[x] - along[p]) / (along[n] - along[p])).fmax(0.0).fmin(1.0)
      } else {
        0.5
      }
      self.gaps[p] + (self.gaps[n] - self.gaps[p]) * t
    }
    ([i], _) | (_, [i]) => self.gaps[i]
    _ => self.gaps[x]
  }
}

///|
/// `first` is the run's first index along the lines.
fn Gaps::law(self : Gaps, first : Int32) -> (GapLaw, Int32) {
  let kept : Array[(Int32, Double)] = []
  for x, g in self.gaps {
    if self.used[x] {
      kept.push((first + x, g))
    }
  }
  let (way, turns) = course_of(kept.map(k => k.1), self.floor)
  let trend = if turns > 0 {
    GapTrend::Turning
  } else if way > 0 {
    Rising
  } else if way < 0 {
    Falling
  } else {
    Steady
  }
  let n = kept.length()
  let mut lead = 0
  while lead < n && kept[lead].1 <= self.floor {
    lead += 1
  }
  let mut trail = 0
  while trail < n && kept[n - 1 - trail].1 <= self.floor {
    trail += 1
  }
  let hard = if lead == 0 && trail == 0 {
    None
  } else if lead >= trail {
    Some((kept[0].0, kept[lead - 1].0))
  } else {
    Some((kept[n - trail].0, kept[n - 1].0))
  }
  ({ trend, start: kept[0].1, end: kept[n - 1].1, hard, }, turns)
}

///|
/// The run when its gaps are uneven; none when they only grow, only shrink or stay.
fn crease(
  net : ControlNet,
  lines : NetLines,
  run : (Int32, Int32, Int32),
  crease_limit : Double,
  coincident : Double,
) -> CreaseRun? {
  let (line, first, last) = run
  let n = last - first + 1
  let across = Array::makei(n, x => {
    lines.at(line + 1, first + x) - lines.at(line, first + x)
  })
  let gaps = across.map(v => v.len())
  // Places are taken along the steadier line, so that a slipped point doesn't move them.
  let unrest = (l : Int32) => {
    let mut sum = 0.0
    for k in first..<=last {
      sum += bend(lines, l, k)
    }
    sum
  }
  let steady = if unrest(line + 1) < unrest(line) { line + 1 } else { line }
  let course = Array::makei(n, x => lines.at(steady, first + x))
  let along = [0.0]
  for x in 1..<n {
    along.push(along[x - 1] + (course[x] - course[x - 1]).len())
  }
  let kept = {
    gaps,
    used: Array::make(n, true),
    floor: (OUTLIER_FLOOR * crease_limit).fmax(coincident),
  }
  kept.leave_slips_out()
  let (law, turns) = kept.law(first)
  let outliers : Array[GapOutlier] = []
  for x in 0..<n {
    if kept.used[x] {
      continue
    }
    let law_gap = kept.expected(x, along)
    let beside : Array[@values.Vec3] = []
    for y in [x - 1, x + 1] {
      if y >= 0 && y < n && kept.used[y] {
        beside.push(across[y])
      }
    }
    let slip = if beside.is_empty() {
      @values.vec3(0.0, 0.0, 0.0)
    } else {
      let sum = beside
        .iter()
        .fold(init=@values.vec3(0.0, 0.0, 0.0), (s, v) => s + v)
      across[x] - sum.scale(1.0 / beside.length().to_double())
    }
    let before = course[if x > 0 { x - 1 } else { x }]
    let after = course[if x + 1 < n { x + 1 } else { x }]
    let (on, off_line) = match (after - before).normalized() {
      Some(t) => {
        let l = slip.dot(t)
        (l.abs(), (slip - t.scale(l)).len())
      }
      None => (0.0, slip.len())
    }
    let k = first + x
    outliers.push({
      index: k,
      point: lines.index(
        if bend(lines, line + 1, k) > bend(lines, line, k) {
          line + 1
        } else {
          line
        },
        k,
      ),
      gap: gaps[x],
      law_gap,
      off: (gaps[x] - law_gap).abs(),
      along: on,
      across: off_line,
    })
  }
  if outliers.is_empty() && turns == 0 {
    return None
  }
  let (knots, degree) = if lines.across_u {
    (net.knots.0, net.degree.0)
  } else {
    (net.knots.1, net.degree.1)
  }
  // The parameter a control point stands for: the mean of the knots inside its reach.
  let abscissa = (i : Int32) => {
    let mut sum = 0.0
    for k in (i + 1)..<=(i + degree) {
      sum += knots[k]
    }
    sum / degree.to_double()
  }
  Some({
    across_u: lines.across_u,
    lines: (line, line + 1),
    run: (first, last),
    gaps: Array::makei(n, x => (first + x, along[x], gaps[x])),
    law,
    outliers,
    turns,
    parameter: 0.5 * (abscissa(line) + abscissa(line + 1)),
    multiplicity: degree,
    midpoint: (lines.at(line, first + n / 2) + lines.at(line + 1, first + n / 2)).scale(
      0.5,
    ),
  })
}
