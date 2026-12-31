// The faces' names, ported from crates/doc/src/sheet_face_names.rs (`part`, `rim_edges`,
// `edge_of_bend`, `sketch_line`, `bend_making`, `contour_bend`, `hole_at`) and `sheet_role` of
// crates/doc/src/lineage.rs. The pieces of one face the app tells apart by their neighbours or by
// number (`#1`) have one name here.

///|
/// Whether `x` comes before `y` letter by letter, as the names in an edge's do.
fn before(x : String, y : String) -> Bool {
  let n = if x.length() < y.length() { x.length() } else { y.length() }
  for i in 0..<n {
    match (x.get(i), y.get(i)) {
      (Some(a), Some(b)) if a != b => return a < b
      _ => ()
    }
  }
  x.length() <= y.length()
}

///|
fn on_edge(s : @values.Seg2, p : @values.Vec2, tol : Double) -> Bool {
  s.point_at(fmax(0.0, fmin(1.0, s.closest_param(p)))).dist2(p) <= tol
}

///|
/// The anchor and span of the bend panel `i` is named from: the bend that makes it, or for an
/// open profile's first panel the one the profile goes on with.
fn Sheet::bend_of_panel(
  self : Sheet,
  i : Int32,
) -> (Anchor, (Double, Double))? raise SheetError {
  for j in self.joints {
    if j.kind is Bent(bend) && bend.roll is None && j.b.panel == i {
      return Some((j.b, bend.far))
    }
  }
  if at(self.panels, i).made is Lined {
    for j in self.joints {
      if j.kind is Bent(bend) &&
        bend.roll is None &&
        j.a.panel == i &&
        at(self.panels, j.b.panel).made is Lined &&
        at(self.panels, j.b.panel).name.0 == at(self.panels, i).name.0 {
        return Some((j.a, bend.near))
      }
    }
  }
  None
}

///|
/// What made the straight edge `a`-`b` of panel `i`, in its chart: a sketch line's `side:l1`, or
/// `far`, `end0`, `end1`, `past0`, `past1` of the bend that makes the panel. `outline` holds the
/// lines of the panel's outline.
fn Sheet::rim(
  self : Sheet,
  i : Int32,
  outline : Array[(@values.Vec2, @values.Vec2)],
  a : @values.Vec2,
  b : @values.Vec2,
) -> String? raise SheetError {
  let small = self.rule.thickness * 1.0e-3
  if at(self.panels, i).made is Taken(edges) {
    // The body's own edges, before what the bend that leads here says of its sides.
    let (m, d) = (a.lerp2(b, 0.5), b - a)
    for e in edges {
      if e.0 is Line(a=p, b=q) &&
        on_edge(e.0, m, small) &&
        d.cross2(q - p).abs() <= 1.0e-6 * a.dist2(b) * p.dist2(q) {
        return Some(e.1)
      }
    }
  }
  guard self.bend_of_panel(i) is Some((an, (lo, hi))) else {
    guard at(self.panels, i).made is Drawn(curves) else { return None }
    for c in curves {
      if c.0 is Line(..) && on_edge(c.0, a, small) && on_edge(c.0, b, small) {
        return Some(c.1)
      }
    }
    return None
  }
  let along = (p : @values.Vec2) => (p - an.origin).dot2(an.dir)
  let side = (a : @values.Vec2, b : @values.Vec2) => {
    (a.lerp2(b, 0.5) - an.origin).cross2(an.dir)
  }
  let sum = outline.fold(init=0.0, (s, l) => s + side(l.0, l.1))
  let sign = if sum < 0.0 { -1.0 } else { 1.0 }
  let parallel = (a : @values.Vec2, b : @values.Vec2) => {
    (b - a).unit2() is Some(d) && d.cross2(an.dir).abs() < 1.0e-6
  }
  if !parallel(a, b) {
    return Some(
      if along(a.lerp2(b, 0.5)) < (lo + hi) / 2.0 {
        "end0"
      } else {
        "end1"
      },
    )
  }
  let mut farthest = @double.neg_infinity
  for l in outline {
    if parallel(l.0, l.1) {
      farthest = fmax(farthest, side(l.0, l.1) * sign)
    }
  }
  let off = side(a, b) * sign
  if off >= farthest - small && off > small {
    return Some("far")
  }
  let (s0, s1) = (fmin(along(a), along(b)), fmax(along(a), along(b)))
  if s0 < lo - small {
    Some("past0")
  } else if s1 > hi + small {
    Some("past1")
  } else {
    None
  }
}

///|
/// What made the curved edge `s` of panel `i`, `back` from the flat to its chart, where the panel
/// was read from a body: the edge of the body it lies on.
fn Sheet::round_rim(
  self : Sheet,
  i : Int32,
  back : @geom.Rigid2,
  s : @values.Seg2,
) -> String? raise SheetError {
  guard at(self.panels, i).made is Taken(edges) else { return None }
  let small = self.rule.thickness * 1.0e-3
  let run = [s.start(), s.point_at(0.5), s.end()].map(p => back.point(p))
  for e in edges {
    if !(e.0 is Line(..)) && run.all(p => on_edge(e.0, p, small)) {
      return Some(e.1)
    }
  }
  None
}

///|
fn lines_of(r : @values.Region2) -> Array[(@values.Vec2, @values.Vec2)] {
  let out = []
  for s in r.outer.segs {
    if s is Line(a~, b~) && a.dist2(b) > 1.0e-9 {
      out.push((a, b))
    }
  }
  out
}

///|
/// Where panel `i` hangs from the one before it by a roll: the roll's name, and whether the
/// sheet's surface is outside it.
fn Sheet::roll_of(self : Sheet, i : Int32) -> ((String, String), Bool)? {
  for j in self.joints {
    if j.b.panel == i &&
      j.kind is Bent({ roll: Some({ name, .. }), toward, .. }) {
      return Some((name, toward))
    }
  }
  None
}

///|
/// The name of `part`, as the sheet had it when it was last built, or made by `feature` now.
/// `ends`: which ends of a relief's two bends meet at it.
fn Sheet::name_part(
  self : Sheet,
  feature : String,
  part : Part,
  ends~ : (Bool, Bool) = (true, true),
) -> String? raise SheetError {
  let had = (p : Part) => {
    for k in self.known {
      if k.0 == p {
        return Some(k.1)
      }
    }
    None
  }
  if had(part) is Some(n) {
    return Some(n)
  }
  let made = (i : Int32, role : String, from : Part?) => {
    match had(Face(i, true)) {
      Some(cap) => {
        let from = match from {
          Some(p) => had(p).unwrap_or(cap)
          None => cap
        }
        Some("\{feature}:\{role}:\{from}")
      }
      None => {
        let (prefix, after) = at(self.panels, i).name
        Some(prefix + role + after)
      }
    }
  }
  let roll = match part {
    Curve(i, outer) => self.roll_of(i).map(r => (r.0, outer == r.1))
    TabFace(i, surface) => self.roll_of(i).map(r => (r.0, surface))
    End(i, _) => if self.roll_of(i) is Some(_) { return None } else { None }
    _ => None
  }
  if roll is Some(((prefix, after), surface)) {
    return Some(prefix + (if surface { "top" } else { "bottom" }) + after)
  }
  match part {
    Face(i, surface) => made(i, if surface { "top" } else { "bottom" }, None)
    Edge(i, role) =>
      made(
        i,
        role,
        match role {
          "past0" => Some(End(i, true))
          "past1" => Some(End(i, false))
          _ => None
        },
      )
    Curve(i, outer) =>
      made(i, if outer { "bend.outer" } else { "bend.inner" }, None)
    End(i, first) =>
      made(i, if first { "bend.end0" } else { "bend.end1" }, None)
    OnBead(k, role) => {
      let (before, after) = at(self.beads, k).names
      Some(before + role + after)
    }
    TabFace(i, surface) => {
      let mut toward = false
      for j in self.joints {
        if j.b.panel == i && j.kind is Bent(b) {
          toward = b.toward
        }
      }
      made(
        i,
        if surface {
          "tab.top"
        } else {
          "tab.bottom"
        },
        Some(Curve(i, surface == toward)),
      )
    }
    Relief(a, b) => {
      // between the walls its bends stand on: a new bend's edge, an earlier bend's own end
      let had_a = had(Face(a, true)) is Some(_)
      let had_b = had(Face(b, true)) is Some(_)
      let stands = (i : Int32, old : Bool, end : Bool) => {
        if old {
          return had(End(i, end))
        }
        guard at(self.panels, i).made is ByBend &&
          at(self.panels, i).name.1.strip_prefix(":") is Some(n) else {
          return None
        }
        Some(n.to_owned())
      }
      match (stands(a, had_a, ends.0), stands(b, had_b, ends.1)) {
        (Some(x), Some(y)) if !(had_a && had_b) => {
          let (x, y) = if before(x, y) { (x, y) } else { (y, x) }
          Some("\{feature}:relief(\{x}|\{y})")
        }
        _ => Some(feature + ":relief")
      }
    }
  }
}

///|
/// The role of the wall along `s`, in the flat, where a rip that was an edge of a converted body
/// made it of panel `i`'s outline.
fn Sheet::rip_role(
  self : Sheet,
  flat : Flat,
  i : Int32,
  s : @values.Seg2,
) -> String? raise SheetError {
  let run = [s.start(), s.point_at(0.5), s.end()]
  for e in flat.ripped {
    if e.0 == i && run.all(p => on_edge(e.1, p, 1.0e-6)) {
      return match at(self.joints, e.2).kind {
        Ripped(rip) => rip.role
        Bent(_) | RunsOn(_, _) => None
      }
    }
  }
  None
}

///|
/// Each face's name, and the parts they were made for with the names those now have.
fn Sheet::names(
  self : Sheet,
  feature : String,
  flat : Flat,
  pieces : Array[(Piece, @values.Region2)],
  roles : Array[(Piece, FaceRole)],
) -> (Array[String?], Array[Int32?], Array[(Part, String)]) raise SheetError {
  let small = self.rule.thickness * 1.0e-3
  let starts : Map[Int32, Double] = Map([])
  let mut face = 0
  let outlines : Array[Array[(@values.Vec2, @values.Vec2)]] = self.panels.map(_ => {
    []
  })
  for p in pieces {
    if p.0 is OfPanel(i) {
      let back = at(flat.places, i).inverse()
      for l in lines_of(p.1) {
        at(outlines, i).push((back.point(l.0), back.point(l.1)))
      }
    }
  }
  let joined = (j : Int32) => at(self.joints, j).b.panel
  let relief = (s : @values.Seg2) => {
    for r in flat.reliefs {
      let on = [s.start(), s.point_at(0.5), s.end()].all(p => {
        r.0.outer.segs.any(g => on_edge(g, p, small))
      })
      if on {
        let (lo, hi) = box_of(r.0.outer.segs.map(g => g.start()))
        let c = lo.lerp2(hi, 0.5)
        let first = (j : Int32) => {
          for z in flat.zones {
            if z.joint == j {
              return c.dist2(z.near.0) + c.dist2(z.far.0) <=
                c.dist2(z.near.1) + c.dist2(z.far.1)
            }
          }
          true
        }
        return Some(
          (Relief(joined(r.1.0), joined(r.1.1)), (first(r.1.0), first(r.1.1))),
        )
      }
    }
    None
  }
  let hole = (s : @values.Seg2, on_bend : Bool) => {
    let run = [s.start(), s.point_at(0.5), s.end()]
    let on = (i : Int32, segs : Array[(@values.Seg2, String, @values.Seg2?)]) => {
      let back = at(flat.places, i).inverse()
      let run = run.map(p => back.point(p))
      for g in segs {
        if run.all(p => on_edge(g.0, p, small)) {
          if g.2 is Some(line) {
            starts[face] = starts_at(line, run, small)
          }
          return Some(g.1)
        }
      }
      None
    }
    for h in self.holes {
      if on(h.panel, h.segs) is Some(n) {
        // folded back, the wall on a bend of a tool that no sketch or drill made has no name
        if on_bend && !h.folded && !self.unfolded && !n.contains(":side:") {
          return None
        }
        return Some(n)
      }
    }
    for i, p in self.panels {
      if p.made is Drawn(curves) &&
        on(i, curves.map(c => (c.0, c.1, None))) is Some(n) {
        return Some(p.name.0 + n + p.name.1)
      }
    }
    None
  }
  let known = self.known.copy()
  let at_ends = (part : Part, ends : (Bool, Bool)) => {
    let name = self.name_part(feature, part, ends~)
    if name is Some(n) && !known.any(k => k.0 == part) {
      known.push((part, n))
    }
    name
  }
  let of = (part : Part) => at_ends(part, (true, true))
  let names = []
  for k, r in roles {
    face = k
    names.push(
      match r {
        (OfPanel(_), OnForm(k, role)) => of(OnBead(k, role))
        (OfPanel(_), Bore(by)) => Some("\{by}:perforation")
        (OfZone(_) | TabOf(..), OnForm(_, _) | Bore(_)) => None
        (OfPanel(i), Side(surface~)) => of(Face(self.root(i), surface))
        (OfPanel(i), Wall(s)) =>
          match (self.rip_role(flat, i, s), relief(s)) {
            (Some(role), _) => of(Edge(self.root(i), role))
            (_, Some((p, ends))) => at_ends(p, ends)
            _ => {
              let back = at(flat.places, i).inverse()
              let rim = if s is Line(a~, b~) {
                let (a, b) = (back.point(a), back.point(b))
                let m = a.lerp2(b, 0.5)
                if at(outlines, i).any(l => from_stretch(m, l.0, l.1) <= 1.0e-6) {
                  self.rim(self.root(i), at(outlines, i), a, b)
                } else {
                  None
                }
              } else {
                self.round_rim(self.root(i), back, s)
              }
              match rim {
                Some(role) => of(Edge(self.root(i), role))
                None => hole(s, false)
              }
            }
          }
        (OfZone(z), Side(surface~)) => {
          let zone = at(flat.zones, z)
          let toward = self.bend(zone.joint) is Some((_, b)) && b.toward
          of(Curve(joined(zone.joint), surface == toward))
        }
        (OfZone(z), Wall(s)) => {
          let zone = at(flat.zones, z)
          let m = s.start().lerp2(s.end(), 0.5)
          let on = (p : @values.Vec2, q : @values.Vec2) => {
            from_stretch(m, p, q) <= 1.0e-6
          }
          if on(zone.near.0, zone.far.0) {
            of(End(joined(zone.joint), true))
          } else if on(zone.near.1, zone.far.1) {
            of(End(joined(zone.joint), false))
          } else {
            match relief(s) {
              Some((p, ends)) => at_ends(p, ends)
              None => hole(s, true)
            }
          }
        }
        (TabOf(zone~, ..), Side(surface~)) =>
          of(TabFace(joined(at(flat.zones, zone).joint), surface))
        (TabOf(..), Wall(s)) =>
          match relief(s) {
            Some((p, ends)) => at_ends(p, ends)
            None => hole(s, false)
          }
      },
    )
  }
  (names, ranks(names, starts), known)
}

///|
/// Where along `line`, by its own parameter, the piece of it through the points of `run` starts,
/// going the way it runs: a piece of a closed one may run over its start.
fn starts_at(
  line : @values.Seg2,
  run : Array[@values.Vec2],
  small : Double,
) -> Double {
  let closed = line.start().dist2(line.end()) <= small
  let at = (p : @values.Vec2) => {
    let t = fmax(0.0, fmin(1.0, line.closest_param(p)))
    if closed && (t >= 1.0 || line.start().dist2(p) <= small) {
      0.0
    } else {
      t
    }
  }
  let (a, m, b) = (at(run[0]), at(run[1]), at(run[2]))
  if !closed {
    return fmin(a, b)
  }
  let round = (t : Double) => {
    let d = t - a
    if d < 0.0 {
      d + 1.0
    } else {
      d
    }
  }
  if round(m) <= round(b) {
    a
  } else {
    b
  }
}

///|
/// The place of each face among those of its name, from 1, by where they start along what they
/// were drawn with.
fn ranks(names : Array[String?], starts : Map[Int32, Double]) -> Array[Int32?] {
  names.mapi((i, name) => {
    guard starts.get(i) is Some(own) else { return None }
    let before : Array[Double] = []
    for k, start in starts {
      if names[k] == name && start < own && !before.contains(start) {
        before.push(start)
      }
    }
    Some(before.length() + 1)
  })
}

///|
/// What follows the role in the names of a flange on the edge `e`: `:` and the name of the wall
/// the edge stands on, nothing where that is an edge of a converted body.
fn Sheet::rim_name(self : Sheet, e : FreeEdge) -> String raise SheetError {
  let region = at(self.panels, e.panel).region
  let root = self.root(e.panel)
  if self.rim(root, lines_of(region), e.a, e.b) is Some(role) &&
    !role.has_prefix("side(") {
    for k in self.known {
      if k.0 == Edge(root, role) {
        return ":" + k.1
      }
    }
  }
  ""
}
