// Construction lines by a rule: level, upright, at an angle, along or square to another line,
// touching curves, halving a corner; and the two axes of the sketch. From
// `crates/engine/src/cmd/sketch_construction.rs`.

///|
/// A line that would do: where it starts and which way it goes.
priv struct Guide {
  start : @values.Vec2
  way : @values.Vec2
}

///|
fn cross2(a : @values.Vec2, b : @values.Vec2) -> Double {
  a.x * b.y - a.y * b.x
}

///|
fn Guide::off(self : Guide, p : @values.Vec2) -> Double {
  cross2(p - self.start, self.way).abs()
}

///|
/// The centre and radius of a circle or an arc.
fn round_of(
  sk : @sketch.Sketch,
  c : Int32,
) -> (@values.Vec2, Double) raise Unfit {
  guard sk.curves[c].kind is (Circle(..) | Arc(..)) &&
    sk.center(c) is Some(centre) &&
    sk.radius(c) is Some(r) &&
    r > 1.0e-9 else {
    raise Unfit("Click a circle or an arc.")
  }
  (centre, r)
}

///|
/// Whether a place on the circle of curve `c` is on what is drawn of it.
fn on_sweep(sk : @sketch.Sketch, c : Int32, q : @values.Vec2) -> Bool {
  guard sk.curves[c].kind is Arc(..) else { return true }
  let turn = 2.0 * @math.PI
  sk
  .exact_pieces(c)
  .any(piece => {
    guard piece is Arc(center~, start~, sweep~, ..) else { return false }
    let at = angle_of(q - center)
    let on = if sweep >= 0.0 {
      round_to(start, at)
    } else {
      round_to(at, start)
    }
    on <= sweep.abs() + 1.0e-8 || on > turn - 1.0e-8
  })
}

///|
/// Draw `{"way", "at"?, "to"?, "curves", "near"?, "angle", "length", "apart"}`; false when
/// `what` is not this.
fn guided(
  k : Sketching,
  what : String,
  asked : Map[String, Json],
) -> Bool raise {
  let sk = k.sketch
  if what == "axes" {
    if sk.curves.any(c => c.infinite && c.fixed && c.kind is Line(a=0, ..)) {
      raise Unfit("The axes are drawn already.")
    }
    for way in [@values.vec2(10.0, 0.0), @values.vec2(0.0, 10.0)] {
      let l = sk.add_line(sk.points[0].pos, sk.points[0].pos + way, a=0)
      sk.curves[l].infinite = true
      sk.curves[l].construction = true
      sk.curves[l].fixed = true
    }
    return true
  }
  guard what == "guide" else { return false }
  guard session.val is Some(s) else { raise Unfit("No design is open.") }
  let way = typed(asked, "way")
  let curves = indexes(asked.get("curves"), sk.curves.length())
  let place_of = (name : String) => {
    match asked.get(name) {
      Some(Object({ "x": Number(x, ..), "y": Number(y, ..), .. })) if x.abs() <
        1.0e6 &&
        y.abs() < 1.0e6 => Some(@values.vec2(x, y))
      _ => None
    }
  }
  let at = () => {
    guard place_of("at") is Some(at) else {
      raise Unfit("That is not a place on the sketch.")
    }
    at
  }
  let line = (i : Int32) => {
    guard curves.get(i) is Some(c) && sk.curves[c].kind is Line(a~, b~) else {
      raise Unfit("Click a straight line.")
    }
    guard unit(where_is(k, b) - where_is(k, a)) is Some(d) else {
      raise Unfit("That line has no direction.")
    }
    (c, where_is(k, a), d)
  }
  let curve = (i : Int32) => {
    guard curves.get(i) is Some(c) else { raise Unfit("Click a curve.") }
    c
  }
  let given = (name : String) => {
    let text = typed(asked, name).trim().to_owned()
    if text == "" {
      return None
    }
    let text = in_units(s, text)
    let value = typed_value(s, text, false)
    if value <= 1.0e-9 || value >= 1.0e8 {
      raise Unfit("A size must be more than nothing.")
    }
    Some((text, value))
  }
  let takes_length = way
    is ("horizontal" | "vertical" | "angle" | "parallel" | "perpendicular")
  let length = if takes_length { given("length") } else { None }
  let apart = if way is ("horizontal" | "vertical" | "parallel") {
    given("apart")
  } else {
    None
  }
  let side = (v : Double) => if v < 0.0 { -1.0 } else { 1.0 }
  let found : Array[Guide] = []
  let push = (start : @values.Vec2, d : @values.Vec2) => {
    if unit(d) is Some(way) {
      let one = { start, way, }
      // The same line twice in a row counts once.
      if !(found.last() is Some(last) &&
        cross2(last.way, way).abs() < 1.0e-9 &&
        last.off(start) < 1.0e-8) {
        found.push(one)
      }
    }
  }
  let end_of = (c : Int32, q : @values.Vec2) => {
    guard sk.curves[c].kind.ends() is Some((a, b)) else { return None }
    for p in [a, b] {
      if size(where_is(k, p) - q) <= 1.0e-6 && leaving(sk, c, p) is Some(d) {
        return Some((p, d))
      }
    }
    None
  }
  match way {
    "free" => {
      guard place_of("to") is Some(to) else {
        raise Unfit("The line needs a second point.")
      }
      if size(to - at()) < 1.0e-6 {
        raise Unfit("The second point must lie away from the first.")
      }
      push(at(), to - at())
    }
    "horizontal" => {
      let y = if apart is Some((_, d)) { side(at().y) * d } else { at().y }
      push(@values.vec2(at().x, y), @values.vec2(1.0, 0.0))
    }
    "vertical" => {
      let x = if apart is Some((_, d)) { side(at().x) * d } else { at().x }
      push(@values.vec2(x, at().y), @values.vec2(0.0, 1.0))
    }
    "angle" =>
      push(at(), towards(typed_value(s, typed(asked, "angle"), true), 1.0))
    "perpendicular" => push(at(), left_of(line(0).2))
    "parallel" => {
      let (_, a, d) = line(0)
      if apart is Some((_, far)) {
        let across = left_of(d)
        let origin = a + across.scale(side(dot2(across, at() - a)) * far)
        push(origin + d.scale(dot2(at() - origin, d)), d)
      } else {
        push(at(), d)
      }
    }
    "bisector" => {
      let ((_, a, u), (_, c, v)) = (line(0), line(1))
      let turn = cross2(u, v)
      if turn.abs() < 1.0e-9 {
        raise Unfit("These two lines never meet.")
      }
      let meet = a + u.scale(cross2(c - a, v) / turn)
      push(meet, u + v)
      push(meet, u - v)
    }
    "tangent_at" => {
      let c = curve(0)
      if sk.curves[c].kind is (Circle(..) | Arc(..)) {
        let (centre, r) = round_of(sk, c)
        guard unit(at() - centre) is Some(out) else {
          raise Unfit("The point can't be the centre.")
        }
        let q = centre + out.scale(r)
        if on_sweep(sk, c, q) {
          push(q, left_of(out))
        }
      } else {
        guard end_of(c, at()) is Some((p, d)) else {
          raise Unfit(
            "Click a circle or an arc, or the end of a spline or a conic.",
          )
        }
        push(where_is(k, p), d)
      }
    }
    "tangent_external" => {
      let c = curve(0)
      let (centre, r) = round_of(sk, c)
      let far = size(at() - centre)
      if far <= r + 1.0e-9 {
        raise Unfit("The point must be outside the circle.")
      }
      let u = (at() - centre).scale(1.0 / far)
      let share = r / far
      let up = (1.0 - share * share).max(0.0).sqrt()
      for turn in [1.0, -1.0] {
        let touch = centre +
          (u.scale(share) + left_of(u).scale(turn * up)).scale(r)
        if on_sweep(sk, c, touch) {
          push(at(), touch - at())
        }
      }
    }
    "tangent_two" => {
      let (a, b) = (curve(0), curve(1))
      if a == b {
        raise Unfit("Click two different curves.")
      }
      let ((c1, r1), (c2, r2)) = (round_of(sk, a), round_of(sk, b))
      let far = size(c2 - c1)
      guard unit(c2 - c1) is Some(u) else {
        raise Unfit("Circles about one centre have no tangent in common.")
      }
      for sign in [1.0, -1.0] {
        let along = (r1 - sign * r2) / far
        if along.abs() > 1.0 + 1.0e-12 {
          continue
        }
        let along = along.clamp(min=-1.0, max=1.0)
        let up = (1.0 - along * along).max(0.0).sqrt()
        for turn in [1.0, -1.0] {
          let n = u.scale(along) + left_of(u).scale(turn * up)
          let q = c1 + n.scale(r1)
          if on_sweep(sk, a, q) && on_sweep(sk, b, c2 + n.scale(sign * r2)) {
            push(q, left_of(n))
          }
        }
      }
    }
    _ => raise Unfit("There is no such line.")
  }
  guard found.get(0) is Some(first) else {
    raise Unfit("No line can do that here.")
  }
  let near = place_of("near")
  let mut line_at = first
  if near is Some(near) {
    for one in found {
      if one.off(near) < line_at.off(near) {
        line_at = one
      }
    }
  }
  let { start, way: d, } = line_at
  let l = match way {
    "free" => {
      let a = place(k, asked.get("at"))
      sk.add_line_pts(a, place(k, asked.get("to")))
    }
    _ => {
      let d = if length is Some(_) &&
        near is Some(near) &&
        dot2(near - start, d) < 0.0 {
        d.scale(-1.0)
      } else {
        d
      }
      let end = start +
        d.scale(if length is Some((_, value)) { value } else { 10.0 })
      let from = match way {
        "tangent_two" | "bisector" => None
        "tangent_at" => end_of(curve(0), start).map(e => e.0)
        _ =>
          if apart is Some(_) {
            None
          } else {
            Some(place(k, asked.get("at")))
          }
      }
      match from {
        Some(a) => sk.add_line(start, end, a~)
        None => sk.add_line(start, end)
      }
    }
  }
  sk.curves[l].infinite = length is None
  sk.curves[l].construction = true
  guard sk.curves[l].kind is Line(a=from, ..) else { return true }
  let on = (kind : @sketch.ConstraintKind) => sk.add_constraint(kind) |> ignore
  match way {
    "horizontal" => on(Horizontal(l~))
    "vertical" => on(Vertical(l~))
    "angle" =>
      k.typed[sk.add_constraint(LineAngle(l~, value=angle_of(d)))] = typed(
        asked, "angle",
      )
    "parallel" => on(Parallel(a=l, b=line(0).0))
    "perpendicular" => on(Perpendicular(a=l, b=line(0).0))
    "tangent_at" | "tangent_external" | "tangent_two" =>
      on(Tangent(a=l, b=curve(0)))
    _ => ()
  }
  if length is Some((text, value)) {
    k.typed[sk.add_constraint(Length(l~, value~))] = text
  }
  if way == "tangent_two" {
    on(Tangent(a=l, b=curve(1)))
  }
  if apart is Some((text, value)) {
    let kind : @sketch.ConstraintKind = match way {
      "parallel" => PointLineDistance(p=from, l=line(0).0, value~)
      "horizontal" => DistanceY(p=0, q=from, value~)
      _ => DistanceX(p=0, q=from, value~)
    }
    k.typed[sk.add_constraint(kind)] = text
  }
  if way == "tangent_at" {
    let c = curve(0)
    let own_end = sk.curves[c].kind.ends() is Some((a, b)) &&
      (a == from || b == from)
    if sk.radius(c) is Some(_) && !own_end {
      on(PointOnCurve(p=from, c~))
    }
  }
  if way == "bisector" {
    let ((a, _, _), (b, _, _)) = (line(0), line(1))
    guard sk.curves[a].kind is Line(a=a0, b=a1) else { return true }
    let pa = if size(where_is(k, a1) - start) > 1.0e-6 { a1 } else { a0 }
    let away = where_is(k, pa) - start
    let pb = sk.add_point(start + d.scale(2.0 * dot2(away, d)) - away)
    on(PointOnCurve(p=from, c=a))
    on(PointOnCurve(p=from, c=b))
    on(PointOnCurve(p=pb, c=b))
    on(Symmetric(p=pa, q=pb, l~))
  }
  true
}
