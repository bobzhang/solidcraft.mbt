// After `cornered` of crates/kernel-solidcore/src/smlib_sweeps.rs (solids) and of
// crates/kernel-solidcore/src/surfaces.rs (sheets): a path in one plane with corners and free-form
// curves. Each smooth stretch of it is swept on its own, carried on straight past its corners, and cut
// back to their mitres.

///|
/// A smooth stretch of a path in one plane: its pieces, how the profile comes to its start and to its end,
/// the ways the path takes there, and the corners there.
priv struct SmoothRun {
  pieces : Array[@dress.PathPiece]
  spans : Array[@geom.PathSpan]
  from : Carry
  to : Carry
  ways : (@values.Vec3, @values.Vec3)
  before : Mitre?
  after : Mitre?
}

///|
fn SmoothRun::start(self : SmoothRun) -> @values.Vec3 {
  self.spans[0].start()
}

///|
fn SmoothRun::end(self : SmoothRun) -> @values.Vec3 {
  self.spans[self.spans.length() - 1].end()
}

///|
/// Whether it is along lines only.
fn SmoothRun::is_straight(self : SmoothRun) -> Bool {
  self.pieces.iter().all(p => p.seg is Line(..))
}

///|
/// The stretch with a line of `pre` before it and one of `post` after it.
fn SmoothRun::carried_on(
  self : SmoothRun,
  pre : Double,
  post : Double,
) -> Array[@dress.PathPiece] {
  let plane = self.pieces[0].plane
  let across = (p : @values.Vec3) => {
    let r = p - plane.origin
    v2(r.dot(plane.x), r.dot(plane.y))
  }
  let line = (a : @values.Vec3, b : @values.Vec3) => {
    let piece : @dress.PathPiece = {
      plane,
      seg: Line(a=across(a), b=across(b)),
    }
    piece
  }
  let out = []
  if pre > 0.0 {
    let a = self.start()
    out.push(line(a - self.ways.0.scale(pre), a))
  }
  out.append(self.pieces)
  if post > 0.0 {
    let b = self.end()
    out.push(line(b, b + self.ways.1.scale(post)))
  }
  out
}

///|
fn carried_plane(plane : @values.Plane, by : Carry) -> @values.Plane {
  {
    origin: by.point(plane.origin),
    x: by.vector(plane.x),
    y: by.vector(plane.y),
  }
}

///|
/// The smooth runs of a path that has corners, a free-form curve and one plane that all of it lies in, or
/// `None` for another path.
fn smooth_runs_of(
  path : Array[@dress.PathPiece],
) -> Array[SmoothRun]? raise LoftError {
  if path.is_empty() || path.iter().all(p => p.seg is (Line(..) | Arc(..))) {
    return None
  }
  let spans = path.map(p => @geom.PathSpan::of_sketch(p.plane, p.seg))
  let runs = smooth_runs(spans)
  if runs.length() < 2 {
    return None
  }
  let plane = path[0].plane
  guard unit3(plane.normal()) is Some(up) else { raise Invalid("path plane") }
  for p in path {
    if p.plane.normal().cross(up).len() > 1.0e-12 ||
      (p.plane.origin - plane.origin).dot(up).abs() > 1.0e-9 {
      raise Unsupported(
        "a path with a corner and a spline that isn't in one plane",
      )
    }
  }
  for i in 1..<spans.length() {
    if !(distance(spans[i - 1].end(), spans[i].start()) <= 1.0e-5) {
      raise Invalid("the path curves are not connected end to end")
    }
  }
  if distance(spans[0].start(), spans[spans.length() - 1].end()) <= 1.0e-4 {
    raise Unsupported("a closed path with a corner and a spline")
  }
  let ways = runs.map(run => {
    guard run[0].tangents() is Some((a, _)) &&
      run[run.length() - 1].tangents() is Some((_, b)) &&
      unit3(a) is Some(a) &&
      unit3(b) is Some(b) else {
      raise Invalid("a path segment has no direction")
    }
    (a, b)
  })
  let out : Array[SmoothRun] = []
  let mut from = Carry::still()
  let mut before : Mitre? = None
  let mut first = 0
  for i, run in runs {
    let (t0, t1) = ways[i]
    let (a, b) = (run[0].start(), run[run.length() - 1].end())
    // in one plane the profile turns as far as the path does
    let turn = Carry::turn(a, up, @det.atan2(t0.cross(t1).dot(up), t0.dot(t1)))
    let to = { ..turn, t: turn.t + (b - a), }.after(from)
    let after = if i + 1 < runs.length() {
      Some(mitre_of(b, t1, ways[i + 1].0))
    } else {
      None
    }
    out.push({
      pieces: path[first:first + run.length()].to_owned(),
      spans: run,
      from,
      to,
      ways: (t0, t1),
      before,
      after,
    })
    if after is Some(m) {
      from = Carry::turn(m.at, m.axis, m.turn).after(to)
    }
    before = after
    first = first + run.length()
  }
  Some(out)
}

///|
/// The profile must be drawn where the path starts, across it.
fn at_the_start(
  plane : @values.Plane,
  first : SmoothRun,
) -> Unit raise LoftError {
  guard unit3(plane.normal()) is Some(n) else { raise Invalid("sweep frame") }
  if (first.start() - plane.origin).dot(n).abs() > 1.0e-7 {
    raise Unsupported(
      "a profile away from the start of a path with a corner and a spline",
    )
  }
  if n.dot(first.ways.0).abs() < 1.0e-6 {
    raise Unsupported("a profile drawn along its path")
  }
}

///|
/// The profile swept along a path in one plane with corners and free-form curves, a smooth stretch at a time;
/// `None` for another path.
pub fn sweep_spline_cornered(
  plane : @values.Plane,
  region : @values.Region2,
  path : Array[@dress.PathPiece],
) -> Array[CorneredRun]? raise LoftError {
  guard smooth_runs_of(path) is Some(runs) else { return None }
  region_ok(region)
  at_the_start(plane, runs[0])
  let out = []
  for s in runs {
    let here = carried_plane(plane, s.from)
    let mut leads : (Solid, @brep.Brep)? = None
    let mut tails : (Solid, @brep.Brep)? = None
    let mut pre = 0.0
    let mut post = 0.0
    if s.before is Some(m) {
      let reach = (p, d) => outline_reach(plane, region, s.from, p, d)
      pre = m.lead(reach, false)
      let moved = { ..s.from, t: s.from.t + s.ways.0.scale(-pre), }
      leads = Some(
        (
          section_prism(plane, region, moved, s.ways.0.scale(pre)),
          m.cutter(reach, -s.ways.0, -m.normal, pre, s.spans[0]),
        ),
      )
    }
    if s.after is Some(m) {
      let reach = (p, d) => outline_reach(plane, region, s.to, p, d)
      post = m.lead(reach, true)
      tails = Some(
        (
          section_prism(plane, region, s.to, s.ways.1.scale(post)),
          m.cutter(
            reach,
            s.ways.1,
            m.normal,
            post,
            s.spans[s.spans.length() - 1],
          ),
        ),
      )
    }
    out.push(
      if s.is_straight() {
        // what carries a line on is one wall with it
        let start = { ..here, origin: here.origin - s.ways.0.scale(pre), }
        let steps = []
        if leads is Some((_, cut)) {
          steps.push(CornerStep::Cut(cut))
        }
        if tails is Some((_, cut)) {
          steps.push(Cut(cut))
        }
        { body: sweep(start, region, s.carried_on(pre, post)), steps, }
      } else {
        let length = sum_of(s.spans.map(p => p.length().unwrap_or(0.0)))
        cornered_run(
          sweep(here, region, s.pieces),
          leads,
          tails,
          length > 4.0 * (pre + post),
        )
      },
    )
  }
  Some(out)
}

///|
/// The walls of `chain` along such a path. They are known by their segments where each smooth run starts, or
/// `everywhere` but past the corners.
fn cornered_walls(
  plane : @values.Plane,
  chain : Array[@values.Seg2],
  runs : Array[SmoothRun],
  one_curve : (@values.Seg2, @values.Seg2) -> Bool,
  everywhere~ : Bool = false,
  share~ : Double = 10.0,
) -> Walls raise LoftError {
  let reach = reach_of(plane, chain, runs[0].start())
  // a sheet's walls aren't carried on any farther where the profile leans, and may leave a notch; a solid's are
  let lean = if everywhere && unit3(plane.normal()) is Some(n) {
    let along = n.dot(runs[0].ways.0).abs()
    @det.sqrt(fmax(1.0 - along * along, 0.0)) / fmax(along, 1.0e-3)
  } else {
    0.0
  }
  let past = (m : Mitre?) => {
    match m {
      Some(m) =>
        reach * @det.tan(m.turn * 0.5) * 1.1 +
        reach * lean +
        reach * 1.0e-3 +
        1.0e-6
      None => 0.0
    }
  }
  let passing = (m : Mitre?) => {
    m.map(m => {
      let j : Passing = { place: m.at, normal: m.normal, corner: true, }
      j
    })
  }
  let parts = []
  for s in runs {
    let (pre, post) = (past(s.before), past(s.after))
    let here = carried_plane(plane, s.from)
    let start = { ..here, origin: here.origin - s.ways.0.scale(pre), }
    let on = s.carried_on(pre, post)
    let made = if everywhere &&
      !s.pieces.iter().all(p => p.seg is (Line(..) | Arc(..))) {
      let first = if pre > 0.0 { 1 } else { 0 }
      spline_walls(start, chain, on, one_curve, named=k => {
        k >= first && k < first + s.pieces.length()
      })
    } else {
      sweep_sheet(start, [chain], on, one_curve~)
    }
    // the wall that carries several curves on to the corner is known by the one in the middle of them all, even
    // where the mitre leaves nothing of that one (measured in SolidCraft 0.70.0)
    let made = if everywhere || s.before is None {
      made
    } else {
      {
        ..made,
        segments: made.segments.map(own => {
          if own.length() > 1 {
            [middle_one(chain, own)]
          } else {
            own
          }
        }),
      }
    }
    let once = made.cut_back(passing(s.before), s.ways.0, false)
    let twice = once.cut_back(passing(s.after), s.ways.1, true)
    if (s.before is Some(_) && physical_equal(once, made)) ||
      (s.after is Some(_) && physical_equal(twice, once)) {
      raise Unsupported("a path with a corner whose mitre cuts no wall")
    }
    parts.push(twice)
  }
  // Where the mitre crosses a bend the two runs meet a little apart: the original sews at ten times the
  // walls' tolerance.
  let loose = parts.fold(init=0.0, (m, p) => fmax(m, p.brep.tolerance))
  sewn_walls(parts, within=fmax(share * loose, 1.0e-6))
}

///|
/// The one of the segments `own` of `chain`, end to end, that the middle of their length lies on; between two
/// the first.
fn middle_one(
  chain : Array[@values.Seg2],
  own : Array[Int32],
) -> Int32 raise LoftError {
  let lengths = own.map(k => seg_length(at(chain, k)))
  let half = sum_of(lengths) * 0.5
  let mut gone = 0.0
  for i, l in lengths {
    gone = gone + l
    if gone >= half * (1.0 - 1.0e-9) {
      return own[i]
    }
  }
  own[own.length() - 1]
}

///|
/// How far the path turns about `up` along the smooth run, a turn back counted off.
fn SmoothRun::turning(self : SmoothRun, up : @values.Vec3) -> Double {
  let mut turn = 0.0
  let mut last : @values.Vec3? = None
  for s in self.spans {
    for i in 0..<65 {
      guard at_parameter(s, i.to_double() / 64.0) is Some((_, t)) else {
        continue
      }
      if last is Some(l) {
        turn = turn + @det.atan2(l.cross(t).dot(up), l.dot(t))
      }
      last = Some(t)
    }
  }
  turn
}

///|
/// A wall on a net that is flat as one on its plane, facing as it did.
fn as_plane(b : @brep.Brep, f : @brep.Face) -> @brep.Face raise LoftError {
  let points = match f.surface {
    Spline(points~, ..) => points
    RationalSpline(homogeneous~, ..) =>
      homogeneous.map(r => r.map(h => v3(h.x / h.w, h.y / h.w, h.z / h.w)))
    _ => return f
  }
  guard points is [[o, .. row], .. rows] else { return f }
  // the net's own directions, as far across it as it goes
  guard row.last() is Some(p) &&
    rows.last() is Some([q, ..]) &&
    unit3((q - o).cross(p - o)) is Some(n) &&
    unit3(q - o) is Some(x) else {
    return f
  }
  if !points.iter().all(r => r.iter().all(p => (p - o).dot(n).abs() <= 1.0e-9)) {
    return f
  }
  let y = n.cross(x)
  let curves = []
  let loops = f.loops.map(l => {
    match l {
      Edges(edges~) =>
        @brep.Loop::Edges(
          edges=edges.map(u => {
            let pcurve = dropped(at(b.edges, u.edge), o, x, y)
            curves.push(pcurve)
            { ..u, pcurve, }
          }),
        )
      l => l
    }
  })
  {
    surface: Plane(origin=o, u_axis=x, v_axis=y),
    nurbs: None,
    domain: covered(curves),
    loops,
  }
}

///|
/// The solid of `sweep_spline_cornered` with its walls sewn in the corners' mitres and flat ends put on, not
/// joined as bodies. `None` for a path without a corner beside a bend. Where the two runs stand apart in a mitre that crosses a bend
/// (some 1e-4 mm) a narrow flat ledge lies between them, as in SolidCraft; where the walls can't be sewn that
/// closely there is none.
pub fn sweep_spline_sewn(
  plane : @values.Plane,
  region : @values.Region2,
  path : Array[@dress.PathPiece],
  closely~ : Bool,
) -> Solid? raise LoftError {
  guard smooth_runs_of(path) is Some(runs) else { return None }
  Some(sewn_solid(plane, region, runs, if closely { 1.0 } else { 10.0 }))
}

///|
/// The flat ledges inside the rims left open in the corner with the mitre plane `m`.
fn ledges(
  b : @brep.Brep,
  open : Array[(Int32, Bool)],
  m : Mitre,
  most : Double,
) -> Array[(@brep.Face, Bool, FaceOrigin)] raise LoftError {
  let left = open.copy()
  let ends = (u : (Int32, Bool)) => {
    let (v, w) = at(b.edges, u.0).vertices
    if u.1 {
      (v, w)
    } else {
      (w, v)
    }
  }
  let out = []
  while !left.is_empty() {
    let first = left.remove(0)
    let row = [first]
    let from = ends(first).0
    let mut to = ends(first).1
    while to != from {
      guard left.search_by(u => ends(u).0 == to) is Some(k) else {
        raise Failed("walls that are open at a corner of the path")
      }
      let u = left.remove(k)
      row.push(u)
      to = ends(u).1
    }
    // twice the area inside: by chords, twice as many once more, and what the error's square law leaves of both
    let origin = at(b.vertices, from).point
    let by_chords = (n : Int32) => {
      let mut sum = v3(0.0, 0.0, 0.0)
      for u in row {
        let c = edge_curve(at(b.edges, u.0))
        let (lo, hi) = at(b.edges, u.0).interval
        let point = (k : Int32) => {
          let t = k.to_double() / n.to_double()
          let t = if u.1 { t } else { 1.0 - t }
          c.eval(lo + (hi - lo) * t) - origin
        }
        for k in 0..<n {
          sum = sum + point(k).cross(point(k + 1))
        }
      }
      sum
    }
    let sum = (by_chords(128).scale(4.0) - by_chords(64)).scale(1.0 / 3.0)
    guard unit3(m.normal) is Some(n) && sum.len() * 0.5 <= most else {
      raise Failed("walls that stand apart at a corner of the path")
    }
    let n = if sum.dot(n) > 0.0 { n } else { n.scale(-1.0) }
    guard unit3(m.axis) is Some(x) else { raise Failed("a corner's axis") }
    out.push(
      (
        ringed_flat(b, row, origin, x, n.cross(x)),
        true,
        FaceOrigin::Side(loop_=0, segments=[]),
      ),
    )
  }
  out
}

///|
/// `sweep_spline_sewn`, its walls sewn where they are within `share` of their own tolerance.
fn sewn_solid(
  plane : @values.Plane,
  region : @values.Region2,
  runs : Array[SmoothRun],
  share : Double,
) -> Solid raise LoftError {
  region_ok(region)
  at_the_start(plane, runs[0])
  let last = runs[runs.length() - 1]
  // the outside as it runs round the profile, the holes the other way, so that all walls face alike
  let backwards : Array[Bool] = []
  let chains = [region.outer, ..region.holes].mapi((i, l) => {
    let turned = (loop_area(l.segs) > 0.0) != (i == 0)
    backwards.push(turned)
    if turned {
      l.segs.rev().map(seg_reversed)
    } else {
      l.segs
    }
  })
  let walls = beside_each_other(
    chains.map(c => {
      cornered_walls(plane, c, runs, (_, _) => false, everywhere=true, share~)
    }),
  )
  guard unit3(plane.normal()) is Some(n) &&
    unit3(plane.x) is Some(x) &&
    unit3(runs[0].pieces[0].plane.normal()) is Some(up) else {
    raise Invalid("sweep frame")
  }
  // out of the body where it starts, and where it ends
  let sign = if n.dot(runs[0].ways.0) > 0.0 { 1.0 } else { -1.0 }
  let ends : Array[(@values.Vec3, @values.Vec3, @values.Vec3)] = [
    (plane.origin, n.scale(-sign), x),
    (
      last.to.point(plane.origin),
      last.to.vector(n).scale(sign),
      last.to.vector(x),
    ),
  ]
  // which loop each face is of
  let loop_of = []
  let mut own = 0
  for l, shell in walls.brep.shells {
    guard shell is Faces(faces~, ..) else {
      raise Failed("walls without faces")
    }
    own = own + faces.length()
    while loop_of.length() < own {
      loop_of.push(l)
    }
  }
  guard walls.brep.shells.length() == chains.length() else {
    raise Failed("walls that hang together in parts")
  }
  // the edges in the corners' mitres: only over these do flat walls become one, and
  // those where a bend's walls are carried on as straight ones
  let folds = []
  let beside = []
  for i, e in walls.brep.edges {
    let p = at(walls.brep.vertices, e.vertices.0).point
    let q = at(walls.brep.vertices, e.vertices.1).point
    let within = (m : @values.Vec3, n : @values.Vec3) => {
      (p - m).dot(n).abs() <= 1.0e-6 && (q - m).dot(n).abs() <= 1.0e-6
    }
    let mut mitre = false
    let mut past = false
    for s in runs {
      if s.after is Some(m) {
        mitre = mitre || within(m.at, m.normal)
        past = past || within(s.to.point(plane.origin), s.to.vector(n))
      }
      if s.before is Some(_) {
        past = past || within(s.from.point(plane.origin), s.from.vector(n))
      }
    }
    if mitre {
      folds.push(i)
    } else if past {
      beside.push(i)
    }
  }
  // the profile's area and its middle, and what that middle sweeps
  let mut area = loop_area(region.outer.segs).abs()
  let mut middle = loop_centroid(region.outer.segs).scale(area)
  for h in region.holes {
    let a = loop_area(h.segs).abs()
    area = area - a
    middle = middle - loop_centroid(h.segs).scale(a)
  }
  let mitres = runs.iter().filter_map(s => s.after).to_array()
  let close = (over : Bool) => {
    let items : Array[(@brep.Face, Bool, FaceOrigin)] = []
    // the flat walls along a bend that stay walls of their own
    let own : Array[Bool] = []
    let open = mitres.map(_ => ([] : Array[(Int32, Bool)]))
    let rims = ends.map(_ => chains.map(_ => ([] : Array[(Int32, Bool)])))
    for l, shell in walls.brep.shells {
      guard shell is Faces(faces~, ..) else { continue }
      for o in faces {
        let net = at(walls.brep.faces, o.face)
        let f = as_plane(walls.brep, net)
        own.push(
          !(net.surface is Plane(..)) &&
          f.surface is Plane(..) &&
          !at(walls.segments, o.face).is_empty(),
        )
        let forward = o.forward != over
        items.push(
          (
            f,
            forward,
            Side(
              loop_=l,
              segments=match at(walls.segments, o.face) {
                [] => []
                own =>
                  [
                    if backwards[l] {
                      own.map(k => chains[l].length() - 1 - k)
                    } else {
                      own
                    },
                  ]
              },
            ),
          ),
        )
        for row in f.loops {
          guard row is Edges(edges~) else { continue }
          for u in edges {
            let e = at(walls.brep.edges, u.edge)
            if e.uses.length() != 1 {
              continue
            }
            let p = at(walls.brep.vertices, e.vertices.0).point
            let q = at(walls.brep.vertices, e.vertices.1).point
            let near = ends.search_by(c => {
              (p - c.0).dot(c.1).abs() <= 1.0e-6 &&
              (q - c.0).dot(c.1).abs() <= 1.0e-6
            })
            if near is Some(k) {
              rims[k][l].push((u.edge, u.forward != forward))
              continue
            }
            let near = mitres.search_by(m => {
              (p - m.at).dot(m.normal).abs() <= 1.0e-6 &&
              (q - m.at).dot(m.normal).abs() <= 1.0e-6
            })
            guard near is Some(k) else {
              raise Failed("walls that are open at a corner of the path")
            }
            open[k].push((u.edge, u.forward != forward))
          }
        }
      }
    }
    let caps : Array[(@brep.Face, Bool, FaceOrigin)] = []
    let flats = []
    for k, m in mitres {
      flats.append(ledges(walls.brep, open[k], m, 0.1 * area))
    }
    for k, c in ends {
      let y = c.1.cross(c.2)
      let flats = rims[k].map(rim => ringed_flat(walls.brep, rim, c.0, c.2, y))
      caps.push(
        (
          {
            ..flats[0],
            loops: flats.fold(init=[], (all, f) => [..all, ..f.loops]),
          },
          true,
          if k == 0 {
            StartCap
          } else {
            EndCap
          },
        ),
      )
    }
    let solid = numbered(
      walls.brep.vertices,
      walls.brep.edges,
      [
        ..caps,
        ..flattened(walls.brep.edges, items, folds, own, beside~),
        ..flats,
      ],
    )
    { ..solid, brep: { ..solid.brep, tolerance: walls.brep.tolerance, }, }
  }
  let middle = plane.to_world(middle.scale(1.0 / area))
  let mut due = 0.0
  for s in runs {
    let inward = (s.from.point(middle) - s.start()).dot(up.cross(s.ways.0))
    let length = sum_of(s.spans.map(p => p.length().unwrap_or(0.0)))
    due = due + length - inward * s.turning(up)
    if s.after is Some(m) {
      let turn = if m.axis.dot(up) > 0.0 { m.turn } else { -m.turn }
      let there = (s.to.point(middle) - m.at).dot(up.cross(s.ways.1))
      due = due - 2.0 * there * @det.tan(turn * 0.5)
    }
  }
  // near enough to tell a body from one that lacks a part or is inside out: where a mitre crosses a bend, the
  // rule leaves the bend's own part of it out
  let due = due * area * n.dot(runs[0].ways.0).abs()
  // with walls that face in, the ends' rims would run the wrong way round
  let solid = try {
    let solid = close(false)
    check_volume(solid, due, 0.02)
    solid
  } catch {
    _ => {
      let solid = close(true)
      check_volume(solid, due, 0.02)
      solid
    }
  }
  solid
}
