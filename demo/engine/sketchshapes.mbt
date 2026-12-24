// The other ways to draw a shape in the page's sketcher: points, lines from their middle, arcs
// from their centre or going on from a curve, circles by two or three points or touching curves,
// turned, rounded and edge rectangles, slots about a middle and along an arc. Each makes the
// points, curves and constraints the command of the same name makes in
// `crates/engine/src/cmd/sketch.rs` and `sketch_create.rs`.

///|
fn unit(v : @values.Vec2) -> @values.Vec2? {
  let l = size(v)
  if l > 1.0e-12 {
    Some(v.scale(1.0 / l))
  } else {
    None
  }
}

///|
/// Turned a quarter anticlockwise.
fn left_of(v : @values.Vec2) -> @values.Vec2 {
  @values.vec2(-v.y, v.x)
}

///|
fn angle_of(v : @values.Vec2) -> Double {
  @math.atan2(v.y, v.x)
}

///|
fn towards(t : Double, r : Double) -> @values.Vec2 {
  @values.vec2(@math.cos(t) * r, @math.sin(t) * r)
}

///|
/// How far it is round anticlockwise from one direction to another.
fn round_to(from : Double, to : Double) -> Double {
  let turn = 2.0 * @math.PI
  let d = (to - from) % turn
  if d < 0.0 {
    d + turn
  } else {
    d
  }
}

///|
/// The circle through three points: its centre and radius.
fn circle_through(
  a : @values.Vec2,
  b : @values.Vec2,
  c : @values.Vec2,
) -> (@values.Vec2, Double) raise Unfit {
  let (u, v) = (b - a, c - a)
  let turn = 2.0 * (u.x * v.y - u.y * v.x)
  if turn.abs() < 1.0e-9 * (dot2(u, u) + dot2(v, v)) {
    raise Unfit("These three points are on a line.")
  }
  let centre = @values.vec2(
    a.x + (v.y * dot2(u, u) - u.y * dot2(v, v)) / turn,
    a.y + (u.x * dot2(v, v) - v.x * dot2(u, u)) / turn,
  )
  (centre, size(a - centre))
}

///|
/// The way curve `c` goes on past its end at the point `p`.
fn leaving(sk : @sketch.Sketch, c : Int32, p : Int32) -> @values.Vec2? {
  let from = (a : Int32, b : Int32) => unit(sk.points[b].pos - sk.points[a].pos)
  match sk.curves[c].kind {
    Line(a~, b~) =>
      if p == b {
        from(a, b)
      } else if p == a {
        from(b, a)
      } else {
        None
      }
    Arc(c=centre, a~, b~) => {
      guard p == a || p == b else { return None }
      guard from(centre, p) is Some(out) else { return None }
      let on = left_of(out)
      Some(if p == b { on } else { on.scale(-1.0) })
    }
    Conic(a~, b~, apex~, ..) =>
      if p == a || p == b {
        from(apex, p)
      } else {
        None
      }
    Spline(pts~, ..) => {
      let pieces = sk.exact_pieces(c)
      guard pieces.get(0) is Some(first) && pieces.last() is Some(last) else {
        return None
      }
      if pts.last() == Some(p) {
        unit(way(last, true))
      } else if pts.get(0) == Some(p) {
        unit(way(first, false).scale(-1.0))
      } else {
        None
      }
    }
    _ => None
  }
}

///|
/// The direction of a piece of a spline at its start or its end.
fn way(seg : @values.Seg2, at_end : Bool) -> @values.Vec2 {
  let of = (points : Array[@values.Vec2]) => {
    let points = if at_end { points.rev() } else { points }
    for p in points {
      let d = p - points[0]
      if size(d) > 1.0e-12 {
        return if at_end { d.scale(-1.0) } else { d }
      }
    }
    @values.vec2(0.0, 0.0)
  }
  match seg {
    Line(a~, b~) => b - a
    Cubic(p0~, p1~, p2~, p3~) => of([p0, p1, p2, p3])
    Conic(a~, apex~, b~, ..) => of([a, apex, b])
    Bezier(points) => of(points)
    Arc(start~, sweep~, ..) => {
      let t = left_of(towards(if at_end { start + sweep } else { start }, 1.0))
      if sweep < 0.0 {
        t.scale(-1.0)
      } else {
        t
      }
    }
  }
}

///|
/// Draw the shape `what` into the sketch; false when it is none of these.
fn shape(k : Sketching, what : String, asked : Map[String, Json]) -> Bool raise {
  let sk = k.sketch
  let at = (name : String) => {
    guard asked.get(name)
      is Some(Object({ "x": Number(x, ..), "y": Number(y, ..), .. })) &&
      x.abs() < 1.0e6 &&
      y.abs() < 1.0e6 else {
      raise Unfit("That is not a place on the sketch.")
    }
    @values.vec2(x, y)
  }
  let on = (kind : @sketch.ConstraintKind) => sk.add_constraint(kind) |> ignore
  // An arc anticlockwise from `a` to `b`, or clockwise and so drawn backwards.
  let arc = (centre : Int32, a : Int32, b : Int32, back : Bool) => {
    let at = (p : Int32) => sk.points[p].pos
    if back {
      let c = sk.add_arc(at(centre), at(b), at(a), c=centre, a=b, b=a)
      sk.curves[c].reversed = true
      c
    } else {
      sk.add_arc(at(centre), at(a), at(b), c=centre, a~, b~)
    }
  }
  let sides = (corners : Array[Int32]) => {
    let out = []
    for i, p in corners {
      out.push(sk.add_line_pts(p, corners[(i + 1) % corners.length()]))
    }
    out
  }
  match what {
    "point" => {
      let here = at("a")
      if sk.points.any(q => size(q.pos - here) < 1.0e-7) {
        raise Unfit("There is a point already.")
      }
      place(k, asked.get("a")) |> ignore
    }
    "midline" => {
      let (m, end) = (at("a"), at("b"))
      if size(end - m) < 1.0e-6 {
        raise Unfit("The line has no length.")
      }
      let middle = place(k, asked.get("a"))
      let q = place(k, asked.get("b"))
      let p = sk.add_point(m.scale(2.0) - end)
      on(Midpoint(p=middle, l=sk.add_line_pts(p, q)))
    }
    "arc_centre" => {
      let (c, a, b) = (at("a"), at("b"), at("over"))
      let r = size(a - c)
      if r < 1.0e-6 {
        raise Unfit("The arc has no size.")
      }
      guard unit(b - c) is Some(d) else {
        raise Unfit("The end can't be on the centre.")
      }
      let end = c + d.scale(r)
      if size(end - a) < 1.0e-6 {
        raise Unfit("The arc has no length.")
      }
      let centre = place(k, asked.get("a"))
      let from = place(k, asked.get("b"))
      // Only the direction of the third click counts, unless its point is just on the arc.
      let to = if asked.get("over") is Some(Object({ "p": _, .. })) &&
        size(end - b) < 1.0e-6 {
        place(k, asked.get("over"))
      } else {
        sk.add_point(end)
      }
      arc(centre, from, to, asked.get("back") is Some(True)) |> ignore
    }
    "arc_tangent" => {
      guard asked.get("a") is Some(Object({ "p": p, .. })) else {
        raise Unfit("Begin at the end of a line, an arc or a spline.")
      }
      let start = index_in(Some(p), sk.points.length())
      let s0 = sk.points[start].pos
      let end = at("b")
      // A trimmed curve's end is a point of its own on the one that cut it.
      let here = [start]
      for i, q in sk.points {
        if i != start && size(q.pos - s0) <= 1.0e-6 {
          here.push(i)
        }
      }
      let mut found = None
      for q in here {
        for c, curve in sk.curves {
          if found is None &&
            !curve.construction &&
            leaving(sk, c, q) is Some(way) {
            found = Some((c, q, way))
          }
        }
      }
      guard found is Some((from, q, way)) else {
        raise Unfit("No line, arc or spline ends there.")
      }
      let (n, d) = (left_of(way), end - s0)
      let den = 2.0 * dot2(n, d)
      if size(d) < 1.0e-6 || den.abs() < 1.0e-6 * size(d) {
        raise Unfit("The end is straight ahead: draw a line instead.")
      }
      let centre = sk.add_point(s0 + n.scale(dot2(d, d) / den))
      let to = place(k, asked.get("b"))
      on(Tangent(a=from, b=arc(centre, q, to, den < 0.0)))
    }
    "circle_two" => {
      let (a, b) = (at("a"), at("b"))
      if size(b - a) < 1.0e-6 {
        raise Unfit("The circle has no size.")
      }
      sk.add_circle((a + b).scale(0.5), size(b - a) / 2.0) |> ignore
    }
    "circle_three" => {
      let (centre, r) = circle_through(at("a"), at("b"), at("over"))
      let through = []
      for name in ["a", "b", "over"] {
        // Where a click was on something, the circle stays on it.
        if asked.get(name) is Some(Object({ "p": _, .. } | { "c": _, .. })) {
          through.push(place(k, asked.get(name)))
        }
      }
      let c = sk.add_circle(centre, r)
      for p in through {
        on(PointOnCurve(p~, c~))
      }
    }
    "circle_tangent" => {
      let curves = indexes(asked.get("curves"), sk.curves.length())
      let radius = if asked.contains("radius") {
        guard session.val is Some(s) else { raise Unfit("No design is open.") }
        let text = typed(asked, "radius").trim().to_owned()
        if text == "" {
          raise Unfit("Give a radius.")
        }
        let text = in_units(s, text)
        Some((typed_value(s, text, false), text))
      } else {
        None
      }
      let wanted = if radius is None { 3 } else { 2 }
      if curves.length() != wanted {
        raise Unfit("Click \{wanted} different curves to touch.")
      }
      touching(k, curves, at("near"), radius)
    }
    "rectangle_three" => {
      let (a, b, over) = (at("a"), at("b"), at("over"))
      guard unit(b - a) is Some(d) else {
        raise Unfit("The rectangle has no size.")
      }
      let up = left_of(d).scale(dot2(over - a, left_of(d)))
      if size(up) < 1.0e-6 {
        raise Unfit("The rectangle has no size.")
      }
      let p0 = place(k, asked.get("a"))
      let p1 = place(k, asked.get("b"))
      let l = sides([p0, p1, sk.add_point(b + up), sk.add_point(a + up)])
      on(Perpendicular(a=l[0], b=l[1]))
      on(Parallel(a=l[0], b=l[2]))
      on(Parallel(a=l[1], b=l[3]))
    }
    "rectangle_edge" => {
      let (m, end, over) = (at("a"), at("b"), at("over"))
      guard unit(end - m) is Some(d) else {
        raise Unfit("The rectangle has no size.")
      }
      let half = end - m
      let up = left_of(d).scale(dot2(over - m, left_of(d)))
      if size(up) < 1.0e-6 {
        raise Unfit("The rectangle has no size.")
      }
      let middle = place(k, asked.get("a"))
      let l = sides([
        sk.add_point(m - half),
        sk.add_point(m + half),
        sk.add_point(m + half + up),
        sk.add_point(m - half + up),
      ])
      if d.y.abs() < 1.0e-12 || d.x.abs() < 1.0e-12 {
        let level = d.y.abs() < 1.0e-12
        for i in [0, 2, 1, 3] {
          on(
            if level == (i % 2 == 0) {
              Horizontal(l=l[i])
            } else {
              Vertical(l=l[i])
            },
          )
        }
      } else {
        on(Perpendicular(a=l[0], b=l[1]))
        on(Parallel(a=l[0], b=l[2]))
        on(Parallel(a=l[1], b=l[3]))
      }
      on(Midpoint(p=middle, l=l[0]))
    }
    "rectangle_rounded" => rounded(k, asked, at("a"), at("b"))
    "polygon_edge" => {
      let (a, b) = (at("a"), at("b"))
      guard asked.get("sides") is Some(Number(n, ..)) &&
        n == n.floor() &&
        n >= 3.0 &&
        n <= 200.0 else {
        raise Unfit("A polygon has 3 to 200 sides.")
      }
      if size(b - a) < 1.0e-6 {
        raise Unfit("The polygon has no size.")
      }
      let made = @sketchedit.polygon_on_edge(sk, a, b, n.to_int())
      for id in made.curves {
        if sk.curve_index(id) is Some(l) &&
          sk.curves[l].kind is Line(a=p, b=q) &&
          size(sk.points[p].pos - a) < 1.0e-6 &&
          size(sk.points[q].pos - b) < 1.0e-6 {
          held(sk, p, asked.get("a"))
          held(sk, q, asked.get("b"))
        }
      }
    }
    "slot_middle" => {
      let (m, end, over) = (at("a"), at("b"), at("over"))
      guard unit(end - m) is Some(d) else {
        raise Unfit("The slot has no length.")
      }
      let width = 2.0 * dot2(over - m, left_of(d)).abs()
      if width < 1.0e-6 {
        raise Unfit("The slot has no width.")
      }
      let made = @sketchedit.slot(sk, m.scale(2.0) - end, end, width)
      if sk.point_index(made.middle) is Some(p) {
        held(sk, p, asked.get("a"))
      }
      if sk.curve_index(made.centre_line) is Some(l) &&
        sk.curves[l].kind is Line(b=q, ..) {
        held(sk, q, asked.get("b"))
      }
    }
    "slot_arc" => {
      let (a, b, t) = (at("a"), at("b"), at("over"))
      let (o, r) = circle_through(a, t, b)
      let (ta, tb) = (angle_of(a - o), angle_of(b - o))
      let (t0, sweep) = if round_to(ta, angle_of(t - o)) < round_to(ta, tb) {
        (ta, round_to(ta, tb))
      } else {
        (tb, round_to(tb, ta))
      }
      arc_slot(sk, o, r, t0, sweep, 2.0 * (size(at("width") - o) - r).abs())
    }
    "slot_arc_centre" => {
      let (o, a, b) = (at("a"), at("b"), at("over"))
      let r = size(a - o)
      if r < 1.0e-6 || size(b - o) < 1.0e-6 {
        raise Unfit("The slot has no size.")
      }
      let (ta, tb) = (angle_of(a - o), angle_of(b - o))
      let (t0, sweep) = if asked.get("back") is Some(True) {
        (tb, round_to(tb, ta))
      } else {
        (ta, round_to(ta, tb))
      }
      arc_slot(sk, o, r, t0, sweep, 2.0 * (size(at("width") - o) - r).abs())
    }
    "divide" => {
      guard asked.get("segments") is Some(Number(n, ..)) &&
        n == n.floor() &&
        n >= 2.0 &&
        n <= 500.0 else {
        raise Unfit("A curve is divided into 2 to 500 pieces.")
      }
      for c in indexes(asked.get("curves"), sk.curves.length()) {
        if sk.curves[c].infinite {
          raise Unfit("An infinite line has no length to divide.")
        }
        let closed = sk.curves[c].kind
          is (Circle(..) | Ellipse(..) | Spline(periodic=true, ..))
        let path = sk.exact_pieces(c)
        for i in (if closed { 0 } else { 1 })..<n.to_int() {
          let share = i.to_double() / n
          guard at_length(path, share) is Some(q) else {
            raise Unfit("This curve can't be divided.")
          }
          on(PointAlong(p=sk.add_point(q), c~, at=share))
        }
      }
    }
    _ => return false
  }
  true
}

///|
/// The point at a share of the length of the pieces: a curved one is measured by 64 chords.
fn at_length(path : Array[@values.Seg2], share : Double) -> @values.Vec2? {
  let at = (seg, t) => @profile.Seg2Geom::point_at(seg, t)
  let chords = []
  let mut whole = 0.0
  for seg in path {
    let steps = if seg is (Line(..) | Arc(..)) { 1 } else { 64 }
    for j in 0..<steps {
      let from = j.to_double() / steps.to_double()
      let to = (j + 1).to_double() / steps.to_double()
      let length = match seg {
        Arc(radius~, sweep~, ..) => (radius * sweep).abs()
        _ => size(at(seg, to) - at(seg, from))
      }
      whole += length
      chords.push((seg, from, to, length))
    }
  }
  if !(whole > 1.0e-12) {
    return None
  }
  let mut left = whole * share
  for chord in chords {
    let (seg, from, to, length) = chord
    if left <= length && length > 0.0 {
      return Some(at(seg, from + (to - from) * left / length))
    }
    left -= length
  }
  path.last().map(seg => at(seg, 1.0))
}

///|
/// A slot along the arc about `o`: its sides, its round ends, the arc along its middle and the
/// point halfway, held there by two equal chords.
fn arc_slot(
  sk : @sketch.Sketch,
  o : @values.Vec2,
  r : Double,
  t0 : Double,
  sweep : Double,
  width : Double,
) -> Unit raise {
  let h = width / 2.0
  if width < 1.0e-6 {
    raise Unfit("The slot has no width.")
  }
  if h >= r {
    raise Unfit("The slot is wider than the arc along its middle.")
  }
  if !(sweep > 1.0e-6 && sweep < 2.0 * @math.PI - 1.0e-6) {
    raise Unfit("The arc along its middle has no length.")
  }
  let t1 = t0 + sweep
  let new_at = (t : Double, r : Double) => sk.add_point(o + towards(t, r))
  let oc = sk.add_point(o)
  let ps = new_at(t0, r)
  let pe = new_at(t1, r)
  let mid = new_at(t0 + sweep / 2.0, r)
  let outer_s = new_at(t0, r + h)
  let inner_s = new_at(t0, r - h)
  let outer_e = new_at(t1, r + h)
  let inner_e = new_at(t1, r - h)
  let arc = (c : Int32, a : Int32, b : Int32) => {
    sk.add_arc(sk.points[c].pos, sk.points[a].pos, sk.points[b].pos, c~, a~, b~)
  }
  let outer = arc(oc, outer_s, outer_e)
  let inner = arc(oc, inner_s, inner_e)
  let cap_e = arc(pe, outer_e, inner_e)
  let cap_s = arc(ps, inner_s, outer_s)
  let centre = arc(oc, ps, pe)
  sk.curves[centre].construction = true
  for pair in [(outer, cap_e), (inner, cap_e), (outer, cap_s), (inner, cap_s)] {
    sk.add_constraint(Tangent(a=pair.0, b=pair.1)) |> ignore
  }
  sk.add_constraint(PointOnCurve(p=mid, c=centre)) |> ignore
  let to_s = sk.add_line_pts(mid, ps)
  let to_e = sk.add_line_pts(mid, pe)
  sk.curves[to_s].construction = true
  sk.curves[to_e].construction = true
  sk.add_constraint(Equal(a=to_s, b=to_e)) |> ignore
}

///|
/// A rectangle with rounded corners and a point held in its middle.
fn rounded(
  k : Sketching,
  asked : Map[String, Json],
  a : @values.Vec2,
  b : @values.Vec2,
) -> Unit raise {
  let sk = k.sketch
  guard session.val is Some(s) else { raise Unfit("No design is open.") }
  let text = typed(asked, "radius").trim().to_owned()
  if text == "" {
    raise Unfit("Give a radius.")
  }
  let text = in_units(s, text)
  let r = typed_value(s, text, false)
  let (x0, x1) = if a.x < b.x { (a.x, b.x) } else { (b.x, a.x) }
  let (y0, y1) = if a.y < b.y { (a.y, b.y) } else { (b.y, a.y) }
  let half = 0.5 * (if x1 - x0 < y1 - y0 { x1 - x0 } else { y1 - y0 })
  if half < 1.0e-6 {
    raise Unfit("The rectangle has no size.")
  }
  if r <= 0.0 {
    raise Unfit("A size must be more than nothing.")
  }
  if r >= half - 1.0e-9 {
    raise Unfit("The radius must be less than half the shorter side.")
  }
  // From the lower left corner round.
  let points = []
  for c in [(x0, y0), (x1, y0), (x1, y1), (x0, y1)] {
    points.push(sk.add_point(@values.vec2(c.0, c.1)))
  }
  let names = []
  for i in 0..<4 {
    let l = sk.add_line_pts(points[i], points[(i + 1) % 4])
    names.push(sk.curves[l].id)
  }
  for i in [0, 2, 1, 3] {
    if sk.curve_index(names[i]) is Some(l) {
      sk.add_constraint(if i % 2 == 0 { Horizontal(l~) } else { Vertical(l~) })
      |> ignore
    }
  }
  let made = @sketchedit.fillet(
    sk,
    [
      Between(names[0], names[3]),
      Between(names[0], names[1]),
      Between(names[1], names[2]),
      Between(names[2], names[3]),
    ],
    r,
  )
  for c in sk.constraints {
    if made.dimensions.contains(c.id) {
      k.typed[typed_key(c)] = text
    }
  }
  // The centres of the lower left and the upper right corner.
  let centres = []
  for i in [0, 2] {
    guard made.curves.get(i) is Some(name) &&
      sk.curve_index(name) is Some(c) &&
      sk.curves[c].kind is Arc(c~, ..) else {
      raise Unfit("The corners could not be rounded.")
    }
    centres.push(c)
  }
  let (k0, k1) = (centres[0], centres[1])
  let diagonal = sk.add_line_pts(k0, k1)
  sk.curves[diagonal].construction = true
  let middle = sk.add_point((sk.points[k0].pos + sk.points[k1].pos).scale(0.5))
  sk.add_constraint(Midpoint(p=middle, l=diagonal)) |> ignore
}

///|
/// Where the centre of a circle of radius `d` touching `shape` can be.
fn centre_paths(shape : @sketch.Shape, d : Double) -> Array[@sketch.Shape] {
  match shape {
    Line(a~, b~) => {
      guard unit(b - a) is Some(u) else { return [] }
      [d, -d].map(s => {
        let n = left_of(u).scale(s)
        @sketch.Shape::Line(a=a + n, b=b + n)
      })
    }
    Round(c~, r~, ..) =>
      [r + d, (r - d).abs()]
      .filter(x => x > 1.0e-12)
      .map(r => @sketch.Shape::Round(c~, r~, start=0.0, sweep=2.0 * @math.PI))
  }
}

///|
/// A circle touching the curves, from `near` on: with a radius for two of them, or without for
/// three. What is there stays where it is.
fn touching(
  k : Sketching,
  curves : Array[Int32],
  near : @values.Vec2,
  radius : (Double, String)?,
) -> Unit raise {
  let sk = k.sketch
  let shapes = []
  for c in curves {
    guard @regions.shape_of(sk, c) is Some(shape) else {
      raise Unfit("The circle can only touch lines, arcs and circles.")
    }
    shapes.push(shape)
  }
  let r0 = match radius {
    Some((r, _)) => r
    None => {
      let mut sum = 0.0
      for s in shapes {
        sum += size(s.project(near) - near)
      }
      let r = sum / shapes.length().to_double()
      if r > 1.0e-6 {
        r
      } else {
        1.0
      }
    }
  }
  if !(r0 > 1.0e-9) {
    raise Unfit("A size must be more than nothing.")
  }
  let mut start = near
  if radius is Some(_) {
    // Where it touches both already, so that only the circle moves.
    let mut best : Double? = None
    for x in centre_paths(shapes[0], r0) {
      for y in centre_paths(shapes[1], r0) {
        for q in @sketch.intersections_within(x, y, 1.0e-9 * (1.0 + r0)) {
          let far = size(q - near)
          if best is None || (best is Some(b) && far < b) {
            best = Some(far)
            start = q
          }
        }
      }
    }
  }
  let first = sk.points.length()
  let c = sk.add_circle(start, r0)
  for other in curves {
    sk.add_constraint(Tangent(a=other, b=c)) |> ignore
  }
  if radius is Some((value, text)) {
    k.typed[sk.add_constraint(Radius(c~, value~))] = text
  }
  let trial = sk.copy()
  for i in 0..<first {
    trial.points[i].fixed = true
  }
  if trial.solve().ok() {
    for i in first..<sk.points.length() {
      sk.points[i].pos = trial.points[i].pos
    }
    if trial.curves[c].kind is Circle(r~, ..) &&
      sk.curves[c].kind is Circle(c=p, ..) {
      sk.curves[c].kind = Circle(c=p, r~)
    }
  }
  if !sk.copy().solve().ok() {
    raise Unfit("No circle touches these there.")
  }
}

///|
/// The corners of an offset belong to it: curves from `first` on that were drawn from one get a
/// point of their own there.
fn untied(sk : @sketch.Sketch, first : Int32) -> Unit raise {
  let corners = []
  for offset in sk.offsets {
    if offset.topology is Some(t) {
      for role in t.roles {
        for id in [role.start, role.end] {
          if sk.point_index(id) is Some(p) && !corners.contains(p) {
            corners.push(p)
          }
        }
      }
    }
  }
  for p in corners {
    let users = []
    for i in first..<sk.curves.length() {
      if sk.curves[i].kind.uses(p) {
        users.push(i)
      }
    }
    if users.is_empty() {
      continue
    }
    let q = sk.add_point(sk.points[p].pos)
    for i in users {
      sk.curves[i].kind = sk.curves[i].kind.map_points(x => {
        if x == p {
          q
        } else {
          x
        }
      })
    }
    sk.add_constraint(Coincident(p~, q~)) |> ignore
  }
}

///|
/// A side drawn along another that is level or plumb already is so by its two ends: the
/// constraint that would only repeat it goes. `had` are the constraints from before.
fn implied_gone(sk : @sketch.Sketch, had : Array[String]) -> Unit {
  let same = Array::makei(sk.points.length(), i => i)
  let root = (i : Int32) => {
    let mut i = i
    while same[i] != i {
      i = same[i]
    }
    i
  }
  for c in sk.constraints {
    if c.kind is Coincident(p~, q~) && root(p) != root(q) {
      same[root(p)] = root(q)
    }
  }
  // The two ends, and whether they are level.
  let axis = (c : @sketch.Constraint) => {
    match c.kind {
      Horizontal(l~) | Vertical(l~) =>
        if sk.curves[l].kind is Line(a~, b~) {
          Some((root(a), root(b), c.kind is Horizontal(..)))
        } else {
          None
        }
      HorizontalPoints(p~, q~) => Some((root(p), root(q), true))
      VerticalPoints(p~, q~) => Some((root(p), root(q), false))
      _ => None
    }
  }
  for id in sk.constraints.map(c => c.id) {
    guard !had.contains(id) &&
      sk.constraints.iter().find_first(c => c.id == id) is Some(c) &&
      c.kind is (Horizontal(..) | Vertical(..)) &&
      axis(c) is Some((a, b, level)) else {
      continue
    }
    let told = sk.constraints.any(o => {
      o.id != id &&
      axis(o) is Some((p, q, same_way)) &&
      same_way == level &&
      p != q &&
      ((p == a && q == b) || (p == b && q == a))
    })
    if told {
      sk.constraints.retain(c => c.id != id)
    }
  }
}
