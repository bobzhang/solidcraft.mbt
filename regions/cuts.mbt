// `crates/sketch/src/profiles.rs`, `island_loops`, its first part: the shapes of an
// island's curves and where they cut each other.

///|
/// One shape of an island: a line, arc or circle, or a chord sampled from a free-form
/// curve.
priv struct Drawn {
  /// Index of the sketch curve.
  curve : Int32
  shape : Shape
  /// Which piece of an exact free-form segment it is.
  tag : Piece?
}

///|
priv struct Shapes {
  shapes : Array[Drawn]
  /// The exact segments of the free-form curves.
  exact : Map[Int32, Array[@values.Seg2]]
  /// How many pieces each segment of each curve makes.
  expected : Map[Int32, Array[Int32]]
  /// Whether every curve of the island is there.
  complete : Bool
}

///|
/// The shapes of an island's curves, up to `max_edges` of them.
fn Shapes::of(
  d : Drawing,
  curves : Array[Int32],
  max_edges : Int32,
  tol : Double,
) -> Shapes {
  let shapes : Array[Drawn] = []
  let exact = Map([])
  let expected = Map([])
  // End points of the profile curves, by x: free-form polylines pass through those lying on
  // them (`polyline_through`).
  let curve_ends = []
  for ci in curves {
    if d.curves.get(ci) is Some({ kind, drawn: true, .. }) &&
      kind.ends() is Some((a, b)) {
      for i in [a, b] {
        if d.point(i) is Some(p) && p.is_finite() {
          curve_ends.push(p)
        }
      }
    }
  }
  stable_sort(curve_ends, (a, b) => total_cmp(a.x, b.x))
  for ci in curves {
    guard d.curves.get(ci) is Some({ kind, drawn: true, .. }) else { continue }
    let chord = (a, b) => {
      if d.two_points(a, b) is Some((a, b)) && a.dist(b) > MERGE_TOL {
        shapes.push({ curve: ci, shape: Line(a~, b~), tag: None, })
      }
    }
    if d.analytic(ci) {
      expected[ci] = [1]
    }
    match kind {
      Line(a~, b~) => chord(a, b)
      Circle(c~, r~) =>
        if d.point(c) is Some(c) {
          shapes.push({
            curve: ci,
            shape: Round(c~, r~, start=0.0, sweep=TAU),
            tag: None,
          })
        }
      Arc(c~, a~, b~) =>
        if d.arc(c, a, b) is Some(Arc(center~, radius~, start~, sweep~)) {
          shapes.push({
            curve: ci,
            shape: Round(c=center, r=radius, start~, sweep~),
            tag: None,
          })
        }
      // A straight conic is one line, the chord. Sampled chords of it would run beside that
      // line (and beside a side drawn on it) without sharing its nodes, so the outline there
      // is lost (#28810).
      Conic(a~, b~, ..) if d.analytic(ci) => chord(a, b)
      // Free-form curves take part as polylines of their exact segments; loops that use a
      // whole segment get the exact one back.
      _ =>
        match d.exact_segs(ci) {
          Some(ex) => {
            let spans = []
            for k, seg in ex {
              let poly = polyline_through(seg, curve_ends, tol)
              let n = if poly.is_empty() { 0 } else { poly.length() - 1 }
              spans.push(n)
              for j in 0..<n {
                let a = poly[j]
                let b = poly[j + 1]
                if a.dist(b) > MERGE_TOL {
                  shapes.push({
                    curve: ci,
                    shape: Line(a~, b~),
                    tag: Some({ curve: ci, segment: k, piece: j, pieces: n, }),
                  })
                }
              }
            }
            expected[ci] = spans
            exact[ci] = ex
          }
          None =>
            for s in d.segs(ci) {
              if s is Line(a~, b~) {
                shapes.push({ curve: ci, shape: Line(a~, b~), tag: None, })
              }
            }
        }
    }
    if shapes.length() > max_edges {
      return { shapes, exact, expected, complete: false, }
    }
  }
  { shapes, exact, expected, complete: true, }
}

///|
/// How a cut of a curve merges with the cuts next to it, in order of precedence.
#derive(Eq, Compare)
priv enum Cut {
  /// A crossing next to an end of one of the two curves that misses the other: it gives way
  /// to any other cut it is merged with.
  Weak
  /// An end lying on the curve, or a crossing: one cut with any other a few tolerances away.
  Firm
  /// A crossing next to another curve's end that lies on only one of the two, or an exact
  /// chord's crossing on a full circle: one cut only with a cut within the tolerance of it.
  Apart
}

///|
/// An end of a line or an arc: the corner it was joined into (`merge_nearby_endpoints`), its
/// point (by its number in the island) and its curve.
priv struct Corner {
  group : Int32
  point : Int32
  curve : Int32
}

///|
/// Do two shapes of lines, arcs or circles lie on one line or circle (within `tol` all
/// along)? Where they overlap they don't cross: the points where one ends on the other cut
/// them (each end lies within `tol` of the other). Their crossing, computed from round-off
/// alone, would land anywhere along them and cut both apart there. Two whole circles have no
/// ends to cut them, so they keep their crossings.
fn overlapping(x : Shape, y : Shape, tol : Double) -> Bool {
  let near_line = (
    a : @values.Vec2,
    b : @values.Vec2,
    p : @values.Vec2,
    q : @values.Vec2,
  ) => {
    guard (b - a).normalized() is Some(d) else { return false }
    (p - a).cross(d).abs() <= tol && (q - a).cross(d).abs() <= tol
  }
  match (x, y) {
    (Line(a~, b~), Line(a=c, b=d)) =>
      near_line(a, b, c, d) && near_line(c, d, a, b)
    (Round(c~, r~, ..), Round(c=c2, r=r2, ..)) =>
      !(x.is_full() && y.is_full()) && same_circle(c, r, c2, r2, tol)
    _ => false
  }
}

///|
/// Parameter of `p` at an end of the shape (lines: 0 or 1), for intersections at end points.
fn end_param(sh : Shape, p : @values.Vec2, tol : Double) -> Double? {
  match sh {
    Line(a~, b~) =>
      if p.dist(a) <= tol {
        Some(0.0)
      } else if p.dist(b) <= tol {
        Some(1.0)
      } else {
        None
      }
    Round(c~, r~, start~, sweep~) => {
      let s0 = c + @geom.from_angle(start).scale(r)
      let s1 = c + @geom.from_angle(start + sweep).scale(r)
      if p.dist(s0) <= tol || p.dist(s1) <= tol {
        Some(0.0)
      } else {
        None
      }
    }
  }
}

///|
/// Whether `p` is on the shape, its ends included.
fn meets_shape(sh : Shape, p : @values.Vec2, tol : Double) -> Bool {
  sh.param_on(p, tol) is Some(_) || end_param(sh, p, tol) is Some(_)
}

///|
/// The two ends of a shape; `None` for a whole circle.
fn shape_ends(sh : Shape) -> (@values.Vec2, @values.Vec2)? {
  match sh {
    Line(a~, b~) => Some((a, b))
    Round(sweep~, ..) =>
      if sweep < TAU - 1.0e-12 {
        Some((sh.point(0.0), sh.point(sweep)))
      } else {
        None
      }
  }
}

///|
/// Where the shapes of an island are cut.
priv struct Cuts {
  /// Each shape's cuts: the parameter, and how it merges with the cuts next to it.
  cuts : Array[Array[(Double, Cut)]]
  /// Where curves meet at their carriers' crossing.
  anchors : Array[@values.Vec2]
}

///|
/// What the search for the cuts reads over and over.
priv struct Cutter {
  d : Drawing
  tol : Double
  given : Shapes
  boxes : Array[@geom.Aabb2]
  grid : Grid
  /// The ends of the shapes, and the ends by grid cell.
  ends : Array[@values.Vec2]
  end_cells : Map[(Int64, Int64), Array[Int32]]
}

///|
/// The ends that may lie in box `b`: all of them for a box that spans too many cells.
fn Cutter::ends_in(self : Cutter, b : @geom.Aabb2, f : (Int32) -> Unit) -> Unit {
  match self.grid.cells(b) {
    Some(cells) =>
      for c in cells {
        if self.end_cells.get(c) is Some(list) {
          for k in list {
            f(k)
          }
        }
      }
    None =>
      for k in 0..<self.ends.length() {
        f(k)
      }
  }
}

///|
/// The box of a shape, grown by `tol`.
fn shape_box(sh : Shape, tol : Double) -> @geom.Aabb2 {
  match sh {
    Line(a~, b~) =>
      @geom.Aabb2::{
        min: @values.vec2(a.x.fmin(b.x), a.y.fmin(b.y)),
        max: @values.vec2(a.x.fmax(b.x), a.y.fmax(b.y)),
      }.inflated(tol)
    Round(c~, r~, ..) =>
      {
        min: @values.vec2(c.x - r - tol, c.y - r - tol),
        max: @values.vec2(c.x + r + tol, c.y + r + tol),
      }
  }
}

///|
/// Finds where the shapes of an island cut each other. `groups` gives each point of `island`
/// the corner it was joined into.
fn find_cuts(
  d : Drawing,
  given : Shapes,
  island : IslandEnds,
  groups : Array[Int32],
  tol : Double,
) -> Cuts {
  let shapes = given.shapes
  let corners_of = (ci : Int32) => {
    let corner = (p : Int32) => {
      island.number
      .get(p)
      .map(k => Corner::{ group: groups[k], point: k, curve: ci, })
    }
    match d.curves.get(ci) {
      Some({ kind: Line(a~, b~) | Arc(a~, b~, ..), .. }) =>
        (corner(a), corner(b))
      _ => (None, None)
    }
  }
  let ends = []
  let end_corners = []
  let own_corners = []
  for s in shapes {
    let corners = corners_of(s.curve)
    own_corners.push(corners)
    if shape_ends(s.shape) is Some((a, b)) {
      ends.push(a)
      ends.push(b)
      end_corners.push(corners.0)
      end_corners.push(corners.1)
    }
  }
  // Bounding boxes, and a uniform grid over them: only shapes sharing a cell can meet.
  let boxes = shapes.map(s => shape_box(s.shape, tol))
  let grid = Grid::new(boxes)
  let end_cells = Map([])
  for k, p in ends {
    end_cells.add_to(grid.cell(p), k)
  }
  let cutter : Cutter = { d, tol, given, boxes, grid, ends, end_cells, }
  let out : Cuts = {
    cuts: Array::makei(shapes.length(), _ => []),
    anchors: [],
  }
  let carriers : Map[Int32, Carrier?] = Map([])
  let carrier_of = (ci : Int32) => {
    match carriers.get(ci) {
      Some(c) => c
      None => {
        let c = Carrier::of(d, ci)
        carriers[ci] = c
        c
      }
    }
  }
  // Whether the end `e` was joined with the end `own` of the shape's own curve where the two
  // curves touch (`ends_on_each_other`).
  let touches = (e : Corner?, own : Corner?) => {
    guard (e, own) is (Some(e), Some(o)) &&
      e.group == o.group &&
      e.curve != o.curve &&
      carrier_of(e.curve) is Some(qc) &&
      carrier_of(o.curve) is Some(oc) else {
      return false
    }
    ends_on_each_other(island.points[e.point], qc, island.points[o.point], oc)
  }
  // End points of other curves lying on each shape.
  for i, s in shapes {
    let own = own_corners[i]
    cutter.ends_in(boxes[i], k => {
      // An end joined with an end of this curve where the two touch (an arc ending
      // tangentially a hair short of a line's end) meets it at that end: cut there too, the
      // curve would keep a piece from the cut to its end that starts and ends at one corner,
      // and no loop gets past it. An end that merely lies near stays a cut, so a line
      // overshooting a corner keeps the short piece open.
      if touches(end_corners[k], own.0) || touches(end_corners[k], own.1) {
        return
      }
      if s.shape.param_on(ends[k], tol) is Some(t) {
        out.cuts[i].push((t, Firm))
      }
    })
  }
  // Past this many shapes the crossings are not looked for.
  if shapes.length() <= MAX_PROFILE_EDGES {
    cutter.crossings(out)
  }
  out
}

///|
/// For each shape, the later ones whose boxes share a grid cell with its box, in order.
fn Cutter::partners(self : Cutter) -> Array[Array[Int32]] {
  let n = self.boxes.length()
  let cells : Map[(Int64, Int64), Array[Int32]] = Map([])
  let global = []
  for i, b in self.boxes {
    match self.grid.cells(b) {
      Some(cs) =>
        for c in cs {
          cells.add_to(c, i)
        }
      None => global.push(i)
    }
  }
  let partners : Array[Array[Int32]] = Array::makei(n, _ => [])
  for _, v in cells {
    // The shapes of a cell come in order.
    for k, i in v {
      for m in (k + 1)..<v.length() {
        partners[i].push(v[m])
      }
    }
  }
  for g in global {
    for j in 0..<n {
      if j != g {
        let (lo, hi) = ordered(g, j)
        partners[lo].push(hi)
      }
    }
  }
  for p in partners {
    p.sort()
    p.dedup()
  }
  partners
}

///|
/// Lines (and arcs) lying on a line (or an arc) are one path with it, carried by it: another
/// curve meets them all where it meets the carrier, so they are cut at the same points. Met
/// one by one, a curve touching them, or crossing them at a shallow angle, would meet each a
/// little apart, and pieces cut at different points would not be one edge. Their crossings
/// with each other, computed from round-off alone, are no cuts. The carrier is the first of
/// them, and each lies on it itself (not just on one that lies on it); a carrier takes one
/// whole circle at most, as two whole circles keep their crossings.
fn Cutter::carriers(
  self : Cutter,
  partners : Array[Array[Int32]],
) -> Array[Int32] {
  let shapes = self.given.shapes
  let carrier = Array::makei(shapes.length(), i => i)
  let whole = shapes.map(s => s.shape.is_full())
  for i, s in shapes {
    if carrier[i] != i || !self.d.analytic(s.curve) {
      continue
    }
    for j in partners[i] {
      let y = shapes[j]
      let full = y.shape.is_full()
      if carrier[j] == j &&
        !(full && whole[i]) &&
        self.boxes[i].meets(self.boxes[j]) &&
        self.d.analytic(y.curve) &&
        overlapping(s.shape, y.shape, self.tol) {
        carrier[j] = i
        if full {
          whole[i] = true
        }
      }
    }
  }
  carrier
}

///|
/// Where the chord `c` of a free-form curve crosses `other` from sampling alone: the touch.
fn Cutter::sampled(self : Cutter, c : Drawn, other : Shape) -> @values.Vec2? {
  if c.tag is Some(tag) &&
    self.given.exact.get(tag.curve) is Some(ex) &&
    ex.get(tag.segment) is Some(seg) {
    chord_crossing_from_sampling(c.shape, seg, other, self.tol)
  } else {
    None
  }
}

///|
/// What the curve ends next to the crossing `p` of `x` and `y` make of it: whether it is a cut
/// already, and how it merges.
///
/// Crossings at (or next to) curve ends lying on both curves are already cuts. Not next to an
/// end of one of the two curves that misses the other: nothing cut the other curve there, and
/// it would cross without meeting it (a line 3e-5 from the junction of two curves of a loop,
/// #755). Such a crossing is a weak cut. An end of another curve cuts only the curves it lies
/// on: next to one lying on one of the two, the crossing is a point of its own on that one,
/// apart from the end's (a line crossing a circle 3e-5 from where a spline ends on it meets the
/// circle there, and the spline still does, #18208; a line crossing a square's side next to its
/// corner leaves the corner); next to one lying on neither, the crossing is a plain cut.
fn Cutter::near_ends(
  self : Cutter,
  p : @values.Vec2,
  x : Shape,
  y : Shape,
) -> (Bool, Cut) {
  let tol = self.tol
  // Every end within reach, whatever the grid's cell size (so an island's smaller grid finds
  // the same ends as the whole sketch's).
  let reach = @geom.Aabb2::{ min: p, max: p, }.inflated(tol * 100.0)
  let mut already = false
  let mut kind = Cut::Firm
  self.ends_in(reach, k => {
    let e = self.ends[k]
    if !(e.dist(p) < tol * 100.0) {
      return
    }
    match (meets_shape(x, e, tol), meets_shape(y, e, tol)) {
      (true, true) => already = true
      (false, false) => ()
      _ =>
        if end_param(x, e, tol) is Some(_) || end_param(y, e, tol) is Some(_) {
          kind = Weak
        } else if kind != Weak {
          kind = Apart
        }
    }
  })
  (already, kind)
}

///|
/// Adds the crossings of the shapes to `out`.
fn Cutter::crossings(self : Cutter, out : Cuts) -> Unit {
  let tol = self.tol
  let shapes = self.given.shapes
  let partners = self.partners()
  let carrier = self.carriers(partners)
  for i, si in shapes {
    for j in partners[i] {
      if !self.boxes[i].meets(self.boxes[j]) {
        continue
      }
      let sj = shapes[j]
      let gi = carrier[i]
      let gj = carrier[j]
      if gi == gj {
        continue
      }
      let x = si.shape
      let y = sj.shape
      let gx = shapes[gi].shape
      let gy = shapes[gj].shape
      // A chord of a free-form curve that ends on a line or arc and crosses it again further
      // on, where the curve itself only touches it (a spline tangent to an arc at their shared
      // end), crosses it from sampling alone: no cut.
      let mut touch : @values.Vec2? = None
      if shapes[gj].tag is None {
        touch = self.sampled(si, gy)
      }
      if touch is None && shapes[gi].tag is None {
        touch = self.sampled(sj, gx)
      }
      let mut pts = intersections_within(gx, gy, tol)
      if touch is Some(on) {
        pts.retain(p => p.dist(on) <= tol * 100.0)
      }
      // A tangent touch gives two nearly equal roots: one point.
      if pts is [p, q] && p.dist(q) < tol * 100.0 {
        pts = [(p + q).scale(0.5)]
      }
      // A drawn chord cuts the circle at two points. A second chord can cross it close to
      // either point and still close a strip with the first chord. Coincident copies use the
      // same cut kind as their carrier.
      let circle_chord = pts.length() == 2 &&
        self.d.analytic(shapes[gi].curve) &&
        self.d.analytic(shapes[gj].curve) &&
        ((gx.is_full() && gy is Line(..)) || (gy.is_full() && gx is Line(..))) &&
        pts.all(p => meets_shape(gx, p, tol) && meets_shape(gy, p, tol))
      for p in pts {
        if !(meets_shape(x, p, tol) && meets_shape(y, p, tol)) {
          continue
        }
        let (already, kind) = self.near_ends(p, x, y)
        // Both curves must keep the crossing. If the line merges it with another cut, it can
        // leave the circle's distinct cut disconnected. A line endpoint already there still
        // marks the crossing on the circle.
        let cut = (sh : Shape, other : Shape) => {
          let line_end_on_circle = already &&
            sh.is_full() &&
            end_param(other, p, tol) is Some(_)
          if circle_chord && (line_end_on_circle || (!already && kind == Firm)) {
            Some(Cut::Apart)
          } else if already {
            None
          } else {
            Some(kind)
          }
        }
        if cut(x, y) is Some(kind) && x.param_on(p, tol) is Some(t) {
          out.cuts[i].push((t, kind))
        }
        if cut(y, x) is Some(kind) && y.param_on(p, tol) is Some(t) {
          out.cuts[j].push((t, kind))
        }
        if !already && (gi != i || gj != j) {
          out.anchors.push(p)
        }
      }
    }
  }
}
