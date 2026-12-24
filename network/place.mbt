// Where a curve lies along its direction's common parameter: `Placement`, `placement`,
// `network_params`, `chord_params`, `place_nodes` and `joint_breaks` of
// solidcore/crates/solidcore-kernel/src/nurbs/network.rs.

///|
/// `values` at `xs` joined by lines, at `x`.
fn lerp_between(
  xs : Array[Double],
  values : Array[@values.Vec3],
  x : Double,
) -> @values.Vec3 {
  let of = (i : Int32) => values.get(i).unwrap_or(nought)
  if xs.is_empty() || values.is_empty() {
    return nought
  }
  if xs.length() == 1 || values.length() == 1 {
    return of(0)
  }
  let k = (partition_point(xs, t => t <= x) - 1).max(0).min(xs.length() - 2)
  let x0 = xs[k]
  let x1 = xs[k + 1]
  let w = if x1 > x0 { clamp((x - x0) / (x1 - x0), 0.0, 1.0) } else { 0.0 }
  let next = values.get(k + 1).unwrap_or(of(k))
  of(k).scale(1.0 - w) + next.scale(w)
}

///|
/// A curve placed on its direction's parameter: the share of its length there, and the shifts
/// that bring its crossings onto the common points.
priv struct Placement {
  map : @nurbs.Monotone
  /// The map at strength 1, where the ends run at another speed.
  at_one : @nurbs.Monotone?
  at : Array[Double]
  shift : Array[@values.Vec3]
}

///|
fn Placement::point(
  self : Placement,
  track : Track,
  x : Double,
) -> @values.Vec3 raise {
  track.at(self.map.eval(x).0) + lerp_between(self.at, self.shift, x)
}

///|
fn Placement::param_of(self : Placement, s : Double) -> Double {
  let mut lo = 0.0
  let mut hi = 1.0
  for _ in 0..<64 {
    let mid = (lo + hi) / 2.0
    if self.map.eval(mid).0 < s {
      lo = mid
    } else {
      hi = mid
    }
  }
  (lo + hi) / 2.0
}

///|
fn Placement::ders(
  self : Placement,
  track : Track,
  x : Double,
) -> (@values.Vec3, @values.Vec3) raise {
  self.ders_on(self.map, track, x)
}

///|
fn Placement::ders_at_one(
  self : Placement,
  track : Track,
  x : Double,
) -> (@values.Vec3, @values.Vec3) raise {
  self.ders_on(self.at_one.unwrap_or(self.map), track, x)
}

///|
fn Placement::ders_on(
  self : Placement,
  map : @nurbs.Monotone,
  track : Track,
  x : Double,
) -> (@values.Vec3, @values.Vec3) raise {
  let (s, ds, dds) = map.eval(x)
  let (p1, p2) = track.ders(s, (map.eval(0.0).0, map.eval(1.0).0))
  let n = self.at.length()
  let slope = if n < 2 {
    nought
  } else {
    let k = (partition_point(self.at, t => t <= x) - 1).max(0).min(n - 2)
    let x0 = self.at[k]
    let x1 = self.at[k + 1]
    if self.shift.get(k) is Some(s0) &&
      self.shift.get(k + 1) is Some(s1) &&
      x1 > x0 {
      (s1 - s0).over(x1 - x0)
    } else {
      nought
    }
  }
  (p1.scale(ds) + slope, p2.scale(ds * ds) + p1.scale(dds))
}

///|
/// The curve placed so that the shares `nodes` of its length fall on their parameters, its ends
/// run `ends` times as fast.
fn placement(
  track : Track,
  nodes : Array[(Double, Double)],
  crossings : Array[(Double, Double, @values.Vec3)],
  ends : (Double, Double),
  periodic : Bool,
) -> Placement raise {
  let mut xs = nodes.map(n => n.0)
  let mut ys = nodes.map(n => n.1)
  let n = xs.length()
  if periodic && n >= 2 {
    // a node past each end, so that the slopes at the seam agree
    let (x0, y0) = (xs[n - 2], ys[n - 2])
    let (x1, y1) = (xs[1], ys[1])
    xs = [x0 - 1.0, ..xs, 1.0 + x1]
    ys = [y0 - 1.0, ..ys, 1.0 + y1]
  }
  let curve = track.id
  let ordered = (f : () -> @nurbs.Monotone raise @nurbs.SpaceRefusal) => {
    f() catch {
      _ => refuse(CrossedOutOfOrder(curve~))
    }
  }
  let one = ordered(() => @nurbs.Monotone::new(xs, ys))
  let (map, at_one) = if ends == (1.0, 1.0) {
    (one, None)
  } else {
    (ordered(() => @nurbs.Monotone::with_end_factors(xs, ys, ends)), Some(one))
  }
  {
    map,
    at_one,
    at: crossings.map(c => c.0),
    shift: crossings.map(c => c.2 - track.at(c.1)),
  }
}

///|
/// The common parameters of `count` crossings along curves that have them at the shares `rows`:
/// their mean, each curve's first and last at 0 and 1.
fn network_params(
  rows : Array[Array[Double]],
  count : Int32,
  across : Array[CurveId],
) -> Array[Double] raise {
  let n = rows.length().max(1).to_double()
  if count == 0 {
    return []
  }
  if count == 1 {
    let firsts = []
    for r in rows {
      if r.get(0) is Some(x) {
        firsts.push(x)
      }
    }
    let at_end = (x : Double) => x <= 1.0e-9 || x >= 1.0 - 1.0e-9
    let all_at_ends = firsts.iter().all(at_end)
    if firsts.any(at_end) && !all_at_ends {
      refuse(CrossEndAndPartway)
    }
    if all_at_ends && firsts.any(x => x < 0.5) && firsts.any(x => x > 0.5) {
      refuse(
        CrossOppositeEnds(curve=at(across, 0, "a crossing without its curve")),
      )
    }
    if all_at_ends {
      return [if firsts.iter().all(x => x < 0.5) { 0.0 } else { 1.0 }]
    }
    let mut sum = 0.0
    for x in firsts {
      sum = sum + x
    }
    return [sum / n]
  }
  let out = Array::make(count, 0.0)
  for r in rows {
    guard r.get(0) is Some(a) && r.last() is Some(b) else {
      raise internal("a curve without crossings")
    }
    if !gt(b - a, 1.0e-12) {
      refuse(CrossOutOfOrder)
    }
    for i, x in r {
      if i < count {
        out[i] = out[i] + (x - a) / (b - a) / n
      }
    }
  }
  out[0] = 0.0
  out[count - 1] = 1.0
  for i in 1..<count {
    if !(out[i] - out[i - 1] > 1.0e-9) {
      refuse(SamePlace)
    }
  }
  out
}

///|
/// The parameters of curves nothing crosses: by how far each is from the one before it.
fn chord_params(us : Array[Track]) -> Array[Double] raise {
  let out = [0.0]
  let mut acc = 0.0
  for i in 1..<us.length() {
    let mut d = 0.0
    for k in 0..<=32 {
      let s = k.to_double() / 32.0
      d = d + us[i - 1].at(s).dist(us[i].at(s)) / 33.0
    }
    if !gt(d, 1.0e-9) {
      refuse(OnEachOther(a=us[i - 1].id, b=us[i].id))
    }
    acc = acc + d
    out.push(acc)
  }
  out.map(x => x / acc)
}

///|
fn place_nodes(
  cross : Array[(Double, Double, @values.Vec3)],
  count : Int32,
) -> Array[(Double, Double)] {
  if count >= 2 {
    return cross.map(c => (c.0, c.1))
  }
  let nodes = [(0.0, 0.0)]
  if cross.get(0) is Some((x, s, _)) &&
    x > 1.0e-9 &&
    x < 1.0 - 1.0e-9 &&
    s > 1.0e-9 &&
    s < 1.0 - 1.0e-9 {
    nodes.push((x, s))
  }
  nodes.push((1.0, 1.0))
  nodes
}

///|
/// Where each curve's joints fall on the common parameter.
fn joint_breaks(
  tracks : Array[Track],
  places : Array[Placement],
  cross : Double,
) -> Array[Array[Double]] {
  let placed : Array[Double] = []
  tracks.mapi((i, t) => {
    let p = places[i]
    let located : Array[(Double, Double)] = []
    if t.closed && t.length > 0.0 {
      for x in [0.0, 1.0, ..p.at, ..placed] {
        located.push((x, p.map.eval(x).0))
      }
    }
    let reach = fmax(cross, EFF_ZERO_PARAM * t.length)
    let breaks = t
      .joint_params()
      .map(s => {
        let near = located.filter(l => (s - l.1).abs() * t.length <= reach)
        match least_index(near.length(), k => (s - near[k].1).abs()) {
          Some(k) => near[k].0
          None => p.param_of(s)
        }
      })
    if t.closed {
      placed.append(breaks)
    }
    breaks
  })
}

///|
fn sorted_breaks(b : Array[Double]) -> Array[Double] {
  let b = b.filter(x => x.is_finite() && x >= 0.0 && x <= 1.0)
  b.sort_by(total_cmp)
  let out : Array[Double] = []
  for x in b {
    if out.last() is Some(y) && (x - y).abs() < BREAK_GAP {
      continue
    }
    out.push(x)
  }
  out
}
