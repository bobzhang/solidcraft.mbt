// New in this port: the read faces, once their seams are in, as a record in its canonical
// order.

///|
/// A face of the record being built, its edges by the model's numbers.
priv struct Made {
  /// The file's face.
  source : Int64
  face : @brep.Face
  uses : Array[Array[(Use, @brep.Curve2)]]
  mut forward : Bool
}

///|
/// One shell being read.
priv struct Hull {
  sheets : Array[Sheet]
  made : Array[Made]
  /// Whether every edge of it is used at least twice.
  mut closed : Bool
}

///|
/// Joins edges used once that are the same curve between the same points: files that write
/// each face with edges of its own.
fn Model::sew(self : Model, sheets : Array[Sheet]) -> Unit raise StepError {
  let count = Array::make(self.rims.length(), 0)
  for s in sheets {
    for l in s.loops {
      for u in l {
        count[u.rim] += 1
      }
    }
  }
  let free = []
  for i, n in count {
    if n == 1 {
      free.push(i)
    }
  }
  if free.length() < 2 {
    return
  }
  // By the middle of each edge along its x, so that only near ones are compared.
  let middles = []
  for i in free {
    let rim = self.rims[i]
    let (lo, hi) = rim.interval
    middles.push((rim.point(0.5 * (lo + hi)), i))
  }
  middles.sort_by((a, b) => a.0.x.compare(b.0.x))
  let near = 2.0 * self.tolerance
  let same : @hashmap.HashMap[Int32, Use] = @hashmap.HashMap([])
  let mut looked = 0
  for i, m in middles {
    if same.get(m.1) is Some(_) {
      continue
    }
    let mut j = i + 1
    while j < middles.length() && middles[j].0.x - m.0.x <= near {
      let n = middles[j]
      j += 1
      looked += 1
      if looked > 20_000_000 {
        return
      }
      if same.get(n.1) is Some(_) || n.0.dist(m.0) > near {
        continue
      }
      let (a, b) = (self.rims[m.1], self.rims[n.1])
      let end = (v : Int32) => self.vertices[self.find(v)]
      let straight = end(a.ends.0).dist(end(b.ends.0)) <= near &&
        end(a.ends.1).dist(end(b.ends.1)) <= near
      let crossed = end(a.ends.0).dist(end(b.ends.1)) <= near &&
        end(a.ends.1).dist(end(b.ends.0)) <= near
      if !straight && !crossed {
        continue
      }
      // Two half circles have the same ends too: points on the way must agree.
      let on = [0.25, 0.75]
        .iter()
        .all(f => {
          let (lo, hi) = b.interval
          match b.eval.point(lo + f * (hi - lo)) {
            Some(p) => nearest_on(a.eval, a.interval, a.knots, p).1 <= near
            None => false
          }
        })
      if !on {
        continue
      }
      let forward = if straight && crossed {
        // A closed edge: by the way it leaves.
        let (lo, hi) = b.interval
        guard b.eval.point(lo + 0.25 * (hi - lo)) is Some(p) else { continue }
        nearest_on(a.eval, a.interval, a.knots, p).0 <
        0.5 * (a.interval.0 + a.interval.1)
      } else {
        straight
      }
      let (p, q) = if forward { b.ends } else { (b.ends.1, b.ends.0) }
      for pair in [(a.ends.0, p), (a.ends.1, q)] {
        let (x, y) = (self.find(pair.0), self.find(pair.1))
        if x != y {
          let gap = self.vertices[x].dist(self.vertices[y])
          self.same[y] = x
          self.gaps[x] = fmax(self.gaps[x], self.gaps[y] + gap)
        }
      }
      same.set(n.1, use_of(m.1, forward))
      break
    }
  }
  if same.length() == 0 {
    return
  }
  for s in sheets {
    s.loops = s.loops.map(l => {
      l.map(u => {
        match same.get(u.rim) {
          Some(t) => use_of(t.rim, t.forward == u.forward)
          None => u
        }
      })
    })
  }
}

///|
/// The farthest a face reaches in one parameter: its points, and past them where the edge
/// between them curves on.
fn reach(traces : Array[Trace], of : (Mark) -> Double) -> (Double, Double) {
  let mut lo = inf
  let mut hi = -inf
  for t in traces {
    for l in t.legs {
      for m in l.marks {
        lo = fmin(lo, of(m))
        hi = fmax(hi, of(m))
      }
    }
  }
  let tiny = 1.0e-9 * (hi - lo)
  let mut low = lo
  let mut high = hi
  for t in traces {
    for l in t.legs {
      for i in 2..<l.marks.length() {
        let (p, q, r) = (l.marks[i - 2], l.marks[i - 1], l.marks[i])
        // The parabola through three points.
        let (t0, t1, t2) = (p.t, q.t, r.t)
        if t0 == t1 || t1 == t2 || t0 == t2 {
          continue
        }
        let d0 = (of(q) - of(p)) / (t1 - t0)
        let d1 = (of(r) - of(q)) / (t2 - t1)
        let bend = (d1 - d0) / (t2 - t0)
        if bend == 0.0 {
          continue
        }
        let top = 0.5 * (t0 + t1) - 0.5 * d0 / bend
        if (top - t0) * (top - t2) >= 0.0 {
          continue
        }
        let x = of(p) + d0 * (top - t0) + bend * (top - t0) * (top - t1)
        let (small, large) = (
          fmin(of(p), fmin(of(q), of(r))),
          fmax(of(p), fmax(of(q), of(r))),
        )
        if x > large {
          let x = x + 0.5 * (x - large)
          if x > hi + tiny {
            high = fmax(high, x)
          }
        }
        if x < small {
          let x = x - 0.5 * (small - x)
          if x < lo - tiny {
            low = fmin(low, x)
          }
        }
      }
    }
  }
  (low, high)
}

///|
/// One of the record's faces.
fn Model::make_face(
  self : Model,
  s : Sheet,
  loops : Array[Array[Use]],
) -> Made raise StepError {
  let locus = s.locus
  let (pa, pb) = locus.period
  let traces = loops.map(l => trace(self.geo.work, self.rims, locus, l))
  for t in traces {
    check_gap(t.off, "an edge", "the face's surface")
    if t.winds != (0, 0) {
      raise NotCovered(
        "not supported yet: a loop that does not close on its surface",
      )
    }
  }
  let shifts = [(0.0, 0.0)]
  let outer = traces[0].polygon()
  for i in 1..<traces.length() {
    let l = traces[i].legs[0].marks
    let m = l[l.length() / 2]
    match inside_after(outer, @values.vec2(m.a, m.b), locus.period) {
      Some(shift) => shifts.push(shift)
      None => raise Refused("a hole outside its face")
    }
  }
  let flat = locus.kind is Flat(_)
  let moved = traces.mapi((i, t) => {
    let (da, db) = shifts[i]
    if da == 0.0 && db == 0.0 {
      t
    } else {
      {
        ..t,
        legs: t.legs.map(l => {
          ..l,
          marks: l.marks.map(m => { ..m, a: m.a + da, b: m.b + db, }),
        }),
      }
    }
  })
  let a = reach(moved, m => m.a)
  let b = reach(moved, m => m.b)
  if !(a.1 > a.0 && b.1 > b.0) {
    raise Refused("a face of no size")
  }
  // Not past the poles, and by whole turns to where the surface's own range starts.
  let inside = (
    x : (Double, Double),
    low : Double?,
    high : Double?,
    period : Double,
    start : Double,
  ) => {
    let x = (
      match low {
        Some(p) => fmax(p, x.0)
        None => x.0
      },
      match high {
        Some(p) => fmin(p, x.1)
        None => x.1
      },
    )
    if period > 0.0 {
      let k = ((x.0 - start) / period + 1.0e-9).floor()
      ((x.0 - k * period, x.1 - k * period), -k * period)
    } else {
      (x, 0.0)
    }
  }
  let (start_a, start_b) = match locus.kind {
    Net(net, _) => {
      let (u, v) = net.domain()
      (u.0, v.0)
    }
    Torus(_, _, _) => (0.0, 0.0)
    _ => (0.0, 0.0)
  }
  let (a, da) = inside(a, locus.left_pole, locus.right_pole, pa, start_a)
  let (b, db) = inside(b, locus.low_pole, locus.high_pole, pb, start_b)
  // (a net that doesn't close ends where it does)
  let (a, b) = if locus.kind is Net(net, _) {
    let (u, v) = net.domain()
    let clip = (x : (Double, Double), of : (Double, Double), period : Double) => {
      if period > 0.0 {
        x
      } else {
        (fmax(x.0, of.0), fmin(x.1, of.1))
      }
    }
    (clip(a, u, pa), clip(b, v, pb))
  } else {
    (a, b)
  }
  let mut a = a
  let mut b = b
  let mut da = da
  let mut db = db
  let mut chart = locus.chart(a, b, self.tolerance)
  let mut uses = []
  for turn in 0..<4 {
    let past = { left: 0.0, right: 0.0, below: 0.0, above: 0.0, }
    uses = moved.map(t => {
      t.legs.map(l => {
        (
          l.use_,
          pcurve_on(
            self.rims[l.use_.rim],
            l,
            locus,
            chart,
            (da, db),
            s.surface,
            past,
          ),
        )
      })
    })
    if turn == 3 || flat {
      break
    }
    // A wider box where an edge bulges past this one, up to a whole turn of the surface.
    let wider = (x : (Double, Double), low : Double, high : Double, period) => {
      let width = x.1 - x.0
      let least = 1.0e-9 * width
      if (low <= least && high <= least) ||
        (locus.kind is Net(_, _) && period == 0.0) {
        return None
      }
      let mut low = if low > least { 1.5 * low } else { 0.0 }
      let mut high = if high > least { 1.5 * high } else { 0.0 }
      if period > 0.0 && width + low + high > period {
        let k = fmax(0.0, period - width) / (low + high)
        low *= k
        high *= k
      }
      if low + high <= least {
        return None
      }
      Some((x.0 - low, x.1 + high))
    }
    let wide_a = wider(a, past.left, past.right, pa)
    let wide_b = wider(b, past.below, past.above, pb)
    if wide_a is None && wide_b is None {
      break
    }
    if wide_a is Some(x) {
      let (x, d) = inside(x, locus.left_pole, locus.right_pole, pa, start_a)
      a = x
      da += d
    }
    if wide_b is Some(x) {
      let (x, d) = inside(x, locus.low_pole, locus.high_pole, pb, start_b)
      b = x
      db += d
    }
    chart = locus.chart(a, b, self.tolerance)
  }
  let domain = if flat {
    let mut lo = @values.vec2(inf, inf)
    let mut hi = @values.vec2(-inf, -inf)
    for l in uses {
      for u in l {
        let points = match u.1 {
          Spline(points~, ..) => points
          RationalSpline(homogeneous~, ..) =>
            homogeneous.map(p => @values.vec2(p.x / p.z, p.y / p.z))
        }
        for p in points {
          lo = @values.vec2(fmin(lo.x, p.x), fmin(lo.y, p.y))
          hi = @values.vec2(fmax(hi.x, p.x), fmax(hi.y, p.y))
        }
      }
    }
    ((lo.x, hi.x), (lo.y, hi.y))
  } else {
    chart.domain
  }
  {
    source: s.source,
    face: { surface: chart.surface, nurbs: chart.nurbs, domain, loops: [], },
    uses,
    forward: s.forward,
  }
}

///|
/// Makes the faces of a shell and turns those that disagree with their neighbours about which
/// side is out.
fn Model::make_hull(self : Model, h : Hull) -> Unit raise StepError {
  for s in h.sheets {
    for face in s.plan {
      h.made.push(
        self.make_face(s, face) catch {
          Refused(m) => raise Refused("face #\{s.source}: \{m}")
          NotCovered(m) => raise NotCovered("face #\{s.source}: \{m}")
        },
      )
    }
  }
  let uses : @hashmap.HashMap[Int32, Array[(Int32, Bool)]] = @hashmap.HashMap([])
  for f, m in h.made {
    for l in m.uses {
      for u in l {
        match uses.get(u.0.rim) {
          Some(list) => list.push((f, u.0.forward))
          None => uses.set(u.0.rim, [(f, u.0.forward)])
        }
      }
    }
  }
  let mut closed = true
  let next : Array[Array[(Int32, Bool)]] = h.made.map(_ => [])
  uses.each((_, list) => {
    if list.length() < 2 {
      closed = false
    }
    if list is [(f, a), (g, b)] && f != g {
      // Neighbours that run an edge the same way have opposite signs.
      next[f].push((g, a != b))
      next[g].push((f, a != b))
    }
  })
  h.closed = closed
  let sign : Array[Bool?] = h.made.map(_ => None)
  let mut turned = 0
  for start in 0..<h.made.length() {
    if sign[start] is Some(_) {
      continue
    }
    let part = [start]
    sign[start] = Some(true)
    let mut at = 0
    while at < part.length() {
      let f = part[at]
      at += 1
      let mine = sign[f] is Some(true)
      for n in next[f] {
        let want = if n.1 { mine } else { !mine }
        match sign[n.0] {
          None => {
            sign[n.0] = Some(want)
            part.push(n.0)
          }
          Some(s) => if s != want { raise Refused("a one-sided shell") }
        }
      }
    }
    // The way most of its faces have it.
    let mut same = 0
    for f in part {
      if h.made[f].forward == (sign[f] is Some(true)) {
        same += 1
      }
    }
    let keep = 2 * same >= part.length()
    for f in part {
      let want = (sign[f] is Some(true)) == keep
      if h.made[f].forward != want {
        h.made[f].forward = want
        turned += 1
      }
    }
  }
  if turned > 0 {
    self.faces_turned += turned
  }
}

///|
/// The record of some shells: the first is the outer one of the solid, the others its voids;
/// or each is a solid, or a surface.
fn Model::record(
  self : Model,
  hulls : Array[Hull],
  kind : Kind,
) -> @brep.Brep raise StepError {
  let faces : Array[@brep.Face] = []
  let shells : Array[@brep.Shell] = []
  let edges : Array[@brep.Edge] = []
  let vertices : Array[@brep.Vertex] = []
  let edge_of : @hashmap.HashMap[Int32, Int32] = @hashmap.HashMap([])
  let vertex_of : @hashmap.HashMap[Int32, Int32] = @hashmap.HashMap([])
  let vertex = (v : Int32) => {
    let v = self.find(v)
    match vertex_of.get(v) {
      Some(i) => i
      None => {
        let i = vertices.length()
        vertices.push({
          point: self.vertices[v],
          tolerance: fmax(self.tolerance, 1.01 * self.gaps[v]),
        })
        vertex_of.set(v, i)
        i
      }
    }
  }
  for h in hulls {
    let sides : Array[@brep.OrientedFace] = []
    for m in h.made {
      let fi = faces.length()
      sides.push({ face: fi, forward: m.forward, })
      for li, l in m.uses {
        let n = l.length()
        for k in 0..<n {
          let p = if m.forward { k } else { n - 1 - k }
          let (u, _) = l[p]
          let e = match edge_of.get(u.rim) {
            Some(e) => e
            None => {
              let e = edges.length()
              let rim = self.rims[u.rim]
              let from = vertex(rim.ends.0)
              let to = vertex(rim.ends.1)
              edges.push({
                curve: rim.curve,
                nurbs: rim.nurbs,
                interval: rim.interval,
                vertices: (from, to),
                tolerance: rim.tolerance,
                uses: [],
              })
              edge_of.set(u.rim, e)
              e
            }
          }
          edges[e].uses.push({
            face: fi,
            loop_: li,
            position: p,
            upper: !u.forward,
          })
        }
      }
      faces.push({
        ..m.face,
        loops: m.uses.map(l => {
          @brep.Loop::Edges(
            edges=l.map(u => {
              edge: edge_of.get(u.0.rim).unwrap_or(0),
              forward: u.0.forward,
              pcurve: u.1,
            }),
          )
        }),
      })
    }
    shells.push(Faces(faces=sides, wires=[]))
  }
  let regions : Array[@brep.Region] = if kind == Solid {
    let inner = Array::makei(shells.length(), i => i)
    [
      { shells: [0], void_: false, },
      { shells: inner, void_: false, },
      ..Array::makei(shells.length() - 1, i => {
        ({ shells: [i + 1], void_: true, } : @brep.Region)
      }),
    ]
  } else {
    let all = Array::makei(shells.length(), i => i)
    let list : Array[@brep.Region] = [{ shells: all, void_: false, }]
    for i, h in hulls {
      if h.closed {
        list.push({ shells: [i], void_: kind == Sheets, })
      }
    }
    list
  }
  let b : @brep.Brep = {
    version: @brep.VERSION,
    tolerance: self.tolerance,
    regions,
    shells,
    faces,
    edges,
    vertices,
  }
  b.validate_built() catch {
    e => raise NotCovered("not supported yet: \{e}")
  }
  b
}

///|
/// Whether two bodies' boxes meet.
fn overlap(a : @tess.Measures, b : @tess.Measures) -> Bool {
  a.min.x <= b.max.x &&
  b.min.x <= a.max.x &&
  a.min.y <= b.max.y &&
  b.min.y <= a.max.y &&
  a.min.z <= b.max.z &&
  b.min.z <= a.max.z
}

///|
fn measured(b : @brep.Brep) -> @tess.Measures raise StepError {
  @tess.measure(b) catch {
    e => raise NotCovered("not supported yet: \{e.message()}")
  }
}

///|
/// What some shells are together.
#derive(Eq)
priv enum Kind {
  /// A solid: its outer shell and its voids.
  Solid
  /// Solids apart from each other, one a shell.
  Solids
  Sheets
}

///|
/// A body of shells, each its faces' numbers and whether they are all to be turned over. The
/// first is the outer one of a solid. With the file's face each of the record's is of.
fn Model::body(
  self : Model,
  shells : Array[(Array[Int64], Bool)],
  kind : Kind,
) -> (@brep.Brep, Array[Int64]) raise StepError {
  let mut total = 0
  for s in shells {
    total += s.0.length()
  }
  if total == 0 {
    raise Refused("no faces")
  }
  if total > MAX_FACES {
    raise Refused("more than \{MAX_FACES} faces")
  }
  let hulls : Array[Hull] = shells.map(s => {
    let sheets = s.0.map(id => {
      let sheet = self.sheet(id) catch {
        Refused(m) => raise Refused("face #\{id}: \{m}")
        NotCovered(m) => raise NotCovered("face #\{id}: \{m}")
      }
      if s.1 {
        sheet.forward = !sheet.forward
      }
      sheet
    })
    { sheets, made: [], closed: false, }
  })
  for h in hulls {
    self.sew(h.sheets)
    for s in h.sheets {
      self.plan(s) catch {
        Refused(m) => raise Refused("face #\{s.source}: \{m}")
        NotCovered(m) => raise NotCovered("face #\{s.source}: \{m}")
      }
    }
  }
  let sheets = []
  for h in hulls {
    sheets.append(h.sheets)
  }
  self.cut_edges(sheets)
  for h in hulls {
    self.make_hull(h)
  }
  let kind = if kind != Sheets && hulls.iter().any(h => !h.closed) {
    self.notes.push("imported as surfaces: the outer shell is not closed")
    Kind::Sheets
  } else {
    kind
  }
  let solid = kind != Sheets
  if solid {
    // Outward: the volume of the outer shell is positive, a void's negative.
    let boxes : Array[@tess.Measures] = []
    for i, h in hulls {
      let m = measured(self.record([h], Solid))
      let outer = i == 0 || kind == Solids
      if kind == Solids {
        for b in boxes {
          if overlap(b, m) {
            raise NotCovered(
              "not supported yet: a surface model of several closed shells that may be in each other",
            )
          }
        }
        boxes.push(m)
      }
      if (m.volume < 0.0) == outer {
        for m in h.made {
          m.forward = !m.forward
        }
        self.notes.push(
          if outer {
            "solid turned outward: its shells faced inward"
          } else {
            "the faces of a void pointed into the body; turned over"
          },
        )
      }
    }
  }
  let b = self.record(hulls, kind)
  if !solid || hulls.length() > 1 {
    let m = measured(b)
    if !(m.area > 0.0) || (solid && !(m.volume > 0.0)) {
      raise Refused("a body of no size")
    }
  }
  let sources = []
  for h in hulls {
    for m in h.made {
      sources.push(m.source)
    }
  }
  (b, sources)
}

///|
/// The smallest thing on a body: its shortest edge, by its ends, or its smallest circle.
fn Geo::smallest(
  self : Geo,
  shells : Array[(Array[Int64], Bool)],
) -> Double raise StepError {
  let seen : @hashmap.HashMap[Int64, Bool] = @hashmap.HashMap([])
  let mut least = inf
  let references = (v : Val) => {
    match v {
      List(items) =>
        items.filter_map(v => if v is Ref(r) { Some(r) } else { None })
      Ref(r) => [r]
      _ => []
    }
  }
  // Down from the faces; what is not as it should be is refused when it is read.
  let todo = []
  for s in shells {
    todo.append(s.0)
  }
  while todo.pop() is Some(id) {
    if seen.get(id) is Some(_) {
      continue
    }
    seen.set(id, true)
    guard self.ex.get(id) is Some(e) else { continue }
    match e.name() {
      "ADVANCED_FACE"
      | "FACE_SURFACE"
      | "FACE_OUTER_BOUND"
      | "FACE_BOUND"
      | "EDGE_LOOP" => todo.append(references(e.at(1)))
      "ORIENTED_FACE" => todo.append(references(e.at(2)))
      "ORIENTED_EDGE" => todo.append(references(e.at(3)))
      "EDGE_CURVE" => {
        guard e.ref_at(1) is Some(a) &&
          e.ref_at(2) is Some(z) &&
          self.ex.get(a) is Some(a) &&
          self.ex.get(z) is Some(z) &&
          a.ref_at(1) is Some(a) &&
          z.ref_at(1) is Some(z) else {
          continue
        }
        let d = self.point(a).dist(self.point(z))
        if d > MIN_TOLERANCE {
          least = fmin(least, d)
        } else if e.ref_at(3) is Some(c) &&
          self.curve(c) is (Circle(radius=r, ..) | Ellipse(minor=r, ..)) {
          least = fmin(least, 2.0 * r)
        }
      }
      _ => ()
    }
  }
  least
}
