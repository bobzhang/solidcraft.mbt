// New in this port, not ported: faces cut where a tool's surfaces meet them. The original's
// `splitface.rs` and `trim_sheet` hand this to SMLib; its rules (what parts a sheet, which side
// or region a point keeps) are followed in trim.mbt.

///|
/// One face of a tool: its surface, and the face itself where the tool ends with it.
priv struct ToolFace {
  support : Support
  chart : Chart
  bound : (Net, Int32)?
}

///|
/// Where a point lies on a face.
#derive(Eq)
priv enum Place {
  In
  On
  Out
}

///|
fn Net::use_ends(self : Net, u : NUse) -> (Int32, Int32) raise SurfacesError {
  let (a, b) = at(self.edges, u.edge).ends
  if u.forward {
    (a, b)
  } else {
    (b, a)
  }
}

///|
/// The parameters a use starts at and the direction it leaves in, and the same of its end,
/// in the face's (u, v).
fn Net::use_uv(
  self : Net,
  u : NUse,
) -> ((@values.Vec2, @values.Vec2), (@values.Vec2, @values.Vec2)) raise SurfacesError {
  let (a, b) = at(self.edges, u.edge).interval
  let p = pcurve_at(u.pcurve, a)
  let q = pcurve_at(u.pcurve, b)
  if u.forward {
    (p, q)
  } else {
    ((q.0, -q.1), (p.0, -p.1))
  }
}

///|
/// Points round a loop, `steps` a use, in the face's (u, v).
fn Net::ring(
  self : Net,
  l : Array[NUse],
  steps : Int32,
) -> Array[@values.Vec2] raise SurfacesError {
  let out = []
  for k, u in l {
    let (a, b) = at(self.edges, u.edge).interval
    let n = match u.pcurve {
      Spline(points=[_, _], ..) => 1
      _ => steps
    }
    for i in 0..<n {
      let s = i.to_double() / n.to_double()
      let t = if u.forward { a + (b - a) * s } else { b - (b - a) * s }
      out.push(pcurve_at(u.pcurve, t).0)
    }
    // a pole is a whole side of the parameters
    let end = self.use_uv(u).1.0
    let next = self.use_uv(at(l, (k + 1) % l.length())).0.0
    if end.dist2(next) > 1.0e-7 {
      out.push(end)
    }
  }
  out
}

///|
fn ring_area(ring : Array[@values.Vec2]) -> Double {
  let n = ring.length()
  let mut sum = 0.0
  for i in 0..<n {
    let p = ring[i]
    let q = ring[(i + 1) % n]
    sum += p.x * q.y - p.y * q.x
  }
  sum / 2.0
}

///|
fn ring_holds(ring : Array[@values.Vec2], p : @values.Vec2) -> Bool {
  let n = ring.length()
  let mut inside = false
  for i in 0..<n {
    let a = ring[i]
    let b = ring[(i + 1) % n]
    if (a.y > p.y) != (b.y > p.y) &&
      p.x < a.x + (p.y - a.y) * (b.x - a.x) / (b.y - a.y) {
      inside = !inside
    }
  }
  inside
}

///|
/// Where the point `p`, at `(u, v)` of a face with the loops `loops`, lies: on the face, within
/// `tol` of its boundary, or off it.
fn Net::place(
  self : Net,
  loops : Array[Array[NUse]],
  uv : @values.Vec2,
  p : @values.Vec3,
  tol : Double,
) -> Place raise SurfacesError {
  let q = v3(uv.x, uv.y, 0.0)
  let mut best = @double.infinity
  let mut inner : Bool? = None
  for l in loops {
    for u in l {
      let e = at(self.edges, u.edge)
      if nearest_on(e.parameters(), e.interval, p).1 <= tol {
        return On
      }
      let trim = form2(u.pcurve)
      let (t, d) = nearest_on(trim.curve(), e.interval, q)
      if d < best {
        best = d
        let (a, b) = e.interval
        let rim = 1.0e-9 * (b - a)
        inner = if t > a + rim && t < b - rim {
          let (c, along) = pcurve_at(u.pcurve, t)
          let side = along.cross2(uv - c)
          Some((side > 0.0) == u.forward)
        } else {
          None
        }
      }
    }
  }
  let inside = match inner {
    Some(x) => x
    None => {
      let mut x = false
      for l in loops {
        if ring_holds(self.ring(l, 48), uv) {
          x = !x
        }
      }
      x
    }
  }
  if inside {
    In
  } else {
    Out
  }
}

///|
/// Whether the tool's face reaches `p`, a point of its surface.
fn ToolFace::reaches(
  self : ToolFace,
  p : @values.Vec3,
  tol : Double,
) -> Bool raise SurfacesError {
  match self.bound {
    None =>
      // a wall's curve isn't carried on past its ends
      if self.support is Swept(form, ends, z) {
        let foot = p - z.scale((p - plain(at(form.points, 0))).dot(z))
        nearest_on(form.curve(), ends, foot).1 <= tol
      } else {
        true
      }
    Some((net, f)) => {
      let q = self.chart.find(p)
      if self.chart.point(q).dist(p) > 2.0 * tol {
        return false
      }
      net.place(at(net.faces, f).loops, self.chart.own(q), p, tol) != Out
    }
  }
}

///|
/// Where an edge meets a surface: the parameters inside it where its distance passes through
/// zero, and those where it comes within `tol` without passing, at both ends of that stretch.
/// `whole` when all of it lies within `tol`.
fn meetings(
  e : NEdge,
  tool : Support,
  tol : Double,
  ends? : (@values.Vec3) -> Bool raise SurfacesError,
) -> (Array[Double], Bool) raise SurfacesError {
  let c = e.parameters()
  let (a, b) = e.interval
  let marks = []
  let steps = if c is Line(..) && tool is Plane(_, _) { 2 } else { 96 }
  for i in 0..<steps {
    marks.push(a + (b - a) * (i.to_double() / steps.to_double()))
  }
  marks.push(b)
  match c {
    Spline(knots~, ..) | RationalSpline(knots~, ..) =>
      for k in distinct(knots) {
        if k > a && k < b {
          marks.push(k)
        }
      }
    _ => ()
  }
  marks.sort()
  marks.dedup()
  let f = (t : Double) => tool.field(curve_at(c, t).0)
  let values = marks.map(f)
  if values.iter().all(x => x.abs() <= tol) {
    return ([], true)
  }
  let out : Array[Double] = []
  // the zero of `g` between two parameters where its signs differ
  let zero = (
    g : (Double) -> Double raise SurfacesError,
    t0 : Double,
    t1 : Double,
  ) => {
    let mut lo = t0
    let mut hi = t1
    let mut flo = g(lo)
    let mut fhi = g(hi)
    for i in 0..<200 {
      if (hi - lo).abs() <= 4.0e-16 * (lo.abs() + hi.abs()) {
        break
      }
      // the secant's zero, and every third time the middle
      let s = lo + (hi - lo) * (flo / (flo - fhi))
      let t = if i % 3 == 2 || !(s > lo && s < hi) {
        (lo + hi) / 2.0
      } else {
        s
      }
      if t == lo || t == hi {
        break
      }
      let ft = g(t)
      if ft == 0.0 {
        return t
      }
      if (ft > 0.0) == (flo > 0.0) {
        lo = t
        flo = ft
      } else {
        hi = t
        fhi = ft
      }
    }
    if flo.abs() <= fhi.abs() {
      lo
    } else {
      hi
    }
  }
  let n = marks.length()
  for i in 1..<n {
    let x = at(values, i - 1)
    let y = at(values, i)
    if (x > 0.0 && y < 0.0) || (x < 0.0 && y > 0.0) {
      out.push(zero(f, at(marks, i - 1), at(marks, i)))
    } else if y == 0.0 && i + 1 < n {
      let next = at(values, i + 1)
      if x * next < 0.0 {
        out.push(at(marks, i))
      }
    }
  }
  // the least of `sign * f` between two parameters
  let least_in = (sign : Double, t0 : Double, t1 : Double) => {
    let mut lo = t0
    let mut hi = t1
    for _ in 0..<90 {
      let p = lo + (hi - lo) * 0.381966011250105
      let q = hi - (hi - lo) * 0.381966011250105
      if sign * f(p) <= sign * f(q) {
        hi = q
      } else {
        lo = p
      }
    }
    let t = (lo + hi) / 2.0
    (t, sign * f(t))
  }
  // whether the tool only touches the edge at `t`, and its own edge passes there: that is one
  // place, and not the two where it comes near and leaves
  let touches = (t : Double, least : Double) => {
    if least.abs() <= TOUCH && ends is Some(ends) {
      ends(curve_at(c, t).0)
    } else {
      false
    }
  }
  // stretches within `tol`: passed through somewhere, or left on the side they came from
  let mut i = 0
  while i < n {
    if at(values, i).abs() > tol {
      i += 1
      continue
    }
    let mut j = i
    while j + 1 < n && at(values, j + 1).abs() <= tol {
      j += 1
    }
    if i > 0 && j + 1 < n {
      let x = at(values, i - 1)
      let z = at(values, j + 1)
      let (lo, hi) = (at(marks, i - 1), at(marks, j + 1))
      if x * z < 0.0 {
        let found = out.iter().filter(t => t >= lo && t <= hi).to_array()
        if found.length() != 1 {
          out.retain(t => t < lo || t > hi)
          out.push((at(marks, i) + at(marks, j)) / 2.0)
        }
      } else {
        let sign = if x > 0.0 { 1.0 } else { -1.0 }
        let g = s => sign * f(s) - tol
        out.retain(t => t < lo || t > hi)
        let (t, least) = if i == j { least_in(sign, lo, hi) } else { (lo, tol) }
        if touches(t, least) {
          out.push(t)
        } else {
          out.push(zero(g, lo, at(marks, i)))
          out.push(zero(g, at(marks, j), hi))
        }
      }
    }
    i = j + 1
  }
  // near misses between samples: the least distance, without a change of sign
  for i in 1..<(n - 1) {
    let x = at(values, i - 1)
    let y = at(values, i)
    let z = at(values, i + 1)
    let sign = if x > 0.0 { 1.0 } else { -1.0 }
    if sign * x > tol &&
      sign * y > tol &&
      sign * z > tol &&
      y.abs() <= x.abs() &&
      y.abs() <= z.abs() {
      let (t, least) = least_in(sign, at(marks, i - 1), at(marks, i + 1))
      if touches(t, least) {
        out.push(t)
      } else if least <= tol {
        // through and back, or into the band and out of it
        let level = if least < -tol { 0.0 } else { tol }
        let g = s => sign * f(s) - level
        out.push(zero(g, at(marks, i - 1), t))
        out.push(zero(g, t, at(marks, i + 1)))
      }
    }
  }
  out.sort()
  (out, false)
}

///|
/// How near a tool's surface comes to an edge where it touches it in one point, in millimetres.
const TOUCH : Double = 1.0e-8

///|
/// The angle under which two curves count as starting along one line.
const TANGENT : Double = 1.0e-7

///|
/// A place on a face where a cut can start or end.
priv struct Node {
  uv : @values.Vec2
  vertex : Int32
}

///|
/// An edge as it runs through a face one way.
priv struct Half {
  use_ : NUse
  from : Int32
  to : Int32
  leave : @values.Vec2
  arrive : @values.Vec2
  /// The other way along the same cut.
  twin : Int32
}

///|
/// What cutting a net made of it: for each face, the face it is a piece of; and the edges the
/// cut made or ran along.
priv struct Parted {
  source : Array[Int32]
  seams : Map[Int32, Bool]
  /// How many faces fell into pieces.
  cut : Int32
  /// Whether a cut ended inside a face it did not part.
  loose : Bool
}

///|
/// The parameter of `uv` (own order) along a section, and which of its lines it is on.
fn Section::mark(
  self : Section,
  chart : Chart,
  q : @values.Vec2,
) -> (Double, Double) raise SurfacesError {
  match self {
    Nowhere => (0.0, 0.0)
    Lines(d) => (d.cross2(q), d.x * q.x + d.y * q.y)
    Ring(c, _) => {
      let a = @det.atan2(q.y - c.y, q.x - c.x)
      (0.0, if a < 0.0 { a + 2.0 * PI } else { a })
    }
    Trace(form) => {
      let ends = (at(form.knots, 0), at(form.knots, form.knots.length() - 1))
      (0.0, nearest_on(form.curve(), ends, chart.point(q)).0)
    }
    Level(_) => (0.0, q.x)
    Posts => (q.x, q.y)
    Drawn(list, _) => {
      let mut best = (0.0, 0.0, @double.infinity)
      for i, l in list {
        let (s, far) = l.mark(chart, q)
        if far < best.2 {
          best = (i.to_double(), s, far)
        }
      }
      (best.0, best.1)
    }
  }
}

///|
/// Cuts every face of the net where the tool's faces meet it.
fn Net::cut_by(
  self : Net,
  tools : Array[ToolFace],
  tol : Double,
  after? : Parted,
  only? : Array[Int32],
) -> Parted raise SurfacesError {
  // the faces to cut: all, or the pieces of those listed
  let wanted = Array::makei(self.faces.length(), i => {
    match only {
      None => true
      Some(l) =>
        l.contains(
          match after {
            Some(x) => at(x.source, i)
            None => i
          },
        )
    }
  })
  let in_reach : Map[Int32, Bool] = Map([])
  for i, f in self.faces {
    if at(wanted, i) {
      for l in f.loops {
        for u in l {
          in_reach[u.edge] = true
        }
      }
    }
  }
  let loose : Ref[Bool] = { val: false, }
  let on : Array[Map[Int32, Bool]] = tools.map(_ => Map([]))
  // what an earlier cut parted stays parted
  let seams : Map[Int32, Bool] = match after {
    Some(x) => x.seams.copy()
    None => Map([])
  }
  // the edges split where a tool's face crosses them
  let count = self.edges.length()
  for e in 0..<count {
    if !in_reach.contains(e) {
      continue
    }
    let edge = at(self.edges, e)
    let c = edge.parameters()
    let cuts : Array[(Double, Int32)] = []
    let along = []
    for j, tool in tools {
      let (ts, whole) = meetings(edge, tool.support, tol, ends=p => {
        tool.bound is Some((net, g)) &&
        net.rim_distance(at(net.faces, g).loops, p) <= tol
      })
      for v in [edge.ends.0, edge.ends.1] {
        let p = at(self.vertices, v).point
        if tool.support.field(p).abs() <= tol && tool.reaches(p, tol) {
          at(on, j)[v] = true
        }
      }
      // one that runs along the tool is parted where the tool's own face ends on it
      let ts = if whole {
        along.push(tool)
        self.rim_marks(e, tool, tol)
      } else {
        ts
      }
      for t in ts {
        let p = curve_at(c, t).0
        if !tool.reaches(p, tol) {
          continue
        }
        let mut known : Int32? = None
        for v in [edge.ends.0, edge.ends.1, ..cuts.map(x => x.1)] {
          if at(self.vertices, v).point.dist(p) <= tol {
            known = Some(v)
          }
        }
        let v = match known {
          Some(v) => v
          None => {
            let v = self.vertices.length()
            self.vertices.push({
              point: p,
              tolerance: fmax(edge.tolerance, 1.5 * tol),
            })
            cuts.push((t, v))
            v
          }
        }
        at(on, j)[v] = true
      }
    }
    let seam = seams.contains(e)
    for p in self.split_edge(e, cuts) {
      if seam {
        seams[p] = true
      }
      let (a, b) = at(self.edges, p).interval
      let middle = curve_at(at(self.edges, p).parameters(), (a + b) / 2.0).0
      for tool in along {
        if tool.reaches(middle, tol) {
          seams[p] = true
        }
      }
    }
  }
  // where the tool's own edges run through the faces
  let faces = self.faces.length()
  let extra : Array[Array[(Int32, Node)]] = Array::makei(faces, _ => [])
  for j, tool in tools {
    guard tool.bound is Some((net, g)) else { continue }
    for i in 0..<faces {
      if !at(wanted, i) {
        continue
      }
      let f = at(self.faces, i)
      let chart = f.any_chart()
      let support = chart.support()
      for l in at(net.faces, g).loops {
        for u in l {
          let e = at(net.edges, u.edge)
          let (ts, whole) = meetings(e, support, tol)
          let (a, b) = e.interval
          let ts = if whole { [a, b] } else { [..ts, a, b] }
          for t in ts {
            let p = curve_at(e.parameters(), t).0
            if support.field(p).abs() > tol {
              continue
            }
            let q = chart.find(p)
            if chart.point(q).dist(p) > 2.0 * tol {
              continue
            }
            let uv = chart.own(q)
            match self.place(f.loops, uv, p, tol) {
              Out => ()
              On => self.mark_on(i, p, at(on, j), tol)
              In => {
                // one node for tool faces that share this edge
                let mut known : Int32? = None
                for x in at(extra, i) {
                  if at(self.vertices, x.1.vertex).point.dist(p) <= tol {
                    known = Some(x.1.vertex)
                  }
                }
                match known {
                  Some(v) =>
                    if !at(extra, i)
                      .iter()
                      .any(x => x.0 == j && x.1.vertex == v) {
                      at(extra, i).push((j, { uv, vertex: v, }))
                    }
                  None => {
                    let v = self.vertices.length()
                    self.vertices.push({
                      point: p,
                      tolerance: fmax(self.tolerance, 1.5 * tol),
                    })
                    at(extra, i).push((j, { uv, vertex: v, }))
                  }
                }
              }
            }
          }
        }
      }
    }
  }
  // each face
  let made : Array[NFace] = []
  let source = []
  let mut cut = 0
  for i in 0..<faces {
    let f = at(self.faces, i)
    let pieces = if at(wanted, i) {
      self.cut_face(f, tools, on, at(extra, i), seams, loose, tol)
    } else {
      None
    }
    match pieces {
      None => {
        made.push(f)
        source.push(i)
      }
      Some(list) => {
        if list.length() > 1 {
          cut += 1
        }
        for loops in list {
          made.push({ ..f, loops, })
          source.push(i)
        }
      }
    }
  }
  self.faces.clear()
  for f in made {
    self.faces.push(f)
  }
  match after {
    None => { source, seams, cut, loose: loose.val, }
    Some(x) =>
      {
        source: source.map(i => at(x.source, i)),
        seams,
        cut: cut + x.cut,
        loose: loose.val || x.loose,
      }
  }
}

///|
/// Where the edge `e`, which runs along the surface of `tool`, passes the edges of the tool's
/// own face: those meet a face beside `e` there.
fn Net::rim_marks(
  self : Net,
  e : Int32,
  tool : ToolFace,
  tol : Double,
) -> Array[Double] raise SurfacesError {
  let out : Array[Double] = []
  guard tool.bound is Some((net, g)) else { return out }
  let edge = at(self.edges, e)
  let (a, b) = edge.interval
  for f in self.faces {
    if !f.loops.iter().any(l => l.iter().any(u => u.edge == e)) {
      continue
    }
    let support = f.any_chart().support()
    for l in at(net.faces, g).loops {
      for u in l {
        let rim = at(net.edges, u.edge)
        let (ts, whole) = meetings(rim, support, tol)
        let ts = if whole {
          [rim.interval.0, rim.interval.1]
        } else {
          [..ts, rim.interval.0, rim.interval.1]
        }
        for t in ts {
          let p = curve_at(rim.parameters(), t).0
          let (s, d) = nearest_on(edge.parameters(), edge.interval, p)
          if d <= tol && s > a && s < b {
            out.push(s)
          }
        }
      }
    }
  }
  out
}

///|
/// Marks the boundary point `p` of face `i` as on a tool's face, splitting the edge there.
fn Net::mark_on(
  self : Net,
  i : Int32,
  p : @values.Vec3,
  on : Map[Int32, Bool],
  tol : Double,
) -> Unit raise SurfacesError {
  for l in at(self.faces, i).loops {
    for u in l {
      let e = at(self.edges, u.edge)
      for v in [e.ends.0, e.ends.1] {
        if at(self.vertices, v).point.dist(p) <= tol {
          on[v] = true
          return
        }
      }
    }
  }
  let mut best = (@double.infinity, 0, 0.0)
  for l in at(self.faces, i).loops {
    for u in l {
      let e = at(self.edges, u.edge)
      let (t, d) = nearest_on(e.parameters(), e.interval, p)
      if d < best.0 {
        best = (d, u.edge, t)
      }
    }
  }
  let v = self.vertices.length()
  let e = at(self.edges, best.1)
  self.vertices.push({
    point: curve_at(e.parameters(), best.2).0,
    tolerance: fmax(e.tolerance, 1.5 * tol),
  })
  self.split_edge(best.1, [(best.2, v)]) |> ignore
  on[v] = true
}

///|
/// The loops of the pieces of a face, or none where nothing cuts it.
fn Net::cut_face(
  self : Net,
  f : NFace,
  tools : Array[ToolFace],
  on : Array[Map[Int32, Bool]],
  extra : Array[(Int32, Node)],
  seams : Map[Int32, Bool],
  loose : Ref[Bool],
  tol : Double,
) -> Array[Array[Array[NUse]]]? raise SurfacesError {
  // the corners of the face: a seam's vertex is two of them
  let nodes : Array[Node] = []
  let halves : Array[Half] = []
  let ((u0, u1), (v0, v1)) = f.domain
  let close = 1.0e-7 * (u1 - u0 + (v1 - v0))
  let node_at = (vertex : Int32, uv : @values.Vec2) => {
    for k, n in nodes {
      if n.vertex == vertex && n.uv.dist2(uv) <= close {
        return k
      }
    }
    nodes.push({ uv, vertex, })
    nodes.length() - 1
  }
  // where the boundary passes a pole, one point along a whole side of the parameters: the half
  // edge after each one that ends there
  let jumps : Map[Int32, Int32] = Map([])
  for l in f.loops {
    let first = halves.length()
    for u in l {
      let (a, b) = self.use_ends(u)
      let (p, q) = self.use_uv(u)
      let from = node_at(a, p.0)
      let to = node_at(b, q.0)
      halves.push({ use_: u, from, to, leave: p.1, arrive: q.1, twin: -1, })
    }
    for h in first..<halves.length() {
      let next = if h + 1 < halves.length() { h + 1 } else { first }
      if at(halves, h).to != at(halves, next).from {
        jumps[h] = next
      }
    }
  }
  let boundary = halves.length()
  for x in extra {
    node_at(x.1.vertex, x.1.uv) |> ignore
  }
  let chart = f.any_chart()
  for j, tool in tools {
    let marks = at(on, j)
    let mine = []
    for k, n in nodes {
      if marks.contains(n.vertex) ||
        extra.iter().any(x => x.0 == j && x.1.vertex == n.vertex) {
        mine.push(k)
      }
    }
    // a face the tool lies wholly to one side of needs no section
    if mine.is_empty() && !self.may_ring(f, chart, tool) {
      continue
    }
    let section = Section::on(f, chart, tool.support, tol)
    if section is Nowhere {
      continue
    }
    self.lay(f, chart, tool, section, mine, nodes, halves, seams, tol)
  }
  if halves.length() == boundary {
    return None
  }
  // a cut that ends inside the face parts nothing there
  let gone = halves.map(_ => false)
  for ;; {
    let mut changed = false
    for h in 0..<halves.length() {
      let x = at(halves, h)
      if x.twin < 0 || at(gone, h) || x.from == x.to {
        continue
      }
      let mut others = 0
      for k, y in halves {
        if !at(gone, k) && k != x.twin && k != h && y.from == x.to {
          others += 1
        }
      }
      if others == 0 {
        put(gone, h, true)
        put(gone, x.twin, true)
        changed = true
      }
    }
    if !changed {
      break
    }
  }
  if !halves.iter().any(h => h.twin >= 0 && !(gone.get(h.twin) == Some(true))) {
    loose.val = true
    return None
  }
  for h, next in jumps {
    let ends = [at(halves, h).to, at(halves, next).from]
    for k in boundary..<halves.length() {
      let x = at(halves, k)
      if !at(gone, k) && (ends.contains(x.from) || ends.contains(x.to)) {
        raise NotCovered("a cut through a point where the surface closes")
      }
    }
  }
  Some(self.trace(nodes, halves, gone, jumps))
}

///|
/// Whether a tool whose surface crosses none of the face's edges may still meet it inside.
fn Net::may_ring(
  self : Net,
  f : NFace,
  chart : Chart,
  tool : ToolFace,
) -> Bool raise SurfacesError {
  // a curve no form describes may close anywhere
  if chart is Bent(_) || tool.support is Bent(_) {
    return true
  }
  ignore(Section::of(chart, tool.support)) catch {
    NotCovered(_) => return true
    e => raise e
  }
  guard chart is Flat(_, _, _) && !(tool.support is Plane(_, _)) else {
    return false
  }
  let mut some = false
  let points = match tool.support {
    Round(o, z, r) => {
      guard chart is Flat(q, x, y) else { return false }
      let n = x.cross(y)
      let along = n.dot(z)
      if along.abs() < 1.0e-9 {
        return false
      }
      let c = o + z.scale((q - o).dot(n) / along)
      let side = unit_of(
        if z.dot(x).abs() < 0.9 {
          x - z.scale(x.dot(z))
        } else {
          y - z.scale(y.dot(z))
        },
      )
      let p = c + side.scale(r)
      [p - z.scale((p - q).dot(n) / along)]
    }
    Swept(form, _, z) => {
      guard chart is Flat(q, x, y) else { return false }
      let n = x.cross(y)
      let along = n.dot(z)
      if along.abs() < 1.0e-9 {
        return false
      }
      let p = plain(at(form.points, 0))
      [p - z.scale((p - q).dot(n) / along)]
    }
    _ => []
  }
  for p in points {
    let uv = chart.own(chart.find(p))
    if self.place(f.loops, uv, p, 0.0) != Out && tool.reaches(p, 1.0e-6) {
      some = true
    }
  }
  some
}

///|
/// Adds the stretches of a section between the nodes on it that run inside the face and on the
/// tool.
fn Net::lay(
  self : Net,
  f : NFace,
  chart : Chart,
  tool : ToolFace,
  section : Section,
  mine : Array[Int32],
  nodes : Array[Node],
  halves : Array[Half],
  seams : Map[Int32, Bool],
  tol : Double,
) -> Unit raise SurfacesError {
  let marks = []
  for k in mine {
    let q = chart.own(at(nodes, k).uv)
    let (line, s) = section.mark(chart, q)
    marks.push((line, s, k))
  }
  let apart = match chart {
    Flat(_, _, _) => 4.0 * tol
    Wall(w) => {
      let (a, b) = w.ends()
      1.0e-6 * (b - a)
    }
    Bent(_) => 1.0e-6
  }
  // trails are told apart by their numbers
  let apart = if section is Drawn(_, _) { 0.5 } else { apart }
  // in order along each line
  marks.sort_by((x, y) => {
    if (x.0 - y.0).abs() > apart {
      x.0.compare(y.0)
    } else {
      match x.1.compare(y.1) {
        0 => x.2.compare(y.2)
        c => c
      }
    }
  })
  let mut line = 0
  let stretch = (k0 : Int32, k1 : Int32, s0 : Double, s1 : Double) => {
    let n0 = at(nodes, k0)
    let n1 = at(nodes, k1)
    let q0 = chart.own(n0.uv)
    let q1 = chart.own(n1.uv)
    let middle = match section {
      Lines(_) | Posts => v2((q0.x + q1.x) / 2.0, (q0.y + q1.y) / 2.0)
      Ring(c, r) => {
        let a = (s0 + s1) / 2.0
        c + v2(@det.cos(a), @det.sin(a)).scale(r)
      }
      Trace(form) => chart.find(curve_at(form.curve(), (s0 + s1) / 2.0).0)
      Level(v) => v2((s0 + s1) / 2.0, v)
      Drawn(list, on) => at(list, line).at(chart, on, (s0 + s1) / 2.0)
      Nowhere => return
    }
    let p = chart.point(middle)
    let inside = self.place(f.loops, chart.own(middle), p, tol) == In
    if !inside || !tool.reaches(p, tol) {
      return
    }
    self.lay_edge(
      chart,
      section,
      line,
      (k0, k1),
      (s0, s1),
      nodes,
      halves,
      seams,
    )
  }
  let n = marks.length()
  match section {
    Ring(c, r) => {
      if n == 0 {
        let q = c + v2(r, 0.0)
        let p = chart.point(q)
        for i in 0..<8 {
          let a = i.to_double() * PI / 4.0
          let q = c + v2(@det.cos(a), @det.sin(a)).scale(r)
          let p = chart.point(q)
          if self.place(f.loops, chart.own(q), p, tol) != In ||
            !tool.reaches(p, tol) {
            return
          }
        }
        let vertex = self.vertices.length()
        self.vertices.push({ point: p, tolerance: self.tolerance, })
        nodes.push({ uv: chart.own(q), vertex, })
        let k = nodes.length() - 1
        self.lay_edge(
          chart,
          section,
          0,
          (k, k),
          (0.0, 2.0 * PI),
          nodes,
          halves,
          seams,
        )
        return
      }
      for i in 0..<n {
        let (_, s0, k0) = at(marks, i)
        let (_, s1, k1) = at(marks, (i + 1) % n)
        let s1 = if i + 1 == n { s1 + 2.0 * PI } else { s1 }
        if s1 - s0 > 1.0e-12 {
          stretch(k0, k1, s0, s1)
        }
      }
    }
    Trace(form) => {
      let c = form.curve()
      let a = at(form.knots, 0)
      let b = at(form.knots, form.knots.length() - 1)
      if curve_at(c, a).0.dist(curve_at(c, b).0) <= tol {
        // a closed curve: from the last node round to the first the curve passes its own start
        raise NotCovered("cutting with a closed spline wall")
      }
      for i in 1..<n {
        let (_, s0, k0) = at(marks, i - 1)
        let (_, s1, k1) = at(marks, i)
        if s1 > s0 {
          stretch(k0, k1, s0, s1)
        }
      }
      // the curve's own ends inside the face part nothing
    }
    Drawn(list, on) =>
      for i, l in list {
        line = i
        let own = marks.filter(m => m.0 == i.to_double())
        let count = (l.points.length() - 1).to_double()
        if own.is_empty() {
          if !l.closed {
            continue
          }
          // a loop inside the face and the tool, or outside one of them
          let mut inside = true
          for k in 0..<8 {
            let q = l.at(chart, on, count * k.to_double() / 8.0)
            let p = chart.point(q)
            if self.place(f.loops, chart.own(q), p, tol) != In ||
              !tool.reaches(p, tol) {
              inside = false
              break
            }
          }
          if inside {
            let q = l.at(chart, on, 0.0)
            let vertex = self.vertices.length()
            self.vertices.push({
              point: chart.point(q),
              tolerance: self.tolerance,
            })
            nodes.push({ uv: chart.own(q), vertex, })
            let k = nodes.length() - 1
            self.lay_edge(
              chart,
              section,
              i,
              (k, k),
              (0.0, count),
              nodes,
              halves,
              seams,
            )
          }
          continue
        }
        let last = own.length()
        for j in 0..<last {
          if j + 1 == last && !l.closed {
            break
          }
          let (_, s0, k0) = at(own, j)
          let (_, s1, k1) = at(own, (j + 1) % last)
          let s1 = if j + 1 == last { s1 + count } else { s1 }
          if s1 - s0 > 1.0e-6 {
            stretch(k0, k1, s0, s1)
          }
        }
      }
    _ =>
      for i in 1..<n {
        let (l0, s0, k0) = at(marks, i - 1)
        let (l1, s1, k1) = at(marks, i)
        if (l0 - l1).abs() <= apart && s1 > s0 {
          stretch(k0, k1, s0, s1)
        }
      }
  }
}

///|
/// Adds the edge along a section between two nodes, both ways round.
fn Net::lay_edge(
  self : Net,
  chart : Chart,
  section : Section,
  line : Int32,
  ends : (Int32, Int32),
  span : (Double, Double),
  nodes : Array[Node],
  halves : Array[Half],
  seams : Map[Int32, Bool],
) -> Unit raise SurfacesError {
  let (k0, k1) = ends
  let (s0, s1) = span
  let n0 = at(nodes, k0)
  let n1 = at(nodes, k1)
  let vertices = (n0.vertex, n1.vertex)
  let number = self.edges.length()
  let straight = interval => uv_line(n0.uv, n1.uv, interval)
  let (edge, pcurve) : (NEdge, @brep.Curve2) = match (section, chart) {
    (Lines(_) | Posts, _) => {
      let a = at(self.vertices, n0.vertex).point
      let b = at(self.vertices, n1.vertex).point
      (
        {
          curve: Line(start=a, end=b),
          nurbs: None,
          interval: (0.0, 1.0),
          ends: vertices,
          tolerance: self.tolerance,
        },
        straight((0.0, 1.0)),
      )
    }
    (Ring(c, r), Flat(o, x, y)) => {
      let form = arc_form({ origin: o, x, y, }, c, r, s0, s1 - s0)
      (edge_along(form, vertices, self.tolerance), form.on_plane(o, x, y))
    }
    (Trace(form), Flat(o, x, y)) => {
      let form = form.part(s0, s1)
      (edge_along(form, vertices, self.tolerance), form.on_plane(o, x, y))
    }
    (Level(v), Wall(w)) => {
      let form = w.form
        .part(s0, s1)
        .moved(w.rise.scale((v - w.v0) / (w.v1 - w.v0)))
      let edge = edge_along(form, vertices, self.tolerance)
      (edge, straight(edge.interval))
    }
    (Drawn(list, on), _) => {
      let (space, flat) = at(list, line).fitted(
        chart,
        on,
        (s0, s1),
        (chart.own(n0.uv), chart.own(n1.uv)),
      )
      let flat = if chart is Wall({ crossed: true, .. }) {
        {
          ..flat,
          points: flat.points.map(p => {
            ({ x: p.y, y: p.x, z: 0.0, w: 1.0, } : @geom.HPoint)
          }),
        }
      } else {
        flat
      }
      (edge_along(space, vertices, self.tolerance), flat.flat())
    }
    _ => raise Broken("a section that doesn't fit its face")
  }
  self.edges.push(edge)
  seams[number] = true
  let (a, b) = edge.interval
  let p = pcurve_at(pcurve, a)
  let q = pcurve_at(pcurve, b)
  let h = halves.length()
  halves.push({
    use_: { edge: number, forward: true, pcurve, },
    from: k0,
    to: k1,
    leave: p.1,
    arrive: q.1,
    twin: h + 1,
  })
  halves.push({
    use_: { edge: number, forward: false, pcurve, },
    from: k1,
    to: k0,
    leave: -q.1,
    arrive: -p.1,
    twin: h,
  })
}

///|
/// The pieces the edges part a face into: walked with the face on the left, each hole given to
/// the piece round it.
fn Net::trace(
  self : Net,
  nodes : Array[Node],
  halves : Array[Half],
  gone : Array[Bool],
  jumps : Map[Int32, Int32],
) -> Array[Array[Array[NUse]]] raise SurfacesError {
  let out_of : Array[Array[Int32]] = nodes.map(_ => [])
  for h, x in halves {
    if !at(gone, h) {
      at(out_of, x.from).push(h)
    }
  }
  let next = (h : Int32) => {
    if jumps.get(h) is Some(k) {
      return k
    }
    let x = at(halves, h)
    // clockwise from the way back, through the face
    let turn = (back : @values.Vec2, way : @values.Vec2) => {
      @det.atan2(way.cross2(back), way.x * back.x + way.y * back.y)
    }
    let back = -x.arrive
    let mut best = (@double.infinity, -1)
    let mut alike = false
    for k in at(out_of, x.to) {
      let t = turn(back, at(halves, k).leave)
      let t = if k == x.twin {
        2.0 * PI
      } else if t.abs() <= TANGENT {
        alike = true
        continue
      } else if t < 0.0 {
        t + 2.0 * PI
      } else {
        t
      }
      if (t - best.0).abs() <= TANGENT {
        alike = true
      }
      if t < best.0 {
        best = (t, k)
      }
    }
    if alike {
      // some start along one line: told apart by where they are a little way on
      let mut step = @double.infinity
      let ways = [(h, false)]
      for k in at(out_of, x.to) {
        ways.push((k, true))
      }
      for w in ways {
        let ((p, _), (q, _)) = self.use_uv(at(halves, w.0).use_)
        step = fmin(step, p.dist2(q))
      }
      if !(step > 0.0) {
        raise NotCovered("a cut that touches an edge without crossing it")
      }
      let on = (k : Int32, leaving : Bool) => {
        let u = at(halves, k).use_
        let ((p, d), (q, e)) = self.use_uv(u)
        let (a, b) = at(self.edges, u.edge).interval
        let (o, d) = if leaving { (p, d) } else { (q, e) }
        let s = 1.0e-3 * step / @det.hypot(d.x, d.y)
        let t = if leaving == u.forward { a + s } else { b - s }
        pcurve_at(u.pcurve, t).0 - o
      }
      let back = on(h, false)
      best = (@double.infinity, -1)
      for k in at(out_of, x.to) {
        let t = if k == x.twin { 2.0 * PI } else { turn(back, on(k, true)) }
        if t.abs() <= TANGENT || (t - best.0).abs() <= TANGENT {
          raise NotCovered("a cut that touches an edge without crossing it")
        }
        let t = if t < 0.0 { t + 2.0 * PI } else { t }
        if (t - best.0).abs() <= TANGENT {
          raise NotCovered("a cut that touches an edge without crossing it")
        }
        if t < best.0 {
          best = (t, k)
        }
      }
    }
    guard best.1 >= 0 else { raise Broken("a loop that doesn't close") }
    best.1
  }
  let used = halves.map(_ => false)
  let outers : Array[(Double, Array[NUse], Array[@values.Vec2])] = []
  let holes : Array[(Array[NUse], Array[@values.Vec2])] = []
  for start in 0..<halves.length() {
    if at(gone, start) || at(used, start) {
      continue
    }
    let l : Array[NUse] = []
    let mut h = start
    for _ in 0..<=halves.length() {
      put(used, h, true)
      l.push(at(halves, h).use_)
      h = next(h)
      if h == start {
        break
      }
    }
    guard h == start else { raise Broken("a loop that doesn't close") }
    let ring = self.ring(l, 48)
    let area = ring_area(ring)
    if area > 0.0 {
      outers.push((area, l, ring))
    } else {
      holes.push((l, ring))
    }
  }
  let pieces : Array[Array[Array[NUse]]] = outers.map(o => [o.1])
  for hole in holes {
    // a point beside the hole's first use, just inside the face
    guard hole.0.get(0) is Some(u) else { raise Broken("an empty loop") }
    let (a, b) = at(self.edges, u.edge).interval
    let (p, _) = pcurve_at(u.pcurve, (a + b) / 2.0)
    let mut best : (Double, Int32)? = None
    for k, o in outers {
      if o.1.iter().any(x => x.edge == u.edge) {
        // a loop round the hole's own edge lies inside it
        continue
      }
      if ring_holds(o.2, p) && (best is None || best.unwrap().0 > o.0) {
        best = Some((o.0, k))
      }
    }
    guard best is Some((_, k)) else { raise Broken("a hole outside its face") }
    at(pieces, k).push(hole.0)
  }
  pieces
}

///|
/// A point well inside a face.
fn Net::inner_point(self : Net, f : NFace) -> @values.Vec3 raise SurfacesError {
  let chart = f.any_chart()
  guard uv_box(f.loops) is Some(((u0, u1), (v0, v1))) else {
    raise Broken("a face with no size")
  }
  let mut best : (Double, @values.Vec3)? = None
  for step in [0.3, 0.1, 0.03, 0.01, 1.0e-3, 1.0e-4] {
    for l in f.loops {
      for u in l {
        let (a, b) = at(self.edges, u.edge).interval
        let (p, d) = pcurve_at(u.pcurve, (a + b) / 2.0)
        let d = if u.forward { d } else { -d }
        let l = @det.hypot(d.x / (u1 - u0), d.y / (v1 - v0))
        if !(l > 0.0) {
          continue
        }
        // to the left, measured in the box
        let q = p +
          v2(
            -(d.y / (v1 - v0)) / l * step * (u1 - u0),
            d.x / (u1 - u0) / l * step * (v1 - v0),
          )
        if q.x <= u0 || q.x >= u1 || q.y <= v0 || q.y >= v1 {
          continue
        }
        let x = chart.point(chart.own(q))
        if self.place(f.loops, q, x, 0.0) == In {
          let far = self.rim_distance(f.loops, x)
          if best is None || best.unwrap().0 < far {
            best = Some((far, x))
          }
        }
      }
    }
    if best is Some((_, x)) {
      return x
    }
  }
  raise NotCovered("a sliver of a face")
}

///|
fn Net::rim_distance(
  self : Net,
  loops : Array[Array[NUse]],
  p : @values.Vec3,
) -> Double raise SurfacesError {
  let mut best = @double.infinity
  for l in loops {
    for u in l {
      let e = at(self.edges, u.edge)
      best = fmin(best, nearest_on(e.parameters(), e.interval, p).1)
    }
  }
  best
}

///|
/// How far `p` is from a face.
fn Net::distance_to(
  self : Net,
  f : NFace,
  p : @values.Vec3,
) -> Double raise SurfacesError {
  let chart = f.any_chart()
  let q = chart.find(p)
  let foot = chart.point(q)
  if self.place(f.loops, chart.own(q), foot, 0.0) != Out {
    foot.dist(p)
  } else {
    self.rim_distance(f.loops, p)
  }
}
