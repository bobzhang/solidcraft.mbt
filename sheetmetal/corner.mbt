// Where two bends meet at a corner of a panel, their flanges mitred: `close_corners_on` of
// crates/doc/src/sheet_surface_features.rs.

///|
/// The least sine of the angle a mitre may make with a flange's bend, 15 degrees.
const MITRE_MIN_SIN : Double = 0.25881904510252074

///|
pub const OUTSIDE_BEND_OPEN : String = "are left open: closed, the flanges would overlap in the flat pattern"

///|
const OUTSIDE_BEND_UNCUT : String = "not supported yet: flanges on the outside of a bend that can't end at it (a flange shorter than the bend's setback, or a side at the corner that is not straight); they would overlap in the flat pattern"

///|
fn Sheet::ripped(self : Sheet, i : Int32, k : Int32) -> Bool {
  i != k &&
  self.joints.any(j => {
    j.kind is Ripped(_) &&
    ((j.a.panel == i && j.b.panel == k) || (j.a.panel == k && j.b.panel == i))
  })
}

///|
/// The bend anchored at its sharps that joins panels `i` and `k`.
fn Sheet::bridge(self : Sheet, i : Int32, k : Int32) -> Int32? {
  if i == k {
    return None
  }
  self.joints.search_by(j => {
    j.kind is Bent({ datum: Sharp, .. }) &&
    ((j.a.panel == i && j.b.panel == k) || (j.a.panel == k && j.b.panel == i))
  })
}

///|
/// Whether a bend other than `skip`'s stands on panel `w` across the line through `p` along
/// `along`, near `p`.
fn Sheet::held_at(
  self : Sheet,
  w : Int32,
  p : @values.Vec2,
  along : @values.Vec2,
  skip : (Int32, Int32),
  reach : Double,
) -> Bool {
  for m, j in self.joints {
    guard j.kind is Bent(bend) && m != skip.0 && m != skip.1 else { continue }
    for an in [j.a, j.b] {
      if an.panel == w &&
        an.dir.cross2(along).abs() > 0.1 &&
        from_stretch(p, an.origin, an.point(bend.length)) <= reach {
        return true
      }
    }
  }
  false
}

///|
/// Moves a bend's edge end `end` (0 or its length) to `to`, along its anchors.
fn Sheet::to_corner(
  self : Sheet,
  j : Int32,
  to : Double,
  end : Double,
) -> Unit raise SheetError {
  guard self.bend(j) is Some((joint, bend)) else {
    raise Broken("a corner of no bend")
  }
  let (a, b, length) = if end == 0.0 {
    (
      { ..joint.a, origin: joint.a.point(to), },
      { ..joint.b, origin: joint.b.point(to), },
      bend.length - to,
    )
  } else {
    (joint.a, joint.b, to)
  }
  let bend = { ..bend, length, near: (0.0, length), far: (0.0, length), }
  put(self.joints, j, { a, b, kind: Bent(bend), })
}

///|
/// The points where two lines in space come nearest each other.
fn nearest_points(
  p : @values.Vec3,
  u : @values.Vec3,
  q : @values.Vec3,
  w : @values.Vec3,
) -> (@values.Vec3, @values.Vec3)? {
  let r = p - q
  let (a, b, c) = (u.dot(u), u.dot(w), w.dot(w))
  let (d, e) = (u.dot(r), w.dot(r))
  let den = a * c - b * b
  guard den > 1.0e-12 * a * c else { return None }
  Some((p + u.scale((b * e - c * d) / den), q + w.scale((a * e - b * d) / den)))
}

///|
/// Closes the corners bend `j` makes with the bends made before it. The corners it leaves open,
/// on the outside of a bend, come back. The sheet is changed in place. `open_in`: the joints a
/// converted body has, of which only the corners it left open are closed. `gap`: the rule's when
/// none is given.
fn Sheet::close_corners(
  self : Sheet,
  j : Int32,
  open_in? : Array[Joint],
  gap? : Double,
) -> Array[@values.Vec3] raise SheetError {
  let rule = self.rule
  let t = rule.thickness
  let gap = gap.unwrap_or(rule.gap)
  let places = self.places()
  let reach_of = (b : Bend) => (b.radius + t) * @det.tan(b.angle / 2.0)
  let hem = (b : Bend) => b.datum is AtTangents && b.angle >= PI - 1.0e-9
  let open = []
  let butt = (j : Int32, far : Bool) => self.kept_ends.contains((j, far))
  for k in 0..<j {
    guard self.bend(j) is Some((nj, nb)) else { return open }
    guard self.bend(k) is Some((oj, ob)) else { continue }
    let (on_p, on_f) = (nj.a, nj.b)
    let p = on_p.panel
    let hems = hem(nb) && hem(ob)
    if (!(ob.datum is Sharp) && !hems) || hem(nb) != hem(ob) {
      continue
    }
    let (on_q, on_w, side_q) = if oj.a.panel == p {
      (oj.a, oj.b, 1.0)
    } else if oj.b.panel == p {
      (oj.b, oj.a, -1.0)
    } else if self.ripped(p, oj.a.panel) ||
      self.bridge(p, oj.a.panel) is Some(_) {
      (oj.a, oj.b, 1.0)
    } else if self.bridge(p, oj.b.panel) is Some(_) {
      (oj.b, oj.a, -1.0)
    } else {
      continue
    }
    let across = on_q.panel != p
    let (w, f) = (on_w.panel, on_f.panel)
    if self.ripped(f, w) {
      continue
    }
    let bridged = if across && !self.ripped(p, on_q.panel) {
      self.bridge(p, on_q.panel)
    } else {
      None
    }
    let (pf, pw) = (at(places, f), at(places, w))
    let (c1, c2) = if across {
      let (pp, pq) = (at(places, p), at(places, on_q.panel))
      guard nearest_points(
          placed(pp, on_p.origin, 0.0),
          placed_way(pp, on_p.dir),
          placed(pq, on_q.origin, 0.0),
          placed_way(pq, on_q.dir),
        )
        is Some((m1, m2)) else {
        continue
      }
      if m1.dist(m2) > t * 4.0 {
        continue
      }
      let chart = (place : @geom.Rigid3, m : @values.Vec3) => {
        let q = place.inverse().point(m)
        v2(q.x, q.y)
      }
      (chart(pp, m1), chart(pq, m2))
    } else {
      guard cross_lines(on_p.origin, on_p.dir, on_q.origin, on_q.dir) is Some(c) else {
        continue
      }
      (c, c)
    }
    let s1 = (c1 - on_p.origin).dot2(on_p.dir)
    let s2 = (c2 - on_q.origin).dot2(on_q.dir)
    let nearer = (s : Double, len : Double) => {
      if s < len / 2.0 {
        0.0
      } else {
        len
      }
    }
    let e1 = nearer(s1, nb.length)
    let e2 = nearer(s2, ob.length)
    let reach = if hems { t } else { reach_of(nb) + reach_of(ob) + t }
    if (s1 - e1).abs() > reach || (s2 - e2).abs() > reach {
      continue
    }
    if butt(j, e1 != 0.0) || butt(k, e2 != 0.0) {
      continue
    }
    let into1 = if e1 == 0.0 { on_p.dir } else { -on_p.dir }
    let into2 = if e2 == 0.0 { on_q.dir } else { -on_q.dir }
    if !across &&
      !(into2.dot2(on_p.dir.left()) > 1.0e-9 &&
      into1.dot2(on_q.dir.left().scale(side_q)) > 1.0e-9) {
      continue
    }
    let at_f = on_f.point(s1)
    let at_w = on_w.point(s2)
    if !across &&
      (
        self.held_at(w, at_w, on_w.dir, (j, k), reach) ||
        self.held_at(f, at_f, on_f.dir, (j, k), reach)
      ) {
      continue
    }
    if open_in is Some(own) &&
      (
        meets_joint(own, f, at_f, (j, k), reach) ||
        meets_joint(own, w, at_w, (j, k), reach)
      ) {
      continue
    }
    let bridged = match bridged {
      Some(m) => {
        guard self.bend(m) is Some((mj, mb)) else { continue }
        let on = if mj.a.panel == p { mj.a } else { mj.b }
        let along = (c1 - on.origin).dot2(on.dir)
        let end = nearer(along, mb.length)
        if (along - end).abs() > reach {
          continue
        }
        Some((m, along, end))
      }
      None => None
    }
    // the line the two flanges' planes meet along
    let line = match pf.z.cross(pw.z).normalized() {
      Some(line) => line
      None => {
        let near = if hems { t } else { t * 0.5 }
        if !(pf.z.dot(pw.z) > 0.0 &&
          (pw.shift - pf.shift).dot(pf.z).abs() < near) {
          continue
        }
        let away = (place : @geom.Rigid3, an : Anchor, end : Double) => {
          placed_way(place, if end == 0.0 { an.dir } else { -an.dir })
        }
        guard (away(pf, on_f, e1) + away(pw, on_w, e2)).normalized()
          is Some(half) else {
          continue
        }
        half
      }
    }
    let flat = (place : @geom.Rigid3, v : @values.Vec3) => {
      v2(v.dot(place.x), v.dot(place.y))
    }
    let line = if flat(pf, line).dot2(-on_f.dir.left()) < 0.0 {
      -line
    } else {
      line
    }
    let side_w = -side_q
    let (mf, mw) = (flat(pf, line), flat(pw, line))
    if !(mw.dot2(on_w.dir.left().scale(side_w)) > 1.0e-9) {
      continue
    }
    let lean = (m : @values.Vec2, an : Anchor) => {
      match m.unit2() {
        Some(m) => m.cross2(an.dir).abs() < MITRE_MIN_SIN
        None => true
      }
    }
    if lean(mf, on_f) || lean(mw, on_w) {
      continue
    }
    let parts = (m : @values.Vec2, an : Anchor, e : Double) => {
      m.dot2(if e == 0.0 { an.dir } else { -an.dir }) < -1.0e-6
    }
    let rf = at(self.panels, f).region
    let rw = at(self.panels, w).region
    if bridged is Some((m, _, _)) && open_in is None && parts(mf, on_f, e1) {
      guard self.bend(m) is Some((_, mb)) else { continue }
      let back = reach_of(mb)
      let cut = (e : Double, len : Double) => {
        if e == 0.0 {
          back
        } else {
          len - back
        }
      }
      let (sf, sw) = (cut(e1, nb.length), cut(e2, ob.length))
      guard sf > 1.0e-9 &&
        sf < nb.length - 1.0e-9 &&
        sw > 1.0e-9 &&
        sw < ob.length - 1.0e-9 &&
        to_line(rf, on_f, -1.0, e1, sf, -on_f.dir.left(), t) is Some(x) &&
        to_line(rw, on_w, side_w, e2, sw, on_w.dir.left().scale(side_w), t)
        is Some(y) else {
        raise Refused(OUTSIDE_BEND_UNCUT)
      }
      self.set_region(f, x.region)
      self.set_region(w, y.region)
      self.to_corner(j, sf, e1)
      self.to_corner(k, sw, e2)
      open.push(placed(at(places, p), c1, 0.0))
      continue
    }
    let (rf, rw) = if open_in is None {
      (rf, rw)
    } else {
      (fill_bites(rf, at_f, reach), fill_bites(rw, at_w, reach))
    }
    let band = if !across &&
      side_q < 0.0 &&
      open_in is None &&
      (parts(mf, on_f, e1) || parts(mw, on_w, e2)) {
      0.0
    } else {
      t
    }
    guard to_line(rf, on_f, -1.0, e1, s1, mf, band) is Some(moved_f) &&
      to_line(rw, on_w, side_w, e2, s2, mw, band) is Some(moved_w) else {
      continue
    }
    let h = fmin(moved_f.rise, moved_w.rise)
    if !(h > 1.0e-9) {
      continue
    }
    // the rip runs with the new flange's material on its left
    let up = mf.left().dot2(if e1 == 0.0 { on_f.dir } else { -on_f.dir }) > 0.0
    let way = if up { line } else { -line }
    let ends = (x : @values.Vec2, m : @values.Vec2) => {
      let y = x + m.scale(h)
      if up {
        (x, y)
      } else {
        (y, x)
      }
    }
    let y = pf.z
    let into_w = (-pw.z).cross(way)
    let turn = @det.atan2(into_w.dot(y), into_w.dot(way.cross(y)))
    let (cut_f, cut_w) = mitre_cuts(turn~, thickness=t, gap~)
    let inward = (m : @values.Vec2, an : Anchor, end : Double) => {
      let along = if end == 0.0 { an.dir } else { -an.dir }
      (along - m.scale(along.dot2(m))).unit2()
    }
    let step_back = (
      moved : MovedSide,
      m : @values.Vec2,
      into : @values.Vec2?,
      cut : Double,
    ) => {
      guard into is Some(into) && moved.rise > h + 1.0e-9 && cut > 1.0e-12 else {
        return moved.region
      }
      set_back_past(moved, m, h + moved.base_ext, into, cut).unwrap_or(
        moved.region,
      )
    }
    self.set_region(f, step_back(moved_f, mf, inward(mf, on_f, e1), cut_f))
    self.set_region(w, step_back(moved_w, mw, inward(mw, on_w, e2), cut_w))
    if open_in is Some(_) {
      self.set_region(p, fill_bites(at(self.panels, p).region, c1, reach))
    }
    self.to_corner(j, s1, e1)
    self.to_corner(k, s2, e2)
    if bridged is Some((m, along, end)) {
      self.to_corner(m, along, end)
    }
    let ef = ends(at_f, mf)
    let ew = ends(at_w, mw)
    self.joints.push({
      a: { panel: f, origin: ef.0, dir: (ef.1 - ef.0).scale(1.0 / h), },
      b: { panel: w, origin: ew.0, dir: (ew.1 - ew.0).scale(1.0 / h), },
      kind: Ripped({
        a: ef,
        b: ew,
        turn,
        lap: Mitre(gap),
        role: None,
        bowed: None,
      }),
    })
  }
  open
}
