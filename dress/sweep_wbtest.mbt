// New in this port: sweeps against the bodies SolidCraft made of the same features.

///|
let flat_xy : @values.Plane = {
  origin: v3(0.0, 0.0, 0.0),
  x: v3(1.0, 0.0, 0.0),
  y: v3(0.0, 1.0, 0.0),
}

///|
let flat_xz : @values.Plane = {
  origin: v3(0.0, 0.0, 0.0),
  x: v3(1.0, 0.0, 0.0),
  y: v3(0.0, 0.0, -1.0),
}

///|
fn disc(radius : Double) -> @values.Region2 {
  { outer: @values.Loop2::circle(v2(0.0, 0.0), radius), holes: [], }
}

///|
test "sweeps" {
  matches("w_spl", w_spl_out, () => {
    let curve = @fit.fit_beziers([
      v2(0.0, 0.0),
      v2(4.0, 10.0),
      v2(15.0, 18.0),
      v2(30.0, 20.0),
    ]) catch {
      _ => []
    }
    sweep(flat_xy, disc(1.5), chain_path([(flat_xz, curve)], v3(0.0, 0.0, 0.0)))
  })
  matches("w_arc", w_arc_out, () => {
    let r = 19.999999999999996
    let quarter = PI / 2.0
    let bend : @values.Seg2 = Arc(
      center=v2(r, 2.7446430549083456e-15),
      radius=r,
      start=quarter,
      sweep=quarter,
    )
    sweep(
      flat_xy,
      disc(2.0),
      chain_path([(flat_xz, [bend])], v3(0.0, 0.0, 0.0)),
    )
  })
}

///|
/// SolidCraft draws this cylinder from its other end, its circle running the other way.
test "a straight sweep is a cylinder of the right size" {
  let made = sweep(flat_xy, disc(2.0), [
    { plane: flat_xz, seg: Line(a=v2(0.0, 0.0), b=v2(0.0, 20.0)), },
  ])
  let (v, a) = measure(made.body)
  let (want_v, want_a) = measure(record(w_line_out))
  assert_true(close(v, want_v, 1.0e-12) && close(a, want_a, 1.0e-12))
  assert_eq(made.body.faces.length(), 3)
  assert_eq(made.body.edges.length(), 3)
  let ends = made.faces.filter(f => f is Cap(..))
  assert_eq(ends.length(), 2)
}

///|
test "a hole on a flat top beside a cone" {
  let body = record(c_cyl_out)
  let (before, _) = measure(body)
  let made = hole(body, {
    position: v3(0.5, 0.25, 20.0),
    direction: v3(0.0, 0.0, -1.0),
    diameter: 4.0,
    depth: Some(6.0),
    kind: Simple,
  })
  let (after, _) = measure(made.body)
  assert_true(close(before - after, PI * 4.0 * 6.0, 1.0e-9))
}

///|
/// A body swept with a disc of `radius` lies along its path: each point of its walls is `radius`
/// away from the path, there are walls beside every part of it, and each cap is at its own end.
/// Neither the volume nor the area says so.
fn lies_along(
  name : String,
  made : Dressed,
  path : Array[PathPiece],
  radius : Double,
) -> Unit raise {
  let points : Array[@values.Vec3] = []
  for s in path_spans(path) {
    for i in 0..<=400 {
      let t = s.from + (s.to - s.from) * (i.to_double() / 400.0)
      points.push(s.derivs(t).0)
    }
  }
  let beside = points.map(_ => false)
  let draft = Draft::of(made.body)
  for k, f in draft.faces {
    if at(made.faces, k) is Cap(end~) {
      let there = at(points, if end { points.length() - 1 } else { 0 })
      for l in f.loops {
        for q in l {
          let d = (at(draft.vertices, q.end(draft)).point - there).len()
          guard (d - radius).abs() < 1.0e-6 else {
            fail("\{name}: a cap \{d} from the path's end")
          }
        }
      }
      continue
    }
    let ((u0, u1), (v0, v1)) = f.domain
    for i in 0..<=12 {
      for j in 0..<=60 {
        let u = u0 + (u1 - u0) * (i.to_double() / 12.0)
        let v = v0 + (v1 - v0) * (j.to_double() / 60.0)
        // the walls run along the path in either parameter
        for
          uv in [
            (u, v),
            (
              u0 + (u1 - u0) * (j.to_double() / 60.0),
              v0 + (v1 - v0) * (i.to_double() / 12.0),
            ),
          ] {
          let (p, _, _) = surface_at(f.nurbs.unwrap_or(f.surface), uv.0, uv.1)
          let mut best = @double.infinity
          let mut near = 0
          for m in 1..<points.length() {
            let (a, b) = (at(points, m - 1), at(points, m))
            let along = b - a
            let long = along.dot(along)
            guard long > 0.0 else { continue }
            let s = (p - a).dot(along) / long
            let s = if s < 0.0 { 0.0 } else if s > 1.0 { 1.0 } else { s }
            let d = (p - a - along.scale(s)).len()
            if d < best {
              best = d
              near = m
            }
          }
          guard (best - radius).abs() < 2.0e-3 else {
            fail("\{name}: a wall \{best} from the path, not \{radius}")
          }
          // a millimetre each way along the path
          let here = at(points, near)
          for m, q in points {
            if (q - here).len() < 1.0 {
              beside[m] = true
            }
          }
        }
      }
    }
  }
  let bare = beside.iter().filter(b => !b).count()
  guard bare == 0 else {
    fail(
      "\{name}: \{bare} of \{points.length()} places of the path left bare, from \{@debug.to_string(beside.search(false))}",
    )
  }
}

///|
/// The plane square to the path at its start, its normal along the path or against it.
fn across_start(
  path : Array[PathPiece],
  ahead : Bool,
) -> @values.Plane raise DressError {
  let s = at(path_spans(path), 0)
  let (p, d, _) = s.derivs(s.from)
  let (x, y) = cap_axes(unit_of(d))
  if (x.cross(y).dot(d) > 0.0) == ahead {
    { origin: p, x, y, }
  } else {
    { origin: p, x: y, y: x, }
  }
}

///|
test "sweeps go where their paths go" {
  let flat = (segs : Array[@values.Seg2]) => {
    segs.map(seg => ({ plane: flat_xz, seg, } : PathPiece))
  }
  let paths : Array[(String, Array[PathPiece])] = []
  for start in [0.3, 2.0, -1.2] {
    for sweep in [2.0, -2.0, PI, -PI, 0.4, -5.0] {
      paths.push(
        (
          "arc from \{start} by \{sweep}",
          flat([Arc(center=v2(1.0, 2.0), radius=10.0, start~, sweep~)]),
        ),
      )
    }
  }
  paths.push(("line", flat([Line(a=v2(1.0, 2.0), b=v2(9.0, -4.0))])))
  let curve = @fit.fit_beziers([
    v2(0.0, 0.0),
    v2(4.0, 10.0),
    v2(15.0, 18.0),
    v2(30.0, 20.0),
  ])
  paths.push(("spline", flat(curve)))
  paths.push(("spline back", flat(curve.rev().map(seg_reversed))))
  // a line and an arc that run on into the spline
  let s = at(path_spans(flat(curve)), 0)
  let (_, d, _) = s.derivs(s.from)
  let way = unit_of(d)
  let (dx, dy) = (way.dot(flat_xz.x), way.dot(flat_xz.y))
  for turn in [1.0, -1.0] {
    // the arc ends at the origin along (dx, dy), its centre to the left or right of it
    let c = v2(-dy * 12.0 * turn, dx * 12.0 * turn)
    let last = @det.atan2(-c.y, -c.x)
    let start = last - turn
    let from = v2(c.x + 12.0 * @det.cos(start), c.y + 12.0 * @det.sin(start))
    let (ex, ey) = (-turn * @det.sin(start), turn * @det.cos(start))
    paths.push(
      (
        "line, arc by \{turn}, spline",
        flat(
          [
            Line(a=v2(from.x - 7.0 * ex, from.y - 7.0 * ey), b=from),
            Arc(center=c, radius=12.0, start~, sweep=turn),
            ..curve,
          ],
        ),
      ),
    )
  }
  for p in paths {
    for ahead in [true, false] {
      let made = sweep(across_start(p.1, ahead), disc(1.5), p.1) catch {
        e => fail("\{p.0}, \{ahead}: \{@debug.to_string(e)}")
      }
      lies_along("\{p.0}, \{ahead}", made, p.1, 1.5)
    }
  }
}

///|
/// Leant over: the profile's area times the height, the cap's area twice, and each wall's
/// length times how far apart its two edges are.
test "a straight sweep aslant to the profile" {
  let square : @values.Region2 = {
    outer: {
      segs: [
        Line(a=v2(-1.0, -2.0), b=v2(1.0, -2.0)),
        Line(a=v2(1.0, -2.0), b=v2(1.0, 2.0)),
        Line(a=v2(1.0, 2.0), b=v2(-1.0, 2.0)),
        Line(a=v2(-1.0, 2.0), b=v2(-1.0, -2.0)),
      ],
    },
    holes: [],
  }
  // up 4 and across 3
  let path : Array[PathPiece] = [
    { plane: flat_xz, seg: Line(a=v2(0.0, 0.0), b=v2(3.0, -4.0)), },
  ]
  let made = sweep(flat_xy, square, path)
  measures(
    "block",
    made.body,
    32.0,
    16.0 + 2.0 * 4.0 * 5.0 + 2.0 * 2.0 * 4.0,
    1.0e-12,
  )
  let made = sweep(flat_xy, disc(1.5), path)
  let (v, a) = measure(made.body)
  assert_true(close(v, 4.0 * PI * 2.25, 1.0e-12))
  // twice the caps, and 5 long round an ellipse of half axes 1.5 and 1.2
  let mut round = 0.0
  for k in 0..<64 {
    let (s, c) = @det.sin_cos(2.0 * PI * k.to_double() / 64.0)
    round += (1.5 * 1.5 * s * s + 1.2 * 1.2 * c * c).sqrt() * 2.0 * PI / 64.0
  }
  assert_true(close(a, 2.0 * PI * 2.25 + 5.0 * round, 1.0e-10))
}
