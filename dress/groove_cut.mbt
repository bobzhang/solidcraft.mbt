// Where a groove's walls meet the body: the faces past the wall's ends it runs out through, and
// the result put together. See `groove.mbt`.

///|
/// A face past the wall's end that the groove runs through.
priv struct Layer {
  face : Int32
  /// The loop of `face` its near circle is.
  hole : Int32
  stop : Shore
  /// The circle further on, when there is one.
  far : Rim?
}

///|
/// A circle about the axis, in one edge or several.
priv struct Rim {
  edges : Array[Int32]
  radius : Double
  height : Double
}

///|
/// One end of the groove on one flank.
priv struct FlankEnd {
  /// Its turn angle and vertex at each depth, the crest's first.
  nodes : Array[(Double, Int32)]
  strands : Array[Int32]
}

///|
fn Shore::height(self : Shore, radius : Double) -> Double {
  match self {
    Level(height~) => height
    Coned(radius=r, height~, slope~) => height + (radius - r) / slope
  }
}

///|
/// The circle about the axis an edge lies on: its radius and height.
fn Groover::circle(
  self : Groover,
  edge : Int32,
) -> (Double, Double)? raise DressError {
  let e = at(self.draft.edges, edge)
  guard e.curve is Circle(frame~, radius~) else { return None }
  let w = frame.origin - self.o
  let h = w.dot(self.up)
  guard (w - self.up.scale(h)).len() <= GROOVE_NEAR / 2.0 &&
    frame.x_axis.dot(self.up).abs() <= 1.0e-9 &&
    frame.y_axis.dot(self.up).abs() <= 1.0e-9 else {
    return None
  }
  Some((radius, h))
}

///|
/// The two circles of a face that lies between them, with a seam or without.
fn Groover::between(
  self : Groover,
  face : DFace,
) -> Array[Rim] raise DressError {
  let out : Array[Rim] = []
  let seams : Array[Int32] = []
  for l in face.loops {
    for q in l {
      guard self.circle(q.edge) is Some((r, h)) else {
        seams.push(q.edge)
        continue
      }
      match
        out.search_by(c => {
          (c.radius - r).abs() <= 1.0e-6 && (c.height - h).abs() <= 1.0e-6
        }) {
        Some(i) => at(out, i).edges.push(q.edge)
        None => out.push({ edges: [q.edge], radius: r, height: h, })
      }
    }
  }
  let seams_only = match seams {
    [] => true
    [a, b] => a == b
    _ => false
  }
  let mut whole = seams_only && out.length() == 2
  for c in out {
    let mut turn = 0.0
    for e in c.edges {
      for bow in self.circle_bit(e).round {
        turn += bow.sweep().abs()
      }
    }
    whole = whole && (turn - @values.TAU).abs() <= 1.0e-6
  }
  guard whole else {
    raise NotCovered("a modelled thread on a wall with other openings")
  }
  out
}

///|
fn Groover::other_face(
  self : Groover,
  rim : Rim,
  face : Int32,
) -> Int32 raise DressError {
  let mut found = None
  for i, f in self.draft.faces {
    if i != face && f.loops.any(l => l.any(q => rim.edges.contains(q.edge))) {
      guard found is None else {
        raise NotCovered("a thread that runs out through several faces")
      }
      found = Some(i)
    }
  }
  guard found is Some(i) else { raise Broken("an edge of one face") }
  i
}

///|
/// The faces the groove runs through from the wall's end circle to its root.
fn Groover::layers(
  self : Groover,
  wall : Int32,
  circle : Rim,
  high : Bool,
) -> Array[Layer] raise DressError {
  let s = self.spec
  let out : Array[Layer] = []
  let mut from = wall
  let mut near = circle
  for _ in 0..<8 {
    let i = self.other_face(near, from)
    let face = at(self.draft.faces, i)
    let hole = face.loops
      .search_by(l => {
        l.length() == near.edges.length() &&
        l.all(q => near.edges.contains(q.edge))
      })
      .unwrap_or(-1)
    match face.surface {
      Plane(u_axis~, v_axis~, ..) => {
        guard hole >= 0 else {
          raise NotCovered("a thread that runs out through an edge in pieces")
        }
        guard u_axis.dot(self.up).abs() <= 1.0e-9 &&
          v_axis.dot(self.up).abs() <= 1.0e-9 else {
          raise NotCovered("a thread that runs out through a slanted face")
        }
        // nothing else of the flat face within the groove's depth
        let (lo, hi) = if s.internal {
          (s.crest, s.root)
        } else {
          (s.root, s.crest)
        }
        for k, l in face.loops {
          if k == hole {
            continue
          }
          for q in l {
            let e = at(self.draft.edges, q.edge)
            for j in 0..<=64 {
              let t = e.interval.0 +
                (e.interval.1 - e.interval.0) * (j.to_double() / 64.0)
              let (p, _) = curve_at(e.nurbs.unwrap_or(e.curve), t)
              let w = p - self.o
              let r = (w - self.up.scale(w.dot(self.up))).len()
              guard r < lo - 1.0e-3 || r > hi + 1.0e-3 else {
                raise NotCovered("a thread that runs out through an opening")
              }
            }
          }
        }
        out.push({ face: i, hole, stop: Level(height=near.height), far: None, })
        return out
      }
      Cone(..) => {
        let far = match self.between(face) {
          [a, b] => if a.edges.contains(at(near.edges, 0)) { b } else { a }
          _ =>
            raise NotCovered("a thread that runs out through a face like this")
        }
        let (dr, dh) = (far.radius - near.radius, far.height - near.height)
        guard (dh > 1.0e-6) == high &&
          dh.abs() > 1.0e-6 &&
          (dr > 1.0e-6) == s.internal &&
          dr.abs() > 1.0e-6 else {
          raise NotCovered("a thread that runs out through a cone like this")
        }
        let past = if s.internal {
          far.radius - s.root
        } else {
          s.root - far.radius
        }
        guard past.abs() > 1.0e-4 else {
          raise NotCovered("a chamfer that ends at the thread's root")
        }
        out.push({
          face: i,
          hole: 0,
          stop: Coned(radius=near.radius, height=near.height, slope=dr / dh),
          far: Some(far),
        })
        if past > 0.0 {
          return out
        }
        from = i
        near = far
      }
      _ => raise NotCovered("a thread that runs out through a face like this")
    }
  }
  raise NotCovered("a thread that runs out through many faces")
}

///|
/// Nothing of the body stands past an open end where the groove still cuts.
fn Groover::check_beyond(
  self : Groover,
  layers : Array[Layer],
  rim : Rim,
  high : Bool,
  past : Double,
) -> Unit raise DressError {
  let s = self.spec
  let sense = if high { 1.0 } else { -1.0 }
  let last = at(layers, layers.length() - 1)
  let from = sense * last.stop.height(s.root) + 1.0e-4
  let to = sense * rim.height + past
  let (lo, hi) = if s.internal { (s.crest, s.root) } else { (s.root, s.crest) }
  // The groove ends before the last cone does, however little: its rims and seam don't count.
  let own = []
  if last.stop is Coned(..) {
    for l in at(self.draft.faces, last.face).loops {
      for q in l {
        own.push(q.edge)
      }
    }
  }
  for i, e in self.draft.edges {
    if own.contains(i) {
      continue
    }
    for j in 0..<=64 {
      let t = e.interval.0 +
        (e.interval.1 - e.interval.0) * (j.to_double() / 64.0)
      let (p, _) = curve_at(e.nurbs.unwrap_or(e.curve), t)
      let w = p - self.o
      let h = w.dot(self.up)
      let r = (w - self.up.scale(h)).len()
      guard !(sense * h > from &&
        sense * h < to &&
        r > lo - 1.0e-3 &&
        r < hi + 1.0e-3) else {
        raise NotCovered("a thread that runs out into more of its body")
      }
    }
  }
}

///|
/// Depth on a flank where it meets `stop`, by lift: constant and slope.
fn Groover::depth(
  self : Groover,
  stop : Shore,
  up : Bool,
) -> (Double, Double) raise DressError {
  let h0 = self.half_at(up, 0.0)
  let dh = self.half_at(up, 1.0) - h0
  let dr = self.spec.root - self.spec.crest
  let (above, across, slope) = match stop {
    Level(height~) => (height - h0, dh, 1.0)
    Coned(radius~, height~, slope~) =>
      (
        radius - self.spec.crest + slope * (h0 - height),
        dr - slope * dh,
        -slope,
      )
  }
  guard across.abs() > 1.0e-3 * dr.abs() * (1.0 + slope.abs()) else {
    raise NotCovered("a chamfer as steep as the thread's flanks")
  }
  (above / across, -slope * self.climb() / across)
}

///|
/// The parameters at which a strand is at an angle, whatever the turn.
fn Groover::at_turned(
  self : Groover,
  strand : Strand,
  angle : Double,
) -> Array[Double] raise DressError {
  let (a, _) = at(strand.cuts, 0)
  let (b, _) = at(strand.cuts, strand.cuts.length() - 1)
  let (a0, b0, base) = match strand.way {
    Round(..) => (a, b, 0.0)
    Along(start~, ..) | Skewed(start~, ..) => {
      let base = self.start_angle(start)
      (base + self.angle_at(a), base + self.angle_at(b), base)
    }
    Straight(..) => return []
  }
  let near = 1.0e-7
  let out = []
  let mut x = angle + ((a0 - near - angle) / @values.TAU).ceil() * @values.TAU
  while x <= b0 + near {
    let t = if strand.way is Round(..) { x } else { self.at_angle(x - base) }
    out.push(fmax(a, fmin(b, t)))
    x += @values.TAU
  }
  out
}

///|
fn Groover::vertex_angle(self : Groover, v : Int32) -> Double raise DressError {
  let w = at(self.draft.vertices, v).point - self.o
  @det.atan2(w.dot(self.y), w.dot(self.x))
}

///|
/// A line along the walls between two vertices at one angle.
fn Groover::line(
  self : Groover,
  a : Int32,
  b : Int32,
  turn~ : Double = 0.0,
  depths~ : (Double, Double) = (0.0, 0.0),
) -> Int32 raise DressError {
  let height = (v : Int32) => {
    let p = at(self.draft.vertices, v).point
    (p - self.o).dot(self.up)
  }
  self.strand(
    Straight(
      angle=self.vertex_angle(a),
      heights=(height(a), height(b)),
      turn~,
      depths~,
    ),
    (0.0, a),
    (1.0, b),
  )
}

///|
/// The ring, or it backwards, so that the edge goes the way asked.
fn turned_ring(ring : Array[Step], edge : Int32, forward : Bool) -> Array[Step] {
  if ring.any(s => s.bit.edge == edge && s.forward == forward) {
    ring
  } else {
    ring.rev().map(s => { ..s, forward: !s.forward, })
  }
}

///|
/// The body with a thread's groove cut into face `wall`, a round wall between two circles
/// about its axis.
pub fn cut_groove(
  body : @brep.Brep,
  wall : Int32,
  spec : GrooveSpec,
) -> Dressed raise DressError {
  let draft = Draft::of(body)
  let up = unit_of(spec.axis)
  let hand = if spec.left { -1.0 } else { 1.0 }
  let k = up.scale(hand)
  let x = unit_of(spec.across - up.scale(spec.across.dot(up)))
  let n = spec.starts
  guard n >= 1 &&
    n <= 8 &&
    spec.lead > 1.0e-3 &&
    spec.to - spec.from > 1.0e-6 &&
    spec.crest > 1.0e-3 &&
    spec.root > 1.0e-3 &&
    (spec.root > spec.crest) == spec.internal &&
    (spec.root - spec.crest).abs() > 1.0e-4 &&
    spec.root_half > 1.0e-5 &&
    spec.crest_half > spec.root_half &&
    2.0 * spec.crest_half < spec.lead / n.to_double() - 1.0e-5 else {
    raise NotCovered("a thread of these proportions")
  }
  let total = 2.0 * PI * ((spec.to - spec.from) / spec.lead)
  guard total <= 2.0 * PI * 1500.0 else {
    raise NotCovered("a thread of so many turns")
  }
  let breaks = [0.0]
  let mut half = PI
  while half < total - 2.0 * PI / 16.0 {
    breaks.push(half)
    half += PI
  }
  breaks.push(total)
  let width = span_width(
    spec.lead / (2.0 * PI),
    fmax(1.0e-6, fmin(1.0e-2, spec.lead * 1.0e-4)),
  )
  let stations = []
  for i in 1..<breaks.length() {
    let (a, b) = (at(breaks, i - 1), at(breaks, i))
    stations.push(Stations::new(a, b, ((b - a) / width).ceil().to_int()))
  }
  let g : Groover = {
    spec,
    draft,
    o: spec.origin + up.scale(spec.from),
    up,
    k,
    hand,
    x,
    y: k.cross(x),
    stations,
    breaks,
    total,
    strands: [],
  }
  g.build(wall)
}

///|
fn Groover::build(self : Groover, wall : Int32) -> Dressed raise DressError {
  let g = self
  let draft = self.draft
  let n = self.spec.starts
  let face = at(draft.faces, wall)
  guard face.surface is Cylinder(radius~, ..) &&
    (radius - self.spec.crest).abs() <= GROOVE_NEAR / 4.0 else {
    raise NotCovered("a modelled thread on a wall like this")
  }
  let circles = self.between(face)
  let circles = if at(circles, 0).height < at(circles, 1).height {
    circles
  } else {
    circles.rev()
  }
  let through = [self.spec.ends.0 is Through(_), self.spec.ends.1 is Through(_)]
  let layers : Array[Array[Layer]] = []
  for e in 0..<2 {
    let c = at(circles, e)
    if at(through, e) {
      let list = self.layers(wall, c, e == 1)
      let past = if e == 0 { self.spec.ends.0 } else { self.spec.ends.1 }
      if past is Through(past) && past > 0.0 {
        self.check_beyond(list, c, e == 1, past)
      }
      layers.push(list)
    } else {
      // the whole section inside the wall
      let at_end = if e == 0 {
        -self.spec.crest_half
      } else {
        self.spec.to - self.spec.from + self.spec.crest_half
      }
      guard (if e == 0 { at_end - c.height } else { c.height - at_end }) >
        1.0e-4 else {
        raise NotCovered("a thread that stops at the edge of its wall")
      }
      layers.push([])
    }
  }
  // the radii where the groove's edge turns, at each end
  let levels = layers.map(list => {
    let out = [0.0]
    for l in list {
      if l.far is Some(far) {
        let v = (far.radius - g.spec.crest) / (g.spec.root - g.spec.crest)
        if v < 1.0 {
          out.push(v)
        }
      }
    }
    out.push(1.0)
    out
  })
  let vertex = (way : Way, t : Double) => {
    let (r, a, h) = g.where_at(way, t)
    draft.vertex(g.point(r, a, h), GROOVE_NEAR)
  }
  // ends.[e][start][lower or upper flank]
  let ends : Array[Array[Array[FlankEnd]]] = []
  for e in 0..<2 {
    let rows : Array[Array[FlankEnd]] = []
    for start in 0..<n {
      let row : Array[FlankEnd] = []
      for up in [false, true] {
        let nodes = []
        let strands = []
        if at(through, e) {
          let vs = at(levels, e)
          for j, layer in at(layers, e) {
            let (c0, c1) = self.depth(layer.stop, up)
            let way = Skewed(start~, up~, c0~, c1~)
            let place = (v : Double) => {
              let lift = (v - c0) / c1
              guard lift > 0.0 && lift < g.total else {
                raise NotCovered("a thread that ends in its chamfer")
              }
              g.at_lift(lift)
            }
            let (v0, v1) = (at(vs, j), at(vs, j + 1))
            if j == 0 {
              let t = place(v0)
              nodes.push((t, vertex(way, t)))
            }
            let a = at(nodes, j)
            let t = place(v1)
            guard (t - a.0).abs() > 1.0e-6 else {
              raise NotCovered("a chamfer as steep as the thread's flanks")
            }
            let b = (t, vertex(way, t))
            nodes.push(b)
            strands.push(self.strand(way, a, b))
          }
        } else {
          let t = if e == 0 { 0.0 } else { self.total }
          for v in [0.0, 1.0] {
            nodes.push((t, vertex(Along(start~, up~, v~), t)))
          }
          strands.push(
            self.line(nodes[0].1, nodes[1].1, turn=t, depths=(0.0, 1.0)),
          )
        }
        row.push({ nodes, strands, })
      }
      rows.push(row)
    }
    ends.push(rows)
  }
  let side = (up : Bool) => if up { 1 } else { 0 }
  let end_of = (e : Int32, start : Int32, up : Bool) => {
    at(at(at(ends, e), start), side(up))
  }
  // the edges along the turns: [start][flank][crest or root]
  let along : Array[Array[Array[Int32]]] = []
  for start in 0..<n {
    let row : Array[Array[Int32]] = []
    for up in [false, true] {
      let pair : Array[Int32] = []
      for v in [0.0, 1.0] {
        let read = (f : FlankEnd) => {
          at(f.nodes, if v == 0.0 { 0 } else { f.nodes.length() - 1 })
        }
        let (a, b) = (read(end_of(0, start, up)), read(end_of(1, start, up)))
        guard b.0 - a.0 > 1.0e-3 else {
          raise NotCovered("a thread too short for its ends")
        }
        pair.push(self.strand(Along(start~, up~, v~), a, b))
      }
      row.push(pair)
    }
    along.push(row)
  }
  let helix = (start : Int32, up : Bool, v : Int32) => {
    at(at(at(along, start % n), side(up)), v)
  }
  // round the ends: teeth.[e][depth][start] from a groove to the next, roots.[e][start]
  let teeth : Array[Array[Array[Int32]]] = []
  let roots : Array[Array[Int32]] = []
  for e in 0..<2 {
    let angle = (start : Int32, up : Bool, j : Int32) => {
      let (t, v) = at(end_of(e, start % n, up).nodes, j)
      (
        g.start_angle(start % n) +
        (if start >= n { @values.TAU } else { 0.0 }) +
        g.angle_at(t),
        v,
      )
    }
    let rows : Array[Array[Int32]] = []
    let row : Array[Int32] = []
    if at(through, e) {
      let arc = (
        a : (Double, Int32),
        b : (Double, Int32),
        radius : Double,
        height : Double,
      ) => {
        guard b.0 - a.0 > 1.0e-5 && b.0 - a.0 < @values.TAU - 1.0e-5 else {
          raise NotCovered("a thread's ends like these")
        }
        g.strand(Round(radius~, height~), a, b)
      }
      for j, layer in at(layers, e) {
        let r = self.radius_at(at(at(levels, e), j))
        let list : Array[Int32] = []
        for start in 0..<n {
          list.push(
            arc(
              angle(start, false, j),
              angle(start + 1, true, j),
              r,
              layer.stop.height(r),
            ),
          )
        }
        rows.push(list)
      }
      let last = at(layers, e).length()
      let r = self.spec.root
      let h = at(at(layers, e), last - 1).stop.height(r)
      for start in 0..<n {
        row.push(arc(angle(start, true, last), angle(start, false, last), r, h))
      }
    } else {
      // the caps' edges on the crest and at the root
      let list : Array[Int32] = []
      let t = if e == 0 { 0.0 } else { self.total }
      for start in 0..<n {
        let (a, b) = (end_of(e, start, false), end_of(e, start, true))
        list.push(self.line(at(a.nodes, 0).1, at(b.nodes, 0).1, turn=t))
        row.push(self.line(at(a.nodes, 1).1, at(b.nodes, 1).1, turn=t))
      }
      rows.push(list)
    }
    teeth.push(rows)
    roots.push(row)
  }
  // each flank cut at the half turns
  let crossings : Array[(Int32, Bool, Double, Int32)] = []
  if !self.spec.joined {
    for start in 0..<n {
      for up in [false, true] {
        let edges = [
          helix(start, up, 0),
          helix(start, up, 1),
          ..end_of(0, start, up).strands,
          ..end_of(1, start, up).strands,
        ]
        for b in self.breaks {
          if b == 0.0 || b == self.total {
            continue
          }
          // where the flank's edges cross it: two of them, or one corner that touches it
          let on : Array[(Double, Int32)] = []
          for i in edges {
            let s = at(self.strands, i)
            if s.way is Straight(..) {
              continue
            }
            let (t0, _) = at(s.cuts, 0)
            let (t1, _) = at(s.cuts, s.cuts.length() - 1)
            // a corner on it is taken as it is, one beside it would leave a sliver
            let near = fmin((b - t0).abs(), (b - t1).abs())
            guard near > 1.0e-6 || near <= 1.0e-7 else {
              raise NotCovered("a thread that ends beside a half turn")
            }
            if near <= 1.0e-7 || (t0 < b && b < t1) {
              let v = match s.way {
                Along(v~, ..) => v
                Skewed(c0~, c1~, ..) => c0 + c1 * self.lift_at(b)
                _ => 0.0
              }
              let corner = self.cut(i, b)
              if !on.any(p => p.1 == corner) {
                on.push((v, corner))
              }
            }
          }
          match on {
            [] | [_] => ()
            [p, q] => {
              let (p, q) = if p.0 < q.0 { (p, q) } else { (q, p) }
              crossings.push(
                (start, up, b, self.line(p.1, q.1, turn=b, depths=(p.0, q.0))),
              )
            }
            _ => raise NotCovered("a thread that ends in a chamfer like this")
          }
        }
      }
    }
  }
  // seams from the circles that stay, to where they first meet the groove's edge
  let seam_from = (
    circle : Rim,
    on : Array[Int32],
    far : (Double, Double) -> Double,
  ) => {
    let v = at(draft.edges, at(circle.edges, 0)).ends.0
    let angle = g.vertex_angle(v)
    let mut best : (Double, Int32, Double)? = None
    for i in on {
      let s = at(g.strands, i)
      for t in g.at_turned(s, angle) {
        let (r, _, h) = g.where_at(s.way, t)
        let away = far(r, h)
        if !(best is Some(b) && b.0 <= away) {
          best = Some((away, i, t))
        }
      }
    }
    guard best is Some((_, i, t)) else {
      raise NotCovered("a thread that leaves its wall no seam")
    }
    g.line(g.cut(i, t), v)
  }
  let crest_edges : Array[Int32] = []
  for start in 0..<n {
    crest_edges.push(helix(start, false, 0))
    crest_edges.push(helix(start, true, 0))
  }
  let crest_seams : Array[Int32?] = [None, None]
  let cone_seams : Array[Int32?] = [None, None]
  for e in 0..<2 {
    if !at(through, e) {
      let c = at(circles, e)
      crest_seams[e] = Some(
        seam_from(c, crest_edges, (_, h) => (h - c.height).abs()),
      )
    } else {
      let last = at(layers, e).length() - 1
      if at(at(layers, e), last).far is Some(far) {
        let on = [..at(at(teeth, e), last), ..at(roots, e)]
        for start in 0..<n {
          on.push(at(end_of(e, start, false).strands, last))
          on.push(at(end_of(e, start, true).strands, last))
        }
        cone_seams[e] = Some(
          seam_from(far, on, (r, _) => (r - far.radius).abs()),
        )
      }
    }
  }
  // between grooves side by side that both stop inside the wall
  let slot_seams : Array[Int32] = []
  if n > 1 && !at(through, 0) && !at(through, 1) {
    let angle = self.vertex_angle(
      at(draft.edges, at(at(circles, 0).edges, 0)).ends.0,
    )
    for start in 0..<(n - 1) {
      let (low, high) = (helix(start + 1, true, 0), helix(start, false, 0))
      let mut found = None
      for t in self.at_turned(at(self.strands, high), angle) {
        let u = t - @values.TAU / n.to_double()
        if u > 1.0e-3 && t < self.total - 1.0e-3 && found is None {
          found = Some((u, t))
        }
      }
      guard found is Some((u, t)) else {
        raise NotCovered("short threads side by side")
      }
      slot_seams.push(self.line(self.cut(low, u), self.cut(high, t)))
    }
  }
  for s in self.strands {
    self.lay(s)
  }
  let bits = (list : Array[Int32]) => {
    let out : Array[Bit] = []
    for i in list {
      out.append(at(g.strands, i).bits)
    }
    out
  }
  let bit = (i : Int32) => at(at(g.strands, i).bits, 0)
  // a full circle walked round the axis one way or the other
  let circle_step = (rim : Rim, ahead : Bool) => {
    let list : Array[Bit] = []
    for e in rim.edges {
      list.push(g.circle_bit(e))
    }
    let first = at(list, 0)
    let forward = (at(first.round, 0).sweep() > 0.0) == ahead
    if list.length() == 1 {
      let step : Step = { bit: first, forward, }
      [step]
    } else {
      turned_ring(g.ring(list), first.edge, forward)
    }
  }
  let made : Array[DFace] = []
  // the crest
  let (h0, h1) = (at(circles, 0).height, at(circles, 1).height)
  let ordered = (a : Double, b : Double) => {
    if g.hand > 0.0 {
      (a, b)
    } else {
      (-b, -a)
    }
  }
  let (low, high) = ordered(h0, h1)
  let turn_of = (e : Int32) => {
    // the seam's angle, for its circle to lie on the form as it lies on the body
    match crest_seams[e] {
      Some(_) =>
        Some(
          g.vertex_angle(at(draft.edges, at(at(circles, e).edges, 0)).ends.0),
        )
      None => None
    }
  }
  let crest_form : Form = {
    angle: match (turn_of(0), turn_of(1)) {
      (Some(a), _) | (None, Some(a)) => a
      _ => 0.0
    },
    low,
    tall: high - low,
    radius,
    slope: 0.0,
  }
  let crest_face = (ring : Array[Step]) => {
    made.push({
      ..g.round_face(crest_form, ring, cone=false),
      from: Operand(wall),
    })
  }
  // groove on the right hand: against the turns on its lower edge along the form
  let faced = (ring : Array[Step], start : Int32) => {
    turned_ring(ring, bit(helix(start, g.hand < 0.0, 0)).edge, false)
  }
  let crest_circle = (ring : Array[Step], e : Int32) => {
    guard at(crest_seams, e) is Some(seam) else { return ring }
    let ahead = (e == 0) == (g.hand > 0.0)
    g.joined(ring, bit(seam), circle_step(at(circles, e), ahead))
  }
  match (at(through, 0), at(through, 1)) {
    (true, true) =>
      for start in 0..<n {
        crest_face(
          self.ring(
            bits([
              helix(start, false, 0),
              helix(start + 1, true, 0),
              at(at(at(teeth, 0), 0), start),
              at(at(at(teeth, 1), 0), start),
            ]),
          ),
        )
      }
    (false, false) => {
      let slot = (start : Int32) => {
        faced(
          g.ring(
            bits([
              helix(start, false, 0),
              at(at(at(teeth, 1), 0), start),
              helix(start, true, 0),
              at(at(at(teeth, 0), 0), start),
            ]),
          ),
          start,
        )
      }
      let mut ring = slot(0)
      for i, seam in slot_seams {
        ring = self.joined(ring, bit(seam), slot(i + 1))
      }
      crest_face(crest_circle(crest_circle(ring, 0), 1))
    }
    _ => {
      let all = [..crest_edges, ..at(at(teeth, 0), 0), ..at(at(teeth, 1), 0)]
      let ring = faced(self.ring(bits(all)), 0)
      crest_face(crest_circle(crest_circle(ring, 0), 1))
    }
  }
  // the root
  let mut root_low = @double.infinity
  let mut root_high = @double.neg_infinity
  for i in 0..<(4 * n) {
    let up = i % 2 == 1
    let s = at(self.strands, helix(i / 4, up, 1))
    let (t, _) = at(s.cuts, if i % 4 < 2 { 0 } else { s.cuts.length() - 1 })
    let (_, _, h) = self.where_at(s.way, t)
    root_low = fmin(root_low, h)
    root_high = fmax(root_high, h)
  }
  let (low, high) = ordered(root_low, root_high)
  for start in 0..<n {
    made.push({
      ..self.round_face(
        {
          angle: 0.0,
          low,
          tall: high - low,
          radius: self.spec.root,
          slope: 0.0,
        },
        self.ring(
          bits([
            helix(start, false, 1),
            helix(start, true, 1),
            at(at(roots, 0), start),
            at(at(roots, 1), start),
          ]),
        ),
        cone=false,
      ),
      from: Side(segment=0, piece=start),
    })
  }
  // the flanks
  for start in 0..<n {
    for up in [false, true] {
      let all = bits(
        [
          helix(start, up, 0),
          helix(start, up, 1),
          ..end_of(0, start, up).strands,
          ..end_of(1, start, up).strands,
        ],
      )
      if self.spec.joined {
        made.push(self.flank(up, start, self.stations, self.ring(all), 0))
        continue
      }
      for i, st in self.stations {
        let (a, b) = (at(self.breaks, i), at(self.breaks, i + 1))
        let ring = all.filter(q => {
          (q.middle > a || (a == 0.0 && q.middle == a)) &&
          (q.middle < b || (b == g.total && q.middle == b))
        })
        for c in crossings {
          if c.0 == start && c.1 == up && (c.2 == a || c.2 == b) {
            ring.push(bit(c.3))
          }
        }
        if !ring.is_empty() {
          made.push(self.flank(up, start, [st], self.ring(ring), i))
        }
      }
    }
  }
  // the ends
  let dead : Array[Int32] = [wall]
  for e in 0..<2 {
    if !at(through, e) {
      let t = if e == 0 { 0.0 } else { self.total }
      for start in 0..<n {
        let ring = self.ring(
          bits([
            at(at(at(teeth, e), 0), start),
            at(at(roots, e), start),
            at(end_of(e, start, false).strands, 0),
            at(end_of(e, start, true).strands, 0),
          ]),
        )
        let a = self.start_angle(start) + t
        let u = self.x.scale(@det.cos(a)) + self.y.scale(@det.sin(a))
        let out = self.k.cross(u).scale(if e == 0 { 1.0 } else { -1.0 })
        let through = at(draft.vertices, self.first_of(at(ring, 0))).point
        let axes = (u, out.cross(u))
        let uses = self.flat_uses(
          Plane(origin=through, u_axis=axes.0, v_axis=axes.1),
          ring,
          true,
        )
        made.push(
          cap_on(
            draft.edges,
            [uses.map(q => (q.edge, q.forward))],
            through,
            axes,
            Cap(end=e == 1),
          ),
        )
      }
      continue
    }
    let list = at(layers, e)
    for j, layer in list {
      let old = at(draft.faces, layer.face)
      let last = j + 1 == list.length()
      let inner = if last { at(roots, e) } else { at(at(teeth, e), j + 1) }
      match layer.stop {
        Level(..) => {
          let all = [..at(at(teeth, e), j), ..inner]
          for start in 0..<n {
            all.push(at(end_of(e, start, false).strands, j))
            all.push(at(end_of(e, start, true).strands, j))
          }
          let ahead = self.loop_area(at(old.loops, layer.hole)) > 0.0
          let uses = self.flat_uses(old.surface, self.ring(bits(all)), ahead)
          let loops = old.loops.copy()
          loops[layer.hole] = uses
          draft.faces[layer.face] = { ..old, loops, }
        }
        Coned(radius=r, height~, ..) => {
          guard layer.far is Some(rim) else {
            raise Broken("a cone without its circle")
          }
          let far = rim.radius
          let top = layer.stop.height(far)
          let (low, high) = ordered(fmin(height, top), fmax(height, top))
          // from the end of the cone that is lower along the form
          let at_low = if (height < top) == (self.hand > 0.0) { r } else { far }
          let form : Form = {
            angle: self.vertex_angle(at(draft.edges, at(rim.edges, 0)).ends.0),
            low,
            tall: high - low,
            radius: at_low,
            slope: (r + far - 2.0 * at_low) / (high - low),
          }
          let put = (ring : Array[Step]) => {
            made.push({
              ..g.round_face(form, ring, cone=true),
              from: Operand(layer.face),
            })
          }
          dead.push(layer.face)
          if last {
            let all = [..at(at(teeth, e), j), ..inner]
            for start in 0..<n {
              all.push(at(end_of(e, start, false).strands, j))
              all.push(at(end_of(e, start, true).strands, j))
            }
            guard at(cone_seams, e) is Some(seam) else {
              raise Broken("a cone without its seam")
            }
            let far_high = (e == 1) == (self.hand > 0.0)
            let ring = turned_ring(
              self.ring(bits(all)),
              bit(at(at(at(teeth, e), j), 0)).edge,
              far_high,
            )
            put(self.joined(ring, bit(seam), circle_step(rim, !far_high)))
          } else {
            for start in 0..<n {
              put(
                self.ring(
                  bits([
                    at(at(at(teeth, e), j), start),
                    at(inner, start),
                    at(end_of(e, start, false).strands, j),
                    at(end_of(e, (start + 1) % n, true).strands, j),
                  ]),
                ),
              )
            }
          }
        }
      }
    }
  }
  let faces : Array[DFace] = []
  for i, f in draft.faces {
    if !dead.contains(i) {
      faces.push(f)
    }
  }
  faces.append(made)
  let result = { ..draft, faces, }
  result.check_joined()
  let out = result.finish()
  out.body.validate_built() catch {
    e => raise Broken(e.to_string())
  }
  out
}
