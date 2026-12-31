// A jog: an offset step across a flat panel, made as two folds. The first bends the panel along
// the jog line; the second bends the panel the first made back the other way, a straight wall
// further on, so the far side ends up parallel to where it was. `SurfaceSheet::add_jog` of
// `crates/doc/src/sheet_surface_jog.rs`.

///|
/// The face-to-same-face shift an offset asks for, what was added to it, and how the offset was
/// measured.
fn jog_shift(
  offset : Double,
  measure : String,
  t : Double,
) -> (Double, Double, String) raise SheetError {
  let (to_faces, name) = match measure {
    "outside" => (-t, "outside to outside")
    "inside" => (t, "inside to inside")
    "faces" => (0.0, "face to the same face")
    o => raise Refused("unknown jog measure `\{o}` (outside, inside or faces)")
  }
  (offset + to_faces, to_faces, name)
}

///|
/// The smallest face-to-same-face shift of a jog with bends of `angle` and inside `radius` in a
/// sheet `t` thick: the one whose straight wall has no length.
fn min_shift(angle : Double, radius : Double, t : Double) -> Double {
  (2.0 * radius + t) * (1.0 - @det.cos(angle))
}

///|
/// The sheet stepped across the line from `a` to `b` on a face of one of its flat panels: one side
/// stays put, and the other bends by `angle` (radians) at `radius` or the rule's, runs straight for
/// a wall and bends back. `offset` is how far it steps, measured between the outer faces
/// (`outside`), the inner ones (`inside`) or a face and the same face (`faces`). `position`: where
/// the line lies in the two bends and the wall, `start`, `middle` or `end`. `flip` steps toward the
/// material. `stays`: the side that stays, where the design says; else the one `fixed` lies on, or
/// the one with more of the sheet. `pockets`: what is cut into the panels and not through them; the
/// panel each is on afterwards comes back.
pub fn Sheet::jog(
  self : Sheet,
  a : @values.Vec3,
  b : @values.Vec3,
  offset~ : Double,
  measure~ : String,
  angle~ : Double,
  radius? : Double,
  position~ : String,
  flip~ : Bool = false,
  fixed? : @values.Vec3,
  stays? : FoldSide,
  pockets~ : Array[Footprint] = [],
  feature~ : String,
) -> (Made, Array[Int32]) raise SheetError {
  self.refuse_wound()
  guard !self.unfolded else {
    raise Refused("refold the sheet before jogging it")
  }
  let radius = radius.unwrap_or(self.rule.bend_radius)
  guard angle.is_finite() &&
    radius.is_finite() &&
    a.is_finite() &&
    b.is_finite() else {
    raise Broken("a jog's length that is no number")
  }
  let line = self.fold_setup(a, b, angle, radius, flip)
  let notes = self.side_notes(line, fixed, stays, false)
  let stays = match stays {
    Some(s) => s
    None => self.fold_side_of(line, "start", fixed, false, pockets)
  }
  guard angle > 1.0e-6 && angle <= PI - 1.0e-6 else {
    raise Refused("the fold angle must be between 0 and 180°")
  }
  guard radius >= 0.0 else {
    raise Refused("the bend radius must not be negative")
  }
  guard offset.is_finite() && offset >= 0.0 else {
    raise Refused("the jog offset must be a number that is not negative")
  }
  let t = self.rule.thickness
  let (h, to_faces, name) = jog_shift(offset, measure, t)
  let min_h = min_shift(angle, radius, t)
  let wall = (h - min_h) / @det.sin(angle)
  guard wall > 1.0e-3 else {
    let degrees = decimals(angle * 57.29577951308232, 1)
    raise Refused(
      "the offset is too small for two bends of radius \{decimals(radius, 3)} mm at \{degrees}°: measured \{name} it must be more than \{decimals(min_h - to_faces, 3)} mm (it is \{decimals(offset, 3)} mm)",
    )
  }
  let ba = angle * (radius + self.rule.k_factor * t)
  let span = 2.0 * ba + wall
  let back = match position {
    "start" => 0.0
    "middle" | "center" | "centre" => span / 2.0
    "end" => span
    o => raise Refused("unknown jog position `\{o}` (start, middle or end)")
  }
  let f = self.fold_setup(a, b, angle, radius, flip)
  let n = if stays is Left { f.across } else { -f.across }
  let nw = placed_way(f.place(), n)
  // The first bend: its zone starts `back` short of the line, toward the side that stays. The
  // shifted line runs the same way, so the same side of it stays.
  let joints = self.joints.length()
  let (first, on) = self.folded(
    a - nw.scale(back),
    b - nw.scale(back),
    angle,
    radius,
    flip,
    stays,
    pockets,
    feature,
  )
  guard first.joints.length() == joints + 1 else {
    raise Refused(
      "not supported yet: a jog whose first bend splits the sheet into separate tabs",
    )
  }
  // The second bends the wall the first made back the other way, `wall` past the first's zone, on
  // the wall's own chart (the panel's, cut), with the wall's side staying.
  guard first.joints.get(joints) is Some({ b: from, kind: Bent(bend), .. }) else {
    raise Broken("jog")
  }
  let at_wall = at(first.places(), from.panel)
  // Across the bend into the wall: an anchor's `b` panel lies on the right of its line.
  let into = -from.dir.left()
  let start = from.origin + into.scale(wall)
  let a2 = placed(at_wall, start, 0.0)
  let b2 = placed(at_wall, start + from.dir.scale(bend.length), 0.0)
  let keep = placed(at_wall, from.origin + into.scale(wall / 2.0), 0.0)
  let moved = pockets.mapi((k, p) => {
    ..p,
    panel: on.get(k).unwrap_or(p.panel),
  })
  let f = first.fold_setup(a2, b2, angle, radius, !flip)
  let wall_stays = first.fold_side_of(f, "start", Some(keep), false, moved)
  let (second, on) = first.folded(
    a2,
    b2,
    angle,
    radius,
    !flip,
    wall_stays,
    moved,
    feature,
  )
  guard second.joints.length() == joints + 2 else {
    raise Refused(
      "not supported yet: a jog whose second bend splits the sheet into separate tabs",
    )
  }
  (second.built(feature, notes), on)
}

///|
/// The sheet folded along a line at the start of its bend, not built yet.
fn Sheet::folded(
  self : Sheet,
  a : @values.Vec3,
  b : @values.Vec3,
  angle : Double,
  radius : Double,
  flip : Bool,
  stays : FoldSide,
  pockets : Array[Footprint],
  feature : String,
) -> (Sheet, Array[Int32]) raise SheetError {
  let f = self.fold_setup(a, b, angle, radius, flip)
  let n = if stays is Left { f.across } else { -f.across }
  match self.plan_fold(f, n, "start", pockets) {
    Good(plan) => self.apply_fold(f, plan, feature, pockets)
    Cannot(why) | Bad(why) => raise Refused(why)
  }
}
