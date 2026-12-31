// Convert to Sheet Metal and Recognize: a body's flat faces as the panels of a sheet, bent where
// the user picks an edge or the body is modelled with a round corner, cut open at every other
// sharp edge. Ported from `read_surfaces`, `to_sharp` and `close_body_corners` of
// crates/doc/src/sheet_surface_convert.rs and `rip_gap_limit` of
// crates/feature-sheet-metal/src/flat/meet.rs. Rolls, engravings, recesses and steps
// aren't covered.

///|
/// Which faces of a body become the sheet.
pub(all) enum Faces {
  /// Every face but these.
  AllBut(Array[@values.Vec3])
  /// These, and every face a bend joins to them.
  Picked(Array[@values.Vec3])
  /// One side of a body that is sheet metal already: the side of the face given, else the larger.
  OneSide(face~ : @values.Vec3?, skip~ : Array[@values.Vec3])
}

///|
/// The inside radius, in thicknesses, from which a cylinder between two planes is a roll.
const ROLL_FROM : Double = 5.011872336272722

///|
/// A bend modelled with its radius: the cylinder's faces, and its two planes with the edges they
/// meet it along and how far each runs on past them to the sharp.
priv struct Modelled {
  rolls : Array[Int32]
  sides : ((Int32, Array[Int32], Double), (Int32, Array[Int32], Double))
  sharp : (@values.Vec3, @values.Vec3)
  /// The inside radius.
  inside : Double
  center : @values.Vec3
  /// Whether its material lies inside the cylinder, where it is a roll: `sharp` is on its axis
  /// then, and no edge of its planes runs on.
  roll : Bool?
}

///|
/// Takes in another piece of the same bend, which cut-outs across it parted.
fn Modelled::join(self : Modelled, piece : Modelled) -> Modelled {
  guard (self.sharp.1 - self.sharp.0).normalized() is Some(d) else {
    return self
  }
  let o = self.sharp.0
  let mut lo = self.sharp.0
  let mut hi = self.sharp.0
  for p in [self.sharp.1, piece.sharp.0, piece.sharp.1] {
    if (p - o).dot(d) < (lo - o).dot(d) {
      lo = p
    }
    if (p - o).dot(d) >= (hi - o).dot(d) {
      hi = p
    }
  }
  let ((a, ea, sa), (b, eb, sb)) = self.sides
  {
    ..self,
    rolls: self.rolls + piece.rolls,
    sharp: (lo, hi),
    sides: ((a, ea + piece.sides.0.1, sa), (b, eb + piece.sides.1.1, sb)),
  }
}

///|
/// What reading a body's sheet found, before it is laid out.
priv struct Reader {
  skins : Skins
  /// Recognizing: each face's other side.
  behind : Array[(Double, Int32)?]
  /// Recognizing: the sheet's own thickness.
  sheet : Double?
  /// Recognizing: what each face's inner loops open onto short of its other side.
  openings : Array[Array[Opening]]
}

///|
/// Whether `g` stands the sheet's thickness in front of the face behind it.
fn Reader::thick(self : Reader, g : Int32) -> Bool raise SheetError {
  match (self.sheet, at(self.behind, g)) {
    (Some(d), Some((e, _))) => (e - d).abs() <= self.skins.tol * 10.0
    _ => false
  }
}

///|
fn Reader::touch(self : Reader, g : Int32, h : Int32) -> Bool raise SheetError {
  at(self.skins.beside, g).any(x => x.1 == h)
}

///|
/// Whether `g`, met from face `f`, is a rim of it: a face of the thickness.
fn Reader::rim(self : Reader, f : Int32, g : Int32) -> Bool raise SheetError {
  guard at(self.behind, f) is Some((_, h)) else { return false }
  self.touch(g, h) &&
  (
    !self.thick(g) ||
    (at(self.behind, g) is Some((_, inside)) && self.touch(f, inside))
  )
}

///|
/// The side a walk from face `from` reaches.
fn Reader::walk(self : Reader, from : Int32) -> Array[Bool] raise SheetError {
  let n = self.skins.skins.length()
  let rims : Array[Bool] = Array::make(n, false)
  for _ in 0..<=n {
    let side : Array[Bool] = Array::make(n, false)
    put(side, from, true)
    let queue = [from]
    let mut head = 0
    while head < queue.length() {
      let f = at(queue, head)
      head += 1
      for x in at(self.skins.beside, f) {
        let (e, g) = x
        if g == f || at(side, g) {
          continue
        }
        let crosses = if self.sheet is None {
          true
        } else {
          let both = (at(self.skins.skins, f), at(self.skins.skins, g))
          !self.rim(f, g) &&
          !at(self.openings, f).any(o => o.own.contains(g)) &&
          !(at(self.behind, g) is Some((_, h)) && at(side, h)) &&
          !at(rims, g) &&
          (match both {
            (Plain(_), Plain(_)) => true
            (Plain(_) | Round(_), Plain(_) | Round(_)) =>
              self.skins.smooth(e, f, g)
            _ => false
          })
        }
        if crosses {
          put(side, g, true)
          queue.push(g)
        }
      }
    }
    if self.sheet is None {
      return side
    }
    let more = []
    for g in 0..<n {
      if g != from && at(side, g) {
        for k in 0..<n {
          if k != g &&
            at(side, k) &&
            self.thick(k) &&
            self.touch(k, g) &&
            self.rim(k, g) {
            more.push(g)
            break
          }
        }
      }
    }
    if more.is_empty() {
      return side
    }
    for g in more {
      put(rims, g, true)
    }
  }
  raise Broken("a sheet's side that never settles")
}

///|
/// No material stands on a face of the sheet but its own walls: `opening`.
fn Reader::check_openings(self : Reader, f : Int32) -> Unit raise SheetError {
  let s = self.skins
  guard at(s.skins, f) is Plain(own) else { return }
  let near = s.tol * 10.0
  let outer = own.region.outer
  for l in at(s.body.faces, f).loops {
    guard l is Edges(edges~) && edges.get(0) is Some(u) else { continue }
    let m = own.place.inverse().point(at(s.rims, u.edge).point(0.5))
    if outer.segs.any(g => on_edge(g, v2(m.x, m.y), s.tol * 100.0)) {
      continue
    }
    let seen = [f]
    let walls = []
    let levels = []
    let queue = []
    for u in edges {
      if at(s.pairs, u.edge) is Some((x, y)) {
        queue.push(if x == f { y } else { x })
      }
    }
    let mut head = 0
    while head < queue.length() {
      let g = at(queue, head)
      head += 1
      if seen.contains(g) {
        continue
      }
      seen.push(g)
      match s.level(f, g) {
        Some((depth, same)) => levels.push((g, depth, same))
        None => {
          walls.push(g)
          for x in at(s.beside, g) {
            queue.push(x.1)
          }
        }
      }
    }
    // Walls bent up from the face, as a collar's or a tongue's, are the sheet's own.
    let stands = levels.filter(x => x.1 < -near)
    if !stands.is_empty() {
      let mut own_walls = at(self.behind, f) is Some(_)
      let thick = []
      for w in walls {
        if self.thick(w) {
          thick.push(w)
        }
      }
      for x in stands {
        let mut any = false
        for w in thick {
          any = any || self.rim(w, x.0)
        }
        own_walls = own_walls && any
      }
      if at(self.behind, f) is Some((_, h)) {
        let mut any = false
        for w in thick {
          if at(self.behind, w) is Some((_, inside)) {
            any = any || inside == h || self.touch(inside, h)
          }
        }
        own_walls = own_walls && any
      }
      let floor = (g : Int32) => {
        g == f || (s.level(f, g) is Some((depth, true)) && depth > -near)
      }
      let on_floor = (g : Int32) => {
        for x in at(s.beside, g) {
          if floor(x.1) {
            return true
          }
        }
        false
      }
      for w in thick {
        if at(self.behind, w) is Some((_, inside)) &&
          on_floor(w) &&
          on_floor(inside) {
          own_walls = false
        }
      }
      if !own_walls {
        raise Refused(
          "the face at \{spot(s.point_of(f))} is raised at \{spot(s.point_of(at(stands, 0).0))}: not a plate of even thickness",
        )
      }
    }
  }
}

///|
/// Whether these faces are a round pocket, stud or hole alone, its floor or top with it, or one with
/// another round wall running into it.
fn Skins::round_part(
  self : Skins,
  faces : Array[Int32],
) -> Bool raise SheetError {
  let near = self.tol * 10.0
  let mut wall : Barrel? = None
  let mut first = -1
  let mut stepped = false
  let mut alone = true
  for f in faces {
    guard at(self.skins, f) is Round(o) else { continue }
    guard wall is Some(c) else {
      wall = Some(o)
      first = f
      continue
    }
    let same = o.axis.cross(c.axis).len() <= 1.0e-6 &&
      (o.origin - c.origin).cross(c.axis).len() <= near &&
      (o.radius - c.radius).abs() <= near
    alone = alone && same
    stepped = stepped || (!same && at(self.beside, f).any(x => x.1 == first))
  }
  guard wall is Some(c) else { return false }
  for f in faces {
    alone = alone &&
      (match at(self.skins, f) {
        Round(_) => true
        Plain(p) => p.place.z.cross(c.axis).len() <= 1.0e-6
        _ => false
      })
  }
  alone || stepped
}

///|
/// Every face of the body is one of the sheet's: on the side `front`, behind it, or a rim between
/// the two, or of what is sunk into either. Another, as of a boss, isn't covered on a flat wall. On
/// a roll's edge it is passed over, as in SolidCraft: what is left in the sheet of each is returned.
fn Reader::check_whole(
  self : Reader,
  front : Array[Bool],
) -> Array[String] raise SheetError {
  let uneven : Array[Bool] = Array::make(self.skins.skins.length(), false)
  let s = self.skins
  let n = s.skins.length()
  let near = s.tol * 10.0
  let back : Array[Bool] = Array::make(n, false)
  for f in 0..<n {
    if at(front, f) && at(self.behind, f) is Some((_, h)) {
      put(back, h, true)
    }
  }
  let sunk : Array[Bool] = Array::make(n, false)
  for f in 0..<n {
    // What goes on down from a recess ends in the other face, or in one of its own.
    if at(front, f) || at(back, f) {
      for o in at(self.openings, f) {
        for g in o.own {
          put(sunk, g, true)
        }
      }
    }
  }
  for g in 0..<n {
    if at(front, g) || at(back, g) || at(sunk, g) {
      continue
    }
    let beside = at(s.beside, g)
    let mut own = (false, false)
    for x in beside {
      let sunk = at(sunk, x.1)
      own = (own.0 || sunk || at(front, x.1), own.1 || sunk || at(back, x.1))
    }
    if own is (true, true) {
      continue
    }
    let mut level = false
    for f in 0..<n {
      guard at(front, f) else { continue }
      level = level ||
        (match (s.level(f, g), self.sheet) {
          (Some((depth, true)), _) => depth.abs() <= near
          (Some((depth, false)), Some(t)) => (depth - t).abs() <= near
          _ => false
        })
    }
    if !level {
      put(uneven, g, true)
    }
  }
  let out = []
  let seen : Array[Bool] = Array::make(n, false)
  for g in 0..<n {
    guard at(uneven, g) && !at(seen, g) else { continue }
    // The floor or the top, and the walls round it.
    let part = [g]
    put(seen, g, true)
    let mut open = false
    let mut beside = false
    let mut rolled = false
    let on : Set[Int32] = Set([])
    let mut i = 0
    while i < part.length() {
      for x in at(s.beside, at(part, i)) {
        let h = x.1
        if at(front, h) || at(back, h) {
          beside = true
          on.insert(h)
          rolled = rolled || at(s.skins, h) is (Round(_) | Taper(_))
          open = open || at(front, h)
        } else if !at(seen, h) {
          put(seen, h, true)
          part.push(h)
        }
      }
      i += 1
    }
    if beside && !rolled {
      raise NotCovered(
        "recognising sheet metal with a part that is no even sheet at \{spot(s.point_of(g))}",
      )
    }
    // Its rim one closed edge within a roll: SolidCraft fails to outline what is left of that, but
    // where the sheet goes on behind it on a cone; and it can't sew what two that meet leave.
    if on.to_array() is [f, .. more] &&
      more
      .iter()
      .all(h => {
        (at(self.behind, f) is Some((_, o)) && o == h) ||
        (at(self.behind, h) is Some((_, o)) && o == f)
      }) &&
      (at(s.skins, f) is Round(_) || open) &&
      s.round_part(part) {
      raise Refused(
        "the part at \{spot(s.point_of(g))} is no even sheet, and SolidCraft can't read a round one within a roll either. Make it after this step",
      )
    }
    out.push(
      if open {
        "the part at \{spot(s.point_of(g))} is no even sheet: the sheet is cut away there all through, as in SolidCraft. To keep what is made there, make it after this step"
      } else {
        "the part at \{spot(s.point_of(g))} is no even sheet: the sheet goes on there without it, as in SolidCraft. To keep it, make it after this step"
      },
    )
  }
  out
}

///|
/// `r` run on past its edge from `a` to `z` by `by`, out to a modelled bend's sharp: `to_sharp`.
fn to_sharp(
  r : @values.Region2,
  a : @values.Vec2,
  z : @values.Vec2,
  by : Double,
  tol : Double,
) -> @values.Region2 raise SheetError {
  let near = tol * 100.0
  let along = (s : @values.Seg2, x : @values.Vec2) => {
    guard s is Line(a=p, b=q) && (q - p).unit2() is Some(d) else { return None }
    let u = (x - p).dot2(d)
    if x.dist2(p + d.scale(u)) <= near && u >= -near && u <= p.dist2(q) + near {
      Some(u)
    } else {
      None
    }
  }
  let mut found : (Array[@values.Seg2], Int32, Double, Double)? = None
  for l in r.loops() {
    for k, s in l.segs {
      if found is None && along(s, a) is Some(ua) && along(s, z) is Some(uz) {
        found = Some((l.segs, k, ua, uz))
      }
    }
  }
  guard found is Some((segs, k, ua, uz)) else {
    raise Refused(
      "meets a modelled bend along an edge that is not on a line of its outline or of a hole",
    )
  }
  let n = segs.length()
  let (p, q) = if ua <= uz { (a, z) } else { (z, a) }
  guard (q - p).unit2() is Some(d) else {
    raise Refused("meets a modelled bend along an edge with no length")
  }
  let extent = fmax(size_of(r), 1.0e-9)
  let out = if r.holds(p.lerp2(q, 0.5) + d.left().scale(extent * 1.0e-4)) {
    -d.left()
  } else {
    d.left()
  }
  let line = at(segs, k)
  let p_end = p.dist2(line.start()) <= near
  let q_end = q.dist2(line.end()) <= near
  let carried = (
    s : @values.Seg2,
    at_ : @values.Vec2,
    from : @values.Vec2,
    ends : Bool,
  ) => {
    if ends &&
      s is Line(..) &&
      (at_ - from).unit2() is Some(w) &&
      w.dot2(out) > 1.0e-6 &&
      w.cross2(d).abs() > 1.0e-6 {
      at_ + w.scale(by / w.dot2(out))
    } else {
      at_ + out.scale(by)
    }
  }
  let before = at(segs, (k + n - 1) % n)
  let after = at(segs, (k + 1) % n)
  let p_out = carried(before, p, before.start(), p_end)
  let q_out = carried(after, q, after.end(), q_end)
  let band = polygon([p, q, q_out, p_out])
  match combine([r], [{ ..band, outer: band.outer.ccw(), }], true) {
    [one] => one
    _ => raise Refused("run on to a modelled bend's sharp is not one piece")
  }
}

///|
/// The widest gap a rip that closes a corner can have without cutting either flange back past the
/// side it had before, how far a flange's end moves for each mm of it, and which panel's.
fn Sheet::gap_limit(
  before : Sheet,
  joint : Joint,
) -> (Double, Double, Int32, @values.Vec2)? raise SheetError {
  guard joint.kind is Ripped({ lap: Mitre(_), .. } as rip) else { return None }
  let t = before.rule.thickness
  let none = mitre_cuts(turn=rip.turn, thickness=t, gap=0.0)
  let one = mitre_cuts(turn=rip.turn, thickness=t, gap=1.0)
  let mut best : (Double, Double, Int32, @values.Vec2)? = None
  for
    x in [
      (joint.a.panel, rip.a, none.0, one.0 - none.0),
      (joint.b.panel, rip.b, none.1, one.1 - none.1),
    ] {
    let (panel, (start, end), base, slope) = x
    if !(slope > 1.0e-9) {
      continue
    }
    guard (end - start).unit2() is Some(way) else { return None }
    let outer = at(before.panels, panel).region.outer
    let toward = if (@profile.Loop2Geom::centroid(outer) - start).dot2(
        way.left(),
      ) <
      0.0 {
      -way.left()
    } else {
      way.left()
    }
    let mut reach = @double.infinity
    for s in outer.segs {
      guard s is Line(a~, ..) else { return None }
      reach = fmin(reach, (a - start).dot2(toward))
    }
    let limit = (reach - base) / slope
    guard limit > 0.0 && limit.is_finite() else { return None }
    if !(best is Some((l, _, _, _)) && l <= limit) {
      best = Some((limit, slope, panel, start))
    }
  }
  best
}

///|
/// `a` made the same as `b`.
fn Sheet::put_back(self : Sheet, was : Sheet) -> Unit {
  self.panels.clear()
  self.panels.append(was.panels)
  self.joints.clear()
  self.joints.append(was.joints)
}

///|
/// The corners bend `j` makes with the bends before it, closed where the body left them open: the
/// widest gap they could have, and the corners the rule's gap cuts back.
fn Sheet::close_body_corners(
  self : Sheet,
  j : Int32,
  own : Array[Joint],
  tol : Double,
) -> (Double?, Array[(Int32, @values.Vec2)]) raise SheetError {
  let gap = self.rule.gap
  let before = self.copy()
  ignore(self.close_corners(j, open_in=own))
  let limits = []
  for joint in self.joints.iter().drop(before.joints.length()).to_array() {
    if before.gap_limit(joint) is Some(l) {
      limits.push(l)
    }
  }
  let mut least : (Double, Double, Int32, @values.Vec2)? = None
  for l in limits {
    if !(least is Some(x) && x.0 <= l.0) {
      least = Some(l)
    }
  }
  guard least is Some((limit, slope, _, _)) else { return (None, []) }
  if gap != limit && (gap - limit).abs() * slope <= tol {
    self.put_back(before)
    ignore(self.close_corners(j, open_in=own, gap=limit))
    return (Some(limit), [])
  }
  let cut = []
  for l in limits {
    if gap > l.0 && (gap - l.0) * l.1 > tol {
      cut.push((l.2, l.3))
    }
  }
  (Some(limit), cut)
}

///|
/// The faces of `body` as a sheet of the rule's: every face a panel, bent at the edges and round
/// corners picked and at the body's own round corners, cut open at every other edge between two.
/// `names` are those of the body's faces; `outward` puts the material outside them. A pick of
/// `known` is that of the face beside it, wherever its point is now.
pub fn from_faces(
  rule : Rule,
  body : @brep.Brep,
  names : Array[String],
  faces : Faces,
  bends~ : Array[@values.Vec3] = [],
  outward~ : Bool = false,
  known~ : Array[(@values.Vec3, Int32)] = [],
  feature~ : String,
) -> Made raise SheetError {
  rule.check()
  let recognizing = faces is OneSide(..)
  let s = Skins::of(body, outward && !recognizing)
  let n = s.skins.length()
  let t = rule.thickness
  let tol = s.tol
  if recognizing {
    for i, x in s.skins {
      // A cone may be a countersink.
      if x is Unread(why) &&
        !(at(s.body.faces, i).surface is @brep.Surface::Cone(..)) {
        raise NotCovered(
          "recognising sheet metal with \{why} at \{spot(s.point_of(i))}",
        )
      }
    }
  }
  let face_at = (p : @values.Vec3, what : String) => {
    for x in known {
      if x.0 == p && x.1 >= 0 && x.1 < n {
        return x.1
      }
    }
    match s.face_at(p) {
      Some(f) => {
        s.off_edges(f, p)
        f
      }
      None => {
        if s.skins.any(x => x is (Unread(_) | Bad(_))) {
          raise SheetError::NotCovered("a pick beside a face it can't read")
        }
        raise SheetError::Refused(
          "no face of the body at the \{what} point \{spot(p)}",
        )
      }
    }
  }
  let on_edge = (p : @values.Vec3, e : Int32) => {
    let rim = at(s.rims, e)
    rim.known && rim.distance(p) <= s.near
  }
  let edges_at = (p : @values.Vec3) => {
    let out = []
    for e in 0..<s.rims.length() {
      if on_edge(p, e) {
        out.push(e)
      }
    }
    out
  }
  let is_roll = (g : Int32) => at(s.skins, g) is (Round(_) | Taper(_))
  // A bend picked off every edge is one modelled with its radius, picked on its roll.
  let mut rolled : Array[Int32] = []
  let add = (list : Array[Int32], x : Int32) => {
    if !list.contains(x) {
      list.push(x)
    }
  }
  for p in bends {
    if !edges_at(p).is_empty() {
      continue
    }
    if s.rims.any(r => !r.known) {
      raise NotCovered("a bend picked on a body with free curves")
    }
    match s.face_at(p) {
      Some(g) if is_roll(g) => add(rolled, g)
      Some(_) =>
        raise Refused(
          "the bend at \{spot(p)} is on a face, not an edge: pick the edge it bends at",
        )
      None => raise Refused("no edge of the body at the bend point \{spot(p)}")
    }
  }
  let skip = match faces {
    AllBut(points) => points
    OneSide(skip~, ..) => skip
    Picked(_) => []
  }
  let chosen : Array[Int32] = []
  if faces is Picked(points) {
    for p in points {
      chosen.push(face_at(p, "picked face"))
    }
  }
  let skipped = skip.map(p => face_at(p, "skipped face"))

  // Recognizing, the sheet's side.
  let behind = if recognizing { s.behinds() } else { Array::make(n, None) }
  let extent = (f : Int32) => {
    let ends = []
    for x in at(s.beside, f) {
      let r = at(s.rims, x.0)
      let steps = if r.round is None { 1 } else { 32 }
      for k in 0..<=steps {
        ends.push(r.point(k.to_double() / steps.to_double()))
      }
    }
    let mut lo = v3(@double.infinity, @double.infinity, @double.infinity)
    let mut hi = -lo
    for p in ends {
      lo = v3(fmin(lo.x, p.x), fmin(lo.y, p.y), fmin(lo.z, p.z))
      hi = v3(fmax(hi.x, p.x), fmax(hi.y, p.y), fmax(hi.z, p.z))
    }
    if lo.x <= hi.x {
      lo.dist(hi)
    } else {
      0.0
    }
  }
  let thin = (f : Int32) => {
    match at(behind, f) {
      Some((d, _)) if d > 0.0 && d * 6.0 <= extent(f) => Some(d)
      _ => None
    }
  }
  let chart = (f : Int32) => {
    match at(s.skins, f) {
      Plain(x) => (x.region, 1.0)
      Round(x) =>
        match s.chart_of(f) {
          Some(r) => (r, x.radius)
          None => raise SheetError::Broken("a thin face without an outline")
        }
      // (the original reads no area of a cone)
      Taper(_) =>
        match s.chart_of(f) {
          Some(r) => (r, 0.0)
          None => raise SheetError::Broken("a thin face without an outline")
        }
      _ => raise SheetError::NotCovered("recognising a face it can't read")
    }
  }
  let mut start = 0
  let mut own : Double? = None
  match faces {
    OneSide(face=Some(p), ..) => {
      let f = face_at(p, "surface face")
      guard thin(f) is Some(d) else {
        raise Refused(
          "the face at \{spot(p)} has no face behind it a sheet's thickness away: Convert takes its surfaces",
        )
      }
      start = f
      own = Some(d)
    }
    OneSide(face=None, ..) => {
      let mut left : Array[(Int32, Double, Array[Double])] = []
      for f in 0..<n {
        guard thin(f) is Some(d) else { continue }
        let (r, by) = chart(f)
        let p = s.point_of(f)
        let out = at(s.skins, f).out(p).unwrap_or(v3(0.0, 0.0, 0.0))
        left.push(
          (
            f,
            d,
            [
              r.outer.signed_area().abs() * by,
              r.holes.length().to_double(),
              out.z,
              out.y,
              out.x,
              p.z,
              p.y,
              p.x,
            ],
          ),
        )
      }
      guard !left.is_empty() else {
        raise Refused(
          "not sheet metal: no face of the body has another facing back at it a small, even distance behind; Convert takes its surfaces",
        )
      }
      for i in 0..<8 {
        let top = left.fold(init=@double.neg_infinity, (m, x) => fmax(m, x.2[i]))
        let slack = match i {
          0 => 1.0e-9 * top.abs()
          1 => 0.5
          2 | 3 | 4 => 1.0e-9
          _ => tol
        }
        left = left.filter(x => top - x.2[i] <= slack)
      }
      let (f, d, _) = at(left, left.length() - 1)
      start = f
      own = Some(d)
    }
    Picked(_) => {
      guard chosen.get(0) is Some(f) else {
        raise Refused("pick a face of the sheet")
      }
      start = f
    }
    AllBut(_) => {
      guard s.skins.search_by(x => {
          x is (Plain(_) | Round(_) | Taper(_) | Unread(_))
        })
        is Some(f) else {
        raise Refused(
          "not supported yet: a body with no face that is a plane, a cylinder or a cone",
        )
      }
      start = f
    }
  }
  let openings : Array[Array[Opening]] = match own {
    Some(d) if recognizing => Array::makei(n, f => s.openings(f, d))
    _ => Array::make(n, [])
  }
  let read : Reader = { skins: s, behind, sheet: own, openings, }
  let own = own.map(d => (d * 1.0e9).round() / 1.0e9)
  let modelled_t = own.unwrap_or(t)
  let mut side = read.walk(start)
  if faces is OneSide(face=None, ..) && at(behind, start) is Some((_, h)) {
    let size = (side : Array[Bool]) => {
      let mut sum = 0.0
      for f, on in side {
        if on {
          let (r, by) = chart(f)
          sum += r.area() * by
        }
      }
      sum
    }
    let other = read.walk(h)
    if size(other) > size(side) * (1.0 + 1.0e-9) {
      start = h
      side = other
    }
  }
  let near = tol * 10.0
  if read.sheet is Some(d) {
    let found = []
    for g in 0..<n {
      if at(side, g) && at(behind, g) is Some((e, _)) && (e - d).abs() > near {
        found.push(e)
      }
    }
    if !found.is_empty() {
      found.push(d)
      found.sort()
      let list : Array[Double] = []
      for e in found {
        if !(list.last() is Some(x) && (e - x).abs() <= near) {
          list.push(e)
        }
      }
      raise Refused(
        "walls \{list.map(e => decimals(e, 3)).join(" and ")} mm thick: not one sheet; Convert takes its surfaces",
      )
    }
  }

  // A pick on the sheet's other side is the face, or the edge, across the thickness from it.
  let on_side = (g : Int32) => {
    if at(side, g) {
      Some(g)
    } else {
      match at(behind, g) {
        Some((_, h)) if at(side, h) => Some(h)
        _ => None
      }
    }
  }
  let on_side_edge = (e : Int32) => {
    guard at(s.pairs, e) is Some((x, y)) else { return None }
    if at(side, x) && at(side, y) {
      return Some(e)
    }
    guard on_side(x) is Some(hx) && on_side(y) is Some(hy) else { return None }
    let m = at(s.rims, e).point(0.5)
    let mut best : (Double, Int32)? = None
    for u in at(s.beside, hx) {
      if u.1 == hy {
        let d = at(s.rims, u.0).point(0.5).dist(m)
        if !(best is Some((x, _)) && x <= d) {
          best = Some((d, u.0))
        }
      }
    }
    best.map(b => b.1)
  }
  let bent : Array[Int32] = []
  let now = []
  for g in rolled {
    if on_side(g) is Some(h) {
      add(now, h)
    }
  }
  rolled = now
  for e in 0..<s.rims.length() {
    if !bends.any(p => {
        let rim = s.rims[e]
        rim.known && rim.distance(p) <= s.near
      }) {
      continue
    }
    guard at(s.pairs, e) is Some((x, y)) else { continue }
    if x != y && s.smooth(e, x, y) {
      for g in [x, y] {
        if is_roll(g) && on_side(g) is Some(h) {
          add(rolled, h)
        }
      }
    } else if on_side_edge(e) is Some(e) {
      add(bent, e)
    }
  }
  let planes_beside = (g : Int32) => {
    let out = []
    if at(s.skins, g) is Round(_) {
      for u in at(s.beside, g) {
        if u.1 != g && at(s.skins, u.1) is Plain(_) && s.smooth(u.0, g, u.1) {
          add(out, u.1)
        }
      }
    }
    out.sort()
    out
  }
  let one_bend = (g : Int32, h : Int32) => {
    guard (at(s.skins, g), at(s.skins, h)) is (Round(x), Round(y)) else {
      return false
    }
    let planes = planes_beside(g)
    one_axis(x, y, tol) &&
    (x.radius - y.radius).abs() <= near &&
    x.inward == y.inward &&
    planes.length() == 2 &&
    planes == planes_beside(h)
  }
  let joined = (g : Int32) => {
    let out = []
    for u in at(s.beside, g) {
      if u.1 != g && at(side, u.1) && s.smooth(u.0, g, u.1) {
        add(out, u.1)
      }
    }
    out
  }
  let rolls_across = (g : Int32, h : Int32) => {
    at(s.skins, g) is Round(x) &&
    at(s.skins, h) is Round(y) &&
    one_axis(x, y, tol) &&
    (x.radius - y.radius).abs() > near
  }
  // A modelled bend picked on its other side stands for the one between the faces picked.
  let twins : Array[(Int32, Int32)] = []
  if faces is Picked(_) {
    let reached = []
    for g in chosen {
      if on_side(g) is Some(h) {
        add(reached, h)
      }
    }
    for _ in 0..<=rolled.length() {
      let mut before = -1
      while reached.length() != before {
        before = reached.length()
        for g in rolled {
          let on = joined(g)
          if reached.contains(g) || on.any(h => reached.contains(h)) {
            add(reached, g)
            for h in on {
              add(reached, h)
            }
          }
        }
        for e in bent {
          if at(s.pairs, e) is Some((x, y)) &&
            (reached.contains(x) || reached.contains(y)) {
            add(reached, x)
            add(reached, y)
          }
        }
      }
      let mut swap : (Int32, Int32)? = None
      for g in rolled {
        if reached.contains(g) || swap is Some(_) {
          continue
        }
        let found = []
        for h in 0..<n {
          if at(side, h) &&
            !rolled.contains(h) &&
            rolls_across(g, h) &&
            joined(h).any(k => reached.contains(k)) {
            found.push(h)
          }
        }
        if found.get(0) is Some(h) {
          let mut one = true
          for k in found {
            one = one && (k == h || one_bend(h, k))
          }
          if one {
            swap = Some((g, h))
          }
        }
      }
      guard swap is Some((g, h)) else { break }
      rolled = rolled.filter(x => x != g)
      add(rolled, h)
      twins.push((g, h))
    }
  }
  let as_picked = (g : Int32) => {
    for x in twins {
      if x.0 == g {
        return x.1
      }
    }
    g
  }
  let more = []
  for h in 0..<n {
    if at(side, h) && is_roll(h) && !rolled.contains(h) {
      for g in rolled {
        if one_bend(g, h) {
          add(more, h)
        }
      }
    }
  }
  rolled.append(more)

  // The sheet's faces.
  let mut taken : Array[Bool] = side.copy()
  if faces is Picked(_) {
    taken = Array::make(n, false)
    for g in chosen {
      guard on_side(g) is Some(h) else {
        raise Refused(
          "the face at \{spot(s.point_of(g))} is not a face of the sheet's side",
        )
      }
      put(taken, h, true)
    }
    for g in rolled {
      put(taken, g, true)
      for h in joined(g) {
        put(taken, h, true)
      }
    }
    let mut again = true
    while again {
      again = false
      for e in bent {
        if at(s.pairs, e) is Some((x, y)) && at(taken, x) != at(taken, y) {
          put(taken, x, true)
          put(taken, y, true)
          again = true
        }
      }
    }
  }
  for f in skipped {
    put(taken, f, false)
  }
  let name_of = (i : Int32) => {
    guard names.get(i) is Some(n) && n != "" else {
      raise SheetError::Broken("a face of the body without a name")
    }
    n
  }
  for f in 0..<n {
    if at(taken, f) {
      match at(s.skins, f) {
        Bad(why) => {
          let point = spot(s.point_of(f))
          let name = name_of(f)
          raise Refused(
            "the face `\{name}` at \{point} can't be a panel: \{why}. Skip it (`\{name}`) to leave it out",
          )
        }
        Unread(why) =>
          raise NotCovered(
            "a sheet from a face with \{why} (at \{spot(s.point_of(f))})",
          )
        _ => ()
      }
    }
  }

  let uneven = []
  // One rolled face alone.
  if taken.filter(x => x).length() == 1 &&
    taken.search_by(x => x) is Some(f) &&
    is_roll(f) &&
    bends.is_empty() {
    if recognizing {
      if openings.any(o => !o.is_empty()) {
        raise NotCovered("recognising sheet metal rolled with a recess in it")
      }
      uneven.append(read.check_whole(side))
    }
    let sheet = s.tube(rule, f, name_of, feature, recognizing~)
    let notes = []
    notes.append(uneven)
    if own is Some(own) && (own - t).abs() > tol {
      notes.push(
        "the body is \{decimals(own, 3)} mm thick: the sheet is the rule's \{decimals(t, 3)} mm",
      )
    }
    return sheet.built(feature, notes)
  }

  let like = (a : Double, b : Double) => {
    (a - b).abs() <= 1.0e-9 * fmax(a.abs(), 1.0)
  }
  // The bends modelled with their radius.
  let modelled : Array[Modelled] = []
  for f in 0..<n {
    guard at(taken, f) && at(s.skins, f) is Round(c) else { continue }
    let inside = if c.inward { c.radius - modelled_t } else { c.radius }
    if !(inside >= 0.0) {
      continue
    }
    let roll = inside >= ROLL_FROM * t
    let sides : Array[(Int32, Int32)] = []
    // Every edge to each of its walls; the first of a wall is the one that counts.
    let edges : Array[(Int32, Int32)] = []
    for u in at(s.beside, f) {
      let (e, g) = u
      let rim = at(s.rims, e)
      if g == f ||
        !(at(taken, g) && at(s.skins, g) is Plain(_)) ||
        !(rim.round is None && rim.known) {
        continue
      }
      if (rim.b - rim.a).normalized() is Some(d) &&
        d.cross(c.axis).len() <= 1.0e-6 &&
        s.smooth(e, f, g) {
        edges.push((g, e))
        if !sides.any(x => x.0 == g) {
          sides.push((g, e))
        }
      }
    }
    guard sides is [(a, ea), (b, eb)] &&
      at(s.skins, a) is Plain(pa) &&
      at(s.skins, b) is Plain(pb) else {
      continue
    }
    let (na, nb) = (-pa.place.z, -pb.place.z)
    if roll {
      // Each edge a seam all along, and no other edge of it one of the sheet's.
      let own = at(s.beside, f).filter(u => u.1 == f || at(taken, u.1))
      if own.length() != 2 {
        continue
      }
      let on_axis = (p : @values.Vec3) => {
        c.origin + c.axis.scale((p - c.origin).dot(c.axis))
      }
      let ends = [
        at(s.rims, ea).a,
        at(s.rims, ea).b,
        at(s.rims, eb).a,
        at(s.rims, eb).b,
      ]
      ends.sort_by((p, q) => p.dot(c.axis).compare(q.dot(c.axis)))
      let piece : Modelled = {
        rolls: [f],
        sides: if a <= b {
          ((a, [ea], 0.0), (b, [eb], 0.0))
        } else {
          ((b, [eb], 0.0), (a, [ea], 0.0))
        },
        sharp: (on_axis(at(ends, 0)), on_axis(at(ends, 3))),
        inside: if c.inward {
          c.radius - t
        } else {
          c.radius
        },
        center: c.origin,
        roll: Some(c.inward),
      }
      if piece.sharp.0.dist(piece.sharp.1) > tol {
        modelled.push(piece)
      }
      continue
    }
    // Which edge of several to one wall is the first follows the order inside SolidCraft's kernel.
    // It matters where the bend moves the wall, or where its length hangs on it.
    if edges.length() > sides.length() {
      let span = (e : Int32) => {
        let x = (at(s.rims, e).a - c.origin).dot(c.axis)
        let y = (at(s.rims, e).b - c.origin).dot(c.axis)
        (fmin(x, y), fmax(x, y))
      }
      let spans = []
      for x in edges {
        for y in edges {
          if x.0 == a && y.0 == b {
            let (p, q) = (span(x.1), span(y.1))
            spans.push((fmin(p.0, q.0), fmax(p.1, q.1)))
          }
        }
      }
      let (lo, hi) = at(spans, 0)
      if !(like(modelled_t, t) && like(inside, rule.bend_radius)) ||
        spans.any(x => (x.0 - lo).abs() > tol || (x.1 - hi).abs() > tol) {
        let cut = edges.filter(x => !sides.contains(x))
        raise Refused(
          "the bend modelled R \{decimals(inside, 3)} at \{spot(at(s.rims, at(cut, 0).1).point(0.5))} is cut into from the side, and which piece of it SolidCraft reads it from isn't known. Make that cut after this step",
        )
      }
    }
    if na.cross(nb).len() <= 1.0e-9 {
      continue
    }
    let run_on = (
      p : @values.Vec3,
      n : @values.Vec3,
      m : @values.Vec3,
      o : @values.Vec3,
    ) => {
      let foot = c.origin - n.scale((c.origin - p).dot(n))
      guard n.cross(c.axis).normalized() is Some(w) else { return None }
      let by = (o - foot).dot(m) / w.dot(m)
      if by.is_finite() {
        Some((by.abs(), foot + w.scale(by)))
      } else {
        None
      }
    }
    guard run_on(pa.place.shift, na, nb, pb.place.shift) is Some((sa, on)) &&
      run_on(pb.place.shift, nb, na, pa.place.shift) is Some((sb, _)) else {
      continue
    }
    let mut lo = @double.infinity
    let mut hi = @double.neg_infinity
    for e in [ea, eb] {
      for p in [at(s.rims, e).a, at(s.rims, e).b] {
        lo = fmin(lo, (p - c.origin).dot(c.axis))
        hi = fmax(hi, (p - c.origin).dot(c.axis))
      }
    }
    if !(hi > lo) {
      continue
    }
    let on_sharp = (x : Double) => {
      on + c.axis.scale(x - (on - c.origin).dot(c.axis))
    }
    let one = (a, [ea], sa)
    let two = (b, [eb], sb)
    let piece : Modelled = {
      rolls: [f],
      sides: if a <= b {
        (one, two)
      } else {
        (two, one)
      },
      sharp: (on_sharp(lo), on_sharp(hi)),
      inside,
      center: c.origin,
      roll: None,
    }
    let mut joins = false
    for i, m in modelled {
      if !joins &&
        m.roll is None &&
        one_bend(at(m.rolls, 0), f) &&
        m.sides.0.0 == piece.sides.0.0 &&
        m.sides.1.0 == piece.sides.1.0 {
        put(modelled, i, m.join(piece))
        joins = true
      }
    }
    if !joins {
      modelled.push(piece)
    }
  }
  // A ring the sheet runs on smoothly all the way round is cut open where the way across its faces
  // closes: a roll beside that is a panel of its own.
  let opened = s.where_rings_open(
    taken.mapi((f, on) => {
      on && !modelled.any(m => m.roll is None && m.rolls.contains(f))
    }),
    if faces is Picked(_) {
      Some(start)
    } else {
      None
    },
    bent,
    modelled.filter(m => m.roll is None).map(m => (m.sides.0.0, m.sides.1.0)),
  )
  modelled.retain(m => {
    m.roll is None || !(m.sides.0.1 + m.sides.1.1).any(e => opened.contains(e))
  })
  for m in modelled {
    for g in m.rolls {
      put(taken, g, false)
    }
  }

  // The edges between two faces of the sheet.
  let roles : Array[(Int32, Int32, Int32, Role)] = []
  for e, p in s.pairs {
    guard p is Some((x, y)) && at(taken, x) && at(taken, y) else { continue }
    let rolls = is_roll(x) || is_roll(y)
    if x == y {
      if rolls {
        continue
      }
      raise NotCovered("a face that meets itself")
    }
    if rolls && s.smooth(e, x, y) {
      roles.push((e, x, y, if opened.contains(e) { Cut } else { On }))
      continue
    }
    if rolls && bent.contains(e) {
      raise Refused(
        "not supported yet: a bend on the edge of a roll, at \{spot(at(s.rims, e).point(0.5))}",
      )
    }
    if s.smooth(e, x, y) {
      raise NotCovered("a sheet with two faces in one plane side by side")
    }
    roles.push((e, x, y, if bent.contains(e) { Bend } else { Cut }))
  }
  if taken.mapi((f, on) => on && is_roll(f)).contains(true) {

  }
  for p in bends {
    let mut between = false
    for e in edges_at(p) {
      guard on_side_edge(e) is Some(e) else { continue }
      if roles.any(r => r.0 == e) {
        between = true
      }
      if at(s.pairs, e) is Some((x, y)) &&
        modelled.any(m => {
          m.roll is None &&
          (m.rolls.contains(as_picked(x)) || m.rolls.contains(as_picked(y)))
        }) {
        between = true
      }
    }
    if !between &&
      s.face_at(p) is Some(g) &&
      on_side(g) is Some(h) &&
      rolled.contains(as_picked(h)) {
      between = true
    }
    if !between {
      if read.sheet is Some(d) {
        for e in edges_at(p) {
          guard at(s.pairs, e) is Some((x, y)) else { continue }
          let g = if at(side, x) { y } else { x }
          if at(behind, g) is Some((dg, _)) && (dg - d).abs() > near {
            raise Refused(
              "the bend at \{spot(p)} joins a wall \{decimals(dg, 3)} mm thick to a sheet \{decimals(d, 3)} mm thick: not a sheet of even thickness",
            )
          }
        }
      }
      raise Refused(
        "the bend at \{spot(p)} is not between two faces of the sheet",
      )
    }
  }

  // The panels in order from the first face across the bends.
  let left = taken.copy()
  let parent : Array[Int32] = Array::make(n, -1)
  let order : Array[Int32] = []
  let root = if faces is Picked(_) && at(taken, start) {
    Some(start)
  } else {
    left.search_by(x => x)
  }
  guard root is Some(root) else {
    raise Refused("every face of the body is skipped")
  }
  put(left, root, false)
  order.push(root)
  let mut head = 0
  let reach = (f : Int32, g : Int32) => {
    if at(left, g) {
      put(left, g, false)
      put(parent, g, f)
      order.push(g)
    }
  }
  let firsts : Array[Int32] = []
  while true {
    if head == order.length() {
      // A further piece, which no bend joins to those before.
      guard left.search_by(x => x) is Some(f) else { break }
      put(left, f, false)
      order.push(f)
      firsts.push(f)
    }
    let f = at(order, head)
    head += 1
    for r in roles {
      if r.3 is (Bend | On) {
        if r.1 == f {
          reach(f, r.2)
        } else if r.2 == f {
          reach(f, r.1)
        }
      }
    }
    for m in modelled {
      if m.sides.0.0 == f {
        reach(f, m.sides.1.0)
      } else if m.sides.1.0 == f {
        reach(f, m.sides.0.0)
      }
    }
  }
  if recognizing {
    for f in order {
      read.check_openings(f)
    }
    uneven.append(read.check_whole(side))
  }
  let index = (f : Int32) => {
    match order.search(f) {
      Some(i) => i
      None => raise SheetError::Broken("a face that is no panel")
    }
  }
  let flank_of = (f : Int32) => {
    match at(s.skins, f) {
      Plain(x) => x
      _ => raise SheetError::Broken("a panel that is no plane")
    }
  }
  let to_chart = (place : @geom.Rigid3, p : @values.Vec3) => {
    let q = place.inverse().point(p)
    v2(q.x, q.y)
  }
  let known : Array[(Part, String)] = []
  let panels : Array[Panel] = []
  let places = []
  let sunk : Array[Recess] = []
  let mut bored = false
  let as_modelled = like(modelled_t, t) &&
    modelled.all(m => m.roll is Some(_) || like(m.inside, rule.bend_radius))
  let sink = (panel : Int32, far : Bool, o : Opening, to : @geom.Rigid3, from) => {
    if o.why is Some(why) {
      raise SheetError::NotCovered("recognising sheet metal with \{why}")
    }
    for x in o.shapes {
      let (shape, depth) = x
      let (shape, depth) = match shape {
        Flat(r) => {
          if depth >= t - near {
            raise SheetError::NotCovered(
              "recognising sheet metal with a recess as deep as the rule's sheet is thick",
            )
          }
          (RecessShape::Flat(relaid(r, from, to)), depth)
        }
        Countersink(centre~, radius~, end~) => {
          let centre = to_chart(to, placed(from, centre, 0.0))
          let kept = fmin(depth, t)
          let end = radius - (radius - end) / depth * kept
          (Countersink(centre~, radius~, end~), kept)
        }
      }
      sunk.push({ panel, far, shape, depth, thickness: t, })
    }
  }
  let rolls : Array[(Int32, RolledPanel)] = []
  for i, f in order {
    if is_roll(f) {
      let roll = s.rolled_panel(rule, f, i, name_of, feature)
      places.push(roll.place)
      panels.push(roll.panel)
      known.append(roll.known)
      rolls.push((f, roll))
      continue
    }
    let own_face = flank_of(f)
    places.push(own_face.place)
    let mut region = own_face.region
    // The panel keeps the material beside a recess, less what goes on through it. The original loses
    // what goes on where the sheet it makes isn't as the body was modelled, and bores a countersink
    // through as wide as its mouth.
    for o in at(openings, f) {
      if o.why is None && o.shapes.any(x => x.0 is Countersink(..)) {
        bored = true
        continue
      }
      if !as_modelled && !o.through.is_empty() {
        raise NotCovered(
          "recognising sheet metal with a hole through a recess in the side it is made from, at another thickness or bend radius than the rule's",
        )
      }
      sink(i, false, o, own_face.place, own_face.place)
      guard loop_at(region.holes, o.rim, tol * 100.0) is Some(k) else {
        raise Broken("a recess with no mouth")
      }
      let holes = region.holes.copy()
      ignore(holes.remove(k))
      holes.append(o.through)
      region = { ..region, holes, }
    }
    for g, x in s.skins {
      if x is Plain(other) &&
        !at(side, g) &&
        !at(openings, g).is_empty() &&
        at(behind, g) is Some((_, h)) &&
        h == f &&
        read.thick(g) {
        for o in at(openings, g) {
          sink(i, true, o, own_face.place, other.place)
        }
      }
    }
    // The edges the panel runs on past to a modelled bend's sharp.
    let grown : Array[(@values.Vec2, @values.Vec2)] = []
    for m in modelled {
      for x in [m.sides.0, m.sides.1] {
        if x.0 == f && m.roll is None {
          for e in x.1 {
            let rim = at(s.rims, e)
            let a = to_chart(own_face.place, rim.a)
            let z = to_chart(own_face.place, rim.b)
            if x.2 > 1.0e-9 {
              grown.push((a, z))
            }
            region = to_sharp(region, a, z, x.2, tol) catch {
              Refused(why) =>
                raise Refused("the face at \{spot(s.point_of(f))} \{why}")
              e => raise e
            }
          }
        }
      }
    }
    let name = name_of(f)
    known.push((Face(i, true), name))
    let drawn = []
    for x in own_face.beyond {
      if grown.any(g => carried_on(x.0, g.0, g.1)) {
        continue
      }
      if own_face.beyond.filter(y => y.1 == x.1).length() == 1 {
        let other = name_of(x.1)
        let edge = if before(name, other) {
          name + "|" + other
        } else {
          other + "|" + name
        }
        let role = "side(\{edge})"
        drawn.push((x.0, role))
        known.push((Edge(i, role), feature + ":" + role))
      }
    }
    panels.push({
      name: (feature + ":", ":" + name),
      region,
      made: Taken(drawn),
      placed: true,
      wound: None,
    })
  }

  // The joints.
  let joints : Array[Joint] = []
  let mids = []
  let anchor = (f : Int32, from : @values.Vec3, to : @values.Vec3) => {
    let place = flank_of(f).place
    let (p, q) = (to_chart(place, from), to_chart(place, to))
    guard (q - p).unit2() is Some(dir) else {
      raise SheetError::Broken("an edge with no length")
    }
    (({ panel: index(f), origin: p, dir, } : Anchor), p, q)
  }
  let turned = (f : Int32, beside : @values.Vec3, from, to) => {
    // whether the face's material lies on the right of the way from `from` to `to`
    let place = flank_of(f).place
    let r = at(panels, index(f)).region
    let (p, q) = (to_chart(place, from), to_chart(place, to))
    guard (q - p).unit2() is Some(d) else { return false }
    !r.holds(
      to_chart(place, beside) +
      d.left().scale(fmax(size_of(r), 1.0e-9) * 1.0e-4),
    )
  }
  let bend_of = (length : Double, angle : Double, toward : Bool) => {
    (
      {
        angle,
        radius: rule.bend_radius,
        toward,
        datum: Sharp,
        length,
        near: (0.0, length),
        far: (0.0, length),
        relief: (Bare, Bare),
        k_factor: None,
        roll: None,
        keeps: [],
      } : Bend)
  }
  let turn_of = (na : @values.Vec3, nb : @values.Vec3) => {
    @det.acos(fmax(-1.0, fmin(1.0, na.dot(nb))))
  }
  // An edge of a rolled face on its panel, the material on the left, and whether that runs against
  // the edge as the body has it.
  let on_roll = (f : Int32, e : Int32) => {
    guard rolls.iter().find_first(r => r.0 == f) is Some((_, roll)) else {
      return None
    }
    guard roll.laid.iter().find_first(u => u.0 == e)
      is Some((_, [Line(a~, b~)])) else {
      raise SheetError::NotCovered("a sheet cut open along a curved edge")
    }
    let rim = at(s.rims, e)
    let (here, there) = match at(s.skins, f) {
      Round(c) => (b.x - a.x, c.params(rim.b).x - c.params(rim.a).x)
      Taper(c) =>
        (
          @det.hypot(b.x, b.y) - @det.hypot(a.x, a.y),
          c.params(rim.b).x - c.params(rim.a).x,
        )
      _ => raise SheetError::Broken("a face that is no roll")
    }
    Some((a, b, (here < 0.0) != (there < 0.0)))
  }
  // The role of the walls along the one edge two faces share.
  let role_between = (x : Int32, y : Int32) => {
    if s.pairs.filter(p => p == Some((x, y)) || p == Some((y, x))).length() != 1 {
      return None
    }
    let (p, q) = (name_of(x), name_of(y))
    let role = if before(p, q) { "side(\{p}|\{q})" } else { "side(\{q}|\{p})" }
    for f in [x, y] {
      let part = Edge(index(f), role)
      if !known.any(k => k.0 == part) {
        known.push((part, feature + ":" + role))
      }
    }
    Some(role)
  }
  for r in roles {
    let (e, x, y, role) = r
    let rim = at(s.rims, e)
    let (fa, fb) = if at(parent, x) != y { (x, y) } else { (y, x) }
    if rim.round is Some(_) || !rim.known {
      guard role is Cut else {
        raise NotCovered("a bend or a smooth seam along a curved edge")
      }
      let (bowed, turns) = s.bowed_rip(rule, e, fa, fb, rolls, f => {
        (flank_of(f).place, at(panels, index(f)).region)
      })
      let side = (f : Int32, b : BowedSide, on_a : Bool) => {
        let (p, q) = if on_a { b.ends } else { (b.ends.1, b.ends.0) }
        let dir = (q - p)
          .unit2()
          .unwrap_or(
            way2(p, if p.dist2(b.middle) > 0.0 { b.middle } else { q }),
          )
        ({ panel: index(f), origin: p, dir, } : Anchor)
      }
      joints.push({
        a: side(fa, bowed.a, true),
        b: side(fb, bowed.b, false),
        kind: Ripped({
          a: bowed.a.ends,
          b: (bowed.b.ends.1, bowed.b.ends.0),
          turn: at(turns, 0),
          lap: Mitre(rule.gap),
          role: role_between(x, y),
          bowed: Some(bowed),
        }),
      })
      mids.push(rim.point(0.5))
      continue
    }
    let back = match on_roll(fa, e) {
      Some((_, _, back)) => back
      None => turned(fa, rim.point(0.5), rim.a, rim.b)
    }
    let (from, to) = if back { (rim.b, rim.a) } else { (rim.a, rim.b) }
    let (aa, a0, a1) = match on_roll(fa, e) {
      Some((p, q, _)) =>
        ({ panel: index(fa), origin: p, dir: way2(p, q), }, p, q)
      None => anchor(fa, from, to)
    }
    let (ab, b0, b1) = match on_roll(fb, e) {
      Some((q, p, other)) => {
        guard other != back else {
          raise Broken("a rip whose sides run the same way")
        }
        ({ panel: index(fb), origin: p, dir: way2(p, q), }, p, q)
      }
      None => anchor(fb, from, to)
    }
    let (na, nb) = (s.out_at(fa, from), s.out_at(fb, from))
    let kind = if role is On {
      RunsOn(
        a0.dist2(a1),
        at(places, ab.panel).then(at(places, aa.panel).inverse()),
      )
    } else if role is Bend {
      let mut lift = 0.0
      let pb = flank_of(fb).place
      let way = v2(pb.x.dot(na), pb.y.dot(na))
      for g in at(panels, index(fb)).region.outer.segs {
        for q in extremes(g, [way]) {
          let h = (placed(pb, q, 0.0) - from).dot(na)
          if h.abs() > lift.abs() {
            lift = h
          }
        }
      }
      let len = a0.dist2(a1)
      let bend = bend_of(len, turn_of(na, nb), lift < 0.0)
      // A wall standing on part of the other panel's edge bends only where it stands.
      let setback = bend.setback(rule)
      if setback > t * (1.0 + 1.0e-9) {
        for z in [(aa, 1.0), (ab, -1.0)] {
          let (an, sign) = z
          let across = (h : Double) => {
            let o = an.origin + an.dir.left().scale(sign * h)
            extent_across(at(panels, an.panel).region, o, an.dir).map(x => {
              (fmax(x.0, 0.0), fmin(x.1, len))
            })
          }
          let same = (x : (Double, Double), y : (Double, Double)) => {
            (x.0 - y.0).abs() <= tol && (x.1 - y.1).abs() <= tol
          }
          if across(setback) is Some(top) &&
            across((t + setback) / 2.0) is Some(above) &&
            across(t / 2.0) is Some(strip) &&
            same(top, above) &&
            !same(top, strip) {
            raise NotCovered("a bend on part of an edge that runs on past it")
          }
        }
      }
      Bent(bend)
    } else {
      let role = role_between(x, y)
      let way = unit_of(to - from)
      let (y, into_b) = (-na, nb.cross(way))
      Ripped({
        a: (a0, a1),
        b: (b0, b1),
        turn: @det.atan2(into_b.dot(y), into_b.dot(way.cross(y))),
        lap: Mitre(rule.gap),
        role,
        bowed: None,
      })
    }
    joints.push({ a: aa, b: ab, kind, })
    mids.push(rim.point(0.5))
  }
  for r in rolls {
    // the original can't sew the parts of a cone parted along a line
    if r.1.panel.wound is Some({ form: Cone(_), .. }) &&
      rolls.any(q => {
        q.0 != r.0 &&
        q.1.panel.wound is Some({ form: Cone(_), .. }) &&
        q.1.laid.any(u => r.1.laid.any(v => v.0 == u.0))
      }) {
      raise NotCovered("a cone in several faces side by side")
    }
    s.refuse_cone_seam(r.1, name_of(r.0), recognizing)
    for j in r.1.seams(index(r.0), rule.gap) {
      let place = at(places, j.a.panel)
      joints.push(j)
      mids.push(place.shift)
    }
  }
  let radii = []
  let zones = []
  for m in modelled {
    let (x, y) = (m.sides.0.0, m.sides.1.0)
    let (fa, fb) = if at(parent, x) != y { (x, y) } else { (y, x) }
    let mine = if m.sides.0.0 == fa { m.sides.0 } else { m.sides.1 }
    let (s0, s1) = m.sharp
    let d = s1 - s0
    let mid = at(s.rims, at(mine.1, 0)).point(0.5)
    let beside = s0 + d.scale((mid - s0).dot(d) / fmax(d.dot(d), 1.0e-300))
    let (from, to) = if turned(fa, beside, s0, s1) {
      (s1, s0)
    } else {
      (s0, s1)
    }
    let (aa, _, _) = anchor(fa, from, to)
    let (ab, _, _) = anchor(fb, from, to)
    let (na, nb) = (-flank_of(fa).place.z, -flank_of(fb).place.z)
    let toward = m.roll.unwrap_or((m.center - from).dot(na) < 0.0)
    let bend = bend_of(s0.dist(s1), turn_of(na, nb), toward)
    let bend : Bend = if m.roll is Some(_) {
      let name = name_of(at(m.rolls, 0))
      known.push((Curve(ab.panel, toward), name))
      for first in [true, false] {
        let corner = if first { from } else { to }
        if s.end_of_roll(at(m.rolls, 0), corner, to - from) is Some(g) {
          let other = name_of(g)
          let edge = if before(name, other) {
            name + "|" + other
          } else {
            other + "|" + name
          }
          known.push((End(ab.panel, first), "\{feature}:side(\{edge})"))
        }
      }
      {
        ..bend,
        radius: m.inside,
        datum: AtTangents,
        k_factor: Some(ROLL_K),
        roll: Some({ name: (feature + ":", ":" + name), along: from == s0, }),
      }
    } else {
      radii.push((joints.length(), m.inside))
      bend
    }
    zones.push((joints.length(), m, fa))
    joints.push({ a: aa, b: ab, kind: Bent(bend), })
    mids.push(from.lerp(to, 0.5))
  }

  // What of each modelled bend no face of its cylinder covers.
  let uncovered = []
  for z in zones {
    let (j, m, fa) = z
    guard at(joints, j) is { a: an, kind: Bent(bend), .. } else { continue }
    let place = flank_of(fa).place
    let (o3, d3) = (placed(place, an.origin, 0.0), placed_way(place, an.dir))
    let toward_b = -an.dir.left()
    let setback = bend.setback(rule)
    let width = bend.allowance(rule)
    let lay = (along : Double, across : Double) => {
      an.origin + an.dir.scale(along) + toward_b.scale(across)
    }
    let len = bend.length
    let strip = polygon([
      lay(0.0, -setback),
      lay(len, -setback),
      lay(len, width - setback),
      lay(0.0, width - setback),
    ])
    let mut rest = [{ ..strip, outer: strip.outer.ccw(), }]
    let (on_a, on_b) = if m.sides.0.0 == fa {
      (m.sides.0.1, m.sides.1.1)
    } else {
      (m.sides.1.1, m.sides.0.1)
    }
    for k, f in m.rolls {
      guard at(s.skins, f) is Round(c) else { continue }
      guard s.rolled_out(f, c) is Some((region, uses)) else {
        raise NotCovered(
          "a sheet with a bend whose ends or cut-outs are neither square nor along it",
        )
      }
      let angle = (e : Int32) => {
        for u in uses {
          if u.0 == e {
            return Some((u.1.y + u.2.y) / 2.0)
          }
        }
        None
      }
      guard angle(at(on_a, k)) is Some(va) && angle(at(on_b, k)) is Some(vb) else {
        continue
      }
      if m.roll is Some(_) && ((vb - va).abs() - bend.angle).abs() > 1.0e-6 {
        raise NotCovered("a sheet rolled more than half way round")
      }
      let turn = if vb >= va { 1.0 } else { -1.0 }
      let base = (c.origin - o3).dot(d3)
      let rate = c.axis.dot(d3)
      let map = (p : @values.Vec2) => {
        lay(
          base + rate * p.x,
          -setback + turn * (p.y - va) * width / (vb - va).abs(),
        )
      }
      let laid = (l : @values.Loop2) => {
        (
          {
            segs: l.segs.map(g => {
              (Line(a=map(g.start()), b=map(g.end())) : @values.Seg2)
            }),
          } : @values.Loop2)
      }
      rest = minus(rest, [
        {
          outer: laid(region.outer).ccw(),
          holes: region.holes.map(h => laid(h).ccw().run_back()),
        },
      ])
    }
    for r in rest {
      if r.area() > tol * tol {
        let reaches = (end : Double) => {
          r.outer.segs.any(g => {
            ((g.start() - an.origin).dot2(an.dir) - end).abs() <= near
          })
        }
        uncovered.push((j, r, reaches(0.0), reaches(len)))
      }
    }
  }
  // A flat panel before any roll.
  let mut laid = 0
  for i in 1..<panels.length() {
    let flat = (k : Int32) => at(panels, k).wound is None
    if flat(i) != flat(laid) {
      if flat(i) {
        laid = i
      }
      continue
    }
    let (a, b) = (at(panels, i).region.area(), at(panels, laid).region.area())
    let (p, q) = (at(places, i).shift, at(places, laid).shift)
    if a > b || (a == b && lies_lower(p, q)) {
      laid = i
    }
  }
  let sheet : Sheet = {
    rule,
    place: at(places, 0),
    panels,
    joints,
    corners: [],
    cuts: [],
    holes: [],
    kept_ends: [],
    corner_reliefs: [],
    bend_reliefs: [],
    loose: [],
    laid,
    laid_by_size: true,
    flat_place: rolls
    .iter()
    .find_first(r => index(r.0) == laid)
    .map(r => r.1.flat_place),
    roots: firsts.map(f => (index(f), at(places, index(f)))),
    beads: [],
    perforations: [],
    unfolded: false,
    crossed: false,
    known,
  }
  // Every panel folds onto its face, those a ring of bends joins twice as well.
  for i, p in sheet.places() {
    let q = at(places, i)
    let far = fmax(size_of(at(panels, i).region), 1.0) * 1.0e-6 * 10.0
    if p.shift.dist(q.shift) > far ||
      p.x.dist(q.x) > 1.0e-6 ||
      p.y.dist(q.y) > 1.0e-6 {
      raise Broken("a panel that doesn't fold onto its face")
    }
  }
  sheet.check_rings(mids, near)

  // The corners walls round an opening meet at, cut; what lists the joints follows.
  let (gone, opening_corners, given_up) = sheet.cut_opening_corners(tol)
  let kept = (j : Int32) => !gone.contains(j)
  let now_at = (j : Int32) => j - gone.filter(g => g < j).length()
  let joint_mids = []
  for j, m in mids {
    if kept(j) {
      joint_mids.push(m)
    }
  }
  let radii = radii.filter(r => kept(r.0)).map(r => (now_at(r.0), r.1))
  let uncovered = uncovered
    .filter(u => kept(u.0))
    .map(u => (now_at(u.0), u.1, u.2, u.3))

  // The corners the body left open, closed.
  let made = sheet.joints.length()
  let own_joints = sheet.joints.copy()
  let span = (j : Joint) => {
    match j.kind {
      Bent(b) => Some((j.a.origin, j.a.point(b.length)))
      _ => None
    }
  }
  let mut own_gap : Double? = None
  let cut_corners = []
  for j in 0..<made {
    if own_joints[j].kind is Bent({ roll: None, .. }) {
      let (limit, cut) = sheet.close_body_corners(j, own_joints, tol)
      own_gap = match (own_gap, limit) {
        (Some(a), Some(b)) => Some(fmin(a, b))
        (a, b) => if a is Some(_) { a } else { b }
      }
      if recognizing {
        for c in cut {
          cut_corners.push(spot(placed(at(places, c.0), c.1, 0.0)))
        }
      }
    }
  }
  for u in uncovered {
    let (j, region, at_start, at_end) = u
    guard span(at(own_joints, j)) is Some((s0, s1)) &&
      span(at(sheet.joints, j)) is Some((n0, n1)) else {
      continue
    }
    if (at_start && s0.dist2(n0) > tol) || (at_end && s1.dist2(n1) > tol) {
      continue
    }
    sheet.cuts.push({ panel: at(sheet.joints, j).a.panel, region, })
  }
  sheet.name_reliefs(feature, order.map(name_of))

  let notes = []
  notes.append(uneven)
  if own is Some(own) && (own - t).abs() > tol {
    notes.push(
      "the body is \{decimals(own, 3)} mm thick: the sheet is the rule's \{decimals(t, 3)} mm",
    )
  }
  if opening_corners.get(0) is Some((panel, corner)) {
    let n = opening_corners.length()
    let (corners, are) = if n == 1 {
      ("corner", "is")
    } else {
      ("corners", "are")
    }
    let less = if given_up < 0.0 { "more" } else { "less" }
    notes.push(
      "\{n} \{corners} where walls round an opening meet (one at \{spot(placed(at(places, panel), corner, 0.0))}) \{are} cut on the diagonal, as the flat needs: \{decimals((given_up * t).abs(), 3)} mm³ \{less}",
    )
  }
  for r in radii {
    if (r.1 - rule.bend_radius).abs() > tol {
      notes.push(
        "the corner at \{spot(at(joint_mids, r.0))} modelled R \{decimals(r.1, 3)} bends at the rule's R \{decimals(rule.bend_radius, 3)}",
      )
    }
  }
  let (settled, _) = sheet.settle()
  settled.refuse_holes_in_bends(tol)
  let gone = []
  let flat = settled.flat()
  for i, r in flat.panels {
    if r.outer.signed_area() <= 0.0 {
      gone.push(at(order, i))
    }
  }
  if !gone.is_empty() {
    let list = gone.map(f => "the panel from the face at \{spot(s.point_of(f))}")
    let last = list.pop().unwrap_or("")
    let list = if list.is_empty() {
      last
    } else {
      list.join(", ") + " and " + last
    }
    let named = gone.map(f => "`\{name_of(f)}`").join(", ")
    raise Refused(
      "\{list}: the rips round each leave it no material, the rule's \{decimals(t, 3)} mm mitred in from its edges past each other. Skip those faces (\{named}), or use a thinner rule",
    )
  }
  if bored {
    notes.push(
      "a countersink in the side the sheet is made from is bored through as wide as its mouth, as in SolidCraft",
    )
  }
  let made = { ..sheet.built(feature, notes), sunk, }
  if made.sheet.crossed && !recognizing {
    raise Refused(
      "two panels overlap: each is the rule's \{decimals(t, 3)} mm behind its face, and their material meets. Skip one of the faces, or convert under a thinner rule",
    )
  }
  if own_gap is Some(gap) && cut_corners.get(0) is Some(first) {
    let n = cut_corners.length()
    let (corners, are) = if n == 1 {
      ("corner", "is")
    } else {
      ("corners", "are")
    }
    if !sunk.is_empty() {
      raise NotCovered("recognising sheet metal with a recess and cut corners")
    }
    let less = volume_of(body) - volume_of(made.body)
    let less = if less > 1.0e-6 {
      ": \{decimals(less, 3)} mm³ less"
    } else {
      ""
    }
    made.notes.push(
      "\{n} \{corners} where flanges stand \{decimals(gap, 3)} mm apart (one at \{first}) \{are} cut back to the rule's gap of \{decimals(rule.gap, 3)} mm\{less}",
    )
  }
  made
}

///|
/// What an edge between two faces of a sheet is made: a cut, a bend, or nothing where the sheet runs
/// on across it.
priv enum Role {
  Cut
  Bend
  On
}

///|
/// The smooth edges the way from face to face of a sheet does not cross: the first piece's from
/// `first`, each face's edges in the body's order, then its `modelled` bends.
fn Skins::where_rings_open(
  self : Skins,
  taken : Array[Bool],
  first : Int32?,
  bent : Array[Int32],
  modelled : Array[(Int32, Int32)],
) -> Array[Int32] raise SheetError {
  let round = (f : Int32) => at(self.skins, f) is (Round(_) | Taper(_))
  if !taken.mapi((f, on) => on && round(f)).contains(true) {
    return []
  }
  let ways : Array[(Int32, Int32, Int32, Bool)] = []
  for e, p in self.pairs {
    guard p is Some((x, y)) && x != y && at(taken, x) && at(taken, y) else {
      continue
    }
    if (round(x) || round(y)) && self.smooth(e, x, y) {
      ways.push((e, x, y, true))
    } else if bent.contains(e) {
      ways.push((e, x, y, false))
    }
  }
  let left = taken.copy()
  let crossed = []
  let mut next = first.filter(f => at(taken, f) catch { _ => false })
  while true {
    let start = if next is None { left.search_by(x => x) } else { next }
    guard start is Some(root) else { break }
    next = None
    put(left, root, false)
    let queue = [root]
    let mut head = 0
    while head < queue.length() {
      let f = at(queue, head)
      head += 1
      let reach = (g : Int32) => {
        if at(left, g) {
          put(left, g, false)
          queue.push(g)
          true
        } else {
          false
        }
      }
      for w in ways {
        if (w.1 == f && reach(w.2)) || (w.2 == f && reach(w.1)) {
          crossed.push(w.0)
        }
      }
      for m in modelled {
        if m.0 == f {
          ignore(reach(m.1))
        } else if m.1 == f {
          ignore(reach(m.0))
        }
      }
    }
  }
  ways.filter(w => w.3 && !crossed.contains(w.0)).map(w => w.0)
}

///|
/// Refuses a ring of bends that doesn't close when it is laid flat.
fn Sheet::check_rings(
  self : Sheet,
  mids : Array[@values.Vec3],
  near : Double,
) -> Unit raise SheetError {
  let places = self.flat_places()
  let open = []
  for j, joint in self.joints {
    guard joint.kind is Bent(bend) else { continue }
    let off = bend.allowance(self.rule) - 2.0 * bend.setback(self.rule)
    let (pa, pb) = (at(places, joint.a.panel), at(places, joint.b.panel))
    let to = pa.point(joint.a.origin - joint.a.dir.left().scale(off))
    let turn = pa.vector(joint.a.dir).cross2(pb.vector(joint.b.dir)).abs()
    if pb.point(joint.b.origin).dist2(to) > near ||
      turn > 1.0e-6 ||
      pa.vector(joint.a.dir).dot2(pb.vector(joint.b.dir)) < 0.0 {
      open.push(spot(at(mids, j)))
    }
  }
  if !open.is_empty() {
    raise Refused(
      "the edge at \{open.join(" and the one at ")} closes a ring of bends and seams: leave one of the ring's edges out of the bends to cut it open",
    )
  }
}

///|
/// A hole reaching into the band a bend takes from its panel has no one place in the flat.
fn Sheet::refuse_holes_in_bends(
  self : Sheet,
  tol : Double,
) -> Unit raise SheetError {
  let places = self.places()
  for joint in self.joints {
    guard joint.kind is Bent({ roll: None, .. } as bend) else { continue }
    let setback = bend.setback(self.rule)
    for x in [(joint.a, 1.0), (joint.b, -1.0)] {
      let (an, side) = x
      let n = an.dir.left().scale(side * setback)
      let (p, q) = (an.origin, an.point(bend.length))
      let band = polygon([p, q, q + n, p + n])
      let band : @values.Region2 = { ..band, outer: band.outer.ccw(), }
      for h in at(self.panels, an.panel).region.holes {
        let hole : @values.Region2 = { outer: h.ccw(), holes: [], }
        let met = hole.area() - area_of(minus([hole], [band]))
        if met > tol * fmax(setback, 1.0) {
          raise Refused(
            "the hole at \{spot(placed(at(places, an.panel), @profile.Loop2Geom::centroid(h), 0.0))} reaches into a bend: not supported yet",
          )
        }
      }
    }
  }
}

///|
/// The names of the corner reliefs a conversion cuts: after the faces its two bends lead to.
fn Sheet::name_reliefs(
  self : Sheet,
  feature : String,
  names : Array[String],
) -> Unit raise SheetError {
  let bent = []
  for j in self.joints {
    if j.kind is Bent(_) {
      bent.push((j.a.panel, j.b.panel))
    }
  }
  for i, x in bent {
    for k in (i + 1)..<bent.length() {
      let y = at(bent, k)
      let away = if x.0 == y.0 {
        (x.1, y.1)
      } else if x.0 == y.1 {
        (x.1, y.0)
      } else if x.1 == y.0 {
        (x.0, y.1)
      } else if x.1 == y.1 {
        (x.0, y.0)
      } else {
        continue
      }
      let (p, q) = (at(names, away.0), at(names, away.1))
      let (p, q) = if before(p, q) { (p, q) } else { (q, p) }
      let name = "\{feature}:relief(\{p}|\{q})"
      self.known.push((Relief(x.1, y.1), name))
      self.known.push((Relief(y.1, x.1), name))
    }
  }
}

///|
/// The round bites a relief took out of a panel's corners near `p` put back, for the rule's to be
/// cut afresh: `fill_bites`.
fn fill_bites(
  region : @values.Region2,
  p : @values.Vec2,
  reach : Double,
) -> @values.Region2 raise SheetError {
  let segs = region.outer.ccw().segs
  let mut again = true
  while again {
    again = false
    let n = segs.length()
    if n < 4 {
      break
    }
    for i in 0..<n {
      let (before, after) = ((i + n - 1) % n, (i + 1) % n)
      guard at(segs, i) is Arc(center~, radius~, ..) &&
        at(segs, before) is Line(a=a1, b=b1) &&
        at(segs, after) is Line(a=a2, b=b2) &&
        !region.holds(center) &&
        center.dist2(p) <= radius + reach &&
        (b1 - a1).unit2() is Some(d1) &&
        (b2 - a2).unit2() is Some(d2) &&
        cross_lines(a1, d1, a2, d2) is Some(x) &&
        (x - b1).dot2(d1) >= 0.0 &&
        (a2 - x).dot2(d2) >= 0.0 else {
        continue
      }
      put(segs, before, Line(a=a1, b=x))
      put(segs, after, Line(a=x, b=b2))
      ignore(segs.remove(i))
      again = true
      break
    }
  }
  { outer: { segs, }, holes: region.holes, }
}

///|
/// Whether one of `joints` other than `skip` runs on panel `x` within `reach` of `p`.
fn meets_joint(
  joints : Array[Joint],
  x : Int32,
  p : @values.Vec2,
  skip : (Int32, Int32),
  reach : Double,
) -> Bool {
  for m, j in joints {
    if m == skip.0 || m == skip.1 {
      continue
    }
    let runs = match j.kind {
      Bent(b) =>
        [j.a, j.b]
        .filter(an => an.panel == x)
        .map(an => (an.origin, an.point(b.length)))
      RunsOn(length, _) =>
        [j.a, j.b]
        .filter(an => an.panel == x)
        .map(an => (an.origin, an.point(length)))
      Ripped(r) =>
        [(j.a.panel, r.a), (j.b.panel, r.b)].filter(e => e.0 == x).map(e => e.1)
    }
    if runs.any(r => from_stretch(p, r.0, r.1) <= reach) {
      return true
    }
  }
  false
}

///|
/// Whether the edge `s` of a panel's outline is carried on where the panel runs on past its edge
/// from `a` to `b`: what makes the longer edge isn't one edge of the body any more.
fn carried_on(s : @values.Seg2, a : @values.Vec2, b : @values.Vec2) -> Bool {
  guard s is Line(a=p, b=q) && (b - a).unit2() is Some(d) else { return false }
  let near = 1.0e-6
  let meets = (x : @values.Vec2) => x.dist2(a) <= near || x.dist2(b) <= near
  guard meets(p) != meets(q) && (q - p).unit2() is Some(w) else { return false }
  w.cross2(d).abs() > 1.0e-6
}

///|
/// The face across the end of the roll `f` that lies at `corner`, `along` its axis, where one
/// edge between the two makes that end.
fn Skins::end_of_roll(
  self : Skins,
  f : Int32,
  corner : @values.Vec3,
  along : @values.Vec3,
) -> Int32? raise SheetError {
  guard along.normalized() is Some(d) else { return None }
  let mut found : Int32? = None
  for x in at(self.beside, f) {
    let (e, g) = x
    let rim = at(self.rims, e)
    if rim.known &&
      rim.round is Some(_) &&
      [rim.a, rim.b].all(p => (p - corner).dot(d).abs() <= self.near) {
      if found is Some(_) {
        return None
      }
      found = Some(g)
    }
  }
  guard found is Some(g) &&
    self.pairs.filter(p => p == Some((f, g)) || p == Some((g, f))).length() == 1 else {
    return None
  }
  found
}
