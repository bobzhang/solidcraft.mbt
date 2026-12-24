// Split Face. The original: crates/kernel-solidcore/src/splitface.rs (split_faces_with_map,
// split_faces_where_crossed, curve_patches), whose refusals are kept. solidcore cuts the faces
// with its general intersections; here the lines come from closed forms, or are followed step
// by step, between flat and turned surfaces.

///|
/// What splits faces.
#derive(Eq, @debug.Debug)
pub(all) enum SplitTool {
  /// A plane; its normal is the positive side.
  Plane(@values.Plane)
  /// The whole surface of a body's face; the way it faces is the positive side.
  Face(@brep.Brep, Int32)
  /// Curves in a plane, each a chain of segments, swept along a direction (the plane's normal
  /// for `None`); an open one runs on straight past its ends. Its left is the positive side.
  Curves(@values.Plane, Array[Array[@values.Seg2]], @values.Vec3?)
}

///|
/// A body with faces split.
#derive(Eq, @debug.Debug)
pub(all) struct Split {
  body : @brep.Brep
  /// By face of the result: the face of the body before it is, or is a piece of.
  faces : Array[Int32]
  /// The listed faces the tool doesn't cross, left whole.
  missed : Array[Int32]
  /// By face of the result: for a piece of a split face, the side of the tool it lies on, one
  /// for each curve (1 positive, −1 negative, 0 on it); empty for every other face.
  sides : Array[Array[Int32]]
  /// The lines the faces were split along, to be kept when pieces of one surface are joined
  /// (`counts.merged`'s `keep`).
  lines : Array[Array[@values.Vec3]]
}

///|
/// Most segments of a sketch tool.
const MAX_SEGMENTS : Int32 = 10000

///|
fn frame_normal(p : @values.Plane) -> @values.Vec3? {
  let n = p.x.cross(p.y)
  let l = n.len()
  if l > 1.0e-12 && l.is_finite() {
    Some(n.scale(1.0 / l))
  } else {
    None
  }
}

///|
/// The tool's surfaces, a group for each of its curves.
fn SplitTool::cutters(
  self : SplitTool,
  middle : @values.Vec3,
  size : Double,
) -> Array[Array[Cutter]] raise FacesError {
  match self {
    Plane(p) => {
      guard frame_normal(p) is Some(n) && p.origin.len().is_finite() else {
        raise Refused("a split plane with no normal")
      }
      [[{ sup: Plane(p.origin, n), fence: All, side: 1.0, ends: [], }]]
    }
    Face(body, face) => {
      if face < 0 || face >= body.faces.length() {
        raise Refused("the tool body has no face \{face}")
      }
      let model = Model::of(body)
      let f = model.face(face)
      match (f.surface, f.sup) {
        (_, Other(s)) => raise Unsupported("splitting by \{s}")
        (Blend(..) | BallPatch(..) | Sweep(..), _) =>
          raise Unsupported(
            "splitting by a round, exact only within its own edges",
          )
        _ => ()
      }
      [[{ sup: f.sup, fence: All, side: f.outward(), ends: [], }]]
    }
    Curves(plane, curves, along) => {
      guard frame_normal(plane) is Some(n) else {
        raise Refused("a sketch plane with no normal")
      }
      let sweep = match along {
        None => n
        Some(d) => {
          let l = d.len()
          if !(l > 1.0e-12 && l.is_finite()) {
            raise Refused("the projection direction must be a nonzero vector")
          }
          let d = d.scale(1.0 / l)
          if d.dot(n).abs() < 1.0e-6 {
            raise Refused(
              "the projection direction runs along the sketch plane",
            )
          }
          if d.dot(n) < 0.0 {
            -d
          } else {
            d
          }
        }
      }
      let mut count = 0
      for c in curves {
        count = count + c.length()
      }
      if count > MAX_SEGMENTS {
        raise Refused("too many split curves")
      }
      let far = 4.0 * size + 1.0 + (plane.origin - middle).len()
      curves.map(c => curve_cutters(plane, n, c, sweep, far))
    }
  }
}

///|
fn seg_ends(s : @values.Seg2) -> (@values.Vec2, @values.Vec2) raise FacesError {
  match s {
    Line(a~, b~) => (a, b)
    Arc(center~, radius~, start~, sweep~) => {
      let at = (t : Double) => {
        let (s, c) = @det.sin_cos(t)
        v2(center.x + radius * c, center.y + radius * s)
      }
      (at(start), at(start + sweep))
    }
    _ => raise Unsupported("splitting along a spline or conic")
  }
}

///|
/// One sketch curve swept: a strip or a part of a cylinder for each segment, and for an open
/// curve one more strip past either end.
fn curve_cutters(
  plane : @values.Plane,
  n : @values.Vec3,
  segs : Array[@values.Seg2],
  sweep : @values.Vec3,
  far : Double,
) -> Array[Cutter] raise FacesError {
  guard segs.get(0) is Some(first) && segs.last() is Some(last) else {
    raise Refused("an empty split curve")
  }
  let ends = segs.map(s => seg_ends(s))
  for e in ends {
    if !(e.0.x.is_finite() &&
      e.0.y.is_finite() &&
      e.1.x.is_finite() &&
      e.1.y.is_finite()) {
      raise Refused("split curves need finite segments")
    }
  }
  let gap = (a : @values.Vec2, b : @values.Vec2) => {
    @det.hypot(a.x - b.x, a.y - b.y)
  }
  for i in 1..<ends.length() {
    if gap(ends[i - 1].1, ends[i].0) > 1.0e-6 {
      raise Unsupported("a split curve whose segments don't follow each other")
    }
  }
  let from = ends[0].0
  let to = ends[ends.length() - 1].1
  let closed = gap(from, to) <= 1.0e-9 * (1.0 + @det.hypot(from.x, from.y))
  let world = (p : @values.Vec2) => {
    plane.origin + plane.x.scale(p.x) + plane.y.scale(p.y)
  }
  let out : Array[Cutter] = []
  fn strip(a : @values.Vec2, b : @values.Vec2) -> Unit raise FacesError {
    let p = world(a)
    let q = world(b)
    let l = (q - p).len()
    if !(l > 1.0e-12) {
      raise Refused("a zero-length split line")
    }
    let d = (q - p).scale(1.0 / l)
    // with the sweep's part along the line taken away
    let up = unit_of(across(sweep, d))
    let normal = up.cross(d)
    // the strip's ends run along the sweep, so the fence is square to it
    let along = d - sweep.scale(d.dot(sweep))
    let reach = along.dot(along)
    let fence = if sweep.dot(d).abs() < 1.0e-12 {
      Fence::Strip(p, d, l)
    } else {
      let m = reach.sqrt()
      Strip(p, along.scale(1.0 / m), l * m)
    }
    out.push({
      sup: Plane(p, normal),
      fence,
      side: 1.0,
      ends: [(p, sweep), (q, sweep)],
    })
  }

  let tangent = (s : @values.Seg2, end : Bool) => {
    match s {
      Line(a~, b~) => {
        let l = gap(a, b)
        v2((b.x - a.x) / l, (b.y - a.y) / l)
      }
      Arc(start~, sweep~, ..) => {
        let (s, c) = @det.sin_cos(if end { start + sweep } else { start })
        if sweep >= 0.0 {
          v2(-s, c)
        } else {
          v2(s, -c)
        }
      }
      _ => v2(1.0, 0.0)
    }
  }
  let list = segs.copy()
  if !closed {
    let a = tangent(first, false)
    let a = v2(from.x - a.x * far, from.y - a.y * far)
    let b = tangent(last, true)
    let b = v2(to.x + b.x * far, to.y + b.y * far)
    if list[0] is Line(b=e, ..) {
      list[0] = Line(a~, b=e)
    } else {
      list.insert(0, Line(a~, b=from))
    }
    let k = list.length() - 1
    if list[k] is Line(a=s, ..) {
      list[k] = Line(a=s, b~)
    } else {
      list.push(Line(a=to, b~))
    }
  }
  let square = sweep.cross(n).len() <= 1.0e-12 &&
    (plane.x.len() - 1.0).abs() < 1.0e-9 &&
    (plane.y.len() - 1.0).abs() < 1.0e-9 &&
    plane.x.dot(plane.y).abs() < 1.0e-9
  for s in list {
    match s {
      Line(a~, b~) => strip(a, b)
      Arc(center~, radius~, start~, sweep=turn) => {
        if !square {
          raise Unsupported("splitting along an arc projected aslant")
        }
        if !(radius > 0.0 && turn != 0.0 && turn.abs() <= @values.TAU + 1.0e-9) {
          raise Refused("split curves need finite segments")
        }
        let o = world(center)
        let (a, b) = seg_ends(s)
        out.push({
          sup: Cyl(o, n, radius),
          fence: Sector(
            o,
            plane.x,
            plane.y,
            fmin(start, start + turn),
            fmax(start, start + turn),
          ),
          side: if turn > 0.0 {
            -1.0
          } else {
            1.0
          },
          ends: [(world(a), sweep), (world(b), sweep)],
        })
      }
      _ => raise Unsupported("splitting along a spline or conic")
    }
  }
  out
}

///|
/// Where a corner of the split lines is on the face.
priv enum Place {
  Corner(Int32)
  OnEdge(Int32, Double)
  Within
}

///|
priv struct Spot {
  p : @values.Vec3
  place : Place
}

///|
/// One stretch of a split line between two spots.
priv struct Piece {
  path : Curved
  a : Int32
  b : Int32
}

///|
/// Where a path crosses a surface, as fractions between its ends; `None` where it lies on it.
/// A path that touches it without crossing, where `counts` says it matters, is refused.
fn Curved::crossings(
  self : Curved,
  target : Sup,
  tol : Double,
  counts : (@values.Vec3) -> Bool,
) -> Array[Double]? raise FacesError {
  let n = 256
  let read = (t : Double) => target.dist(self.at(t).0)
  let d = []
  let mut most = 0.0
  for i in 0..<=n {
    let x = read(i.to_double() / n.to_double())
    most = fmax(most, x.abs())
    d.push(x)
  }
  if most <= tol {
    return None
  }
  let out = []
  fn close(a : Double, b : Double, up : Bool) -> Unit raise FacesError {
    let mut lo = a
    let mut hi = b
    for _ in 0..<60 {
      let m = 0.5 * (lo + hi)
      if (read(m) < 0.0) == up {
        lo = m
      } else {
        hi = m
      }
    }
    out.push(0.5 * (lo + hi))
  }

  for i in 0..<n {
    let a = d[i]
    let b = d[i + 1]
    let t = i.to_double() / n.to_double()
    let u = (i + 1).to_double() / n.to_double()
    if (a < 0.0) != (b < 0.0) {
      close(t, u, a < 0.0)
    }
    if i == 0 {
      continue
    }
    // the nearest it comes without crossing
    let z = d[i - 1]
    if (z < 0.0) != (a < 0.0) ||
      (b < 0.0) != (a < 0.0) ||
      a.abs() > z.abs() ||
      a.abs() > b.abs() {
      continue
    }
    let sign = if a < 0.0 { -1.0 } else { 1.0 }
    let mut lo = (i - 1).to_double() / n.to_double()
    let mut hi = u
    for _ in 0..<80 {
      let m = lo + (hi - lo) / 3.0
      let k = hi - (hi - lo) / 3.0
      if sign * read(m) < sign * read(k) {
        hi = k
      } else {
        lo = m
      }
    }
    let m = 0.5 * (lo + hi)
    let x = sign * read(m)
    if x < -tol {
      close((i - 1).to_double() / n.to_double(), m, sign < 0.0)
      close(m, u, sign > 0.0)
    } else if x <= tol {
      let p = self.at(m).0
      let away = fmin((p - self.at(0.0).0).len(), (p - self.at(1.0).0).len())
      if away > 10.0 * tol && counts(p) {
        raise Unsupported("a split line that only touches an edge of the face")
      }
    }
  }
  Some(out)
}

///|
/// The split lines on one face, between its corners, edges and each other.
priv struct Lines {
  spots : Array[Spot]
  pieces : Array[Piece]
  /// The face's own seams the tool runs along.
  seams : Array[Int32]
  /// Whether some line ended inside the face and was left out.
  short : Bool
}

///|
fn Model::lines(
  self : Model,
  f : MFace,
  cutters : Array[Cutter],
  middle : @values.Vec3,
) -> Lines raise FacesError {
  let tol = slack_of(self.size)
  let sheet = self.sheet(f)
  let spots : Array[Spot] = []
  let add = (p : @values.Vec3, place : Place) => {
    if spots.iter().all(s => (s.p - p).len() > 2.0 * tol) {
      spots.push({ p, place, })
    }
  }
  let edges : Array[Int32] = []
  let seams : Array[Int32] = []
  for l in f.loops {
    for u in l {
      if edges.contains(u.edge) {
        seams.push(u.edge)
      } else {
        edges.push(u.edge)
      }
    }
  }
  // the face's corners on the tool, then where its edges cross it
  for e in edges {
    let ends = self.edge(e).ends
    for v in [ends.0, ends.1] {
      let p = self.point(v)
      if cutters
        .iter()
        .any(c => c.sup.dist(p).abs() <= tol && c.fence.depth(p) >= -tol) {
        add(p, Corner(v))
      }
    }
  }
  let along : Array[(Int32, Int32)] = []
  for e in edges {
    let path = self.edge(e).path
    for k, c in cutters {
      if c.sup.same(f.sup, middle, self.size, tol) {
        continue
      }
      match path.crossings(c.sup, tol, p => c.fence.depth(p) >= -tol) {
        None => along.push((e, k))
        Some(found) =>
          for t in found {
            let p = path.at(t).0
            if c.fence.depth(p) >= -tol {
              add(p, OnEdge(e, t))
            }
          }
      }
    }
  }
  // where the tool's own surfaces join on the face
  for c in cutters {
    for e in c.ends {
      for t in line_hits(e.0, e.1, f.sup, 4.0 * self.size) {
        let p = e.0 + e.1.scale(t)
        if (p - middle).len() <= self.size &&
          sheet.depth_in(sheet.loops, p) > -tol {
          // on an edge of the face it lies along
          let mut place = Place::Within
          for a in along {
            let path = self.edge(a.0).path
            if path.shape is Line(q, r) {
              let d = r - q
              let t = (p - q).dot(d) / d.dot(d)
              if t > 0.0 && t < 1.0 && (q + d.scale(t) - p).len() <= tol {
                place = OnEdge(a.0, t)
              }
            }
          }
          add(p, place)
        }
      }
    }
  }
  // the whole curves
  let courses : Array[(Course, Int32)] = []
  for k, c in cutters {
    if c.sup.same(f.sup, middle, self.size, tol) {
      continue
    }
    match meet(f.sup, c.sup) {
      Some(found) =>
        for l in found {
          courses.push(
            (
              match l {
                Straight(o, d) => Straight(o, d)
                Round(q) => Round(q)
              },
              k,
            ),
          )
        }
      None => {
        // starts from the corners found, and from inside the face
        let starts : Array[@values.Vec3] = []
        for s in spots {
          if c.sup.dist(s.p).abs() <= tol && c.fence.depth(s.p) >= -tol {
            starts.push(s.p)
          }
        }
        let mut asked = false
        for pair in [(f.sup, c.sup), (c.sup, f.sup)] {
          for r in pair.0.rulings(720) {
            asked = true
            for t in line_hits(r.0, r.1, pair.1, 4.0 * self.size) {
              let p = r.0 + r.1.scale(t)
              if (p - middle).len() <= self.size &&
                c.fence.depth(p) > 0.0 &&
                sheet.depth_in(sheet.loops, p) > tol {
                starts.push(p)
              }
            }
          }
        }
        if !asked {
          raise Unsupported("splitting \{f.sup.name()} by \{c.sup.name()}")
        }
        let tracks : Array[Course] = []
        for p in starts {
          if tracks
            .iter()
            .any(t => {
              t.place(p).1 <= 0.01 * self.size &&
              ({
                // near it, and going its way
                let g = f.sup.grad(p).cross(c.sup.grad(p))
                t is Track(list, _) &&
                ({
                  let i = t.place(p).0.floor().to_int()
                  let i = if i + 1 < list.length() { i } else { i - 1 }
                  let d = list[i + 1] - list[i]
                  d.cross(g).len() <= 0.2 * d.len() * g.len() &&
                  t.place(p).1 <= 0.1 * d.len()
                })
              })
            }) {
            continue
          }
          let made = track_from(
            f.sup,
            c.sup,
            p,
            middle,
            1.5 * self.size,
            self.size,
          )
          tracks.push(made)
        }
        for t in tracks {
          courses.push((t, k))
        }
      }
    }
  }
  // where they cross each other
  for x in courses {
    let (course, i) = x
    let c = cutters[i]
    for j, e in cutters {
      if i == j || c.sup.same(e.sup, middle, self.size, tol) {
        continue
      }
      for p in course.on((f.sup, c.sup), e.sup, self.size) {
        if c.fence.depth(p) < -tol ||
          e.fence.depth(p) < -tol ||
          (p - middle).len() > self.size ||
          sheet.depth_in(sheet.loops, p) < -tol {
          continue
        }
        if c.sup.grad(p).cross(e.sup.grad(p)).len() < 1.0e-3 {
          // two that touch: well where they follow each other
          let joint = c.ends
            .iter()
            .any(a => {
              e.ends
              .iter()
              .any(b => {
                across(a.0 - b.0, a.1).len() <= tol &&
                across(p - a.0, a.1).len() <= 0.01 * self.size
              })
            })
          if joint {
            continue
          }
          raise Unsupported("split curves that touch each other")
        }
        add(p, Within)
      }
    }
  }
  // the stretches between
  let pieces : Array[Piece] = []
  let mids : Array[@values.Vec3] = []
  for x in courses {
    let (course, k) = x
    let c = cutters[k]
    let gap = match course {
      Track(_, _) => 0.004 * self.size
      _ => 20.0 * tol
    }
    let on : Array[(Int32, Double)] = []
    for i, s in spots {
      let (t, d) = course.place(s.p)
      if d <= gap && c.sup.dist(s.p).abs() <= 2.0 * tol {
        on.push((i, t))
      }
    }
    on.sort_by((a, b) => a.1.compare(b.1))
    let period = course.period()
    let spans = []
    for i in 1..<on.length() {
      spans.push((on[i - 1], on[i]))
    }
    if period is Some(period) {
      if on.is_empty() {
        // a whole curve inside the face, or none of it
        let p = match course {
          Round(q) => q.at(0.0)
          Track(list, _) => at(list, 0)
          Straight(o, _) => o
        }
        if c.fence.depth(p) > 0.0 && sheet.depth_in(sheet.loops, p) > 0.0 {
          let i = spots.length()
          spots.push({ p, place: Within, })
          spans.push(((i, 0.0), (i, period)))
        }
      } else {
        let last = on[on.length() - 1]
        spans.push((last, (on[0].0, on[0].1 + period)))
      }
    }
    for s in spans {
      let ((a, t0), (b, t1)) = s
      // a first look, before it is made exactly
      let look = [0.5, 0.35, 0.65, 0.2, 0.8, 0.1, 0.9].map(g => {
        let t = t0 + (t1 - t0) * g
        match course {
          Straight(o, d) => o + d.scale(t)
          Round(q) => q.at(t)
          Track(list, closed) => {
            let n = list.length() - 1
            let t = if closed && t >= n.to_double() {
              t - n.to_double()
            } else {
              t
            }
            let i = t.floor().to_int()
            let i = if i >= n { n - 1 } else { i }
            list[i] + (list[i + 1] - list[i]).scale(t - i.to_double())
          }
        }
      })
      if c.fence.depth(look[0]) <= 0.0 {
        continue
      }
      // along an edge of the face already
      let mid = look[0]
      if along
        .iter()
        .any(e => {
          e.1 == k &&
          ({
            let path = self.edge(e.0).path
            let mut near = 1.0e300
            let mut chord = 0.0
            let mut last = path.at(0.0).0
            for i in 1..<=256 {
              let q = path.at(i.to_double() / 256.0).0
              let d = q - last
              let g = fmin(
                fmax((mid - last).dot(d) / fmax(d.dot(d), 1.0e-300), 0.0),
                1.0,
              )
              near = fmin(near, (last + d.scale(g) - mid).len())
              chord = fmax(chord, d.len())
              last = q
            }
            near <=
            tol + (if path.shape is Line(_, _) { 0.0 } else { 0.01 * chord })
          })
        }) {
        continue
      }
      let mut deep = 0.0
      for p in look {
        let d = sheet.depth_in(sheet.loops, p)
        if d.abs() > deep.abs() {
          deep = d
        }
      }
      if deep.abs() <= 2.0e-5 * self.size {
        raise Unsupported("a split line too near an edge of the face")
      }
      if deep < 0.0 {
        continue
      }
      let path = course.stretch(
        (f.sup, c.sup),
        (spots[a].p, t0),
        (spots[b].p, t1),
        self.size,
      )
      let mid = path.at(0.5).0
      let mut twice = false
      for i, p in pieces {
        if ((p.a == a && p.b == b) || (p.a == b && p.b == a)) &&
          (mids[i] - mid).len() <= 20.0 * tol {
          twice = true
        }
      }
      if !twice {
        pieces.push({ path, a, b, })
        mids.push(mid)
      }
    }
  }
  // what ends inside the face cuts nothing off
  let mut left = pieces
  let mut short = false
  while true {
    let count = spots.map(_ => 0)
    for p in left {
      count[p.a] = count[p.a] + 1
      count[p.b] = count[p.b] + 1
    }
    let kept = left.filter(p => {
      let loose = (i : Int32) => spots[i].place is Within && count[i] < 2
      !loose(p.a) && !loose(p.b)
    })
    if kept.length() == left.length() {
      break
    }
    short = true
    left = kept
  }
  {
    spots,
    pieces: left,
    seams: seams.filter(e => {
      along
      .iter()
      .any(a => {
        a.0 == e &&
        cutters[a.1].fence.depth(
          (self.edge(e).path.at(0.5) catch { _ => return false }).0,
        ) >
        0.0
      })
    }),
    short,
  }
}

///|
/// The part of a parameter-space curve over `part`, its parameter run over `to` instead.
fn cut_image(
  c : @brep.Curve2,
  part : (Double, Double),
  to : (Double, Double),
) -> @brep.Curve2 raise FacesError {
  let cut = (knots : Array[Double], net : Array[@geom.HPoint]) => {
    let p = knots.length() - net.length() - 1
    let (knots, net) = @nurbs.restrict_row(p, knots, net, part) catch {
      e => raise Broken("trimming an edge: \{e.to_string()}")
    }
    if part == to {
      (knots, net)
    } else {
      let s = (to.1 - to.0) / (part.1 - part.0)
      (
        knots.map(k => {
          if k == part.0 {
            to.0
          } else if k == part.1 {
            to.1
          } else {
            to.0 + (k - part.0) * s
          }
        }),
        net,
      )
    }
  }
  match c {
    Spline(knots~, points~) => {
      let (knots, net) = cut(
        knots,
        points.map(p => ({ x: p.x, y: p.y, z: 0.0, w: 1.0, } : @geom.HPoint)),
      )
      Spline(knots~, points=net.map(h => v2(h.x / h.w, h.y / h.w)))
    }
    RationalSpline(knots~, homogeneous~) => {
      let (knots, net) = cut(
        knots,
        homogeneous.map(p => {
          ({ x: p.x, y: p.y, z: 0.0, w: p.z, } : @geom.HPoint)
        }),
      )
      RationalSpline(knots~, homogeneous=net.map(h => v3(h.x, h.y, h.w)))
    }
  }
}

///|
/// The part of an edge's own curve between two of its parameters.
fn Curved::cut(
  self : Curved,
  t0 : Double,
  t1 : Double,
) -> Curved raise FacesError {
  let form = match self.form() {
    SurfaceIntersection(leader~, ..) => leader
    c => c
  }
  let trim = (knots : Array[Double], net : Array[@geom.HPoint]) => {
    @nurbs.restrict_row(knots.length() - net.length() - 1, knots, net, (t0, t1)) catch {
      e => raise Broken("trimming an edge: \{e.to_string()}")
    }
  }
  let form : @brep.Curve = match form {
    Spline(knots~, points~) => {
      let (knots, net) = trim(knots, points.map(p => weighted(p, 1.0)))
      Spline(knots~, points=net.map(h => v3(h.x / h.w, h.y / h.w, h.z / h.w)))
    }
    RationalSpline(knots~, homogeneous~) => {
      let (knots, net) = trim(knots, homogeneous)
      RationalSpline(knots~, homogeneous=net)
    }
    _ => raise Unsupported("splitting a polyline edge")
  }
  let shape = match self.shape {
    Arc(c, a, b) => {
      let w = self.interval.1 - self.interval.0
      let turn = (t : Double) => {
        // the angle there, run on from the start
        let f = (t - self.interval.0) / w
        let mut x = a
        for i in 1..<=16 {
          x = near_angle(c.angle(self.at(f * i.to_double() / 16.0).0), x)
        }
        x
      }
      Shape::Arc(
        c,
        if t0 == self.interval.0 {
          a
        } else {
          turn(t0)
        },
        if t1 == self.interval.1 {
          b
        } else {
          turn(t1)
        },
      )
    }
    _ => Free
  }
  match self.curve {
    Circle(..) | Ellipse(..) =>
      { curve: self.curve, nurbs: Some(form), interval: (t0, t1), shape, }
    _ => { curve: form, nurbs: None, interval: (t0, t1), shape, }
  }
}

///|
/// Cuts an edge at some of its fractions, each with its new corner, in every face that uses
/// it. The parts, in order.
fn Model::cut_edge(
  self : Model,
  e : Int32,
  cuts : Array[(Double, Int32)],
) -> Array[Int32] raise FacesError {
  let old = self.edge(e)
  let cuts = cuts.copy()
  cuts.sort_by((a, b) => a.0.compare(b.0))
  let (lo, hi) = old.path.interval
  let marks = [(lo, old.ends.0)]
  for c in cuts {
    marks.push((lo + (hi - lo) * c.0, c.1))
  }
  marks.push((hi, old.ends.1))
  let parts : Array[(Int32, (Double, Double), (Double, Double))] = []
  for i in 1..<marks.length() {
    let (t0, a) = marks[i - 1]
    let (t1, b) = marks[i]
    let straight = old.path.curve is Line(..)
    let path = if straight {
      line_path(self.point(a), self.point(b))
    } else {
      old.path.cut(t0, t1)
    }
    self.edges.push({ path, ends: (a, b), tolerance: old.tolerance, })
    parts.push(
      (
        self.edges.length() - 1,
        (t0, t1),
        if straight {
          (0.0, 1.0)
        } else {
          (t0, t1)
        },
      ),
    )
  }
  for f in self.faces {
    guard f is Some(f) else { continue }
    if !f.loops.iter().any(l => l.iter().any(u => u.edge == e)) {
      continue
    }
    let loops = []
    for l in f.loops {
      let out : Array[MUse] = []
      for u in l {
        if u.edge != e {
          out.push(u)
          continue
        }
        let n = parts.length()
        for k in 0..<n {
          let p = parts[if u.forward { k } else { n - 1 - k }]
          out.push({
            edge: p.0,
            forward: u.forward,
            pcurve: match u.pcurve {
              Some(c) => Some(cut_image(c, p.1, p.2))
              None => None
            },
          })
        }
      }
      loops.push(out)
    }
    f.loops = loops
  }
  parts.map(p => p.0)
}

///|
/// A step round a piece of the face being split.
priv struct Pace {
  use_ : MUse
  way : Bool
  from : Int32
  to : Int32
  mut next : Int32
}

///|
/// Cuts face `i` along its lines. The body, and the pieces' faces; `None` where the lines
/// divide nothing.
fn Model::carve(
  self : Model,
  i : Int32,
  lines : Lines,
) -> (Model, Array[Int32], Array[Array[@values.Vec3]])? raise FacesError {
  if lines.pieces.is_empty() && lines.seams.is_empty() {
    return None
  }
  let m = self.copy()
  // corners, and the edges cut at them
  let ids : Array[Int32] = lines.spots.map(_ => -1)
  let cuts : Map[Int32, Array[(Double, Int32)]] = Map([])
  for p in lines.pieces {
    for k in [p.a, p.b] {
      if ids[k] >= 0 {
        continue
      }
      match lines.spots[k].place {
        Corner(v) => ids[k] = v
        Within => ids[k] = m.add_vertex(lines.spots[k].p)
        OnEdge(e, t) => {
          let v = m.add_vertex(lines.spots[k].p)
          ids[k] = v
          match cuts.get(e) {
            Some(list) => list.push((t, v))
            None => cuts[e] = [(t, v)]
          }
        }
      }
    }
  }
  let first_new = self.vertices.length()
  // the face's seams, and those of them that are split lines too
  let mut seams : Array[(Int32, Bool)] = []
  let seen = []
  for l in m.face(i).loops {
    for u in l {
      if seen.contains(u.edge) {
        seams.push((u.edge, lines.seams.contains(u.edge)))
      } else {
        seen.push(u.edge)
      }
    }
  }
  for e, list in cuts {
    let parts = m.cut_edge(e, list)
    let out = []
    for s in seams {
      if s.0 == e {
        for p in parts {
          out.push((p, s.1))
        }
      } else {
        out.push(s)
      }
    }
    seams = out
  }
  let f = m.face(i)
  let added = lines.pieces.map(p => m.add_edge(p.path, ids[p.a], ids[p.b]))
  // the ways round
  let paces : Array[Pace] = []
  for l in f.loops {
    let first = paces.length()
    let n = l.length()
    for j in 0..<n {
      let u = if f.out { l[j] } else { l[n - 1 - j] }
      let way = u.forward == f.out
      let ends = m.edge(u.edge).ends
      let (from, to) = if way { ends } else { (ends.1, ends.0) }
      paces.push({ use_: u, way, from, to, next: first + (j + 1) % n, })
    }
  }
  let touched = []
  for k, e in added {
    let p = lines.pieces[k]
    let (a, b) = (ids[p.a], ids[p.b])
    touched.push(a)
    touched.push(b)
    for way in [true, false] {
      paces.push({
        use_: { edge: e, forward: way == f.out, pcurve: None, },
        way,
        from: if way {
          a
        } else {
          b
        },
        to: if way {
          b
        } else {
          a
        },
        next: -1,
      })
    }
  }
  let heading = (p : Pace, end : Bool) => {
    let d = m.edge(p.use_.edge).path.at(if end == p.way { 1.0 } else { 0.0 }).1
    unit_of(if p.way { d } else { -d })
  }
  for p in paces {
    if !touched.contains(p.to) {
      continue
    }
    let v = m.point(p.to)
    let n = f.sup.grad(v).scale(f.outward())
    let back = -heading(p, true)
    let mut best = 1.0e300
    let mut next = -1
    let mut second = 1.0e300
    for k, q in paces {
      if q.from != p.to {
        continue
      }
      let t = heading(q, false)
      let turn = -@det.atan2(back.cross(t).dot(n), back.dot(t))
      let turn = if turn < 0.0 { turn + @values.TAU } else { turn }
      let turn = if q.use_.edge == p.use_.edge && q.way != p.way {
        // back the way it came
        @values.TAU
      } else if turn < 1.0e-5 || turn > @values.TAU - 1.0e-5 {
        raise Unsupported("a split line that leaves along an edge")
      } else {
        turn
      }
      if turn < best {
        second = best
        best = turn
        next = k
      } else {
        second = fmin(second, turn)
      }
    }
    if next < 0 || second - best < 1.0e-5 {
      raise Unsupported("a split line that leaves along an edge")
    }
    p.next = next
  }
  let loops : Array[Array[MUse]] = []
  let done = paces.map(_ => false)
  for s in 0..<paces.length() {
    if done[s] {
      continue
    }
    let l = []
    let mut k = s
    while !done[k] {
      done[k] = true
      l.push(paces[k].use_)
      k = paces[k].next
    }
    if k != s {
      raise Broken("a loop that doesn't close")
    }
    if !f.out {
      l.rev_in_place()
    }
    loops.push(l)
  }
  // which goes round which
  let sheet = self.sheet(self.face(i))
  let outlines = loops.map(l => m.outline(sheet, l))
  let outers : Array[(Int32, Double, Array[Array[MUse]])] = []
  for k, o in outlines {
    let a = turned_area(o)
    if a > 0.0 {
      outers.push((k, a, [loops[k]]))
    }
  }
  for k, o in outlines {
    if turned_area(o) > 0.0 {
      continue
    }
    let mut home : Int32? = None
    let mut least = 1.0e300
    for j, x in outers {
      if x.1 >= least {
        continue
      }
      // by the point of it farthest from the other's edge
      let mut deep = 0.0
      for u in loops[k] {
        for g in [0.5, 0.2, 0.8] {
          let p = m.edge(u.edge).path.at(g).0
          let d = sheet.depth_in([outlines[x.0]], p)
          if d.abs() > deep.abs() {
            deep = d
          }
        }
      }
      if deep > 0.0 {
        home = Some(j)
        least = x.1
      }
    }
    guard home is Some(j) else {
      raise Unsupported("an opening in none of the pieces")
    }
    outers[j].2.push(loops[k])
  }
  if outers.is_empty() {
    raise Broken("a face without an outside")
  }
  let turned = !(f.sup is Plane(_, _))
  let pieces : Array[Int32] = []
  let base = f.from.copy()
  for j, x in outers {
    let made : MFace = {
      surface: f.surface,
      nurbs: if turned {
        None
      } else {
        f.nurbs
      },
      domain: f.domain,
      sup: f.sup,
      sign: f.sign,
      out: f.out,
      loops: x.2.map(l => {
        l.map(u => {
          (
            {
              edge: u.edge,
              forward: u.forward,
              pcurve: if turned {
                None
              } else {
                u.pcurve
              },
            } : MUse)
        })
      }),
      points: [],
      shell: f.shell,
      from: base.copy(),
      was: f.was,
    }
    if j == 0 {
      m.faces[i] = Some(made)
      pieces.push(i)
    } else {
      m.faces.push(Some(made))
      pieces.push(m.faces.length() - 1)
    }
  }
  // the old seams join the pieces beside them, where no split line runs along
  let feet : Array[Int32] = []
  let mut m = m
  for s in seams {
    let (e, line) = s
    let users = at(m.users(), e)
    guard users is [a, b] else { raise Broken("a seam without two sides") }
    if a != b {
      if line {
        continue
      }
      let (a, b) = if a < b { (a, b) } else { (b, a) }
      let w = m.walks()
      w.drop_edge(e)
      m.rewalk(w, [a], x => if x == b { a } else { x })
      m.faces[b] = None
      m.order_loops(m.face(a))
      ignore(pieces.remove(place_of(pieces, x => x == b).unwrap_or(0)))
    } else {
      let c = m.copy()
      let w = c.walks()
      w.drop_edge(e)
      let fits = try {
        c.rewalk(w, [a], x => x)
        c.order_loops(c.face(a))
        true
      } catch {
        Unsupported(_) => false
        x => raise x
      }
      if !fits {
        continue
      }
      m = c
    }
    let ends = m.edge(e).ends
    for v in [ends.0, ends.1] {
      if v >= first_new && !feet.contains(v) {
        feet.push(v)
      }
    }
  }
  // lines with one piece on both sides divide nothing
  let users = m.users()
  let idle = []
  for k, e in added {
    if users[e] is [a, b] && a == b {
      idle.push(k)
    }
  }
  if !idle.is_empty() {
    let left = []
    for k, p in lines.pieces {
      if !idle.contains(k) {
        left.push(p)
      }
    }
    if left.is_empty() {
      return None
    }
    return self.carve(i, { ..lines, pieces: left, })
  }
  if pieces.length() < 2 {
    return None
  }
  let marks = []
  let trace = (path : Curved) => {
    let n = if path.shape is Line(_, _) { 1 } else { 64 }
    Array::makei(n + 1, k => path.at(k.to_double() / n.to_double()).0)
  }
  for p in lines.pieces {
    marks.push(trace(p.path))
  }
  for s in seams {
    if s.1 && at(users, s.0) is [a, b] && a != b {
      marks.push(trace(m.edge(s.0).path))
    }
  }
  m.join_edges(feet)
  Some((m, pieces, marks))
}

///|
/// Puts a face's outer loop first; refuses a turned one whose loops go round the axis.
fn Model::order_loops(self : Model, f : MFace) -> Unit raise FacesError {
  let sheet : Sheet = { ..self.sheet({ ..f, loops: [], }), f, }
  let mut outer : Int32? = None
  for k, l in f.loops {
    if turned_area(self.outline(sheet, l)) > 0.0 {
      if outer is Some(_) {
        raise Unsupported("a face that would fall into two")
      }
      outer = Some(k)
    }
  }
  guard outer is Some(k) else {
    raise Unsupported("a face that would be turned inside out")
  }
  if k > 0 {
    let l = f.loops.remove(k)
    f.loops.insert(0, l)
  }
}

///|
/// A point inside each of some faces, off the middle of its largest triangle.
fn inner_points(
  body : @brep.Brep,
  faces : Array[Int32],
) -> Map[Int32, @values.Vec3] raise FacesError {
  let mesh = @tess.tessellate(body, Display(Fine)) catch {
    e => raise Broken("the result: \{e.message()}")
  }
  let best : Map[Int32, (Double, @values.Vec3)] = Map([])
  for k, t in mesh.triangles {
    let f = at(mesh.face_of_triangle, k)
    if !faces.contains(f) {
      continue
    }
    let a = at(mesh.positions, t.0)
    let b = at(mesh.positions, t.1)
    let c = at(mesh.positions, t.2)
    let size = (b - a).cross(c - a).len()
    if best.get(f) is Some((s, _)) && s >= size {
      continue
    }
    best[f] = (size, (a + b + c).scale(1.0 / 3.0))
  }
  let out : Map[Int32, @values.Vec3] = Map([])
  for f, x in best {
    let sup = Sup::of(at(body.faces, f).surface)
    out[f] = match sup {
      Other(_) => x.1
      _ => meeting([sup], x.1, x.1.len() + 1.0).unwrap_or(x.1)
    }
  }
  out
}

///|
/// Splits `faces` where the tool meets them; the solid stays as it is. A listed face the tool
/// misses is left whole and named in `missed`; one that misses them all is refused. The other
/// pieces of a face divided by no more than a seam are split with it, but for those `apart`.
pub fn split_faces(
  body : @brep.Brep,
  faces : Array[Int32],
  tool : SplitTool,
  apart~ : Array[Int32] = [],
) -> Split raise FacesError {
  if faces.is_empty() ||
    faces.iter().any(f => f < 0 || f >= body.faces.length()) {
    raise Refused("no such face")
  }
  for i, f in faces {
    if faces[:i].contains(f) {
      raise Refused("a face is listed twice")
    }
  }
  let mut model = Model::of(body)
  let parts = faces.map(f => {
    if model.face(f).sup is Other(_) {
      [f]
    } else {
      model.with_same_surface([f], apart)
    }
  })
  let picked = faces
  let faces = []
  for l in parts {
    for f in l {
      if !faces.contains(f) {
        faces.push(f)
      }
    }
  }
  let mut lo = v3(1.0e300, 1.0e300, 1.0e300)
  let mut hi = v3(-1.0e300, -1.0e300, -1.0e300)
  for e in model.edges {
    for k in 0..<=8 {
      let p = e.path.at(k.to_double() / 8.0).0
      lo = v3(fmin(lo.x, p.x), fmin(lo.y, p.y), fmin(lo.z, p.z))
      hi = v3(fmax(hi.x, p.x), fmax(hi.y, p.y), fmax(hi.z, p.z))
    }
  }
  let middle = (lo + hi).scale(0.5)
  let groups = tool.cutters(middle, model.size)
  let cutters = []
  for g in groups {
    cutters.append(g)
  }
  if cutters.is_empty() {
    raise Refused("the tool does not cross the selected faces")
  }
  let missed = []
  let marks = []
  let split = []
  let mut short = false
  for i in faces {
    let f = model.face(i)
    if f.sup is Other(s) {
      raise Unsupported("splitting \{s}")
    }
    if !f.points.is_empty() {
      raise Unsupported("splitting a face with a point for a boundary")
    }
    let lines = model.lines(f, cutters, middle)
    match model.carve(i, lines) {
      Some((m, pieces, made)) => {
        model = m
        marks.append(made)
        split.append(pieces)
      }
      None => {
        if lines.short || !lines.pieces.is_empty() {
          short = true
        }
        missed.push(i)
      }
    }
  }
  if split.is_empty() {
    if short {
      raise Refused(
        match tool {
          Plane(_) => "the plane doesn't reach across the surface"
          Face(_, _) => "the tool face's surface ends inside the surface"
          Curves(_, _, _) =>
            "the sketch curves don't reach across the surface, even extended"
        },
      )
    }
    raise Refused("the tool does not cross the selected faces")
  }
  // a face is missed where every part of it is
  let whole = []
  let left = []
  for i, l in parts {
    if l.iter().all(f => missed.contains(f)) {
      whole.push(at(picked, i))
      left.append(l)
    }
  }
  let (made, from) = model.finish()
  let from = from.map(l => at(l, 0))
  let changed = []
  for i, f in from {
    if faces.contains(f) && !left.contains(f) {
      changed.push(i)
    }
  }
  for i in changed {
    if loops_cross(at(made.faces, i)) {
      raise Unsupported("split lines that run through each other")
    }
  }
  // the solid is the same one
  let was = @tess.measure(body) catch { e => raise Broken(e.message()) }
  let now = @tess.measure(made) catch {
    e => raise Broken("the result: \{e.message()}")
  }
  let near = (a : Double, b : Double, whole : Double) => {
    (a - b).abs() <= 1.0e-7 * whole
  }
  if !near(was.area, now.area, was.area.abs()) ||
    !near(
      was.volume,
      now.volume,
      fmax(was.volume.abs(), was.area.abs() * model.size * 1.0e-2),
    ) {
    raise Unsupported("a split whose pieces don't add up to the face")
  }
  let points = inner_points(made, changed)
  let tol = slack_of(model.size)
  let sides = Array::makei(made.faces.length(), i => {
    match points.get(i) {
      Some(p) =>
        groups.map(g => {
          let d = side_of(g, p)
          if d.abs() <= tol {
            0
          } else if d > 0.0 {
            1
          } else {
            -1
          }
        })
      None => []
    }
  })
  { body: made, faces: from, missed: whole, sides, lines: marks, }
}
