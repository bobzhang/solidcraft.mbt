// Chamfer: a corner cut off with a line. Ported from `chamfer` in
// `crates/engine/src/cmd/sketch_modify.rs`, and for a corner with an arc
// `chamfer_freeform_corner` in `sketch_corner_freeform.rs` (lines and arcs only).

///|
/// What sizes the second side of a chamfer.
#derive(Eq, Debug)
pub(all) enum Second {
  /// As far as the first.
  Equal
  Distance(Double)
  /// The angle from the first side, in degrees.
  Angle(Double)
}

///|
/// Within this of the corner or a side's far end nothing is left to cut.
const NEAR : Double = 1.0e-6

///|
/// Cut the corners off, each `distance` back along its first side. Two lines keep their sharp
/// corner as a point, and the sizes are dimensions from it, driven by `params` where given (one
/// parameter for both of an equal chamfer). A corner with an arc is cut without dimensions.
pub fn chamfer(
  sk : @sketch.Sketch,
  corners : Array[Corner],
  distance : Double,
  second~ : Second = Equal,
  params~ : (String?, String?) = (None, None),
) -> Cornered raise Refused {
  // A distance of zero or less is a wrong size, not a corner too short for it.
  if !(distance > 1.0e-9) {
    raise Refused("`distance` must be positive")
  }
  if second is Distance(d) && !(d > 1.0e-9) {
    raise Refused("`distance2` must be positive")
  }
  corners_asked(corners)
  for q in corners {
    refuse_group_corner(sk, q)
  }
  // A corner symmetric to another is cut with it.
  let corners = symmetric_corners(sk, corners, Cut)
  for q in corners {
    refuse_group_corner(sk, q)
  }
  let released = release_corner_offsets(sk, corners)
  // Every corner is cut alike, in one edit. A corner named twice would be cut again where the
  // first cut left a new corner, so it is refused. Two lines that share no end are brought to
  // where they meet first, so that corner is found by its point too. (The corners are kept by
  // the point's id: a weld renumbers the points.)
  let seen = []
  for q in corners {
    prepare_corner(sk, q)
    let { la, lb, c, .. } = line_corner(sk, q, Cut) catch { _ => continue }
    let key = (point_id(sk, c), la.min(lb), la.max(lb))
    if seen.contains(key) {
      raise Refused("a corner is listed twice")
    }
    seen.push(key)
  }
  let lines = []
  let kept = []
  let dimensions = []
  for q in corners {
    let two_lines = try {
      line_corner(sk, q, Cut) |> ignore
      true
    } catch {
      _ => false
    }
    if !two_lines && curved_corner(sk, q) is Some(found) {
      let db = match second {
        Equal => distance
        Distance(value) => value
        Angle(_) =>
          raise Refused(
            "not supported yet: a chamfer by a distance and an angle on a corner with an arc",
          )
      }
      lines.push(chamfer_curved(sk, found, distance, db))
      kept.push(CornerKept::none())
      continue
    }
    let (line, k, made) = chamfer_corner(sk, q, distance, second, params)
    lines.push(curve_id(sk, line))
    kept.push(k)
    dimensions.append(made)
  }
  summed(lines, dimensions, released, kept, [])
}

///|
/// The checks and joins before a chamfer cuts a corner. Running them again on a corner already
/// prepared changes nothing.
fn prepare_corner(sk : @sketch.Sketch, corner : Corner) -> Unit raise Refused {
  refuse_infinite_corner(sk, corner)
  refuse_offset_corner(sk, corner)
  weld_corner(sk, corner)
  meet_lines(sk, corner)
}

///|
/// Cut one corner of two lines and dimension its inputs from the sharp corner: the new line,
/// what became of the corner, and the dimensions.
fn chamfer_corner(
  sk : @sketch.Sketch,
  corner : Corner,
  distance : Double,
  second : Second,
  params : (String?, String?),
) -> (Int32, CornerKept, Array[String]) raise Refused {
  prepare_corner(sk, corner)
  let lines = line_corner(sk, corner, Cut)
  let { la, c, fa, fb, .. } = lines
  let pc = at_point(sk, c)
  let u = (at_point(sk, fa) - pc).normalized().unwrap_or(@values.vec2(1.0, 0.0))
  let v = (at_point(sk, fb) - pc).normalized().unwrap_or(@values.vec2(0.0, 1.0))
  let corner_angle = @det.atan2(u.cross(v), u.dot(v)).abs()
  // Lines in line with each other, or lying on each other, have no corner to cut.
  if !(corner_angle >= 2.0e-6 && corner_angle <= PI - 2.0e-9) {
    raise Refused("the lines are parallel")
  }
  let radians = (degrees : Double) => degrees * (PI / 180.0)
  let db = match second {
    Equal => distance
    Distance(value) => value
    Angle(value) => {
      // Triangle corner–Ta–Tb: the entered angle is at Ta.
      let angle = radians(value)
      let opposite = PI - angle - corner_angle
      if !(angle > 1.0e-6 && opposite > 1.0e-6) {
        raise Refused("that angle does not meet the other line")
      }
      distance * @det.sin(angle) / @det.sin(opposite)
    }
  }
  // Keep the sharp corner even when no existing dimension measures to it. Its index stays
  // stable, and Point On Curve constraints hold it at the intersection of the two sides.
  let (ta, tb, kept) = cut_corner(sk, lines, distance, db, true)
  let line = asked(() => sk.add_line_pts(ta, tb))
  let first = asked(() => {
    sk.add_constraint(Distance(p=c, q=ta, value=distance), param?=params.0)
  })
  let other : @sketch.ConstraintKind = match second {
    Angle(value) => {
      let (a, b) = if u.cross(v) > 0.0 { (line, la) } else { (la, line) }
      // The entered angle looks toward the corner, opposite a side stored from Ta out.
      let flip = line_ends(sk, la) is Some((a, _)) && a == ta
      Angle(a~, b~, value=radians(value), flip~)
    }
    _ => Distance(p=c, q=tb, value=db)
  }
  let second = asked(() => sk.add_constraint(other, param?=params.1))
  (line, kept, [first, second])
}

///|
/// The sides of a corner of lines and arcs, at least one of them an arc, and its point.
fn curved_corner(sk : @sketch.Sketch, q : Corner) -> (Int32, Int32, Int32)? {
  guard curve_corner(sk, q, _ => true, at => profile_sides(sk, at))
    is Some((a, b, p)) &&
    takes_side(sk, a) &&
    takes_side(sk, b) &&
    !(is_line(sk, a) && is_line(sk, b)) else {
    return None
  }
  Some((a, b, p))
}

///|
/// Chamfer a corner with an arc: each side is cut back in place to its point at straight
/// distance `da` or `db` from the corner, the nearest such point along the side, and a line
/// joins the two cut ends. The corner goes, so nothing dimensions the cut from it. The line.
fn chamfer_curved(
  sk : @sketch.Sketch,
  corner : (Int32, Int32, Int32),
  da : Double,
  db : Double,
) -> String raise Refused {
  let (ca, cb, q) = corner
  refuse_kept_corner(sk, q, ca, cb)
  for c in [ca, cb] {
    refuse_measured(sk, c)
  }
  guard sk.point(q) is Some(pc) else { raise Refused("point") }
  let to_a = setback(sk, ca, q, pc, da)
  let to_b = setback(sk, cb, q, pc, db)
  let na = new_point(sk, to_a)
  let nb = new_point(sk, to_b)
  swap_point(sk, ca, q, na)
  swap_point(sk, cb, q, nb)
  let id = curve_id(sk, asked(() => sk.add_line_pts(na, nb)))
  if !sk.point_used_by_curve(q) {
    sk.remove_points([q])
  }
  id
}

///|
/// The point of side `c` at straight distance `d` from the corner `pc`: where the circle of
/// radius `d` about the corner first crosses the side, going out from the corner. Refused when
/// the side ends first, or the point is the side's far end.
fn setback(
  sk : @sketch.Sketch,
  c : Int32,
  q : Int32,
  pc : @values.Vec2,
  d : Double,
) -> @values.Vec2 raise Refused {
  if !(d > NEAR) || d.is_inf() {
    raise Refused("the chamfer distance must be positive")
  }
  let circle = @sketch.Shape::Round(c=pc, r=d, start=0.0, sweep=TAU)
  let budget = { left: 1000000, }
  let segs = pieces_of(sk, c)
  guard ends_of(sk, c) is Some((a, b)) else { raise Refused("curve") }
  let at_start = a == q
  let far = at_point(sk, if at_start { b } else { a })
  let n = segs.length()
  let corner_u = if at_start { 0.0 } else { n.to_double() }
  for k in 0..<n {
    let i = if at_start { k } else { n - 1 - k }
    let seg = segs[i]
    let mut found : (Double, @values.Vec2)? = None
    for h in hits(circle, seg, budget) {
      let t = seg.closest_param(h)
      let away = (i.to_double() + t - corner_u).abs()
      if away > NEAR &&
        (match found {
          Some((least, _)) => total_cmp(away, least) < 0
          None => true
        }) {
        found = Some((away, seg.point_at(t)))
      }
    }
    if found is Some((_, at)) {
      if at.dist(far) <= NEAR {
        break
      }
      return at
    }
  }
  raise Refused(
    "the chamfer distance \{d} is longer than `\{curve_id(sk, c)}` reaches from the corner",
  )
}

///|
/// A dimension or relation of how far a side runs would measure the shortened side.
fn refuse_measured(sk : @sketch.Sketch, c : Int32) -> Unit raise Refused {
  let id = curve_id(sk, c)
  let line = is_line(sk, c)
  for k in sk.constraints {
    let measures = match k.kind {
      Equal(a~, b~) => line && (a == c || b == c)
      Midpoint(l~, ..) => l == c
      Length(l~, ..) => !line && l == c
      ArcLength(c=x, ..) | ArcSweep(c=x, ..) | PointAlong(c=x, ..) =>
        !line && x == c
      SlotOverallLength(a~, b~, ..) => !line && (a == c || b == c)
      _ => false
    }
    if measures {
      raise Refused(
        if line {
          "`\{k.id}` measures the length or midpoint of `\{id}`, and the chamfer shortens `\{id}`, which would change what it measures"
        } else {
          "`\{k.id}` measures how far `\{id}` runs, and the chamfer shortens `\{id}`, which would change what it measures"
        },
      )
    }
  }
}

///|
/// What holds point `p` besides the curves `own`.
fn held_by(sk : @sketch.Sketch, p : Int32, own : Array[Int32]) -> String? {
  for k in sk.constraints {
    if refers_to(k.kind, p) {
      return Some("`\{k.id}` holds or measures to it")
    }
  }
  for i, c in sk.curves {
    if !own.contains(i) && c.kind.uses(p) {
      return Some("`\{c.id}` uses it too")
    }
  }
  match sk.points.get(p) {
    Some({ fixed: true, .. }) => Some("it is fixed")
    Some({ exprs: Some(_), .. }) => Some("an expression places it")
    _ => None
  }
}

///|
/// A corner that `keep_corner` would keep as a virtual sharp corner is refused here.
fn refuse_kept_corner(
  sk : @sketch.Sketch,
  q : Int32,
  a : Int32,
  b : Int32,
) -> Unit raise Refused {
  let mut why = if q == 0 {
    Some("it is the origin")
  } else {
    held_by(sk, q, [a, b])
  }
  if why is None {
    for k in sk.constraints {
      if k.kind is Length(l~, ..) && (l == a || l == b) {
        why = Some(
          "`\{k.id}` holds the length of `\{curve_id(sk, l)}`, measured to it",
        )
        break
      }
    }
  }
  if why is Some(why) {
    raise Refused(
      "a corner with an arc side cannot stay as a virtual sharp corner, and this one would have to: \{why}",
    )
  }
}
