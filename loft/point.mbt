// Ported from crates/kernel-solidcore/src/helix.rs (`loft_to_point_plan`,
// `loft_sections_to_point`, `apex_past_last`), smlib_sweeps.rs (`loft_to_point`,
// `loft_sections_to_point`), solidcore-ops/src/sweep.rs (`apex_above`, `loft_to_point`,
// `loft_to_point_tangent`, `loft_to_point_through`) and solidcore-sweep: loft_sections.rs
// (`loft_row_params`), point_dome.rs (`dome_wall_net`): a loft that closes in a point.

///|
/// How near a section's plane an apex counts as in it.
const APEX_OFF_PLANE : Double = 1.0e-9

///|
/// Whether the apex lies on the side of the plane its normal points to.
fn apex_above(
  plane : @values.Plane,
  apex : @values.Vec3,
) -> Bool raise LoftError {
  let rel = apex - plane.origin
  let normal = plane.normal()
  let h = rel.dot(normal)
  // what the product's own rounding can hide
  let clear = APEX_OFF_PLANE * normal.len() +
    gamma(8) * rel.len() * normal.len()
  if h > clear {
    true
  } else if h < -clear {
    false
  } else {
    raise Invalid("the apex lies in the section's plane")
  }
}

///|
/// Refuses an apex that isn't past the last section, away from the one before.
fn apex_past_last(
  sections : Array[Profile],
  apex : @values.Vec3,
) -> Unit raise LoftError {
  let n = sections.length()
  if n < 2 {
    return
  }
  let before = at(sections, n - 2)
  let last = at(sections, n - 1)
  let refused = "loft to a point: the point must lie past the last section, on the side away from the section before it"
  let above = apex_above(last.plane, apex) catch { _ => raise Invalid(refused) }
  let normal = last.plane.normal()
  let mut sum = 0.0
  let mut count = 0
  for s in before.region.outer.segs {
    for i in 0..<8 {
      let p = before.plane.to_world(seg_point(s, i.to_double() / 8.0))
      sum = sum + (p - last.plane.origin).dot(normal)
      count = count + 1
    }
  }
  let mean = sum / (if count > 1 { count } else { 1 }).to_double()
  if !mean.is_finite() || mean == 0.0 || (mean > 0.0) == above {
    raise Invalid(refused)
  }
}

///|
/// Where each row of a loft to a point lies along it: the rows at the means of their curves'
/// starts, spaced by the distances between those and on to the apex, 0 to 1.
fn row_params(
  rows : Array[Array[Run]],
  apex : @values.Vec3,
) -> Array[Double] raise LoftError {
  let apart = "a loft to a point needs its sections and the point apart from one another"
  let stops : Array[@values.Vec3] = []
  for row in rows {
    let base = at(row, 0).curve.first()
    let mut sum = v3(0.0, 0.0, 0.0)
    for r in row {
      sum = sum + (r.curve.first() - base)
    }
    stops.push(base + sum.scale(1.0 / row.length().to_double()))
  }
  stops.push(apex)
  let along = [0.0]
  let mut total = 0.0
  for i in 1..<stops.length() {
    total = total + distance(stops[i], stops[i - 1])
    along.push(total)
  }
  guard total.is_finite() && total > 0.0 else { raise Invalid(apart) }
  let out = along.map(d => d / total)
  out[out.length() - 1] = 1.0
  for i in 1..<out.length() {
    guard out[i] > out[i - 1] else { raise Invalid(apart) }
  }
  out
}

///|
/// The solid from closed profiles on to a point, `sections` in order from the one farthest from
/// `apex`: walls straight to the point from one profile, smooth through several, the base
/// (`StartCap`) in the first. With `tangent`, from one profile only, the walls leave it square
/// to its plane and close in a dome.
pub fn loft_to_point(
  sections : Array[Profile],
  apex : @values.Vec3,
  tangent~ : Bool = false,
) -> Solid raise LoftError {
  guard sections.get(0) is Some(base) else {
    raise Invalid("a loft to a point needs a profile")
  }
  if tangent && sections.length() > 1 {
    raise Invalid(
      "not supported yet: a tangent tip on a loft of three or more sections",
    )
  }
  for s in sections {
    if !s.region.holes.is_empty() {
      raise Invalid(
        "not supported yet: lofting a section with holes to a point",
      )
    }
    let n = s.region.outer.segs.length()
    if !(apex.x.is_finite() && apex.y.is_finite() && apex.z.is_finite()) ||
      n == 0 ||
      n > 10000 {
      raise Invalid("loft to a point: bad section or apex")
    }
    region_ok(s.region)
  }
  let above = apex_above(base.plane, apex)
  if sections.length() > 1 {
    apex_past_last(sections, apex)
    let (planes, matched, reversed) = matched_loops(sections)
    let rows = section_runs(planes, at(matched, 0))
    return pointed_through(if reversed { rows.rev() } else { rows }, apex)
  }
  // the base wound so that its normal points away from the apex
  let segs = base.region.outer.segs
  let n = segs.length()
  let numbers = Array::makei(n, i => i)
  let turn = (loop_area(segs) > 0.0) == above
  let (segs, numbers) = if turn {
    (segs.rev().map(seg_reversed), numbers.rev())
  } else {
    (segs, numbers)
  }
  let row : Array[Run] = []
  for i, s in segs {
    let curve = segment_curve(base.plane, s, true)
    if !is_plain(s) && curve.unfolds() {
      raise Unsupported(
        "a loft section curve whose control points turn back on themselves",
      )
    }
    row.push({ curve, numbers: [numbers[i]], })
  }
  refuse_open(row)
  let work = Work::new()
  add_base(work, row, apex)
  let normal = base.plane.normal()
  let normal = normal.scale(1.0 / normal.len())
  for r in row {
    let origin = Side(loop_=0, segments=[r.numbers])
    let c = r.curve
    if tangent {
      let rows : Array[Array[@geom.HPoint]] = []
      for h in c.points {
        let p = h_point(h)
        let q = p + normal.scale((apex - p).dot(normal))
        let w = h.w * (1.0 / 2.0.sqrt())
        rows.push([h, hp(q.x * w, q.y * w, q.z * w, w), h_at(apex, h.w)])
      }
      work.add_wall(
        {
          u_degree: c.degree,
          v_degree: 2,
          u_knots: c.knots,
          v_knots: [0.0, 0.0, 0.0, 1.0, 1.0, 1.0],
          rows,
        },
        origin,
      )
    } else if c.is_straight() {
      let (p, q) = (c.first(), c.last())
      work.add_flat(
        [[Straight(p, q), Straight(q, apex), Straight(apex, p)]],
        (q - p).cross(apex - p),
        origin,
      )
    } else {
      work.add_wall(
        {
          u_degree: 1,
          v_degree: c.degree,
          u_knots: [0.0, 0.0, 1.0, 1.0],
          v_knots: c.knots,
          rows: [c.points, c.points.map(_ => h_at(apex, 1.0))],
        },
        origin,
      )
    }
  }
  work.closed()
}

///|
fn h_at(p : @values.Vec3, w : Double) -> @geom.HPoint {
  hp(p.x * w, p.y * w, p.z * w, w)
}

///|
/// Refuses a loop whose curves don't meet end to end.
fn refuse_open(row : Array[Run]) -> Unit raise LoftError {
  for i, r in row {
    let next = at(row, (i + 1) % row.length())
    if !(distance(r.curve.last(), next.curve.first()) <= 1.0e-6) {
      raise Invalid("loft to a point: the section is not one closed loop")
    }
  }
}

///|
/// The base on the first section's curves.
fn add_base(
  work : Work,
  row : Array[Run],
  apex : @values.Vec3,
) -> Unit raise LoftError {
  let away = at(row, 0).curve.first() - apex
  work.add_flat([row.map(r => Bent(r.curve))], away, StartCap)
}

///|
/// The loft through matched rows of curves closing at the apex, a wall for each curve.
fn pointed_through(
  rows : Array[Array[Run]],
  apex : @values.Vec3,
) -> Solid raise LoftError {
  let base = at(rows, 0)
  refuse_open(base)
  let ts = row_params(rows, apex)
  let degree = if rows.length() < 3 { rows.length() } else { 3 }
  let work = Work::new()
  add_base(work, base, apex)
  for i, r in base {
    let column = rows.map(row => row[i].curve)
    column.push({ ..r.curve, points: r.curve.points.map(h => h_at(apex, h.w)), })
    let skin = skin_through(compatible(column), degree, ts, None, None)
    work.add_wall(skin, Side(loop_=0, segments=rows.map(row => row[i].numbers)))
  }
  work.closed()
}
