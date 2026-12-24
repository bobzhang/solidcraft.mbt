// Sheets extruded from sketch curves: `extrude_sheet`, `extrude_sheet_whole_curves` of
// crates/kernel-solidcore/src/surfaces.rs and their checks in checks.rs. New in this port: the
// walls are those of the solid the `extrude` package builds over the chain closed by lines far
// round it, without its caps and the walls over those lines.

///|
const MAX_CHAINS : Int32 = 10_000

///|
fn check_chains(
  chains : Array[Array[@values.Seg2]],
  what : String,
) -> Unit raise SurfacesError {
  if chains.is_empty() || chains.length() > MAX_CHAINS {
    raise Refused("pick the curves or profiles to \{what}")
  }
  for c in chains {
    if c.is_empty() || c.length() > 4096 {
      raise Refused("a curve chain has no curves, or too many")
    }
    if !c.iter().all(s => s.start().is_finite() && s.end().is_finite()) {
      raise Refused("a curve chain is not finite")
    }
    for i in 1..<c.length() {
      if at(c, i - 1).end().dist2(at(c, i).start()) > 1.0e-6 {
        raise Refused("a curve chain has a gap: its curves must run end to end")
      }
    }
  }
}

///|
/// A surface extruded from chains of sketch segments on `plane`, each open or closed, moved
/// from `start` to `end` along the plane's normal (mm; either way round). The walls form one
/// body with no caps, each facing the way its curve runs crossed with the normal, so out of a
/// profile whose outer loop runs counter-clockwise and whose holes run clockwise.
///
/// `one_curve(s, t)` says that the free-form segment `t` carries on the curve of `s` (the spans
/// of one spline): they make one wall. Each face's origins are `Profile(segment)`, the numbers
/// of its segments counted on through the chains; the original names it `F<id>:side:<curve>`.
pub fn extrude_sheet(
  plane : @values.Plane,
  chains : Array[Array[@values.Seg2]],
  start : Double,
  end : Double,
  one_curve~ : (@values.Seg2, @values.Seg2) -> Bool = (_, _) => false,
) -> Made raise SurfacesError {
  guard frame_ok(plane) else {
    raise Refused("extrude frame is not finite and orthonormal")
  }
  guard start.is_finite() &&
    end.is_finite() &&
    start.abs() < 1.0e7 &&
    end.abs() < 1.0e7 else {
    raise Refused("extrude distance is not finite")
  }
  let (lo, hi) = if end >= start { (start, end) } else { (end, start) }
  guard hi - lo >= 1.0e-6 else { raise Refused("extrude distance is zero") }
  check_chains(chains, "extrude")
  let net = Net::new(0.0)
  let mut first = 0
  for chain in chains {
    net.sweep_chain(plane, chain, first, (lo, hi), one_curve)
    first += chain.length()
  }
  net.made()
}

///|
/// Whether line `t` runs straight on from line `s`: the solid's walls over them are one, a
/// sheet's are two.
fn runs_on(s : @values.Seg2, t : @values.Seg2) -> Bool {
  guard (s, t) is (Line(a~, b~), Line(a=c, b=d)) else { return false }
  let u = b - a
  let v = d - c
  u.x * v.x + u.y * v.y > 0.0 &&
  (u.x * v.y - u.y * v.x).abs() <= 1.0e-8 * a.dist2(b) * c.dist2(d)
}

///|
fn Net::sweep_chain(
  self : Net,
  plane : @values.Plane,
  chain : Array[@values.Seg2],
  first : Int32,
  span : (Double, Double),
  one_curve : (@values.Seg2, @values.Seg2) -> Bool,
) -> Unit raise SurfacesError {
  let n = chain.length()
  let head = at(chain, 0)
  let tail = at(chain, n - 1)
  let closed = tail.end().dist2(head.start()) <=
    1.0e-9 * (1.0 + @det.hypot(head.start().x, head.start().y))
  let numbered = chain.mapi((i, s) => (s, first + i))
  // where the solid would make one wall of two lines, the chain is swept in parts
  let breaks = []
  for i in 0..<n {
    if (i > 0 || (closed && n > 1)) &&
      runs_on(at(chain, (i + n - 1) % n), at(chain, i)) {
      breaks.push(i)
    }
  }
  if closed && breaks.is_empty() {
    self.sweep_part(plane, numbered, true, span, one_curve)
    return
  }
  let parts = []
  if closed {
    for k, from in breaks {
      let to = if k + 1 < breaks.length() {
        at(breaks, k + 1)
      } else {
        at(breaks, 0) + n
      }
      parts.push(Array::makei(to - from, j => numbered[(from + j) % n]))
    }
  } else {
    let marks = [0, ..breaks.filter(b => b > 0), n]
    for k in 1..<marks.length() {
      let from = at(marks, k - 1)
      parts.push(Array::makei(at(marks, k) - from, j => numbered[from + j]))
    }
  }
  let one = Net::new(0.0)
  for part in parts {
    one.sweep_part(plane, part, false, span, one_curve)
  }
  if parts.length() > 1 || closed {
    one.sew(1.0e-6)
  }
  let (body, history) = one.finish()
  self.add(body, i => history.get(i)) |> ignore
}

///|
fn Net::sweep_part(
  self : Net,
  plane : @values.Plane,
  part : Array[(@values.Seg2, Int32)],
  closed : Bool,
  span : (Double, Double),
  one_curve : (@values.Seg2, @values.Seg2) -> Bool,
) -> Unit raise SurfacesError {
  let segs = part.map(p => p.0)
  let mut x0 = @double.infinity
  let mut x1 = @double.neg_infinity
  let mut y0 = @double.infinity
  let mut y1 = @double.neg_infinity
  for s in segs {
    let (points, _, _) = seg_net(s)
    for p in points {
      x0 = fmin(x0, p.x)
      x1 = fmax(x1, p.x)
      y0 = fmin(y0, p.y)
      y1 = fmax(y1, p.y)
    }
  }
  let size = x1 - x0 + (y1 - y0)
  guard size.is_finite() && size > 0.0 else {
    raise Refused("a curve chain is not finite")
  }
  let c = v2((x0 + x1) / 2.0, (y0 + y1) / 2.0)
  let r = 4.0 * size
  let round = (turn : Double) => {
    [0, 1, 2].map(i => {
      let a = turn + i.to_double() * 2.0 * PI / 3.0
      c + v2(@det.cos(a), @det.sin(a)).scale(r)
    })
  }
  let own : @values.Loop2 = { segs, }
  let (region, which) : (@values.Region2, Int32) = if closed {
    if own.is_left() {
      ({ outer: own, holes: [], }, 0)
    } else {
      // a loop that runs clockwise is swept as a hole of a triangle far round it
      ({ outer: @values.Loop2::polygon(round(0.3)), holes: [own], }, 1)
    }
  } else {
    guard (segs.get(0), segs.last()) is (Some(head), Some(tail)) else {
      raise Broken("an empty chain")
    }
    let a = head.start()
    let b = tail.end()
    // the lines that close the chain must not run on from its ends
    let mut around = round(0.3)
    for turn in [0.3, 0.7, 1.1, 1.5, 1.9] {
      let points = round(turn)
      around = points
      if leaves(tail.end_tangent(), at(points, 0) - b) &&
        leaves(head.start_tangent(), a - at(points, 2)) {
        break
      }
    }
    let p = at(around, 0)
    let q = at(around, 1)
    let s = at(around, 2)
    let segs = [
      ..segs,
      Line(a=b, b=p),
      Line(a=p, b=q),
      Line(a=q, b=s),
      Line(a=s, b=a),
    ]
    ({ outer: { segs, }, holes: [], }, 0)
  }
  let n = part.length()
  let sheet = if closed { None } else { Some(n) }
  let made = @extrude.extrude_region(
    plane,
    region,
    span.0,
    span.1,
    one_curve~,
    sheet?,
  ) catch {
    Invalid(m) => raise Refused(m)
    Failed(m) => raise NotCovered(m)
  }
  self.add(made.brep, i => {
    match made.origins.get(i) {
      Some(Side(loop_~, segments~)) if loop_ == which &&
        segments.iter().all(k => k < n) =>
        Some({
          origins: segments.map(k => Profile(segment=part[k].1)),
          change: Generated,
        })
      _ => None
    }
  })
  |> ignore
}

///|
/// Whether the directions are apart.
fn leaves(t : @values.Vec2, d : @values.Vec2) -> Bool {
  let l = @det.hypot(t.x, t.y) * @det.hypot(d.x, d.y)
  (t.x * d.y - t.y * d.x).abs() > 1.0e-3 * l
}
