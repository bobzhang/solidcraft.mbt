// The edge flange, ported from crates/doc/src/sheet_surface_features.rs (`flanges_on`,
// `clear_of_neighbours`, `add_hem_on`) and `SheetFlange` of crates/doc/src/eval_more.rs.

///|
/// An edge to flange: a point on it (the middle of the named edge, or where it was picked), and
/// its own height and angle (radians) where it has them.
pub(all) struct FlangeEdge {
  at : @values.Vec3
  height : Double?
  angle : Double?
}

///|
/// The edge at `at`, with the feature's height and angle.
pub fn FlangeEdge::at(at : @values.Vec3) -> FlangeEdge {
  { at, height: None, angle: None, }
}

///|
priv struct Run {
  toward : Bool
  sharp : Double
  leg : Double
  by : Double
  square : (Bool, Bool)
  anchor : (@values.Vec2, @values.Vec2)
  strip : (@values.Vec2, @values.Vec2)
  slants : (Double, Double)
  setback : (Double, Double)
  extension : (Double, Double)
}

///|
priv struct Asked {
  height : Double
  angle : Double
  radius : Double
  position : Position
  from : HeightFrom
  flip : Bool
  offset : Double
  /// At the edge's end `b`, then at its end `a`: a feature's start and end.
  setback : (Double, Double)
  extension : (Double, Double)
}

///|
/// How far past the end `p` of an edge along `d` a bend across that end sets the edge's flat back.
fn Sheet::bent_back(
  self : Sheet,
  panel : Int32,
  p : @values.Vec2,
  d : @values.Vec2,
) -> Double {
  let mut most = 0.0
  for j in self.joints {
    guard j.kind is Bent(bend) else { continue }
    for an in [j.a, j.b] {
      let along = (p - an.origin).dot2(an.dir)
      let across = an.dir.cross2(d).abs()
      if an.panel == panel &&
        across > 1.0e-6 &&
        an.dir.cross2(p - an.origin).abs() <= 1.0e-6 &&
        along >= -1.0e-6 &&
        along <= bend.length + 1.0e-6 {
        most = fmax(most, bend.setback(self.rule) / across)
        break
      }
    }
  }
  most
}

///|
/// A flange on the free edge `e`: the panel's edge moved to where the bend wants it, the new
/// panel and its bend added. Gives the bend's joint. The sheet is changed in place.
fn Sheet::flange_on(
  self : Sheet,
  e : FreeEdge,
  want : Asked,
  name : (String, String),
) -> (Int32, SquareSides?) raise SheetError {
  let { angle, radius, .. } = want
  guard angle > 1.0e-6 && angle <= PI - 1.0e-6 else {
    raise Refused("the flange angle must be between 0 and 180°")
  }
  guard want.offset.is_finite() else {
    raise Refused("the flange offset must be a finite length")
  }
  guard radius >= 0.0 else {
    raise Refused("the bend radius must not be negative")
  }
  guard radius > 0.0 else { raise Refused(KNIFE_EDGE) }
  let run = self.plan(e, want)
  let (origin, to) = run.anchor
  let d = way2(e.a, e.b)
  let t = self.rule.thickness
  let len = (to - origin).dot2(d)
  if (run.by > 0.0 || run.by < -t - 1.0e-9) &&
    (run.strip.1 - run.strip.0).dot2(d) > 1.0e-9 {
    self.move_stretch(e.panel, run.strip, run.anchor, run.by)
  }
  let k0 = if run.square.0 { 0.0 } else { run.slants.0 }
  let k1 = if run.square.1 { 0.0 } else { run.slants.1 }
  let depth = fmax(run.leg, 0.0) + run.sharp
  let (p0, p1) = (0.0, len)
  let (q0, q1) = (k0 * depth, len + k1 * depth)
  // sides that would cross are laid on square until its corners are closed
  let crossing = !(len > 1.0e-9 && q1 - q0 > 1.0e-9)
  let (q0, q1) = if crossing { (p0, p1) } else { (q0, q1) }
  let (e0, e1) = run.extension
  let tangent = -fmin(run.sharp, depth)
  let ps = [v2(p0, 0.0)]
  if e0 > 0.0 {
    ps.append([v2(p0, tangent), v2(p0 - e0, tangent), v2(q0 - e0, -depth)])
  } else {
    ps.push(v2(q0, -depth))
  }
  if e1 > 0.0 {
    ps.append([v2(q1 + e1, -depth), v2(p1 + e1, tangent), v2(p1, tangent)])
  } else {
    ps.push(v2(q1, -depth))
  }
  ps.push(v2(p1, 0.0))
  let n = self.panels.length()
  let j = self.joints.length()
  self.panels.push({
    name,
    region: polygon(ps),
    made: ByBend,
    placed: false,
    wound: None,
  })
  self.joints.push({
    a: { panel: e.panel, origin, dir: d, },
    b: { panel: n, origin: v2(0.0, 0.0), dir: v2(1.0, 0.0), },
    kind: Bent({
      angle,
      radius,
      toward: run.toward,
      datum: Sharp,
      length: len,
      near: (0.0, len),
      far: (0.0, len),
      relief: (Bare, Bare),
      k_factor: None,
      roll: None,
      keeps: [],
    }),
  })
  if run.setback.0 > 0.0 || e0 > 0.0 {
    self.kept_ends.push((j, false))
  }
  if run.setback.1 > 0.0 || e1 > 0.0 {
    self.kept_ends.push((j, true))
  }
  let square = if crossing {
    let side = (x : Double) => (v2(x, 0.0), v2(x, -depth))
    Some({ joint: j, slants: (k0, k1), sides: (side(p0), side(p1)), })
  } else {
    None
  }
  (j, square)
}

///|
/// The sides of a flange laid on square because, carried on, they would cross before its far edge:
/// the ways they would go, and where they are.
priv struct SquareSides {
  joint : Int32
  slants : (Double, Double)
  sides : ((@values.Vec2, @values.Vec2), (@values.Vec2, @values.Vec2))
}

///|
/// Gives square sides their way back once the corners are closed. One another bend met keeps what
/// that made of it; a flange met at neither, or one whose side would cross another, is refused.
fn Sheet::slant_open_sides(
  self : Sheet,
  square : SquareSides,
) -> Unit raise SheetError {
  let closed = "the edges beside it close the flange before it reaches its height"
  guard self.bend(square.joint) is Some((joint, bend)) else { return }
  let an = joint.b
  let met = (
    self.side_met(an.panel, square.sides.0),
    self.side_met(an.panel, square.sides.1),
  )
  if !met.0 && !met.1 {
    raise Refused(closed)
  }
  for
    x in [(0.0, square.slants.0, met.0), (bend.length, square.slants.1, met.1)] {
    let (end, slant, met) = x
    if slant == 0.0 || met {
      continue
    }
    let panel = at(self.panels, an.panel)
    guard to_line(
        panel.region,
        an,
        -1.0,
        end,
        end,
        an.dir.scale(slant) - an.dir.left(),
        0.0,
      )
      is Some(moved) else {
      raise Refused(closed)
    }
    put(self.panels, an.panel, { ..panel, region: moved.region, })
  }
}

///|
/// Whether closing the corners met a side: the panel's outline no longer has it, or a rip starts
/// at its foot.
fn Sheet::side_met(
  self : Sheet,
  i : Int32,
  side : (@values.Vec2, @values.Vec2),
) -> Bool {
  guard self.panels.get(i) is Some(panel) else { return true }
  let (foot, top) = side
  let kept = panel.region.outer.segs.any(s => {
    s is Line(a~, b~) && ((a == foot && b == top) || (a == top && b == foot))
  })
  let ripped = self.joints.any(j => {
    j.kind is Ripped(r) &&
    (
      (j.a.panel == i && (r.a.0 == foot || r.a.1 == foot)) ||
      (j.b.panel == i && (r.b.0 == foot || r.b.1 == foot))
    )
  })
  !kept || ripped
}

///|
/// Where the bend of a flange on `e` lies: the lines of `flanges_on` before it changes anything.
fn Sheet::plan(
  self : Sheet,
  e : FreeEdge,
  want : Asked,
) -> Run raise SheetError {
  let rule = self.rule
  let t = rule.thickness
  let { angle, radius, offset, from, .. } = want
  let (a, b) = (e.a, e.b)
  let d = way2(a, b)
  let out = -d.left()
  let setback = (want.setback.1, want.setback.0)
  let extension = (want.extension.1, want.extension.0)
  let slants = self.edge_slants(e, d)
  let region = at(self.panels, e.panel).region
  // on a hole's edge the flange gives up the relief's width at each corner of the hole
  let (segs, k, hole) = edge_loop(region, a, b)
  let width = if hole && rule.relief_width >= MIN_RELIEF {
    rule.relief_width
  } else {
    0.0
  }
  let parted = if hole && width > 0.0 && k is Some(k) {
    let n = segs.length()
    let into = (p : @values.Vec2, corner : @values.Vec2) => {
      (p - corner).unit2() is Some(w) && w.dot2(out) < -0.1
    }
    (
      into(segs[(k + n - 1) % n].point_at(1.0 - 1.0e-3), a),
      into(segs[(k + 1) % n].point_at(1.0e-3), b),
    )
  } else {
    (false, false)
  }
  let inset = (
    if parted.0 {
      0.0
    } else {
      width
    },
    if parted.1 {
      0.0
    } else {
      width
    },
  )
  let half = @det.tan(angle / 2.0)
  let start = want.position.start(angle~, radius~, thickness=t) - offset
  let toward = e.far_face != want.flip
  let sharp = if toward { (radius + t) * half } else { radius * half }
  let before = from.before_leg(angle~, radius~, thickness=t)
  let leg = want.height - before
  guard leg >= -1.0e-9 else {
    let datum = match from {
      Outer => ""
      Inner => " from the inner sharp"
      Tangent => " from the bend's tangent"
    }
    raise Refused(
      "the flange height\{datum} must be at least \{decimals(before, 3)} mm for this bend",
    )
  }
  // the panel must reach as far behind the edge as the bend starts inside it
  let mut deep = 0.0
  for s in region.outer.segs {
    for p in extremes(s, [out]) {
      deep = fmax(deep, -(p - a).dot2(out))
    }
  }
  guard deep >= start - 1.0e-6 else {
    raise Refused(
      "the sheet must reach at least \{decimals(start, 3)} mm in from the edge for this bend to start on it: it reaches \{decimals(deep, 3)} mm",
    )
  }
  let by = sharp - start
  let round = self.round_ends(e, d, start)
  let p = a + d.scale(round.0.unwrap_or(slants.0 * by)) + out.scale(by)
  let q = b + d.scale(round.1.unwrap_or(slants.1 * by)) + out.scale(by)
  let set = (setback.0 > 0.0, setback.1 > 0.0)
  let back_a = self.bent_back(e.panel, a, d)
  let back_b = self.bent_back(e.panel, b, d)
  let x0 = if set.0 { a + d.scale(setback.0 + back_a) } else { a }
  let x1 = if set.1 { b - d.scale(setback.1 + back_b) } else { b }
  let mut anchor = (
    if set.0 {
      x0 + out.scale(by)
    } else {
      p + d.scale(inset.0)
    },
    if set.1 {
      x1 + out.scale(by)
    } else {
      q - d.scale(inset.1)
    },
  )
  let mut strip = (
    if set.0 {
      x0
    } else {
      a + d.scale(round.0.unwrap_or(0.0) + inset.0)
    },
    if set.1 {
      x1
    } else {
      b + d.scale(round.1.unwrap_or(0.0) - inset.1)
    },
  )
  let mut stopped = (false, false)
  if by > 1.0e-9 {
    // where a mitre's rip ends at this edge's end, the strip starts on the mitre's inner line
    let past_rip = (p : @values.Vec2, into : @values.Vec2) => {
      let mut most = 0.0
      for j in self.joints {
        guard j.kind is Ripped(rip) else { continue }
        for x in [(j.a.panel, true), (j.b.panel, false)] {
          guard x.0 == e.panel &&
            lap_band(rip, x.1, t) is Some(band) &&
            band.cut > ON_LAP else {
            continue
          }
          let far = band.start + band.way.scale(band.length)
          if !((band.start.dist2(p) <= ON_LAP || far.dist2(p) <= ON_LAP) &&
            band.into.dot2(into) > 0.0) {
            continue
          }
          let inner = band.start + band.into.scale(band.cut)
          if cross_lines(p, d, inner, band.way) is Some(x) {
            most = fmax(most, (x - p).dot2(into))
          }
        }
      }
      most
    }
    let s0 = fmax(
      past_rip(a, d) - (if set.0 { setback.0 + back_a } else { 0.0 }),
      0.0,
    )
    let s1 = fmax(
      past_rip(b, -d) - (if set.1 { setback.1 + back_b } else { 0.0 }),
      0.0,
    )
    anchor = (anchor.0 + d.scale(s0), anchor.1 - d.scale(s1))
    strip = (strip.0 + d.scale(s0), strip.1 - d.scale(s1))
  }
  // a bend turning the other way at an end of the edge: this one stops at its tangent line
  let edge_len = a.dist2(b)
  let base = a + out.scale(by)
  let band_lines = [a, base, base + d.left().scale(sharp)]
  for joint in self.joints {
    guard joint.kind is Bent(ob) && ob.datum is Sharp && ob.toward != toward else {
      continue
    }
    let (on_q, side_q) = if joint.a.panel == e.panel {
      (joint.a, 1.0)
    } else if joint.b.panel == e.panel {
      (joint.b, -1.0)
    } else {
      continue
    }
    guard cross_lines(a, d, on_q.origin, on_q.dir) is Some(c) else { continue }
    let reach = (ob.radius + t) * @det.tan(ob.angle / 2.0) +
      (radius + t) * half +
      t
    let s_edge = (c - a).dot2(d)
    let at_start = s_edge < edge_len / 2.0
    let e_edge = if at_start { 0.0 } else { edge_len }
    if (s_edge - e_edge).abs() > reach {
      continue
    }
    let in_q = on_q.dir.left().scale(side_q)
    let tan_q = on_q.origin + in_q.scale(ob.setback(rule))
    let mut q_min = @double.infinity
    let mut q_max = @double.neg_infinity
    for o in band_lines {
      for l in [on_q.origin, tan_q] {
        if cross_lines(o, d, l, on_q.dir) is Some(h) {
          let q = (h - on_q.origin).dot2(on_q.dir)
          q_min = fmin(q_min, q)
          q_max = fmax(q_max, q)
        }
      }
    }
    if q_max <= -1.0e-6 || q_min >= ob.length + 1.0e-6 {
      continue
    }
    let s_q = (c - on_q.origin).dot2(on_q.dir)
    let into_self = if at_start { d } else { -d }
    let into_other = if s_q < ob.length / 2.0 { on_q.dir } else { -on_q.dir }
    if !(into_other.dot2(d.left()) > 1.0e-9 && into_self.dot2(in_q) > 1.0e-9) {
      continue
    }
    let mut cut = if at_start { @double.neg_infinity } else { @double.infinity }
    for o in band_lines {
      if cross_lines(o, d, tan_q, on_q.dir) is Some(h) {
        let s = (h - o).dot2(d)
        cut = if at_start { fmax(cut, s) } else { fmin(cut, s) }
      }
    }
    guard cut.is_finite() else { continue }
    if at_start {
      if cut > (anchor.0 - base).dot2(d) + 1.0e-9 {
        anchor = (base + d.scale(cut), anchor.1)
        stopped = (true, stopped.1)
      }
      if cut > (strip.0 - a).dot2(d) + 1.0e-9 {
        strip = (a + d.scale(cut), strip.1)
      }
    } else {
      if cut < (anchor.1 - base).dot2(d) - 1.0e-9 {
        anchor = (anchor.0, base + d.scale(cut))
        stopped = (stopped.0, true)
      }
      if cut < (strip.1 - a).dot2(d) - 1.0e-9 {
        strip = (strip.0, a + d.scale(cut))
      }
    }
  }
  guard (anchor.1 - anchor.0).dot2(d) > 1.0e-9 else {
    if fmax(inset.0, inset.1) > 0.0 {
      raise Refused(
        "a flange on a hole's edge gives up the bend relief's width, \{decimals(width, 3)} mm, at each corner of the hole: this edge, \{decimals(edge_len, 3)} mm long, leaves it no width",
      )
    }
    raise Refused(
      "the edge's neighbours leave its flange no length at its bend",
    )
  }
  {
    toward,
    sharp,
    leg,
    by,
    square: (
      stopped.0 || set.0 || extension.0 > 0.0,
      stopped.1 || set.1 || extension.1 > 0.0,
    ),
    anchor,
    strip,
    slants,
    setback,
    extension,
  }
}

///|
/// How far a region reaches from `o` along `into`.
fn reach_from(
  r : @values.Region2,
  o : @values.Vec2,
  into : @values.Vec2,
) -> Double {
  let mut far = 0.0
  for s in r.outer.segs {
    for p in extremes(s, [into]) {
      far = fmax(far, (p - o).dot2(into))
    }
  }
  far
}

///|
/// Keeps the flanges `made` clear of the panels a mitre parts from their own:
/// `clear_of_neighbours`.
fn Sheet::clear_of_neighbours(
  self : Sheet,
  made : Array[Int32],
) -> Unit raise SheetError {
  let t = self.rule.thickness
  let places = self.places()
  let mut size = 1.0
  for p in self.panels {
    size = fmax(size, size_of(p.region))
  }
  let tol = size * 1.0e-7
  let cuts = []
  for j in made {
    guard self.bend(j) is Some((joint, nb)) else { continue }
    let (on_p, on_f) = (joint.a, joint.b)
    let (p, f) = (on_p.panel, on_f.panel)
    let (pp, pf) = (at(places, p), at(places, f))
    for end in [0.0, nb.length] {
      let (vp, vf) = (on_p.point(end), on_f.point(end))
      let ends_at = (s : (@values.Vec2, @values.Vec2)) => {
        s.0.dist2(vf) <= tol || s.1.dist2(vf) <= tol
      }
      let closed = self.joints.any(x => {
        x.kind is Ripped(r) &&
        ((x.a.panel == f && ends_at(r.a)) || (x.b.panel == f && ends_at(r.b)))
      })
      if closed {
        continue
      }
      let reach = (nb.radius + t) * @det.tan(nb.angle / 2.0) + t
      let mut beside : Int32? = None
      for x in self.joints {
        guard x.kind is Ripped(r) && beside is None else { continue }
        if x.a.panel == p && from_stretch(vp, r.a.0, r.a.1) <= reach {
          beside = Some(x.b.panel)
        } else if x.b.panel == p && from_stretch(vp, r.b.0, r.b.1) <= reach {
          beside = Some(x.a.panel)
        }
      }
      guard beside is Some(q) && q != f else { continue }
      let pq = at(places, q)
      let side = (pl : @geom.Rigid3, x : @values.Vec3) => {
        let z = (x - pl.shift).dot(pl.z)
        if z > t {
          1.0
        } else if z < 0.0 {
          -1.0
        } else {
          0.0
        }
      }
      let into = -on_f.dir.left()
      let height = reach_from(at(self.panels, f).region, on_f.origin, into)
      let mid_f = placed(
        pf,
        on_f.point(nb.length / 2.0) + into.scale(height / 2.0),
        0.0,
      )
      let sp = side(pp, mid_f)
      let sq = side(pq, placed(pp, on_p.point(nb.length / 2.0), 0.0))
      if sp == 0.0 || sq == 0.0 {
        continue
      }
      let (n_p, n_q) = (pp.z.scale(sp), pq.z.scale(sq))
      let face_q = pq.shift +
        (if sq > 0.0 { pq.z.scale(t) } else { v3(0.0, 0.0, 0.0) })
      let keep = (n_q - n_p).len() * fmax(self.rule.gap, 0.0) / 2.0
      let clear = (x : @values.Vec3) => n_q.dot(x - face_q) - keep
      let way = if end == 0.0 { on_p.dir } else { -on_p.dir }
      let v = placed(pp, vp, 0.0)
      guard bend_cut(
          v,
          placed_way(pp, way),
          n_q,
          (-pp.z, -pf.z),
          nb,
          t,
          2.0 * -clear(v),
        )
        is Some(u_bend) else {
        continue
      }
      let along = if end == 0.0 { on_f.dir } else { -on_f.dir }
      let gauge = (u : Double, y : Double) => {
        let x = vf + along.scale(u) + into.scale(y)
        fmin(clear(placed(pf, x, 0.0)), clear(placed(pf, x, t)))
      }
      let per_u = gauge(1.0, 0.0) - gauge(0.0, 0.0)
      if !(per_u > 1.0e-9) {
        continue
      }
      let start = fmin(nb.setback(self.rule), height)
      let need = (y : Double) => fmax(-gauge(0.0, y) / per_u, 0.0)
      let (u0, u1) = (need(start), need(height))
      if !(u_bend > 1.0e-9 || u0 > 1.0e-9 || u1 > 1.0e-9) {
        continue
      }
      let u0 = if (u0 - u_bend).abs() < 1.0e-9 { u_bend } else { u0 }
      let side = if u0 > 1.0e-9 || u1 > 1.0e-9 {
        Some(
          (
            vf + along.scale(u0) + into.scale(start),
            vf + along.scale(u1) + into.scale(height),
          ),
        )
      } else {
        None
      }
      cuts.push((j, end, u_bend, side))
    }
  }
  let cant = "a flange runs into the panel beside its own, and its side can't be cut back"
  for c in cuts {
    let (j, end, u_bend, side) = c
    guard side is Some((a, b)) &&
      self.bend(j) is Some((joint, _)) &&
      (b - a).unit2() is Some(m) else {
      continue
    }
    let on_f = joint.b
    guard cross_lines(on_f.origin, on_f.dir, a, m) is Some(c) else { continue }
    let s = (c - on_f.origin).dot2(on_f.dir)
    let region = at(self.panels, on_f.panel).region
    guard to_line(region, on_f, -1.0, end, s, m, 0.0) is Some(moved) else {
      raise Refused(cant)
    }
    let vf = on_f.point(end)
    let along = if end == 0.0 { on_f.dir } else { -on_f.dir }
    let into = -on_f.dir.left()
    let foot = on_f.point(s)
    let past = (p : @values.Vec2) => (p - vf).dot2(along) < u_bend - 1.0e-9
    let region = if past(foot) || past(a) {
      let p0 = vf + along.scale(u_bend)
      let path = [p0, p0 + into.scale((a - vf).dot2(into)), a]
      guard foot_moved(moved.region, foot, path, on_f, tol) is Some(r) else {
        raise Refused(cant)
      }
      r
    } else {
      moved.region
    }
    self.set_region(on_f.panel, region)
  }
  for c in cuts.rev() {
    let (j, end, u, _) = c
    guard self.bend(j) is Some((_, bend)) else { continue }
    guard bend.length - u > 1.0e-6 else {
      raise Refused(
        "a flange runs into the panel beside its own: keeping clear of it would cut its bend away",
      )
    }
    self.to_corner(j, if end == 0.0 { u } else { bend.length - u }, end)
  }
}

///|
/// The outline with the corner `from` on the anchor's line led along `path` instead.
fn foot_moved(
  region : @values.Region2,
  from : @values.Vec2,
  path : Array[@values.Vec2],
  an : Anchor,
  tol : Double,
) -> @values.Region2? {
  let segs = region.outer.segs
  let n = segs.length()
  guard segs.search_by(s => s.end().dist2(from) <= tol) is Some(k) else {
    return None
  }
  let next = (k + 1) % n
  guard segs[k] is Line(a=p, ..) && segs[next] is Line(b=q, ..) else {
    return None
  }
  let chain = [p]
  let on_line = (p - an.origin).cross2(an.dir).abs() <= tol
  for x in (if on_line { path } else { path.rev() }) + [q] {
    if chain.last() is Some(l) && l.dist2(x) > tol {
      chain.push(x)
    }
  }
  let lines : Array[@values.Seg2] = []
  for i in 1..<chain.length() {
    lines.push(Line(a=chain[i - 1], b=chain[i]))
  }
  guard lines.pop() is Some(last) else { return None }
  let out = segs.copy()
  out[next] = last
  let all = out[:k].to_owned() + lines + out[k + 1:].to_owned()
  if crossed(all) {
    return None
  }
  Some({ outer: { segs: all, }, holes: region.holes, })
}

///|
/// Flanges on free edges of the sheet, each bent at `radius` (the rule's where none is given) by
/// `angle` (radians, a right angle where none is given), their corners mitred.
///
/// `setback` and `extension`: how far the flange stops short of the edge's start and end, or runs
/// past them; the start is where the edge starts running with the material on its left, seen from
/// outside the sheet's surface. `corner_relief`: a relief of the feature's own at its corners.
pub fn Sheet::flange(
  self : Sheet,
  edges : Array[FlangeEdge],
  height~ : Double,
  angle~ : Double = PI / 2.0,
  radius? : Double,
  position~ : Position = Inside,
  height_from~ : HeightFrom = Outer,
  flip~ : Bool = false,
  offset~ : Double = 0.0,
  setback~ : (Double, Double) = (0.0, 0.0),
  extension~ : (Double, Double) = (0.0, 0.0),
  corner_relief? : (CornerRelief, Double),
  bend_relief? : BendRelief,
  k_factor? : Double,
  allowance? : Double,
  feature~ : String,
) -> Made raise SheetError {
  self.refuse_wound()
  guard !self.unfolded else {
    raise Refused("refold the sheet before adding flanges")
  }
  guard !edges.is_empty() else { raise Broken("a flange on no edge") }
  let radius = radius.unwrap_or(self.rule.bend_radius)
  let t = self.rule.thickness
  for x in [setback.0, setback.1, extension.0, extension.1] {
    guard x.is_finite() && x >= 0.0 else {
      raise Refused("a flange's set-backs and extensions must be zero or more")
    }
  }
  if k_factor is Some(_) && allowance is Some(_) {
    raise Refused("give the flange a K-factor or a bend allowance, not both")
  }
  if k_factor is Some(k) && !(k >= 0.0 && k <= 1.0) {
    raise Refused(
      "the flange's K-factor must be between 0 and 1 (a bend allowance may give one outside it)",
    )
  }
  if allowance is Some(ba) && !(ba > 0.0 && ba.is_finite()) {
    raise Refused("the flange's bend allowance must be more than 0")
  }
  let sheet = self.copy()
  let took = []
  for x in edges {
    if sheet.take_cuts_at(x.at) is Some(i) && !took.contains(i) {
      took.push(i)
    }
  }
  let before = sheet.copy()
  let picks = []
  for x in edges {
    guard x.height.unwrap_or(height).is_finite() &&
      x.angle.unwrap_or(angle).is_finite() &&
      radius.is_finite() else {
      raise Broken("a flange's length that is no number")
    }
    guard before.free_edge_at(x.at) is Some(e) else {
      raise Refused(no_edge(x.at))
    }
    picks.push((e, x))
  }
  // two picked edges that meet where the sheet turns in are parted by a slit first
  for i, x in picks {
    for k, y in picks {
      if i != k &&
        x.0.panel == y.0.panel &&
        x.0.b.dist2(y.0.a) <= 1.0e-6 &&
        way2(x.0.a, x.0.b).cross2(way2(y.0.a, y.0.b)) < -1.0e-9 {
        raise NotCovered("flanges on two edges that meet at an inside corner")
      }
    }
  }
  let several = picks.length() > 1
  let named = (k : Int32, e : SheetError) => {
    match e {
      Refused(m) if several => SheetError::Refused("edge \{k + 1}: \{m}")
      e => e
    }
  }
  let made = []
  let square = []
  for k, x in picks {
    let (e, own) = x
    let meets = (p : @values.Vec2) => {
      let mut found = false
      for i, y in picks {
        if i != k &&
          y.0.panel == e.panel &&
          (y.0.a.dist2(p) <= 1.0e-9 || y.0.b.dist2(p) <= 1.0e-9) {
          found = true
        }
      }
      found
    }
    let keep = (v : (Double, Double)) => {
      (if meets(e.b) { 0.0 } else { v.0 }, if meets(e.a) { 0.0 } else { v.1 })
    }
    let angle = own.angle.unwrap_or(angle)
    let want : Asked = {
      height: own.height.unwrap_or(height),
      angle,
      radius,
      position,
      from: height_from,
      flip,
      offset,
      setback: keep(setback),
      extension: keep(extension),
    }
    let rim = before.rim_name(e)
    let (j, sides) = sheet.flange_on(e, want, (feature + ":", rim)) catch {
      err => raise named(k, err)
    }
    if sides is Some(s) {
      square.push((k, s))
    }
    let own_k = match (k_factor, allowance) {
      (Some(k), _) => Some(k)
      (_, Some(ba)) => Some((ba / angle - radius) / t)
      _ => None
    }
    if own_k is Some(_) && sheet.bend(j) is Some((joint, bend)) {
      put(sheet.joints, j, {
        ..joint,
        kind: Bent({ ..bend, k_factor: own_k, }),
      })
    }
    if corner_relief is Some((shape, size)) {
      sheet.corner_reliefs.push((j, shape, size))
    }
    if bend_relief is Some(shape) {
      sheet.bend_reliefs.push((j, shape))
    }
    made.push(j)
  }
  let notes = []
  for k, j in made {
    let open = sheet.close_corners(j) catch { err => raise named(k, err) }
    for p in open {
      notes.push("the flanges at \{spot(p)} \{OUTSIDE_BEND_OPEN}")
    }
  }
  for x in square {
    sheet.slant_open_sides(x.1) catch {
      err => raise named(x.0, err)
    }
  }
  sheet.clear_of_neighbours(made)
  sheet.give_back_cuts(before, took)
  sheet.built_whole(feature, notes)
}

///|
fn no_edge(p : @values.Vec3) -> String {
  "no free edge of the sheet lies at \{spot(p)}: pick one on the sheet"
}
