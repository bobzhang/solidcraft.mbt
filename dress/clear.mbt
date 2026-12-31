// New in this port, not ported: whether the space a blend takes away or fills is free of the
// rest of the body. A bore that ends close under an edge, or a cavity, may reach into a round
// without crossing any edge of the faces beside it. The original's engine trims its blends with
// every face (solidcore-blend); here such a body is refused.

///|
/// The space between an edge and its blend, as a function that is negative inside and nowhere
/// changes faster than the distance.
priv struct Taken {
  depth : (@values.Vec3) -> Double raise DressError
  /// The blend's size.
  size : Double
  /// The faces that bound it.
  beside : Array[Int32]
  /// Whether a wall's seam may lie there: the blend was cut wherever it crosses one.
  seams : Bool
}

///|
/// The function in a section: `p` from the edge, `a` and `b` the contacts, `center` and `radius`
/// of a round, `loose` how far the sides bend out of the straight.
fn section_depth(
  p : @values.Vec3,
  a : @values.Vec3,
  b : @values.Vec3,
  center : @values.Vec3,
  radius : Double,
  loose : Double,
) -> Double raise DressError {
  let across = unit_of(a.cross(b))
  // outward from the triangle of the edge and the contacts
  let na = unit_of(a.cross(across))
  let nb = unit_of(across.cross(b))
  let nc = unit_of((b - a).cross(across))
  let d = fmax(p.dot(na) - loose, p.dot(nb) - loose)
  let d = fmax(d, (p - a).dot(nc))
  if radius > 0.0 {
    fmax(d, radius - (p - center).len())
  } else {
    d
  }
}

///|
fn Strip::taken(self : Strip) -> Taken raise DressError {
  let beside = [self.faces.0, self.faces.1]
  for e in self.ends {
    match e.how {
      Face(face~) => beside.push(face)
      Cap(face~, ..) => beside.push(face)
      _ => ()
    }
  }
  let a = self.into.0.scale(self.back.0)
  let b = self.into.1.scale(self.back.1)
  let size = fmax(self.back.0, self.back.1)
  // a smooth round's section is somewhere in the triangle of its corner and contacts
  let radius = if self.cut is Round(r) && self.smooth is None { r } else { 0.0 }
  if self.arc is Some(arc) {
    let out = unit_of(self.start - arc.center)
    if arc.apex is Some(p) {
      // a slab as deep as the blend, round the arc's centre
      let (n, _, _) = self.side_values(arc.flat)
      let n = if self.concave { -n } else { n }
      let far = fmax(arc.radius, (p - arc.center).len())
      let far = (far * far + size * size).sqrt()
      return {
        seams: false,
        depth: q => {
          let r = q - arc.center
          let h = r.dot(n)
          fmax(fmax(h, -h - size), r.len() - far)
        },
        size,
        beside,
      }
    }
    // from the plane at one end to that at the other, or as far as an end that isn't square runs
    let (low, high) = match arc.wide {
      Some(wide) => (wide.low, wide.high)
      None => (0.0, arc.angle)
    }
    let ends_known = arc.wide is Some(_) ||
      self.ends.iter().all(e => e.level is None)
    let y_axis = arc.axis.cross(out)
    let ahead = (a : Double) => {
      out.scale(-@det.sin(a)) + y_axis.scale(@det.cos(a))
    }
    let (t0, t1) = (ahead(low), ahead(high))
    let angle = high - low
    return {
      seams: false,
      depth: q => {
        let r = q - arc.center
        let h = r.dot(arc.axis)
        let flat = r - arc.axis.scale(h)
        let p = out.scale(flat.len() - arc.radius) + arc.axis.scale(h)
        let d = section_depth(p, a, b, self.center, radius, 0.0)
        if !ends_known || angle > 2.0 * PI - 1.0e-9 {
          return d
        }
        let (x, y) = (-r.dot(t0), r.dot(t1))
        fmax(d, if angle <= PI { fmax(x, y) } else { fmin(x, y) })
      },
      size,
      beside,
    }
  }
  let mut lo = 0.0
  let mut hi = self.length
  for e in self.ends {
    if e.how is Peak(apex~, ..) {
      let s = (apex - self.start).dot(self.d)
      lo = fmin(lo, s)
      hi = fmax(hi, s)
    }
    for s in [e.reach.0, e.reach.1, e.reach.2] {
      lo = fmin(lo, s)
      hi = fmax(hi, s)
    }
  }
  let loose = match self.bent {
    None => 0.0
    Some(bent) => {
      let bow = (side : RunsAlong?, back : Double) => {
        match side {
          Some(side) => side.bow(back)
          None => 0.0
        }
      }
      fmax(bow(bent.axes.0, self.back.0), bow(bent.axes.1, self.back.1))
    }
  }
  {
    seams: false,
    depth: q => {
      let r = q - self.start
      let s = r.dot(self.d)
      let p = r - self.d.scale(s)
      fmax(
        section_depth(p, a, b, self.center, radius, loose),
        fmax(lo - s, s - hi),
      )
    },
    size,
    beside,
  }
}

///|
/// The space a rim's blend takes: all round `axis` through `center`, the corner at the radius
/// `radius`, the contacts `a` and `b` and a round's centre `middle` from there, in the plane
/// through the axis and `out`.
fn rim_taken(
  center : @values.Vec3,
  axis : @values.Vec3,
  out : @values.Vec3,
  radius : Double,
  a : @values.Vec3,
  b : @values.Vec3,
  middle : @values.Vec3,
  round : Double,
  beside : Array[Int32],
) -> Taken {
  {
    depth: q => {
      let r = q - center
      let h = r.dot(axis)
      let flat = (r - axis.scale(h)).len()
      let p = out.scale(flat - radius) + axis.scale(h)
      section_depth(p, a, b, middle, round, 0.0)
    },
    size: fmax(a.len(), b.len()),
    seams: false,
    beside,
  }
}

///|
/// The space between a corner and its ball: `out`, the normals at its three contacts.
fn ball_taken(
  center : @values.Vec3,
  radius : Double,
  out : Array[@values.Vec3],
  beside : Array[Int32],
) -> Taken {
  {
    depth: q => {
      let r = q - center
      let mut d = radius - r.len()
      for n in out {
        let h = r.dot(n)
        d = fmax(d, fmax(-h, h - radius))
      }
      d
    },
    size: radius,
    seams: false,
    beside,
  }
}

///|
const HIDDEN : String = "a blend that reaches a hole or a cavity behind its faces"

///|
/// The finished faces and edges stay out of the spaces the blends took, except the faces
/// beside each. A face is halved until a piece is out of reach or a fiftieth of the blend small,
/// and followed down from the deepest such piece; an edge until a thousandth.
fn Draft::check_clear(
  self : Draft,
  taken : Array[Taken],
) -> Unit raise DressError {
  let hidden = () => NotCovered(HIDDEN)
  let mut left : Int32 = 200000
  for t in taken {
    // faces that only touch the space are as deep in it as they are inexact
    let slack = 1.0e-6 * t.size + 1.0e-7
    let near = self.edges.map(_ => false)
    let own = self.edges.map(_ => false)
    let touched = self.edges.map(_ => false)
    for f in self.faces {
      if f.from is (Blend(_) | Corner(_)) {
        for l in f.loops {
          for q in l {
            touched[q.edge] = true
          }
        }
      }
    }
    for i, f in self.faces {
      if f.from is (Blend(_) | Corner(_)) {
        continue
      }
      let mine = t.beside.contains(i)
      for l in f.loops {
        // a hole in a face beside the blend is no part of the blend's own border
        let mine = mine && l.iter().any(q => at(touched, q.edge))
        for q in l {
          let seam = t.seams &&
            t.beside.contains(i) &&
            l.iter().filter(o => o.edge == q.edge).count() == 2
          if mine || seam {
            own[q.edge] = true
          } else {
            near[q.edge] = true
          }
        }
      }
    }
    // the edges
    for i, e in self.edges {
      if !at(near, i) || at(own, i) {
        continue
      }
      let curve = e.nurbs.unwrap_or(e.curve)
      let spans : Array[(Double, Double)] = []
      let pieces : Int32 = if curve is Line(..) { 1 } else { 16 }
      let step = (e.interval.1 - e.interval.0) / pieces.to_double()
      for k in 0..<pieces {
        let from = e.interval.0 + step * k.to_double()
        spans.push((from, from + step))
      }
      while spans.pop() is Some((a, b)) {
        left -= 1
        guard left > 0 else { raise hidden() }
        let m = 0.5 * (a + b)
        let (p, _) = curve_at(curve, m)
        let (x, _) = curve_at(curve, a)
        let (y, _) = curve_at(curve, b)
        let reach = 1.1 * fmax((x - p).len(), (y - p).len())
        let d = (t.depth)(p)
        if d >= reach {
          continue
        }
        guard d > -slack else { raise hidden() }
        if reach > 1.0e-3 * t.size {
          spans.push((a, m))
          spans.push((m, b))
        }
      }
    }
    // the faces
    for i, f in self.faces {
      if t.beside.contains(i) ||
        f.loops.is_empty() ||
        f.from is (Blend(_) | Corner(_)) {
        continue
      }
      let surface = f.nurbs.unwrap_or(f.surface)
      let outlines = f.outlines()
      // (another face in the plane of one beside the blend, as inside a ring that stands on it,
      // touches the space all along: in pieces as small as elsewhere that takes too many)
      let level = t.beside
        .iter()
        .any(k => {
          guard self.faces.get(k)
            is Some({ surface: Plane(origin=o, u_axis=a, v_axis=b), .. }) &&
            f.surface is Plane(origin=q, u_axis=c, v_axis=d) else {
            return false
          }
          let n = a.cross(b)
          let m = c.cross(d)
          n.cross(m).len() < 1.0e-9 * n.len() * m.len() &&
          (q - o).dot(n).abs() < 1.0e-9 * n.len()
        })
      let small = if level { 0.2 } else { 2.0e-2 }
      // (a wall in several pieces may have the whole wall's domain on each)
      let ((u0, u1), (v0, v1)) = f.domain
      let ((a0, a1), (b0, b1)) = around(f.loops)
      let (u0, u1) = (fmax(u0, a0), fmin(u1, a1))
      let (v0, v1) = (fmax(v0, b0), fmin(v1, b1))
      let cells : Array[(Double, Double, Double, Double)] = []
      let pieces : Int32 = if surface is Plane(..) { 1 } else { 12 }
      let (du, dv) = (
        (u1 - u0) / pieces.to_double(),
        (v1 - v0) / pieces.to_double(),
      )
      for j in 0..<pieces {
        for k in 0..<pieces {
          cells.push(
            (
              u0 + du * j.to_double(),
              u0 + du * (j + 1).to_double(),
              v0 + dv * k.to_double(),
              v0 + dv * (k + 1).to_double(),
            ),
          )
        }
      }
      // the deepest of the smallest pieces
      let mut lowest = @double.infinity
      let mut place = v2(u0, v0)
      let mut step = v2(0.0, 0.0)
      while cells.pop() is Some((a, b, c, d)) {
        left -= 1
        guard left > 0 else { raise hidden() }
        let (u, v) = (0.5 * (a + b), 0.5 * (c + d))
        let (p, _, _) = surface_at(surface, u, v)
        let mut reach = 0.0
        for
          q in [(a, c), (a, d), (b, c), (b, d), (a, v), (b, v), (u, c), (u, d)] {
          reach = fmax(reach, (surface_at(surface, q.0, q.1).0 - p).len())
        }
        let reach = 1.1 * reach
        let deep = (t.depth)(p)
        if deep >= reach {
          continue
        }
        if deep < -slack && inside_loops(outlines, v2(u, v)) {
          raise hidden()
        }
        if reach > small * t.size {
          let along = (surface_at(surface, b, v).0 - surface_at(surface, a, v).0).len()
          let up = (surface_at(surface, u, d).0 - surface_at(surface, u, c).0).len()
          if along > up {
            cells.push((a, u, c, d))
            cells.push((u, b, c, d))
          } else {
            cells.push((a, b, c, v))
            cells.push((a, b, v, d))
          }
        } else if deep < lowest {
          lowest = deep
          place = v2(u, v)
          step = v2(b - a, d - c)
        }
      }
      // from there down to the deepest place itself
      let least = 1.0e-7 * ((u1 - u0).abs() + (v1 - v0).abs())
      while step.x.abs() + step.y.abs() > least {
        let mut better = false
        for w in [(1.0, 0.0), (-1.0, 0.0), (0.0, 1.0), (0.0, -1.0)] {
          let q = v2(
            fmin(fmax(place.x + w.0 * step.x, u0), u1),
            fmin(fmax(place.y + w.1 * step.y, v0), v1),
          )
          let deep = (t.depth)(surface_at(surface, q.x, q.y).0)
          if deep < lowest {
            lowest = deep
            place = q
            better = true
          }
        }
        if !better {
          step = v2(0.5 * step.x, 0.5 * step.y)
        }
        left -= 1
        guard left > 0 else { raise hidden() }
      }
      if lowest < -slack && inside_loops(outlines, place) {
        raise hidden()
      }
    }
  }
}
