// New in this port, not ported: where two blends of one run (`canal_build.mbt`) meet at a corner
// of their flat face, each ends on the other, along the curve the two surfaces share. Where one
// of them reaches farther down the edge between their walls, it also crosses the other's wall,
// from that edge up to the other blend.

///|
const TURNED_CORNER : String = "a curved edge whose wall turns a corner"

///|
/// The corner of two canals, by the canals' own parameters where they end square (`from` is
/// `start` and `to` is `end`).
priv struct Mitre {
  vertex : Int32
  /// The canal that reaches farther down, and which end of it this is; and the other one.
  deep : (Int32, Int32)
  other : (Int32, Int32)
  /// The edge between their walls.
  upright : Int32
  /// The deep one's section where it meets the other one's rail: 1 where both reach as far.
  high : Double
  /// Along both blends, from the flat face to there: the deep one's parameter, the other's, and
  /// the other's section.
  shared : (Double) -> (Double, Double, Double) raise DressError
  /// From there on down to the upright edge: the deep one's parameter, and the place on the
  /// other's wall.
  over : ((Double) -> (Double, Double, Double) raise DressError)?
}

///|
/// The part of a blend's end along one edge: the edge, and on the blend its parameter and
/// section, from the flat face to the wall.
priv struct EndPart {
  edge : Int32
  knots : Array[Double]
  points : Array[@values.Vec3]
}

///|
/// An edge a mitre leaves on a wall.
priv struct Bridge {
  face : Int32
  edge : Int32
  ends : (Int32, Int32)
  knots : Array[Double]
  /// `along` and `across` on the wall.
  points : Array[@values.Vec3]
}

///|
/// The three numbers that bring `f` to nothing, from `start`.
fn vanishing(
  f : (Double, Double, Double) -> @values.Vec3 raise DressError,
  start : (Double, Double, Double),
) -> (Double, Double, Double) raise DressError {
  let mut x = start
  let mut off = f(x.0, x.1, x.2)
  let h = 1.0e-5
  for _ in 0..<40 {
    if off.len() < 1.0e-13 {
      break
    }
    let (a, b, c) = x
    let da = (f(a + h, b, c) - f(a - h, b, c)).scale(0.5 / h)
    let db = (f(a, b + h, c) - f(a, b - h, c)).scale(0.5 / h)
    let dc = (f(a, b, c + h) - f(a, b, c - h)).scale(0.5 / h)
    let all = da.dot(db.cross(dc))
    guard all.abs() > 1.0e-9 * da.len() * db.len() * dc.len() else { break }
    let step = (
      off.dot(db.cross(dc)) / all,
      da.dot(off.cross(dc)) / all,
      da.dot(db.cross(off)) / all,
    )
    let mut part = 1.0
    let mut better = false
    for _ in 0..<12 {
      let y = (a - part * step.0, b - part * step.1, c - part * step.2)
      let next = f(y.0, y.1, y.2) catch {
        _ => {
          part = part * 0.5
          continue
        }
      }
      if next.len() < off.len() {
        x = y
        off = next
        better = true
        break
      }
      part = part * 0.5
    }
    if !better {
      break
    }
  }
  guard off.len() < 1.0e-9 else { raise too_large() }
  x
}

///|
/// `solve` at any place of [0, 1], each from the nearest one known: from `first` at 0 on.
fn followed(
  solve : (Double, (Double, Double, Double)) -> (Double, Double, Double) raise DressError,
  first : (Double, Double, Double),
  second : (Double, Double, Double),
) -> ((Double) -> (Double, Double, Double) raise DressError) raise DressError {
  let count = 32
  let known = [first]
  let mut last = first
  let mut next = second
  for k in 1..<=count {
    let now = solve(k.to_double() / count.to_double(), next)
    known.push(now)
    next = (2.0 * now.0 - last.0, 2.0 * now.1 - last.1, 2.0 * now.2 - last.2)
    last = now
  }
  let found : Map[Int64, (Double, Double, Double)] = Map([])
  t => {
    if t == 0.0 {
      return first
    }
    let key = t.reinterpret_as_int64()
    if found.get(key) is Some(x) {
      return x
    }
    let y = fmin(fmax(t, 0.0), 1.0) * count.to_double()
    let i = if y >= count.to_double() { count - 1 } else { y.to_int() }
    let (a, b) = (at(known, i), at(known, i + 1))
    let z = y - i.to_double()
    let mix = (a : Double, b : Double) => a + (b - a) * z
    let x = solve(t, (mix(a.0, b.0), mix(a.1, b.1), mix(a.2, b.2)))
    found[key] = x
    x
  }
}

///|
/// The corner at the vertex `v` of two canals that end there, `i` with its end `a` and `j` with
/// its end `b`; `upright`: the one other edge there.
fn mitre_at(
  canals : Array[Canal],
  v : Int32,
  i : (Int32, Int32),
  j : (Int32, Int32),
  upright : Int32,
) -> Mitre raise DressError {
  // where the wall rail of one meets the other's wall, and how far that is below the other's
  // own rail there
  let down = (one : (Int32, Int32), two : (Int32, Int32)) => {
    let c = at(canals, one.0)
    let d = at(canals, two.0)
    let own = one.1.to_double()
    let its = two.1.to_double()
    let k = d.station(its)
    let x = vanishing(
      (s, along, across) => c.station(s).q - d.wall_at(along, across).0,
      (own, k.along, k.across_q),
    )
    let s = (x.1 - d.start) / (d.end - d.start)
    let rail = d.station(s)
    let (_, _, b, _) = d.wall_at(x.1, x.2)
    (x, (x.2 - rail.across_q) * d.inward * b.len())
  }
  let one = down(i, j)
  let two = down(j, i)
  let (deep, other, (foot, gap)) = if one.1 >= two.1 {
    (i, j, one)
  } else {
    (j, i, two)
  }
  let c = at(canals, deep.0)
  let d = at(canals, other.0)
  let level = gap.abs() < 1.0e-7
  guard level || gap > 1.0e-4 else { raise NotCovered(TURNED_CORNER) }
  let own = deep.1.to_double()
  let its = other.1.to_double()
  // where the rails on the flat face meet
  let near = vanishing(
    (s, t, h) => c.station(s).p - d.station(t).p + c.normal.scale(h),
    (own, its, 0.0),
  )
  let (high, top) = if level {
    (1.0, (foot.0, (foot.1 - d.start) / (d.end - d.start)))
  } else {
    let x = vanishing(
      (s, x, t) => c.place(s, x) - d.station(t).q,
      (foot.0, 1.0, (foot.1 - d.start) / (d.end - d.start)),
    )
    (x.1, (x.0, x.2))
  }
  guard high > 1.0e-3 && high <= 1.0 else { raise NotCovered(TURNED_CORNER) }
  let solve = (t : Double, from : (Double, Double, Double)) => {
    let x = high * t
    if t == 1.0 {
      return (top.0, top.1, 1.0)
    }
    vanishing((s, r, y) => c.place(s, x) - d.place(r, y), from)
  }
  let count = 32.0
  let shared = followed(
    solve,
    (near.0, near.1, 0.0),
    (
      near.0 + (top.0 - near.0) / count,
      near.1 + (top.1 - near.1) / count,
      1.0 / count,
    ),
  )
  let over = if level {
    None
  } else {
    let high = high
    let start = d.station(top.1)
    let solve = (t : Double, from : (Double, Double, Double)) => {
      if t == 1.0 {
        return foot
      }
      let x = high + (1.0 - high) * t
      vanishing(
        (s, along, across) => c.place(s, x) - d.wall_at(along, across).0,
        from,
      )
    }
    let first = (top.0, start.along, start.across_q)
    Some(followed(solve, first, first))
  }
  { vertex: v, deep, other, upright, high, shared, over, }
}

///|
/// The corners of a run where its wall turns.
fn Draft::mitres(
  self : Draft,
  canals : Array[Canal],
  others : (Int32) -> Array[Int32],
) -> Array[Mitre] raise DressError {
  let out : Array[Mitre] = []
  for i, c in canals {
    let ends = at(self.edges, c.edge).ends
    for a, v in [ends.0, ends.1] {
      for j in (i + 1)..<canals.length() {
        let d = at(canals, j)
        let its = at(self.edges, d.edge).ends
        for b, w in [its.0, its.1] {
          guard v == w else { continue }
          // (where the edges run on, yet the walls don't)
          if self.turn_at(c.edge, d.edge, v) < CHAIN_ANGLE {
            let k = c.station(a.to_double())
            let l = d.station(b.to_double())
            guard c.cut is Round(_) &&
              ((k.p - l.p).len() >= 1.0e-6 || (k.q - l.q).len() >= 1.0e-6) else {
              continue
            }
          }
          guard others(v) is [upright] &&
            ends.0 != ends.1 &&
            its.0 != its.1 &&
            c.wall != d.wall else {
            raise NotCovered(TURNED_CORNER)
          }
          let (f, g) = self.edge_faces(upright)
          guard (f == c.wall && g == d.wall) || (f == d.wall && g == c.wall) else {
            raise NotCovered(TURNED_CORNER)
          }
          out.push(
            mitre_at(canals, v, (i, a), (j, b), upright) catch {
              Broken(_) => raise NotCovered(TURNED_CORNER)
              e => raise e
            },
          )
        }
      }
    }
  }
  out
}

///|
/// How far the canal `k` runs at its corners, by its own parameter.
fn Mitre::reach(self : Mitre, k : Int32) -> (Double, Double)? raise DressError {
  guard self.deep.0 == k || self.other.0 == k else { return None }
  let mut low = @double.infinity
  let mut high = -low
  for i in 0..<=32 {
    let t = i.to_double() / 32.0
    let x = (self.shared)(t)
    let s = if self.deep.0 == k { x.0 } else { x.1 }
    low = fmin(low, s)
    high = fmax(high, s)
    if self.deep.0 == k && self.over is Some(f) {
      let s = f(t).0
      low = fmin(low, s)
      high = fmax(high, s)
    }
  }
  Some((low, high))
}

///|
/// A wall's use of an edge.
fn Draft::use_on(
  self : Draft,
  face : Int32,
  edge : Int32,
) -> DUse raise DressError {
  let mut found : DUse? = None
  for l in at(self.faces, face).loops {
    for q in l {
      if q.edge == edge {
        found = Some(q)
      }
    }
  }
  guard found is Some(q) else { raise Broken("a face without its edge") }
  q
}

///|
/// The volume between a blend's square section at its corner and the corner: the space from the
/// old corner to the blend and to its wall. `parts`: the blend's end; `down`: on the wall, from
/// the old corner to where the blend's rail ends, each a curve with its interval.
fn Canal::past_corner(
  self : Canal,
  ribs : Ribs,
  s0 : Double,
  corner : @values.Vec3,
  parts : Array[EndPart],
  down : Array[
    ((Double) -> (@values.Vec2, @values.Vec2) raise DressError, Double, Double),
  ],
  flat_wall : Bool,
) -> Double raise DressError {
  let mut sum = 0.0
  let growth = (s : Double, x : Double) => {
    let (_, (a, along, across)) = ribs.slopes(self.cut, s, x)
    along.dot(across.cross(a - corner))
  }
  for part in parts {
    let curve : @brep.Curve = Spline(knots=part.knots, points=part.points)
    for k in 0..<4 {
      let a = k.to_double() / 4.0
      gauss(a, a + 0.25, (t, wt) => {
        let (p, d) = curve_at(curve, t)
        gauss(s0, p.x, (s, ws) => sum += wt * ws * d.y * growth(s, p.y))
      })
    }
  }
  if flat_wall {
    return sum / 3.0
  }
  let from = self.from + (self.to - self.from) * s0
  let flux = (along : Double, across : Double) => {
    let mut all = 0.0
    gauss(from, along, (x, wx) => {
      let (p, a, b, _) = self.wall_at(x, across)
      all += wx * (p - corner).dot(a.cross(b))
    })
    all
  }
  for piece in down {
    let (f, a, b) = piece
    gauss(a, b, (t, wt) => {
      let (p, d) = f(t)
      sum -= wt * flux(p.x, p.y) * d.y
    })
  }
  sum / 3.0
}

///|
/// The bridge as its wall `f` has it.
fn Bridge::on_wall(
  self : Bridge,
  f : DFace,
  canals : Array[Canal],
  draft : Draft,
) -> @brep.Curve2 raise DressError {
  if f.surface is Plane(..) {
    return plane_pcurve(f.surface, at(draft.edges, self.edge))
  }
  guard canals.iter().find_first(c => c.wall == self.face) is Some(c) else {
    raise Broken("a corner without its wall")
  }
  Spline(
    knots=self.knots,
    points=self.points.map(p => {
      if c.swapped {
        v2(p.y, p.x)
      } else {
        v2(p.x, p.y)
      }
    }),
  )
}

///|
/// Makes a corner's vertices and edges and cuts the edge between the walls back to it. What the
/// two blends take past their square sections there is returned, by the sign `between` gives
/// each.
fn Draft::cut_corner(
  self : Draft,
  m : Mitre,
  canals : Array[Canal],
  ribs : Array[Ribs],
  cut_back : (Int32, Int32, Int32) -> Unit raise DressError,
  corners : Map[(Int32, Int32), CanalEnd],
  bridges : Array[Bridge],
  tolerance : Double,
) -> Double raise DressError {
  let c = at(canals, m.deep.0)
  let d = at(canals, m.other.0)
  // by a canal's parameter with its room at the ends
  let own = (c : Canal, s : Double) => {
    (c.start + (c.end - c.start) * s - c.from) / (c.to - c.from)
  }
  let steady = (c : Canal, a : Double, b : Double) => {
    guard c.breaks().iter().all(k => k <= fmin(a, b) || k >= fmax(a, b)) else {
      raise NotCovered(TURNED_CORNER)
    }
  }
  let corner = at(self.vertices, m.vertex).point
  let shared = (t : Double) => {
    let (s, r, y) = (m.shared)(t)
    (own(c, s), own(d, r), y)
  }
  let vertex = (t : Double) => {
    let (s, r, y) = shared(t)
    let p = c.place(s, m.high * t)
    guard (p - d.place(r, y)).len() < 1.0e-7 else { raise too_large() }
    self.vertex(p, tolerance)
  }
  let top = vertex(0.0)
  let middle = vertex(1.0)
  let (knots, points) = fitted(t => c.place(shared(t).0, m.high * t))
  let edge = (points, ends) => {
    self.edge({
      curve: Spline(knots~, points~),
      nurbs: None,
      interval: (0.0, 1.0),
      ends,
      tolerance,
    })
  }
  let along = edge(points, (top, middle))
  let on_deep : Array[EndPart] = [
    {
      edge: along,
      knots,
      points: fitted(t => v3(shared(t).0, m.high * t, 0.0)).1,
    },
  ]
  let on_other : Array[EndPart] = [
    {
      edge: along,
      knots,
      points: fitted(t => {
        let (_, r, y) = shared(t)
        v3(r, y, 0.0)
      }).1,
    },
  ]
  let mut foot = middle
  let bridge : Array[@values.Vec3] = []
  if m.over is Some(over) {
    let x = (t : Double) => m.high + (1.0 - m.high) * t
    let down = (t : Double) => own(c, over(t).0)
    foot = self.vertex(c.place(down(1.0), 1.0), tolerance)
    let across = edge(fitted(t => c.place(down(t), x(t))).1, (middle, foot))
    on_deep.push({
      edge: across,
      knots,
      points: fitted(t => v3(down(t), x(t), 0.0)).1,
    })
    let on_wall = fitted(t => {
        let (_, a, b) = over(t)
        v3(a, b, 0.0)
      }).1
    for p in on_wall {
      bridge.push(p)
    }
    bridges.push({
      face: d.wall,
      edge: across,
      ends: (middle, foot),
      knots,
      points: on_wall,
    })
  }
  let before = at(self.edges, m.upright)
  let first = before.ends.0 == m.vertex
  cut_back(m.upright, m.vertex, foot)
  let after = at(self.edges, m.upright)
  let mut volume = 0.0
  for part in [(m.deep, on_deep, foot), (m.other, on_other, middle)] {
    let ((k, j), parts, low) = part
    let c = at(canals, k)
    let rib = at(ribs, k)
    let s0 = own(c, j.to_double())
    let last = at(parts, parts.length() - 1)
    let tip = fn(e : EndPart, t : Double) -> Double raise DressError {
      curve_at(Spline(knots=e.knots, points=e.points), t).0.x
    }
    let ends = (tip(at(parts, 0), 0.0), tip(last, 1.0))
    steady(c, s0, ends.0)
    steady(c, s0, ends.1)
    corners[(k, j)] = {
      vertices: (top, low),
      across: along,
      slant: Some(x => if x == 0.0 { ends.0 } else { ends.1 }),
      face: None,
      on_face: None,
      parts,
    }
    let flat_wall = at(self.faces, c.wall).surface is Plane(..)
    let path = []
    if !flat_wall {
      let use_ = self.use_on(c.wall, m.upright)
      let along_ = (p : @values.Vec2) => {
        if c.swapped {
          v2(p.y, p.x)
        } else {
          p
        }
      }
      let upright = (t : Double) => {
        let (p, d) = pcurve_at(use_.pcurve, t)
        (along_(p), along_(d))
      }
      let (from, to) = if first {
        (before.interval.0, after.interval.0)
      } else {
        (before.interval.1, after.interval.1)
      }
      let square = if j == 0 { c.start } else { c.end }
      guard (upright(from).0.x - square).abs() <
        1.0e-6 * (1.0 + (c.end - c.start).abs()) else {
        raise NotCovered(TURNED_CORNER)
      }
      path.push((upright, from, to))
      if k == m.other.0 && !bridge.is_empty() {
        path.push(
          (
            t => {
              let (p, d) = curve_at(Spline(knots~, points=bridge), t)
              (v2(p.x, p.y), v2(d.x, d.y))
            },
            1.0,
            0.0,
          ),
        )
      }
      path.push(
        (
          s => {
            let (p, d) = curve_at(Spline(knots=rib.knots, points=rib.wall), s)
            (v2(p.x, p.y), v2(d.x, d.y))
          },
          ends.1,
          s0,
        ),
      )
    }
    let middle = 0.5 * (own(c, 0.0) + own(c, 1.0))
    let mut sign = 0.0
    gauss(0.0, 1.0, (x, w) => {
      let (g0, g1, _) = rib.growth(c.cut, middle, x)
      sign += w * (g0 + 2.0 * g1)
    })
    let past = c.past_corner(rib, s0, corner, parts, path, flat_wall)
    let past = if j == 0 { -past } else { past }
    volume += if sign > 0.0 { past } else { -past }
  }
  volume
}
