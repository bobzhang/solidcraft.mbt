// Flat parts: a part with only faces square to one direction (caps, at any number of levels) and
// walls along it, flat or round. Between two levels its section is the same, so it is a stack of
// layers, each a straight prism, and what two such parts do to each other is seen in one plane.
//
// Ported from `crates/feature-contact`, which asks its kernel for the sections; here they are put
// together from the walls. Parts with holes across the direction aren't read as flat ones yet.

///|
/// How far directions may be off parallel or square (rad).
const PARALLEL : Double = 1.0e-9

///|
/// How near a point has to be to where it should be (mm).
const READ : Double = 1.0e-6

///|
/// Bodies with more faces are not read.
const MAX_FACES = 1024

///|
/// Most directions tried for one body's caps.
const MAX_AXES = 64

///|
/// Bodies with caps at more levels are not read.
const MAX_LEVELS = 64

///|
/// Furthest coordinate, and largest radius, of an outline (mm).
const MAX_REACH : Double = 1.0e6

///|
/// The part between two levels. The material is to the left of every loop.
priv struct Layer {
  lo : Double
  hi : Double
  loops : Array[Array[@values.Seg2]]
  sides : Array[Side]
}

///|
/// A flat part in its own frame: its layers along the normal of `plane`, which is through the
/// origin, from the bottom up.
struct Outline {
  plane : @values.Plane
  layers : Array[Layer]
  /// How far it reaches from the origin in the plane and its levels from the plane, together.
  reach : Double
}

///|
fn Layer::new(
  lo : Double,
  hi : Double,
  loops : Array[Array[@values.Seg2]],
) -> Layer {
  let sides = []
  for l in loops {
    for s in l {
      sides.push(Side::of(s))
    }
  }
  { lo, hi, loops, sides, }
}

///|
/// Whether it is of lines and arcs, near enough to the origin to be compared.
fn Layer::is_usable(self : Layer) -> Bool {
  let near = (x : Double) => x.abs() <= MAX_REACH
  let at = (p : @values.Vec2) => near(p.x) && near(p.y)
  near(self.lo) &&
  near(self.hi) &&
  self.sides.all(s => {
    let kind = match s.seg {
      Line(..) => true
      Arc(center~, radius~, ..) => at(center) && near(radius)
      _ => false
    }
    kind && at(s.seg.start()) && at(s.seg.end())
  })
}

///|
fn parallel(a : @values.Vec3, b : @values.Vec3) -> Bool {
  a.cross(b).len() <= PARALLEL
}

///|
fn square(a : @values.Vec3, b : @values.Vec3) -> Bool {
  a.dot(b).abs() <= PARALLEL
}

///|
/// Every way a closed body is a stack of prisms with outlines of lines and arcs, those of fewest
/// layers first. `flat` gives a point and the unit normal of a flat surface, and `middle` the point
/// halfway along an edge. None for a body that isn't a flat part.
pub fn outlines(
  brep : @brep.Brep,
  size : Double,
  flat : (@brep.Surface) -> (@values.Vec3, @values.Vec3)?,
  middle : (@brep.Edge) -> @values.Vec3?,
) -> Array[Outline] {
  if brep.faces.length() > MAX_FACES {
    return []
  }
  let walls = []
  for f in brep.faces {
    walls.push(
      match f.surface {
        Cylinder(frame~, radius~) => {
          guard frame.x_axis.cross(frame.y_axis).normalized() is Some(axis) else {
            return []
          }
          Round(frame.origin, axis, radius)
        }
        surface => {
          guard flat(surface) is Some((point, normal)) else { return [] }
          Flat(point, normal)
        }
      },
    )
  }
  let axes : Array[@values.Vec3] = []
  for wall in walls {
    if wall is Flat(_, normal) &&
      axes.length() < MAX_AXES &&
      !axes.any(a => parallel(a, normal)) {
      axes.push(normal)
    }
  }
  let read = axes.filter_map(n => outline_along(brep, size, walls, middle, n))
  read.sort_by_key(o => o.layers.length())
  read
}

///|
/// The surface of a face.
priv enum Wall {
  Flat(@values.Vec3, @values.Vec3)
  Round(@values.Vec3, @values.Vec3, Double)
}

///|
/// An edge of a flat part: along its walls, or round a cap.
priv enum Rim {
  Upright(foot~ : @values.Vec2, lo~ : Double, hi~ : Double)
  Level(Double, Around)
}

///|
/// How an edge goes round the axis of a round wall.
priv enum Around {
  Whole
  /// About a centre from a direction, counterclockwise so far.
  Part(Double, Double)
  Straight
}

///|
fn outline_along(
  brep : @brep.Brep,
  size : Double,
  walls : Array[Wall],
  middle : (@brep.Edge) -> @values.Vec3?,
  n : @values.Vec3,
) -> Outline? {
  guard @geom.plane_from_normal(@values.vec3(0.0, 0.0, 0.0), n) is Some(plane) else {
    return None
  }
  let levels = []
  for wall in walls {
    match wall {
      Flat(point, normal) =>
        if parallel(normal, n) {
          levels.push(plane.height(point))
        } else if !square(normal, n) {
          return None
        }
      Round(_, axis, _) => if !parallel(axis, n) { return None }
    }
  }
  // Caps a rounding error apart are at one level; caps further apart and too near to tell apart
  // leave the body unread.
  let same = 1.0e-9 * most(size, 1.0)
  let near = least(same, READ)
  levels.sort()
  let distinct = []
  for level in levels {
    if distinct.last() is Some(last) && level - last <= near {
      continue
    }
    if distinct.last() is Some(last) && level - last <= same {
      return None
    }
    distinct.push(level)
  }
  if distinct.length() > MAX_LEVELS {
    return None
  }
  let rims = []
  for e in brep.edges {
    let (a, b) = e.vertices
    guard brep.vertices.get(a) is Some(a) && brep.vertices.get(b) is Some(b) else {
      return None
    }
    let (ha, hb) = (plane.height(a.point), plane.height(b.point))
    if (ha - hb).abs() <= READ {
      let around = match e.curve {
        Line(..) => Straight
        Circle(frame~, ..) => {
          guard square(frame.x_axis, n) && square(frame.y_axis, n) else {
            return None
          }
          if e.vertices.0 == e.vertices.1 {
            Whole
          } else {
            guard middle(e) is Some(m) else { return None }
            let centre = plane.to_local(frame.origin)
            let turned = (p : @values.Vec3) => {
              (plane.to_local(p) - centre).angle()
            }
            let (from, to) = (turned(a.point), turned(b.point))
            let far = ahead(from, to)
            if ahead(from, turned(m)) < far {
              Part(from, far)
            } else {
              Part(to, TAU - far)
            }
          }
        }
        _ => return None
      }
      rims.push(Level(ha, around))
    } else {
      let foot = plane.to_local(a.point)
      guard e.curve is Line(..) && foot.dist(plane.to_local(b.point)) <= READ else {
        return None
      }
      rims.push(Upright(foot~, lo=least(ha, hb), hi=most(ha, hb)))
    }
  }
  let layers = []
  for i in 1..<distinct.length() {
    let (lo, hi) = (distinct[i - 1], distinct[i])
    guard section(brep, walls, rims, plane, 0.5 * (lo + hi)) is Some(loops) else {
      return None
    }
    // Nothing between two levels: a body in lumps, one above the other.
    if loops.is_empty() {
      continue
    }
    let layer = Layer::new(lo, hi, loops)
    if !layer.is_usable() {
      return None
    }
    layers.push(layer)
  }
  if layers.is_empty() {
    return None
  }
  let far = (x : Double, y : Double) => most(x.abs(), y.abs())
  let mut reach = 0.0
  for layer in layers {
    for s in layer.sides {
      let { min, max, } = s.box
      reach = most(reach, @det.hypot(far(min.x, max.x), far(min.y, max.y)))
    }
  }
  let mut high = 0.0
  for level in distinct {
    high = most(high, level.abs())
  }
  Some({ plane, layers, reach: reach + high, })
}

///|
/// A piece of a section, and the upright edges it runs between.
priv struct Piece {
  seg : @values.Seg2
  ends : (Int32, Int32)
}

///|
/// The loops of the section at a level that is no cap's, the material to their left. None where the
/// walls don't close.
fn section(
  brep : @brep.Brep,
  walls : Array[Wall],
  rims : Array[Rim],
  plane : @values.Plane,
  level : Double,
) -> Array[Array[@values.Seg2]]? {
  let loops = []
  let pieces : Array[Piece] = []
  for i, wall in walls {
    // The upright edges of the face the level passes, each once.
    let feet : Array[(Int32, @values.Vec2)] = []
    let above = []
    for l in brep.faces[i].loops {
      guard l is Edges(edges~) else { continue }
      for use_ in edges {
        match rims[use_.edge] {
          Upright(foot~, lo~, hi~) =>
            if lo < level && level < hi {
              feet.push((use_.edge, foot))
            }
          Level(at, around) => if at > level { above.push(around) }
        }
      }
    }
    match wall {
      Flat(_, normal) => {
        if parallel(normal, plane.normal()) {
          continue
        }
        guard plane.dir_to_local(normal).normalized() is Some(out) else {
          return None
        }
        let along = out.perp()
        feet.sort_by_key(f => f.1.dot(along))
        if feet.length() % 2 != 0 {
          return None
        }
        for k in 0..<(feet.length() / 2) {
          let (a, b) = (feet[2 * k], feet[2 * k + 1])
          pieces.push({ seg: Line(a=a.1, b=b.1), ends: (a.0, b.0), })
        }
      }
      Round(origin, _, radius) => {
        let center = plane.to_local(origin)
        let turned = (p : @values.Vec2) => ahead(0.0, (p - center).angle())
        // Whether the face is there at the level, beside the direction `t`.
        let there = (t : Double) => {
          above
          .filter(edge => {
            match edge {
              Whole => true
              Part(from, far) => ahead(from, t) < far
              Straight => false
            }
          })
          .length() %
          2 ==
          1
        }
        let at : Array[(Double, Int32)] = []
        for f in feet {
          // A seam is there twice.
          if !at.any(a => a.1 == f.0) {
            at.push((turned(f.1), f.0))
          }
        }
        at.sort_by((x, y) => {
          let by = x.0.compare(y.0)
          if by != 0 {
            by
          } else {
            x.1.compare(y.1)
          }
        })
        match at {
          [] =>
            if there(0.0) {
              loops.push([
                @values.Seg2::Arc(center~, radius~, start=0.0, sweep=TAU),
              ])
            }
          [(start, _)] =>
            if there(start + 0.5 * TAU) {
              loops.push([
                @values.Seg2::Arc(center~, radius~, start~, sweep=TAU),
              ])
            }
          _ =>
            for k in 0..<at.length() {
              let (start, a) = at[k]
              let (end, b) = at[(k + 1) % at.length()]
              let sweep = if k + 1 == at.length() {
                end + TAU - start
              } else {
                end - start
              }
              if there(start + 0.5 * sweep) {
                pieces.push({
                  seg: Arc(center~, radius~, start~, sweep~),
                  ends: (a, b),
                })
              }
            }
        }
      }
    }
  }
  guard joined(pieces) is Some(more) else { return None }
  loops.append(more)
  Some(material_left(loops))
}

///|
/// How far counterclockwise it is from one direction to another, less than a turn.
fn ahead(from : Double, to : Double) -> Double {
  let mut by = to - from
  while by < 0.0 {
    by += TAU
  }
  while by >= TAU {
    by -= TAU
  }
  by
}

///|
/// Pieces end to end round loops: each upright edge joins two.
fn joined(pieces : Array[Piece]) -> Array[Array[@values.Seg2]]? {
  let at : Map[Int32, Array[Int32]] = Map([])
  for i, p in pieces {
    for e in [p.ends.0, p.ends.1] {
      match at.get(e) {
        Some(list) => list.push(i)
        None => at[e] = [i]
      }
    }
  }
  if at.values().any(list => list.length() != 2) {
    return None
  }
  let used = Array::make(pieces.length(), false)
  let loops = []
  for first in 0..<pieces.length() {
    if used[first] {
      continue
    }
    used[first] = true
    let out = [pieces[first].seg]
    let (start, end) = pieces[first].ends
    let mut to = end
    let mut on = first
    while to != start {
      guard at.get(to) is Some([a, b]) else { return None }
      let next = if a == on { b } else { a }
      if used[next] {
        return None
      }
      used[next] = true
      let piece = pieces[next]
      if piece.ends.0 == to {
        out.push(piece.seg)
        to = piece.ends.1
      } else {
        out.push(piece.seg.reversed())
        to = piece.ends.0
      }
      on = next
    }
    loops.push(out)
  }
  Some(loops)
}

///|
/// Each loop the way round that has the material on its left: by how many others it is in.
fn material_left(
  loops : Array[Array[@values.Seg2]],
) -> Array[Array[@values.Seg2]] {
  let sides = loops.map(l => l.map(s => Side::of(s)))
  loops.mapi((i, l) => {
    let start = l[0].start()
    let mut hole = false
    for j, other in sides {
      if j != i && inside(start, other) {
        hole = !hole
      }
    }
    let mut area = 0.0
    for s in l {
      area += s
        .mapped(p => p - start, @profile.ArcMap::turn(0.0, false))
        .area_term()
    }
    if (area > 0.0) == hole {
      let back = l.map(s => s.reversed())
      back.rev_in_place()
      back
    } else {
      l
    }
  })
}
