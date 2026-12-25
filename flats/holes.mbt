// Holes drilled across a flat part (`hole_bands`, `whole_hole`, `cut_levels` and `holed` of
// `crates/feature-contact`). Where one passes, a layer keeps the most there can be of it and the
// least there is; and between any two levels what there is, where the hole is round with rims square
// to its axis.

///|
/// How finely the levels a layer is narrowed between are taken (mm).
const NARROW_LEVELS : Double = 1.0e-9

///|
/// Most narrowings of one outline kept.
const MAX_NARROWED = 64

///|
/// A round hole across a layer: about the axis at `level` through `centre` along `run`, its wall
/// between `from` and `to` along it.
priv struct Across {
  level : Double
  centre : @values.Vec2
  run : @values.Vec2
  radius : Double
  from : Double
  to : Double
}

///|
/// A strip `wide` either side of a line of the plane.
fn strip(
  centre : @values.Vec2,
  run : @values.Vec2,
  from : Double,
  to : Double,
  wide : Double,
) -> Array[@values.Vec2] {
  let at = (along : Double, side : Double) => {
    centre + run.scale(along) + run.perp().scale(side)
  }
  [at(from, -wide), at(to, -wide), at(to, wide), at(from, wide)]
}

///|
/// Half the width of what the hole takes away of every section from `lo` to `hi`: as wide as it is
/// at the level of those furthest from its axis.
fn Across::half_width(self : Across, lo : Double, hi : Double) -> Double {
  let off = most((lo - self.level).abs(), (hi - self.level).abs())
  most(self.radius * self.radius - off * off, 0.0).sqrt()
}

///|
/// The outline `loops` less the strip with the corners `strip`, counterclockwise: the pieces of its
/// boundary, the material to their left, in no order.
fn less(
  loops : Array[Array[@values.Seg2]],
  strip : Array[@values.Vec2],
) -> Array[Array[@values.Seg2]] {
  let sides = loops
    .iter()
    .flat_map(l => l.iter())
    .map(s => Side::of(s))
    .to_array()
  let edges = Array::makei(4, i => {
    Side::of(@values.Seg2::Line(a=strip[i], b=strip[(i + 1) % 4]))
  })
  let pieces = (side : Side, by : Array[Side]) => {
    let cuts = [0.0, 1.0]
    for other in by {
      if box_gap(side.box, other.box) <= MEET {
        for p in meetings(side.seg, other.seg) {
          cuts.push(side.seg.closest_param(p))
        }
      }
    }
    cuts.sort()
    let out = []
    for k in 1..<cuts.length() {
      if (cuts[k] - cuts[k - 1]) * side.seg.length() > MEET {
        out.push(
          (
            part_of(side.seg, cuts[k - 1], cuts[k]),
            0.5 * (cuts[k - 1] + cuts[k]),
          ),
        )
      }
    }
    out
  }
  let out = []
  for side in sides {
    for piece in pieces(side, edges) {
      let p = side.seg.point_at(piece.1)
      let kept = if clearance(p, edges) <= READ {
        // Along the strip's side: gone where the material beside it is the strip's.
        guard side.seg.derivative(piece.1).normalized() is Some(along) else {
          continue
        }
        !inside(p + along.perp().scale(10.0 * READ), edges)
      } else {
        !inside(p, edges)
      }
      if kept {
        out.push([piece.0])
      }
    }
  }
  for edge in edges {
    for piece in pieces(edge, sides) {
      let p = edge.seg.point_at(piece.1)
      if clearance(p, sides) > READ && inside(p, sides) {
        out.push([piece.0.reversed()])
      }
    }
  }
  out
}

///|
fn part_of(s : @values.Seg2, from : Double, to : Double) -> @values.Seg2 {
  match s {
    Line(a~, b~) =>
      Line(
        a=if from == 0.0 { a } else { a.lerp(b, from) },
        b=if to == 1.0 { b } else { a.lerp(b, to) },
      )
    Arc(center~, radius~, start~, sweep~) =>
      Arc(
        center~,
        radius~,
        start=start + sweep * from,
        sweep=sweep * (to - from),
      )
    other => other
  }
}

///|
/// The layer as a part the same all through from `lo` to `hi` meets it: every hole across takes away
/// of each of its sections there a slot no narrower than where it is narrowest. Where no two of the
/// holes come near each other that is all there is, else the most there can be. None where the holes
/// are not known.
fn Layer::between(self : Layer, lo : Double, hi : Double) -> Layer? {
  guard self.across is Some(across) else { return None }
  let mut loops = self.loops
  for a in across {
    let wide = a.half_width(lo, hi)
    if wide > READ {
      // An end on the part's side is taken a little past it.
      let end = (at : Double, out : Double) => {
        if clearance(a.centre + a.run.scale(at), self.sides) <= READ {
          at + out
        } else {
          at
        }
      }
      loops = less(
        loops,
        strip(
          a.centre,
          a.run,
          end(a.from, -10.0 * READ),
          end(a.to, 10.0 * READ),
          wide,
        ),
      )
    }
  }
  let boxes = across.map(a => {
    @geom.Aabb2::from_iter(
      strip(a.centre, a.run, a.from, a.to, a.radius).iter(),
    )
  })
  let mut apart = true
  for i, x in boxes {
    for y in boxes[i + 1:] {
      if !(x.max.x < y.min.x ||
        y.max.x < x.min.x ||
        x.max.y < y.min.y ||
        y.max.y < x.min.y) {
        apart = false
      }
    }
  }
  let layer = {
    ..Layer::new(self.lo, self.hi, loops),
    least: if apart {
      None
    } else {
      self.least
    },
  }
  if layer.is_usable() {
    Some(layer)
  } else {
    None
  }
}

///|
/// Layer `i` as a part the same all through from `lo` to `hi` meets it (`Layer::between`), worked out
/// once for each.
fn Outline::narrowed(
  self : Outline,
  i : Int32,
  lo : Double,
  hi : Double,
) -> Layer? {
  let layer = self.layers[i]
  if layer.across is None {
    return None
  }
  let step = (x : Double) => (x / NARROW_LEVELS).round()
  let (lo, hi) = (step(most(lo, layer.lo)), step(least(hi, layer.hi)))
  if !(lo.abs() < 1.0e15 && hi.abs() < 1.0e15 && hi > lo) {
    return None
  }
  for kept in self.narrowed {
    if kept.0 == i && kept.1 == lo && kept.2 == hi {
      return kept.3
    }
  }
  let found = layer.between(lo * NARROW_LEVELS, hi * NARROW_LEVELS)
  if self.narrowed.length() < MAX_NARROWED {
    self.narrowed.push((i, lo, hi, found))
  }
  found
}

///|
/// The band of a hole across a part: the levels it is between, its strip in the plane, as wide as the
/// hole and longer than the part, and its cut where it is known.
priv struct Band {
  lo : Double
  hi : Double
  strip : Array[@values.Vec2]
  exact : Across?
}

///|
/// The bands of the holes whose walls are the faces `across`. None unless each is the whole wall of a
/// hole with the material outside it.
fn hole_bands(
  brep : @brep.Brep,
  walls : Array[Wall],
  across : Array[Int32],
  plane : @values.Plane,
  size : Double,
  box : @geom.Aabb3,
  on : (@brep.Edge, Double) -> @values.Vec3?,
) -> Array[Band]? {
  let corners = Array::makei(8, k => {
    @values.vec3(
      if (k & 1) == 0 {
        box.min.x
      } else {
        box.max.x
      },
      if (k & 2) == 0 {
        box.min.y
      } else {
        box.max.y
      },
      if (k & 4) == 0 {
        box.min.z
      } else {
        box.max.z
      },
    )
  })
  let out = []
  for f in across {
    let (origin, axis) = match walls[f] {
      Round(origin, axis, _) | Tapered(origin, axis, _) => (origin, axis)
      Flat(_, _) => return None
    }
    guard whole_hole(brep, f, origin, axis, plane.normal(), size, on)
      is Some((point, along)) else {
      return None
    }
    let reach = match walls[f] {
      Round(_, _, radius) => radius
      Tapered(_, _, half_angle) => {
        // As wide as the cone is where the part ends, on the side of the apex the wall is on.
        let way = if (point - origin).dot(axis) < 0.0 { -1.0 } else { 1.0 }
        let mut far = 0.0
        for c in corners {
          far = most(far, way * (c - origin).dot(axis))
        }
        far * (@det.sin(half_angle) / @det.cos(half_angle)).abs()
      }
      Flat(_, _) => return None
    }
    if !(@values.is_finite(reach) && reach > 0.0) {
      return None
    }
    let (level, centre) = (plane.height(origin), plane.to_local(origin))
    guard plane.dir_to_local(axis).normalized() is Some(run) else {
      return None
    }
    let mut long = 0.0
    for c in corners {
      long = most(long, c.dist(origin))
    }
    let long = long + reach + 1.0
    out.push({
      lo: level - reach,
      hi: level + reach,
      strip: strip(centre, run, -long, long, reach),
      exact: match (walls[f], along) {
        (Round(_, _, radius), Some((from, to))) =>
          Some({ level, centre, run, radius, from, to, })
        _ => None
      },
    })
  }
  Some(out)
}

///|
/// Whether a face about the axis through `origin`, square to `n`, is the whole wall of a hole: its
/// boundary two rims that each go once round the axis, the material outside it. A slotted hole, half
/// a hole or a rounded edge is not one, nor a boss. A point of the wall, when it is, and where each
/// rim is square to the axis, how far along it the wall runs between them.
fn whole_hole(
  brep : @brep.Brep,
  f : Int32,
  origin : @values.Vec3,
  axis : @values.Vec3,
  n : @values.Vec3,
  size : Double,
  on : (@brep.Edge, Double) -> @values.Vec3?,
) -> (@values.Vec3, (Double, Double)?)? {
  let steps = 16
  let uses : Map[Int32, Int32] = Map([])
  let loops = []
  for l in brep.faces[f].loops {
    guard l is Edges(edges~) else { return None }
    loops.push(edges)
    for e in edges {
      uses[e.edge] = uses.get(e.edge).unwrap_or(0) + 1
    }
  }
  // An edge the face has twice is a seam of its surface.
  let seam = (e : Int32) => uses.get(e).unwrap_or(0) > 1
  let rims : Array[Array[@values.Vec3]] = []
  for edges in loops {
    let count = edges.length()
    let start = match edges.search_by(e => seam(e.edge)) {
      Some(k) => k + 1
      None => 0
    }
    let mut rim = []
    for k in 0..<count {
      let e = edges[(start + k) % count]
      if seam(e.edge) {
        if !rim.is_empty() {
          rims.push(rim)
          rim = []
        }
        continue
      }
      for k in 0..<=steps {
        let part = k.to_double() / steps.to_double()
        guard on(brep.edges[e.edge], if e.forward { part } else { 1.0 - part })
          is Some(p) else {
          return None
        }
        rim.push(p)
      }
    }
    if !rim.is_empty() {
      rims.push(rim)
    }
  }
  guard rims is [first, second] else { return None }
  let side = axis.cross(n)
  let turned = (rim : Array[@values.Vec3]) => {
    let at = (p : @values.Vec3) => {
      @values.vec2((p - origin).dot(n), (p - origin).dot(side))
    }
    let mut turn = 0.0
    for k in 1..<rim.length() {
      let (a, b) = (at(rim[k - 1]), at(rim[k]))
      turn += @det.atan2(a.cross(b), a.dot(b))
    }
    turn
  }
  let closes = 1.0e-6 * most(size, 1.0)
  let span = (rim : Array[@values.Vec3]) => {
    let mut lo = @double.infinity
    let mut hi = -@double.infinity
    for p in rim {
      let at = (p - origin).dot(axis)
      lo = least(lo, at)
      hi = most(hi, at)
    }
    (lo, hi)
  }
  for rim in rims {
    if rim[0].dist(rim[rim.length() - 1]) > closes ||
      (turned(rim).abs() / TAU - 1.0).abs() > 0.01 {
      return None
    }
  }
  let (s0, s1) = (span(first), span(second))
  // A face lies to the left of its boundary seen from the side of its surface's normal, which is out of
  // the material where its shell uses it forward: along the lower rim of a round face the normal is
  // away from the axis when the rim goes round it counterclockwise.
  let lower = if s0.0 + s0.1 < s1.0 + s1.1 { first } else { second }
  let forward = brep.shells.any(shell => {
    shell is Faces(faces~, ..) && faces.any(o => o.face == f && o.forward)
  })
  if (turned(lower) > 0.0) == forward {
    return None
  }
  let along = if s0.1 - s0.0 <= READ && s1.1 - s1.0 <= READ {
    Some((least(s0.0, s1.0), most(s0.1, s1.1)))
  } else {
    None
  }
  Some((first[0], along))
}

///|
/// The middle of the widest stretch from `lo` to `hi` that none of `bands` passes, where the section
/// shows no hole across.
fn clear_level(lo : Double, hi : Double, bands : Array[Band]) -> Double? {
  if bands.is_empty() {
    return Some(0.5 * (lo + hi))
  }
  let taken = bands.map(b => (b.lo, b.hi))
  taken.sort_by_key(t => t.0)
  taken.push((hi, hi))
  let mut from = lo
  let mut widest = (0.0, lo)
  for t in taken {
    if t.0 - from > widest.0 {
      widest = (t.0 - from, 0.5 * (from + t.0))
    }
    from = most(from, t.1)
  }
  if widest.0 > READ {
    Some(widest.1)
  } else {
    None
  }
}

///|
/// Levels from the bottom up, those a rounding error apart as one. None where two are further apart
/// than that and too near to tell apart.
fn distinct(levels : Array[Double], same : Double) -> Array[Double]? {
  levels.sort()
  let out = []
  for level in levels {
    if out.last() is Some(last) {
      if level - last <= least(same, READ) {
        continue
      }
      if level - last <= same {
        return None
      }
    }
    out.push(level)
  }
  Some(out)
}

///|
/// The levels a layer that `bands` pass is cut at: its own and each hole's lowest and highest.
fn cut_levels(
  layer : Layer,
  bands : Array[Band],
  same : Double,
) -> Array[Double]? {
  let near = least(same, READ)
  let levels = [layer.lo, layer.hi]
  for b in bands {
    for l in [b.lo, b.hi] {
      if l > layer.lo + near && l < layer.hi - near {
        levels.push(l)
      }
    }
  }
  distinct(levels, same)
}

///|
/// The layer cut at `levels`: each piece keeps the section as the most there can be, and where holes
/// pass it that less their whole bands as the least there is.
fn Layer::holed(
  self : Layer,
  bands : Array[Band],
  levels : Array[Double],
  same : Double,
) -> Array[Layer]? {
  let near = least(same, READ)
  let out = []
  for k in 1..<levels.length() {
    let (lo, hi) = (levels[k - 1], levels[k])
    let passing = bands.filter(b => b.lo < hi - near && b.hi > lo + near)
    let mut piece = Layer::new(lo, hi, self.loops)
    if !passing.is_empty() {
      let loops = passing.fold(init=self.loops, (loops, b) => {
        less(loops, b.strip)
      })
      let exact = passing.filter_map(b => b.exact)
      piece = {
        ..piece,
        least: Some(Layer::new(lo, hi, loops)),
        across: if exact.length() == passing.length() {
          Some(exact)
        } else {
          None
        },
      }
    }
    if !piece.is_usable() {
      return None
    }
    out.push(piece)
  }
  Some(out)
}
