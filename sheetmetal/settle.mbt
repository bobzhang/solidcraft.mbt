// Where each bend ends and what is cut there, ported from crates/doc/src/sheet_surface_convert.rs
// (`settle`, `bend_corners`, `outline_ends`, `bend_cut`, `bend_section`, `rip_plane`).

///|
/// A bend as its ends are worked out.
priv struct BendEdge {
  joint : Int32
  bend : Bend
  a : Anchor
  b : Anchor
  /// Its anchor's ends in space, and its panels' normals away from their material.
  ends : (@values.Vec3, @values.Vec3)
  normals : (@values.Vec3, @values.Vec3)
  setback : Double
}

///|
/// Its anchor on panel `p`, and the side its material lies on (1 on the left).
fn BendEdge::on(self : BendEdge, p : Int32) -> (Anchor, Double)? {
  if self.a.panel == p {
    Some((self.a, 1.0))
  } else if self.b.panel == p {
    Some((self.b, -1.0))
  } else {
    None
  }
}

///|
fn BendEdge::end(self : BendEdge, e : Int32) -> @values.Vec3 {
  if e == 0 {
    self.ends.0
  } else {
    self.ends.1
  }
}

///|
/// The flange's panel at a corner of panel `p`.
fn BendEdge::other(self : BendEdge, p : Int32) -> Int32 {
  if self.a.panel == p {
    self.b.panel
  } else {
    self.a.panel
  }
}

///|
/// A rip as the corners see it: its two panels, its ends, the plane halfway between its panels
/// (normal toward the first) and the way it runs, at either end.
priv struct RipEdge {
  panels : (Int32, Int32)
  ends : (@values.Vec3, @values.Vec3)
  planes : (@values.Vec3?, @values.Vec3?)
  ways : (@values.Vec3, @values.Vec3)
  gap : Double
}

///|
/// Two bends standing on one panel that meet at a corner of it.
priv struct BendCorner {
  ends : ((Int32, Int32), (Int32, Int32))
  v : @values.Vec3
  panel : Int32
  /// Along each bend's anchor, where the two tangent lines on the panel cross.
  at : (Double, Double)
}

///|
/// A bend's section at the point `v` of its edge: its axis there, the unit radius toward its
/// first panel's face, the one square to it toward its second's, and how far it turns.
fn bend_section(
  v : @values.Vec3,
  normals : (@values.Vec3, @values.Vec3),
  toward : Bool,
  r : Double,
  t : Double,
) -> (@values.Vec3, @values.Vec3, @values.Vec3, Double)? {
  let (na, nb) = normals
  let cos = fmax(-1.0, fmin(1.0, na.dot(nb)))
  guard 1.0 + cos > 1.0e-9 else { return None }
  let depth = if toward { -(r + t) } else { r }
  let axis = v + (na + nb).scale(depth / (1.0 + cos))
  let (ua, ub) = if toward { (na, nb) } else { (-na, -nb) }
  guard (ub - ua.scale(ub.dot(ua))).normalized() is Some(across) else {
    return None
  }
  Some((axis, ua, across, @det.acos(cos)))
}

///|
/// How far a bend is cut back along its edge from the corner `v` so that none of its metal comes
/// nearer than half the gap to the plane through `v` with normal `m`. `d` runs along the edge
/// from `v`. None where running along the edge leads no further from the plane.
fn bend_cut(
  v : @values.Vec3,
  d : @values.Vec3,
  m : @values.Vec3,
  normals : (@values.Vec3, @values.Vec3),
  bend : Bend,
  t : Double,
  gap : Double,
) -> Double? {
  let away = d.dot(m)
  guard away > 1.0e-9 else { return None }
  let r = bend.radius
  guard bend_section(v, normals, bend.toward, r, t)
    is Some((axis, ua, across, theta)) else {
    return None
  }
  let (cu, cv) = (ua.dot(m), across.dot(m))
  let lowest = @det.atan2(-cv, -cu)
  let lowest = if lowest < 0.0 { lowest + TAU } else { lowest }
  let turns = [0.0, theta, if lowest <= theta { lowest } else { 0.0 }]
  let mut nearest = @double.infinity
  for a in turns {
    let (sin, cos) = @det.sin_cos(a)
    for radius in [r, r + t] {
      nearest = fmin(
        nearest,
        (axis - v).dot(m) + radius * (cos * cu + sin * cv),
      )
    }
  }
  Some(fmax((gap / 2.0 - nearest) / away, 0.0))
}

///|
fn Sheet::bend_edges(
  self : Sheet,
  places : Array[@geom.Rigid3],
) -> Array[BendEdge] raise SheetError {
  let out = []
  for j, joint in self.joints {
    guard joint.kind is Bent(bend) && bend.datum is Sharp else { continue }
    let pa = at(places, joint.a.panel)
    let pb = at(places, joint.b.panel)
    out.push({
      joint: j,
      bend,
      a: joint.a,
      b: joint.b,
      ends: (
        placed(pa, joint.a.origin, 0.0),
        placed(pa, joint.a.point(bend.length), 0.0),
      ),
      normals: (-pa.z, -pb.z),
      setback: bend.setback(self.rule),
    })
  }
  out
}

///|
fn Sheet::rip_edges(
  self : Sheet,
  places : Array[@geom.Rigid3],
) -> Array[RipEdge] raise SheetError {
  let out = []
  for joint in self.joints {
    guard joint.kind is Ripped(rip) else { continue }
    let pa = at(places, joint.a.panel)
    if rip.bowed is Some(bowed) {
      let (from, to) = bowed.ends
      out.push({
        panels: (joint.a.panel, joint.b.panel),
        ends: (pa.point(from.point), pa.point(to.point)),
        planes: (
          from.plane.map(m => pa.vector(m)),
          to.plane.map(m => pa.vector(m)),
        ),
        ways: (pa.vector(from.way), pa.vector(to.way)),
        gap: rip.lap.between(),
      })
      continue
    }
    let pb = at(places, joint.b.panel)
    // a point of a side, and the way out of its material there
    let on = (i : Int32, place : @geom.Rigid3, p : @values.Vec2) => {
      if at(self.panels, i).wound is None {
        return (placed(place, p, 0.0), -place.z)
      }
      let lay = at(self.panels, i).folded(@geom.rigid2_identity, place)
      let top = lay.point(self.rule, p, 0.0)
      (top, unit_of(top - lay.point(self.rule, p, self.rule.thickness)))
    }
    let (start, na) = on(joint.a.panel, pa, rip.a.0)
    let (_, nb) = on(joint.b.panel, pb, rip.b.0)
    let ends = (start, on(joint.a.panel, pa, rip.a.1).0)
    let way = unit_of(ends.1 - ends.0)
    // `e` with the first panel on its left seen from outside
    let e = -way
    let (wx, wy) = (na.cross(e), e.cross(nb))
    let plane = match (wx - wy).normalized() {
      Some(m) if wx.dot(m) > 1.0e-9 => Some(m)
      _ => None
    }
    out.push({
      panels: (joint.a.panel, joint.b.panel),
      ends,
      planes: (plane, plane),
      ways: (way, way),
      gap: rip.lap.between(),
    })
  }
  out
}

///|
fn bend_corners(
  bent : Array[BendEdge],
  near : (@values.Vec3, @values.Vec3) -> Bool,
) -> Array[BendCorner] raise SheetError {
  let ends = []
  for i in 0..<bent.length() {
    ends.push((i, 0))
    ends.push((i, 1))
  }
  let out = []
  for n, x in ends {
    let (i, e) = x
    let bi = at(bent, i)
    let v = bi.end(e)
    for m in (n + 1)..<ends.length() {
      let (k, f) = at(ends, m)
      let bk = at(bent, k)
      if k == i || !near(bk.end(f), v) {
        continue
      }
      let panel = if bk.on(bi.a.panel) is Some(_) {
        bi.a.panel
      } else if bk.on(bi.b.panel) is Some(_) {
        bi.b.panel
      } else {
        continue
      }
      guard (bi.on(panel), bk.on(panel)) is (Some((ai, si)), Some((ak, sk))) else {
        continue
      }
      let di = if e == 0 { ai.dir } else { -ai.dir }
      let dk = if f == 0 { ak.dir } else { -ak.dir }
      if !(dk.dot2(ai.dir.left().scale(si)) > 1.0e-9 &&
        di.dot2(ak.dir.left().scale(sk)) > 1.0e-9) {
        continue
      }
      let line = (a : Anchor, s : Double, back : Double) => {
        a.origin + a.dir.left().scale(s * back)
      }
      guard cross_lines(
          line(ai, si, bi.setback),
          ai.dir,
          line(ak, sk, bk.setback),
          ak.dir,
        )
        is Some(c) else {
        continue
      }
      out.push({
        ends: ((i, e), (k, f)),
        v,
        panel,
        at: ((c - ai.origin).dot2(ai.dir), (c - ak.origin).dot2(ak.dir)),
      })
    }
  }
  out
}

///|
/// Where a bend's free end meets each panel's side: how far along its anchors, and whether the
/// side runs on across the panel's tangent line. None for a panel that runs on past the end.
fn Sheet::side_at(
  self : Sheet,
  b : BendEdge,
  on_a : Bool,
  end : Double,
  tol : Double,
) -> (Double, Bool)? raise SheetError {
  let t = self.rule.thickness
  let bend = b.bend
  let width = bend.allowance(self.rule)
  let setback = b.setback
  let reach = (width.abs() + setback + t) * 4.0
  let (an, into, base, sign, tangent) = if on_a {
    (b.a, b.a.dir.left(), 0.0, -1.0, -setback)
  } else {
    (b.b, -b.b.dir.left(), width - 2.0 * setback, 1.0, width - setback)
  }
  let region = at(self.panels, an.panel).region
  let flat = (p : @values.Vec2) => {
    let q = p - an.origin
    v2(q.dot2(an.dir), base + sign * q.dot2(into))
  }
  // the outline's edges, straight runs of them made one
  let lines : Array[Array[(@values.Vec2, @values.Vec2)?]] = []
  let loops = [region.outer]
  loops.append(region.holes)
  let one = (x : (@values.Vec2, @values.Vec2), y : (@values.Vec2, @values.Vec2)) => {
    let u = x.1 - x.0
    let w = y.1 - y.0
    x.1.dist2(y.0) <= tol &&
    u.dot2(w) > 0.0 &&
    u.cross2(w).abs() <= tol * fmax(u.len2(), w.len2())
  }
  for l in loops {
    let out : Array[(@values.Vec2, @values.Vec2)?] = []
    for g in l.segs {
      let next = match g {
        Line(a~, b~) => Some((flat(a), flat(b)))
        _ => None
      }
      match (out.last(), next) {
        (Some(Some(x)), Some(y)) if one(x, y) =>
          out[out.length() - 1] = Some((x.0, y.1))
        _ => out.push(next)
      }
    }
    if out.length() > 2 &&
      out.last() is Some(Some(x)) &&
      out.get(0) is Some(Some(y)) &&
      one(x, y) {
      ignore(out.pop())
      out[0] = Some((x.0, y.1))
    }
    lines.push(out)
  }
  let meets = (g : (@values.Vec2, @values.Vec2)) => {
    let d = g.1 - g.0
    if d.y.abs() <= 1.0e-9 * (d.x.abs() + d.y.abs()) {
      None
    } else {
      let s = g.0.x + d.x * (tangent - g.0.y) / d.y
      if (s - end).abs() <= reach {
        Some(s)
      } else {
        None
      }
    }
  }
  let crosses = (g : (@values.Vec2, @values.Vec2)) => {
    let h0 = g.0.y - tangent
    let h1 = g.1.y - tangent
    (h0 < 0.0) != (h1 < 0.0) && h0.abs() > tol && h1.abs() > tol
  }
  let on_anchor = (p : @values.Vec2) => (p.y - base).abs() <= tol
  let mut beside : (Double, Double, Bool)? = None
  for segs in lines {
    let n = segs.length()
    for k, s in segs {
      guard s is Some((p, q)) && on_anchor(p) && on_anchor(q) else { continue }
      for x in [(p, segs[(k + n - 1) % n]), (q, segs[(k + 1) % n])] {
        guard x.1 is Some(g) else { continue }
        let d = g.1 - g.0
        let slant = if d.y.abs() > 1.0e-9 * (d.x.abs() + d.y.abs()) {
          (d.x / d.y * base).abs()
        } else {
          0.0
        }
        let off = (x.0.x - end).abs()
        if off <= slant + tol &&
          (beside is None || (beside is Some((o, _, _)) && off < o)) &&
          meets(g) is Some(s) {
          beside = Some((off, s, crosses(g)))
        }
      }
    }
  }
  if beside is Some((_, s, across)) {
    return Some((s, across))
  }
  let mut found : (Double, Bool)? = None
  for segs in lines {
    for s in segs {
      guard s is Some(g) else { continue }
      let d = g.1 - g.0
      if d.y.abs() <= 1.0e-9 * (d.x.abs() + d.y.abs()) {
        continue
      }
      // its line through the end on the anchor's line, and into the band
      let through = g.0.x + d.x * (base - g.0.y) / d.y
      if (through - end).abs() > tol {
        continue
      }
      if fmax(g.0.y, g.1.y) < fmin(base, tangent) - tol ||
        fmin(g.0.y, g.1.y) > fmax(base, tangent) + tol {
        continue
      }
      if meets(g) is Some(s) {
        let across = crosses(g)
        if across || !(found is Some((_, true))) {
          found = Some((s, across))
        }
      }
    }
  }
  found
}

///|
/// Every bend's ends settled again: `settle`. Gives what was not cut, in the original's words.
fn Sheet::settle(
  self : Sheet,
  torn_ends~ : Array[(Int32, Int32, Bool)] = [],
) -> (Sheet, Array[String]) raise SheetError {
  let rule = self.rule
  let t = rule.thickness
  let places = self.places()
  let mut size = 1.0
  for p in self.panels {
    size = fmax(size, size_of(p.region))
  }
  let tol = fmax(size * 1.0e-6, 1.0e-6)
  let near = (p : @values.Vec3, q : @values.Vec3) => p.dist(q) <= tol * 10.0
  let bent = self.bend_edges(places)
  let rips = self.rip_edges(places)
  let shape_of = (j : Int32) => {
    let mut shape = rule.bend_relief
    for r in self.bend_reliefs {
      if r.0 == j {
        shape = r.1
      }
    }
    shape
  }
  let bend_end = (j : Int32) => {
    match shape_of(j) {
      Rectangular =>
        Slot(width=rule.relief_width, depth=rule.relief_depth, round=false)
      Obround =>
        Slot(width=rule.relief_width, depth=rule.relief_depth, round=true)
      Tear => Bare
    }
  }
  let ends = bent.map(b => {
    let slot = bend_end(b.joint)
    [(0.0, 0.0, slot), (b.bend.length, b.bend.length, slot)]
  })
  let notes = []
  let corners : Array[Corner] = []
  let found = bend_corners(bent, near)
  let settled = bent.map(_ => [false, false])
  let rip_cut = (b : BendEdge, e : Int32, side : (Int32, Int32) -> Double?) => {
    guard (b.ends.1 - b.ends.0).normalized() is Some(d) else { return None }
    let (v, into) = if e == 0 { (b.ends.0, d) } else { (b.ends.1, -d) }
    let mut most : Double? = None
    for r in rips {
      let (way, plane) = if near(r.ends.0, v) {
        (r.ways.0, r.planes.0)
      } else if near(r.ends.1, v) {
        (r.ways.1, r.planes.1)
      } else {
        continue
      }
      if way.dot(into).abs() > 1.0 - 1.0e-9 {
        continue
      }
      guard plane is Some(m) && side(r.panels.0, r.panels.1) is Some(s) else {
        continue
      }
      if bend_cut(v, into, m.scale(s), b.normals, b.bend, t, r.gap) is Some(x) {
        most = match most {
          Some(y) => Some(fmax(x, y))
          None => Some(x)
        }
      }
    }
    most
  }
  for k in found {
    let joints = (at(bent, k.ends.0.0).joint, at(bent, k.ends.1.0).joint)
    let mut relief = rule.corner_relief
    let mut across = rule.corner_relief_size
    for r in self.corner_reliefs {
      if r.0 == joints.0 || r.0 == joints.1 {
        relief = r.1
        across = r.2
      }
    }
    let mut torn : Array[(Double, Double, Relief)]? = None
    match relief {
      Tear => {
        match self.tear(bent, places, rips, k, near) {
          Ok(x) => torn = x
          Err(why) =>
            notes.push("the corner at \{spot(k.v)} keeps its notch: \{why}")
        }
        corners.push({ joints, relief, size: across, })
      }
      Notch => corners.push({ joints, relief, size: across, })
      Round | Rectangular => {
        let left = [(k.ends.0, k.at.0), (k.ends.1, k.at.1)].map(x => {
          let l = at(bent, x.0.0).bend.length
          if x.0.1 == 0 {
            l - x.1
          } else {
            x.1
          }
        })
        if !(across >= MIN_RELIEF) {
          notes.push(
            "no corner relief at \{spot(k.v)}: the relief size \{decimals(across, 4)} mm is below 0.01 mm",
          )
        } else if fmin(at(left, 0), at(left, 1)) <= across / 2.0 + 1.0e-6 {
          notes.push(
            "no corner relief at \{spot(k.v)}: a relief \{decimals(across, 3)} mm across would take a whole bend away",
          )
        } else {
          corners.push({ joints, relief, size: across, })
        }
      }
    }
    let walls = (
      at(bent, k.ends.0.0).other(k.panel),
      at(bent, k.ends.1.0).other(k.panel),
    )
    for n in 0..<2 {
      let ((i, e), along) = if n == 0 {
        (k.ends.0, k.at.0)
      } else {
        (k.ends.1, k.at.1)
      }
      let (wall, partner) = if n == 0 { walls } else { (walls.1, walls.0) }
      let b = at(bent, i)
      let side = (ra : Int32, rb : Int32) => {
        if ra == wall && rb != partner {
          Some(1.0)
        } else if rb == wall && ra != partner {
          Some(-1.0)
        } else {
          None
        }
      }
      let value = match torn {
        Some(torn) => at(torn, n)
        None => {
          let x = match rip_cut(b, e, side) {
            Some(s) if e == 0 => fmax(along, s)
            Some(s) => fmin(along, b.bend.length - s)
            None => along
          }
          (x, x, Notched)
        }
      }
      let slots = at(ends, i)
      let was = at(slots, e)
      let next = if at(at(settled, i), e) && was != value {
        let back = if e == 0 { fmax } else { fmin }
        let x = back(back(was.0, was.1), back(value.0, value.1))
        (x, x, Notched)
      } else {
        value
      }
      put(slots, e, next)
      put(at(settled, i), e, true)
    }
  }
  for i, b in bent {
    for e in 0..<2 {
      if at(at(settled, i), e) {
        continue
      }
      let mine = (p : Int32) => p == b.a.panel || p == b.b.panel
      let side = (ra : Int32, rb : Int32) => {
        if mine(ra) {
          Some(1.0)
        } else if mine(rb) {
          Some(-1.0)
        } else {
          None
        }
      }
      let length = b.bend.length
      let slots = at(ends, i)
      if rip_cut(b, e, side) is Some(s) {
        let a = if e == 0 { s } else { length - s }
        put(slots, e, (a, a, Notched))
        continue
      }
      let end = if e == 0 { 0.0 } else { length }
      let n = self.side_at(b, true, end, tol)
      let f = self.side_at(b, false, end, tol)
      if n is None && f is None {
        continue
      }
      let along = (x : (Double, Bool)?) => {
        match x {
          Some((s, _)) => s
          None => end
        }
      }
      let relief = if n is Some((_, true)) && f is Some((_, true)) {
        Outlined
      } else {
        at(slots, e).2
      }
      if relief is Bare &&
        shape_of(b.joint) is Tear &&
        (n is None) != (f is None) {
        torn_ends.push((b.joint, e, n is None))
      }
      put(slots, e, (along(n), along(f), relief))
    }
  }
  let out = { ..self.copy(), corners, }
  for i, b in bent {
    let slots = at(ends, i)
    let (n0, f0, r0) = at(slots, 0)
    let (n1, f1, r1) = at(slots, 1)
    if n0 >= n1 && f0 >= f1 {
      raise Refused(
        "the bend at \{spot(b.ends.0.lerp(b.ends.1, 0.5))} is cut away by the rips at its ends",
      )
    }
    put(out.joints, b.joint, {
      ..at(out.joints, b.joint),
      kind: Bent({ ..b.bend, near: (n0, n1), far: (f0, f1), relief: (r0, r1), }),
    })
  }
  (out, notes)
}

///|
/// Relief sizes below this (mm) are not cut.
const MIN_RELIEF : Double = 0.01
