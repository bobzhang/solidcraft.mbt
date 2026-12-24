// Holding a joint's parts where they are while the joint changes. Ported from
// `keep_in_place_params` of `crates/doc/src/joints.rs`.

///|
/// `joint.edit` with `keep_in_place`: `j` is the joint as asked for.
fn Setting::edit_in_place(
  self : Setting,
  assembly : Assembly,
  saved : Joint,
  j : Joint,
  change : Change,
) -> Edited raise JointError {
  for
    follows in [
      ("offset", saved.exprs.offset),
      ("offset_x", saved.exprs.offset_x),
      ("offset_y", saved.exprs.offset_y),
      ("angle", saved.exprs.angle),
    ][:] {
    if follows.1 is Some(e) {
      raise Invalid(
        "\{saved.name}'s \{follows.0} follows an expression (`\{e}`), so keep_in_place cannot change it",
      )
    }
  }
  let q = match assembly.joint_values().get(saved.id) {
    Some(q) if j.kind == saved.kind => q
    _ => j.clamped(j.stored())
  }
  let forbids = j.constraint is Some(_) ||
    j.a.snap.alignment() is Some(_) ||
    j.b.snap.alignment() is Some(_)
  let kept = self.kept_in_place(j, q, forbids)
  check_alignment(kept.a, kept.b, kept.offset_x, kept.offset_y)
  if kept.constraint is Some(_) &&
    (kept.offset_x != 0.0 || kept.offset_y != 0.0) {
    let off = @det.hypot(kept.offset_x, kept.offset_y)
    raise Invalid(
      "lateral offsets require a plain joint; assembly constraints keep their reference geometry (lateral offset \{show_fixed(off, 4)} mm)",
    )
  }
  let kept = {
    ..kept,
    suppressed: change.suppressed.unwrap_or(kept.suppressed),
  }
  let assembly = assembly.with_joint(kept)
  let placed = self.resolve(assembly)
  for e in placed.solution.errors {
    if e.joint == saved.id {
      raise Invalid(e.why)
    }
  }
  for c in placed.solution.conflicts {
    if c.joint == saved.id {
      raise Invalid("keep_in_place: \{c.why}")
    }
  }
  let after = self.moved(placed.written)
  for occurrence in kept.ends() {
    if occurrence == 0 {
      continue
    }
    let (dt, da) = mismatch(self.world(occurrence), after.world(occurrence))
    if dt > 1.0e-4 || da > 1.0e-6 {
      raise Invalid(
        "\{kept.name}: keep_in_place could not hold occurrence \{occurrence} in place (moved by \{show_fixed(dt, 4)} mm and \{show_fixed(degrees(da), 3)}°)",
      )
    }
  }
  { placed, joint: saved.id, warnings: [], }
}

///|
/// Lengths and angles this close to 0 are 0.
fn snap_zero(x : Double) -> Double {
  if x.abs() < 1.0e-9 {
    0.0
  } else {
    x
  }
}

///|
/// An angle within half a turn of 0.
fn half_turned(a : Double) -> Double {
  let r = rem_euclid(a + PI, TAU) - PI
  if r.abs() < 1.0e-12 {
    0.0
  } else {
    r
  }
}

///|
/// A cosine or sine within -1 and 1.
fn unit(c : Double) -> Double {
  if c < -1.0 {
    -1.0
  } else if c > 1.0 {
    1.0
  } else {
    c
  }
}

///|
/// The rotation whose column `c` has `cell(c, r)` in row `r`.
fn rotation(cell : (Int32, Int32) -> Double) -> Mat {
  let v = (c : Int32, r : Int32) => cell(c, r)
  Mat::of(
    v(0, 0),
    v(0, 1),
    v(0, 2),
    v(1, 0),
    v(1, 1),
    v(1, 2),
    v(2, 0),
    v(2, 1),
    v(2, 2),
    0,
    0,
    0,
  )
}

///|
/// The inverse of a's rotation times b's.
fn turned_back(a : Mat, b : Mat) -> Mat {
  rotation((c, r) => {
    -0.0 +
    a.at(r, 0) * b.at(c, 0) +
    a.at(r, 1) * b.at(c, 1) +
    a.at(r, 2) * b.at(c, 2)
  })
}

///|
/// a's rotation times the inverse of b's.
fn turned_from(a : Mat, b : Mat) -> Mat {
  rotation((c, r) => {
    -0.0 +
    a.at(0, r) * b.at(0, c) +
    a.at(1, r) * b.at(1, c) +
    a.at(2, r) * b.at(2, c)
  })
}

///|
/// A rotation as turns about z, y and z.
fn zyz_of(r : Mat) -> Array[Double] {
  let pitch = @det.acos(unit(r.at(2, 2)))
  if @det.sin(pitch).abs() > 1.0e-9 {
    [
      snap_zero(half_turned(@det.atan2(r.at(2, 1), r.at(2, 0)))),
      snap_zero(pitch),
      snap_zero(half_turned(@det.atan2(r.at(1, 2), -r.at(0, 2)))),
    ]
  } else if r.at(2, 2) >= 0.0 {
    [snap_zero(half_turned(@det.atan2(r.at(0, 1), r.at(0, 0)))), 0.0, 0.0]
  } else {
    [snap_zero(half_turned(@det.atan2(-r.at(0, 1), -r.at(0, 0)))), PI, 0.0]
  }
}

///|
/// A rotation as turns about z, y and x.
fn zyx_of(r : Mat) -> Array[Double] {
  let pitch = @det.asin(unit(-r.at(0, 2)))
  if @det.cos(pitch).abs() > 1.0e-9 {
    [
      snap_zero(half_turned(@det.atan2(r.at(0, 1), r.at(0, 0)))),
      snap_zero(pitch),
      snap_zero(half_turned(@det.atan2(r.at(1, 2), r.at(2, 2)))),
    ]
  } else {
    [
      snap_zero(half_turned(@det.atan2(-r.at(1, 0), r.at(1, 1)))),
      snap_zero(pitch),
      0.0,
    ]
  }
}

///|
/// How far axes that must be parallel or square may be off.
const ANGLE_LIMIT : Double = 1.0e-5

///|
/// Joint `j` with the flip, offsets, angle and values that hold its parts where they are, from
/// the values `q`. Without `forbids`, offsets along x and y take up what the values don't.
fn Setting::kept_in_place(
  self : Setting,
  j : Joint,
  q : Array[Double],
  forbids : Bool,
) -> Joint raise JointError {
  let side = (o : Origin, which : String) => {
    self.origin_frame(o) catch {
      e =>
        raise Invalid(
          "\{j.name}: its side \{which} cannot be placed (\{e.message()})",
        )
    }
  }
  let fa = side(j.a, "a")
  let fb = side(j.b, "b")
  let ta = self.world(j.a.occurrence)
  let tb = self.world(j.b.occurrence)
  guard ta.times(fa).inverse() is Some(back) else {
    raise Invalid("\{j.name}: its side a frame is singular")
  }
  let rel = back.times(tb.times(fb))
  let p = rel.axis(3)
  let bx = rel.axis(0)
  let bz = rel.axis(2)
  if !p.is_finite() || !bx.is_finite() || !bz.is_finite() {
    raise Invalid("\{j.name}: non-finite joint frame")
  }
  let within = (off : Double, what : String) => {
    if off > ANGLE_LIMIT {
      raise Invalid(
        "\{j.name}: \{what} (off by \{show_fixed(degrees(off), 3)}°), so keep_in_place cannot hold the parts in place",
      )
    }
  }
  let leaning = @det.atan2(@det.hypot(bz.x, bz.y), bz.z.abs())
  let square = @det.atan2(bz.z.abs(), @det.hypot(bz.x, bz.y))
  let datums = j.a.snap.is_datum() && j.b.snap.is_datum()
  let flipped = if datums == j.flip { half_turn } else { Mat::identity() }
  let sign = if datums == j.flip { -1.0 } else { 1.0 }
  let aligned = if bz.z >= 0.0 { !datums } else { datums }
  let theta = @det.atan2(bx.y, bx.x)
  let v = (i : Int32) => q.get(i).unwrap_or(0.0)
  let (x, y, z) = (snap_zero(p.x), snap_zero(p.y), snap_zero(p.z))
  // The turn left for B about its own axis after `prefix`.
  let spin = (prefix : Mat) => {
    let r = turned_back(prefix, rel)
    snap_zero(half_turned(@det.atan2(r.at(0, 1), r.at(0, 0))))
  }
  // A turn about z as value `i`, or as the rest angle where the value follows an expression.
  let turn = (i : Int32) => {
    if j.exprs.value(i) is Some(_) {
      (v(i), snap_zero(half_turned(theta - v(i))))
    } else {
      (snap_zero(half_turned(theta)), 0.0)
    }
  }
  let at = (x : Double, y : Double, offset : Double) => {
    ..j,
    offset_x: x,
    offset_y: y,
    offset,
  }
  let kept = match j.kind {
    Rigid => {
      within(leaning, "the new origins' axes are not parallel")
      { ..at(x, y, z), flip: aligned, angle: snap_zero(theta), values: [], }
    }
    Revolute => {
      within(leaning, "the new origins' axes are not parallel")
      {
        ..at(x, y, z),
        flip: aligned,
        angle: snap_zero(half_turned(theta - v(0))),
        values: [v(0)],
      }
    }
    Slider => {
      within(leaning, "the new origins' axes are not parallel")
      {
        ..at(x, y, snap_zero(p.z - v(0))),
        flip: aligned,
        angle: snap_zero(theta),
        values: [v(0)],
      }
    }
    Cylindrical => {
      within(leaning, "the new origins' axes are not parallel")
      {
        ..at(x, y, snap_zero(p.z - v(1))),
        flip: aligned,
        angle: snap_zero(half_turned(theta - v(0))),
        values: [v(0), v(1)],
      }
    }
    PinSlot => {
      within(leaning, "the new origins' axes are not parallel")
      {
        ..at(snap_zero(p.x - v(1)), y, z),
        flip: aligned,
        angle: snap_zero(half_turned(theta - v(0))),
        values: [v(0), v(1)],
      }
    }
    Planar => {
      within(leaning, "the new origins' planes are not parallel")
      if forbids {
        let (turn, angle) = turn(2)
        { ..at(0.0, 0.0, z), flip: aligned, angle, values: [x, y, turn], }
      } else {
        {
          ..at(snap_zero(p.x - v(0)), snap_zero(p.y - v(1)), z),
          flip: aligned,
          angle: snap_zero(half_turned(theta - v(2))),
          values: [v(0), v(1), v(2)],
        }
      }
    }
    Ball => {
      let moved = if p.z.abs() <= 1.0e-9 {
        at(x, y, 0.0)
      } else if bz.z.abs() > ANGLE_LIMIT {
        let along = p.z / bz.z
        at(
          snap_zero(p.x - along * bz.x),
          snap_zero(p.y - along * bz.y),
          snap_zero(sign * along),
        )
      } else {
        raise Invalid(
          "\{j.name}: the ball joint centers cannot match at these origins",
        )
      }
      let tail = rot_z(j.angle).times(flipped)
      { ..moved, values: zyz_of(turned_from(rel, tail)), }
    }
    Parallel => {
      within(leaning, "the new origins' axes are not parallel")
      let (turn, angle) = turn(3)
      { ..at(0.0, 0.0, 0.0), flip: aligned, angle, values: [x, y, z, turn], }
    }
    Perpendicular => {
      within(square, "the new origins' axes are not perpendicular")
      let turn = @det.atan2(sign * bz.x, -sign * bz.y)
      let prefix = rot_z(turn).times(flipped).times(rot_x(HALF_PI))
      {
        ..at(0.0, 0.0, 0.0),
        values: [x, y, z, snap_zero(half_turned(turn)), spin(prefix)],
      }
    }
    Angle => {
      let tilt = snap_zero(@det.acos(unit(sign * bz.z)))
      let turn = if @det.sin(tilt).abs() > 1.0e-9 {
        @det.atan2(sign * bz.x, -sign * bz.y)
      } else {
        0.0
      }
      let prefix = rot_z(turn).times(flipped).times(rot_x(tilt))
      {
        ..at(0.0, 0.0, 0.0),
        angle: tilt,
        values: [x, y, z, snap_zero(half_turned(turn)), spin(prefix)],
      }
    }
    PointOnPlane => {
      let r = turned_back(rot_z(j.angle).times(flipped), rel)
      { ..at(0.0, 0.0, z), values: [x, y, ..zyx_of(r)], }
    }
    PointOnLine => {
      if forbids {
        let off = @det.hypot(p.x, p.y)
        if off > CONFLICT_MM {
          raise Invalid(
            "\{j.name}: the point does not lie on the new axis (off by \{show_fixed(off, 4)} mm)",
          )
        }
      }
      let (slide, offset) = if j.exprs.value(0) is Some(_) {
        (v(0), snap_zero(p.z - v(0)))
      } else {
        (z, 0.0)
      }
      let r = turned_back(rot_z(j.angle).times(flipped), rel)
      let moved = if forbids { at(0.0, 0.0, offset) } else { at(x, y, offset) }
      { ..moved, values: [slide, ..zyx_of(r)], }
    }
    LineOnPlane => {
      within(square, "the new axis is not parallel to the plane")
      let turn = @det.atan2(bz.y, bz.x)
      let prefix = rot_z(turn).times(flipped).times(rot_y(HALF_PI))
      {
        ..at(0.0, 0.0, z),
        angle: 0.0,
        values: [x, y, snap_zero(half_turned(turn)), spin(prefix)],
      }
    }
  }
  let kept = if forbids &&
    @det.hypot(kept.offset_x, kept.offset_y) <= CONFLICT_MM {
    { ..kept, offset_x: 0.0, offset_y: 0.0, }
  } else {
    kept
  }
  let numbers = [kept.offset_x, kept.offset_y, kept.offset, ..kept.values]
  if !numbers.all(in_range) || !@values.is_finite(kept.angle) {
    raise Invalid(
      "\{j.name}: keep_in_place puts an offset or value beyond 1000000000",
    )
  }
  let kept = { ..kept, values: kept.clamped(kept.values), }
  let frames = Frames::of(kept.offset_frame_a(fa), fb)
  guard frames.through(kept, kept.values, true, ta) is Some(got) else {
    raise Invalid("\{j.name}: its frames are singular")
  }
  let (dt, da) = mismatch(got, tb)
  if dt > CONFLICT_MM || da > CONFLICT_RAD {
    raise Invalid(
      "\{j.name}: the new origins and limits cannot hold the parts in place (\{gap_words(dt, da)})",
    )
  }
  kept
}

///|
/// How far a part would be left from where it is, each against its limit, with the decimals it
/// takes to tell a refused gap from its limit (`keep_in_place_gap`).
fn gap_words(dt : Double, da : Double) -> String {
  let small = (x : Double, limit : Double) => {
    if x == 0.0 {
      return "0"
    }
    let mut out = ""
    for p in 2..<18 {
      out = show_exponent(x, p)
      let shown = @string.parse_double(out) catch { _ => x }
      if x <= limit || shown > limit {
        break
      }
    }
    out
  }
  let side = (gap : Double, limit : Double) => {
    if gap > limit {
      "over"
    } else {
      "within"
    }
  }
  let turn = if da == 0.0 { "0" } else { show_exponent(degrees(da), 2) }
  "off by \{small(dt, CONFLICT_MM)} mm, \{side(dt, CONFLICT_MM)} the 1e-4 mm limit, and by \{small(da, CONFLICT_RAD)} rad (\{turn}°), \{side(da, CONFLICT_RAD)} the 1e-6 rad limit"
}
