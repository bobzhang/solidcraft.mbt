// The sheet's solid body, folded or flat, ported from crates/doc/src/sheet_surface_fold.rs
// (`solid_of`, `cells`): every piece of the flat gives its two faces, and a wall along each edge
// no other piece shares with it.

///|
/// Where a piece's points lie in space.
priv enum Lay {
  Level(@geom.Rigid2, @geom.Rigid3)
  Round(JointFrame, Joint, Bend, @geom.Rigid3)
  Conical(Funnel)
}

///|
priv struct Cell {
  piece : Piece
  lay : Lay
  loops : Array[Array[Stretch]]
}

///|
/// Edges of the flat walled by one face: a line or an arc on its own, or cubics that join with no
/// corner. They share the way along the run, from 0 to 1, so that it goes on at one speed where
/// they meet; `stops` are where they do, 0 and 1 included.
priv struct Stretch {
  segs : Array[@values.Seg2]
  stops : Array[Double]
}

///|
fn Stretch::of(segs : Array[@values.Seg2]) -> Stretch {
  let segs = segs.map(plainly)
  let shares = [1.0]
  for i in 1..<segs.length() {
    let before = norm(seg_rate(segs[i - 1], 1.0))
    let after = norm(seg_rate(segs[i], 0.0))
    let share = shares[i - 1] * after / before
    shares.push(if share > 0.0 && share.is_finite() { share } else { 1.0 })
  }
  let whole = shares.fold(init=0.0, (a, b) => a + b)
  let stops = [0.0]
  let mut far = 0.0
  for i, x in shares {
    far += x
    stops.push(if i == shares.length() - 1 { 1.0 } else { far / whole })
  }
  { segs, stops, }
}

///|
/// A loop's runs, none past where the loop starts. A loop that is one smooth curve is two.
fn runs_of(segs : Array[@values.Seg2]) -> Array[Stretch] {
  let n = segs.length()
  let joins = (i : Int32) => {
    let (a, b) = (segs[(i + n - 1) % n], segs[i])
    (match (a, b) {
      (Cubic(..), Cubic(..)) | (Conic(..), Conic(..)) => true
      (Bezier(p), Bezier(q)) => p.length() == q.length()
      _ => false
    }) &&
    a.end_tangent().dot2(b.start_tangent()) > 1.0 - 1.0e-9
  }
  let mut first = n
  for i in 0..<n {
    if !joins(i) {
      first = i
      break
    }
  }
  if first == n {
    return [segs[:n / 2].to_owned(), segs[n / 2:].to_owned()]
      .filter(l => !l.is_empty())
      .map(Stretch::of)
  }
  let out : Array[Array[@values.Seg2]] = []
  for k in 0..<n {
    let i = (first + k) % n
    match out.last() {
      Some(run) if k > 0 && joins(i) => run.push(segs[i])
      _ => out.push([segs[i]])
    }
  }
  out.map(Stretch::of)
}

///|
/// The run's own curve from 0 to 1: its knots and its points with their weights.
fn Stretch::free_form(
  self : Stretch,
) -> (Array[Double], Array[(@values.Vec2, Double)]) raise SheetError {
  let points = []
  let mut degree = 0
  for i, s in self.segs {
    let own : Array[(@values.Vec2, Double)] = match s {
      Conic(a~, apex~, b~, w~) => [(a, 1.0), (apex, w), (b, 1.0)]
      Bezier(ps) => ps.map(p => (p, 1.0))
      _ => raise Broken("a run of curves of two kinds")
    }
    guard own.length() >= 2 && (i == 0 || own.length() == degree + 1) else {
      raise Broken("a run of curves of two degrees")
    }
    degree = own.length() - 1
    points.append(if i == 0 { own } else { own[1:].to_owned() })
  }
  let knots = [0.0]
  for i, x in self.stops {
    let last = i == 0 || i == self.stops.length() - 1
    for _ in 0..<(if last && i > 0 { degree + 1 } else { degree }) {
      knots.push(x)
    }
  }
  (knots, points)
}

///|
/// Where along which edge `x` lies.
fn Stretch::place(self : Stretch, x : Double) -> (@values.Seg2, Double, Double) {
  let mut i = 0
  while i + 1 < self.segs.length() && x >= self.stops[i + 1] {
    i += 1
  }
  let wide = self.stops[i + 1] - self.stops[i]
  (self.segs[i], (x - self.stops[i]) / wide, wide)
}

///|
fn Stretch::point_at(self : Stretch, x : Double) -> @values.Vec2 {
  let (s, t, _) = self.place(x)
  s.point_at(t)
}

///|
fn Stretch::rate(self : Stretch, x : Double) -> @values.Vec2 {
  let (s, t, wide) = self.place(x)
  if self.segs.length() == 1 {
    seg_rate(s, t)
  } else {
    seg_rate(s, t).scale(1.0 / wide)
  }
}

///|
/// The run as one edge: itself, or a cubic that starts and ends as it does.
fn Stretch::one(self : Stretch) -> @values.Seg2 {
  match self.segs {
    [Cubic(p0~, p1~, ..), .., Cubic(p2~, p3~, ..)] => Cubic(p0~, p1~, p2~, p3~)
    [s, ..] => s
    [] => Line(a=v2(0.0, 0.0), b=v2(0.0, 0.0))
  }
}

///|
fn Stretch::start(self : Stretch) -> @values.Vec2 {
  self.segs.get(0).map_or(v2(0.0, 0.0), s => s.start())
}

///|
fn Stretch::end(self : Stretch) -> @values.Vec2 {
  self.segs.last().map_or(v2(0.0, 0.0), s => s.end())
}

///|
fn Lay::point(
  self : Lay,
  rule : Rule,
  p : @values.Vec2,
  depth : Double,
) -> @values.Vec3 {
  match self {
    Level(back, place) => placed(place, back.point(p), depth)
    Round(frame, joint, bend, place) => {
      let (u, v) = frame.coords(p)
      let phi = (v + bend.setback(rule)) / bend.neutral(rule)
      let phi = fmax(0.0, fmin(bend.angle, phi))
      let w = bend.wrap(rule, phi, depth)
      let q = joint.a.point(u) - joint.a.dir.left().scale(w.y)
      place.point(lifted(q, w.x))
    }
    Conical(c) => c.point(p, depth)
  }
}

///|
/// How the panel lies in space, its chart at `flat` in the flat and at `place` folded.
fn Panel::folded(
  self : Panel,
  flat : @geom.Rigid2,
  place : @geom.Rigid3,
) -> Lay {
  match self.wound {
    Some({ form: Drum(joint, bend), .. }) =>
      Round(JointFrame::of(joint.a, flat), joint, bend, place)
    Some({ form: Cone(c), .. }) => Conical({ ..c, back: flat.inverse(), })
    None => Level(flat.inverse(), place)
  }
}

///|
/// The way an edge of the flat runs on a piece.
priv enum Course {
  Straight
  /// Round a bend or a cone, at `u` along it, between two angles.
  Turning(Double, Double, Double)
  /// Round a centre in a flat panel.
  Circling
  /// Slanted or round in the flat, on a bend; or a cubic anywhere.
  Winding
  /// Conics or curves of a higher degree in a flat panel.
  Free
}

///|
fn Lay::course(self : Lay, rule : Rule, s : Stretch) -> Course {
  match (self, s.one()) {
    (Level(_, _), Line(..)) => Straight
    (Level(_, _), Arc(..)) => Circling
    (Round(frame, _, bend, _), Line(a~, b~)) => {
      let (ua, va) = frame.coords(a)
      let (ub, vb) = frame.coords(b)
      let phi = (v : Double) => {
        let x = (v + bend.setback(rule)) / bend.neutral(rule)
        // the zone's ends exactly
        if x.abs() <= 1.0e-8 {
          0.0
        } else if (x - bend.angle).abs() <= 1.0e-8 {
          bend.angle
        } else {
          x
        }
      }
      if (va - vb).abs() <= 1.0e-7 {
        Straight
      } else if (ua - ub).abs() <= 1.0e-7 {
        Turning((ua + ub) / 2.0, phi(va), phi(vb))
      } else {
        Winding
      }
    }
    (Conical(c), Line(a~, b~)) => {
      let ((ra, pa), (rb, pb)) = (c.polar(a), c.polar(b))
      if (pa - pb).abs() * fmax(ra, rb) * c.sin <= 1.0e-7 {
        Straight
      } else {
        Winding
      }
    }
    (Conical(c), Arc(center~, radius~, ..)) if c.back
      .point(center)
      .dist2(v2(0.0, 0.0)) <=
      1.0e-9 => Turning(radius, c.polar(s.start()).1, c.polar(s.end()).1)
    (Level(_, _), Conic(..) | Bezier(_)) => Free
    _ => Winding
  }
}

///|
/// The pieces' loops with every straight edge split where another piece's corner lies on it, as
/// runs; the last `loose` of them, set beside the sheet as they are, with a wall for each edge.
fn split_cells(
  cells : Array[(Piece, Lay, Array[Array[@values.Seg2]])],
  loose : Int32,
) -> Array[Cell] {
  let corners = []
  for c in cells {
    for l in c.2 {
      for s in l {
        corners.push(s.start())
      }
    }
  }
  cells.mapi((k, c) => {
    piece: c.0,
    lay: c.1,
    loops: c.2.map(l => {
      let out : Array[@values.Seg2] = []
      for s in l {
        guard s is Line(a~, b~) else {
          out.push(s)
          continue
        }
        let d = b - a
        let l2 = d.dot2(d)
        let l = l2.sqrt()
        let ts = []
        for p in corners {
          let t = (p - a).dot2(d) / fmax(l2, 1.0e-30)
          if t * l > SAME &&
            (1.0 - t) * l > SAME &&
            (a + d.scale(t)).dist2(p) < SAME {
            ts.push(t)
          }
        }
        ts.sort()
        let mut from = a
        let mut last = 0.0
        for t in ts {
          if (t - last) * l > SAME {
            let q = a + d.scale(t)
            out.push(Line(a=from, b=q))
            from = q
            last = t
          }
        }
        out.push(Line(a=from, b~))
      }
      if k >= cells.length() - loose {
        out.map(s => Stretch::of([s]))
      } else {
        match runs_of(out) {
          // one that starts and ends in a corner is two as well
          [{ segs, .. }] if segs.length() > 1 => {
            let half = segs.length() / 2
            [
              Stretch::of(segs[:half].to_owned()),
              Stretch::of(segs[half:].to_owned()),
            ]
          }
          runs => runs
        }
      }
    }),
  })
}

///|
/// Arcs of more than three quarters of a turn halved.
fn halved(segs : Array[@values.Seg2]) -> Array[@values.Seg2] {
  let out : Array[@values.Seg2] = []
  for s in segs {
    match s {
      Arc(center~, radius~, start~, sweep~) if sweep.abs() > 1.5 * PI => {
        let half = sweep / 2.0
        out.push(Arc(center~, radius~, start~, sweep=half))
        out.push(Arc(center~, radius~, start=start + half, sweep=half))
      }
      _ => out.push(s)
    }
  }
  out
}

///|
/// An arc as rational curves of at most a quarter turn; any other edge as it is.
fn freed(s : @values.Seg2) -> Array[@values.Seg2] {
  guard s is Arc(center~, radius~, start~, sweep~) else { return [s] }
  let n = Int32::max(1, (sweep.abs() / (PI / 2.0) - 1.0e-9).ceil().to_int())
  let step = sweep / n.to_double()
  let w = @det.cos(step / 2.0)
  let on = (k : Int32) => s.point_at(k.to_double() / n.to_double())
  Array::makei(n, k => {
    let (sin, cos) = @det.sin_cos(start + step * (k.to_double() + 0.5))
    Conic(
      a=on(k),
      apex=center + v2(cos, sin).scale(radius / w),
      b=on(k + 1),
      w~,
    )
  })
}

///|
/// A wall of the solid and the edge of the flat it stands on, or one of a piece's two faces.
priv enum FaceRole {
  Side(surface~ : Bool)
  Wall(@values.Seg2)
  /// A bead's face, by the bead and its role.
  OnForm(Int32, String)
  /// A hole's of a perforation, by the step that made that.
  Bore(String)
}

///|
/// The body of the pieces with `bores` in them, folded (`places`) or flat in panel 0's plane, and
/// what each face is.
fn Sheet::solid(
  self : Sheet,
  flat : Flat,
  pieces : Array[(Piece, @values.Region2)],
  bores : Array[Bore],
) -> (@brep.Brep, Array[(Piece, FaceRole)]) raise SheetError {
  let rule = self.rule
  let t = rule.thickness
  let places = self.places()
  let level = (i : Int32) => {
    at(self.panels, i).folded(at(flat.places, i), at(places, i))
  }
  let cells = []
  for p in pieces {
    let lay = if self.unfolded {
      Level(self.flat_frame(flat.places), self.laid_place())
    } else {
      match p.0 {
        OfPanel(i) | TabOf(panel=i, ..) => level(i)
        OfZone(z) => {
          let zone = at(flat.zones, z)
          guard self.bend(zone.joint) is Some((joint, bend)) else {
            raise Broken("a zone of no bend")
          }
          Round(zone.frame, joint, bend, at(places, joint.a.panel))
        }
      }
    }
    // laid flat, a bend's round edges stay the free curves they are when it is bent
    let round = (segs : Array[@values.Seg2]) => {
      if self.unfolded && p.0 is OfZone(_) {
        segs.map(freed).flatten()
      } else {
        halved(segs)
      }
    }
    let loops = [round(p.1.outer.ccw().segs)]
    for h in p.1.holes {
      loops.push(round(h.ccw().run_back().segs))
    }
    cells.push((p.0, lay, loops))
  }
  let cells = split_cells(cells, self.loose.length())
  let net = Net::new()
  let roles = []
  let owner = []
  let ring : Array[Int32] = []
  let mut rings = 0
  // every straight edge at the sheet's surface, to find the ones two pieces share
  let lines : Array[
    (
      Int32,
      @values.Vec3,
      @values.Vec3,
      @values.Vec3,
      @values.Vec3,
      @values.Vec3,
    ),
  ] = []
  for c, cell in cells {
    for l in cell.loops {
      for s in l {
        guard s.one() is Line(a~, b~) else { continue }
        let p = (q : @values.Vec2, z : Double) => cell.lay.point(rule, q, z)
        let m = a.lerp2(b, 0.5)
        lines.push((c, p(a, 0.0), p(b, 0.0), p(a, t), p(b, t), p(m, 0.0)))
      }
    }
  }
  let shared = (c : Int32, cell : Cell, s : Stretch) => {
    guard s.one() is Line(a~, b~) else { return false }
    let (pa, pb) = (cell.lay.point(rule, a, 0.0), cell.lay.point(rule, b, 0.0))
    let (qa, qb) = (cell.lay.point(rule, a, t), cell.lay.point(rule, b, t))
    // two bends' ends may meet at both ends and part between them
    let m = cell.lay.point(rule, a.lerp2(b, 0.5), 0.0)
    lines.any(l => {
      l.0 != c &&
      l.5.dist(m) <= WELD &&
      l.1.dist(pb) <= WELD &&
      l.2.dist(pa) <= WELD &&
      l.3.dist(qb) <= WELD &&
      l.4.dist(qa) <= WELD
    })
  }
  // each bead with the piece it is pressed into, whose faces it leaves open
  let formed = []
  if !self.unfolded {
    for k, b in self.beads {
      let place = at(flat.places, b.panel)
      let middle = place.point(b.a.lerp2(b.b, 0.5))
      let on = cells.search_by(c => {
        c.piece == OfPanel(b.panel) &&
        (
          {
            outer: { segs: c.loops[0].fold(init=[], (all, r) => all + r.segs), },
            holes: [],
          } : @values.Region2).holds(middle)
      })
      guard on is Some(c) else {
        raise Refused("a bead lies on no panel of its sheet")
      }
      let foot = b.plan(t).footprint(b).map(s => carried_seg(place, s))
      formed.push(
        (c, k, ({ segs: foot, } : @values.Loop2).ccw().run_back().segs),
      )
    }
  }
  let bored : Array[Array[(Bore, Array[Stretch])]] = cells.map(_ => [])
  for b in bores {
    at(bored, b.piece).push((b, b.outline().map(s => Stretch::of([s]))))
  }
  for c, cell in cells {
    let open = formed.filter(f => f.0 == c)
    let pressed = {
      ..cell,
      loops: [
        ..cell.loops,
        ..open.map(f => f.2.map(s => Stretch::of([s]))),
        ..at(bored, c).map(b => b.1),
      ],
    }
    for side in 0..<2 {
      let depth = if side == 0 { t } else { 0.0 }
      net.cap(rule, pressed, depth, side == 1)
      roles.push((cell.piece, Side(surface=side == 1)))
      owner.push(c)
      ring.push(-1)
    }
    for l in cell.loops {
      rings += 1
      for s in l {
        if !shared(c, cell, s) {
          net.wall(rule, cell, s)
          roles.push((cell.piece, Wall(s.one())))
          owner.push(c)
          ring.push(rings)
        }
      }
    }
    for b in at(bored, c) {
      for s in b.1 {
        net.wall(rule, cell, s)
        roles.push((cell.piece, Bore(b.0.feature)))
        owner.push(c)
      }
    }
    for f in open {
      let bead = at(self.beads, f.1)
      for role in net.form(bead, t, at(places, bead.panel)) {
        roles.push((cell.piece, OnForm(f.1, role)))
        owner.push(c)
        ring.push(-1)
      }
    }
  }
  let (body, order) = net.parted(owner, ring).finish()
  let sorted = []
  for i in order {
    sorted.push(at(roles, i))
  }
  (body, sorted)
}

///|
/// The edge over `s` at `depth`: its number, whether it runs the way `s` does, its form and
/// parameters where it is an arc, and the circle's axes.
priv struct Laid {
  edge : Int32
  forward : Bool
  /// For an arc: its form, and whether `s` goes the way it does.
  round : (Form, Bool)?
  /// For a curve wound on a bend: where along `s` its pieces meet, from 0 to 1.
  wound : Array[Double]
}

///|
fn Net::laid(
  self : Net,
  rule : Rule,
  lay : Lay,
  s : Stretch,
  depth : Double,
) -> Laid raise SheetError {
  let p = lay.point(rule, s.start(), depth)
  let q = lay.point(rule, s.end(), depth)
  let arc = (
    o : @values.Vec3,
    x : @values.Vec3,
    y : @values.Vec3,
    r : Double,
    form : Form,
    ahead : Bool,
    middle : @values.Vec3,
  ) => {
    let (from, to) = if ahead { (p, q) } else { (q, p) }
    let (a, b) = (self.vertex(from), self.vertex(to))
    guard a != b else { raise NotCovered("an arc of a whole turn") }
    let (edge, runs) = match self.find(a, b, middle) {
      Some(found) => found
      None => {
        guard (form.knots.get(0), form.knots.last()) is (Some(t0), Some(t1)) else {
          raise Broken("an arc without knots")
        }
        self.edges.push({
          curve: Circle(frame={ origin: o, x_axis: x, y_axis: y, }, radius=r),
          nurbs: Some(RationalSpline(knots=form.knots, homogeneous=form.points)),
          interval: (t0, t1),
          ends: (a, b),
          middle,
          tolerance: 1.0e-7,
        })
        (self.edges.length() - 1, true)
      }
    }
    guard runs else { raise NotCovered("an arc two pieces share backwards") }
    { edge, forward: ahead, round: Some((form, ahead)), wound: [], }
  }
  match lay.course(rule, s) {
    Straight => {
      let (edge, forward) = self.line(p, q)
      { edge, forward, round: None, wound: [], }
    }
    Turning(u, a, b) => {
      let (axis, sweep) = lay.ring(rule, u, depth)
      let (lo, hi, ahead) = if a < b { (a, b, true) } else { (b, a, false) }
      let form = arc_form(axis.o, axis.x, axis.y, axis.r, sweep).part(
        arc_param(sweep, lo),
        arc_param(sweep, hi),
      )
      let m = lay.point(rule, s.point_at(0.5), depth)
      arc(axis.o, axis.x, axis.y, axis.r, form, ahead, m)
    }
    Winding => {
      let stops = wound_stops(rule, lay, s)
      let curve = wound(stops, x => {
        let w = winding(rule, lay, s, x, depth)
        (w.0, w.1)
      })
      let (a, b) = (self.vertex(p), self.vertex(q))
      guard a != b else { raise NotCovered("a round cut of a whole turn") }
      let middle = lay.point(rule, s.point_at(0.5), depth)
      match self.find(a, b, middle) {
        Some((edge, true)) =>
          return { edge, forward: true, round: None, wound: stops, }
        Some(_) =>
          raise NotCovered("a round cut on a bend that two pieces share")
        None => ()
      }
      self.edges.push({
        curve: Spline(knots=curve.0, points=curve.1),
        nurbs: None,
        interval: (0.0, 1.0),
        ends: (a, b),
        middle,
        tolerance: 1.0e-7,
      })
      {
        edge: self.edges.length() - 1,
        forward: true,
        round: None,
        wound: stops,
      }
    }
    Free => {
      let (knots, points) = s.free_form()
      let (a, b) = (self.vertex(p), self.vertex(q))
      guard a != b else { raise NotCovered("a round cut of a whole turn") }
      let middle = lay.point(rule, s.point_at(0.5), depth)
      if self.find(a, b, middle) is Some((edge, forward)) {
        guard forward else {
          raise NotCovered("a curve two pieces share backwards")
        }
        return { edge, forward, round: None, wound: [], }
      }
      self.edges.push({
        curve: RationalSpline(
          knots~,
          homogeneous=points.map(p => hp(lay.point(rule, p.0, depth), p.1)),
        ),
        nurbs: None,
        interval: (0.0, 1.0),
        ends: (a, b),
        middle,
        tolerance: 1.0e-7,
      })
      { edge: self.edges.length() - 1, forward: true, round: None, wound: [], }
    }
    Circling => {
      guard s.one() is Arc(center~, radius~, start~, sweep~) &&
        lay is Level(back, place) else {
        raise Broken("an arc that is none")
      }
      let from = if sweep > 0.0 { start } else { start + sweep }
      let (sin, cos) = @det.sin_cos(from)
      let x = place.vector(lifted(back.vector(v2(cos, sin)), 0.0))
      let y = place.vector(lifted(back.vector(v2(-sin, cos)), 0.0))
      let o = lay.point(rule, center, depth)
      let form = arc_form(o, x, y, radius, sweep.abs())
      let m = lay.point(rule, s.point_at(0.5), depth)
      arc(o, x, y, radius, form, sweep > 0.0, m)
    }
  }
}

///|
/// The circle a point at `u` along a bend or a cone goes round on, `depth` into the sheet, and how
/// far the sheet turns there.
fn Lay::ring(
  self : Lay,
  rule : Rule,
  u : Double,
  depth : Double,
) -> (Axis, Double) raise SheetError {
  match self {
    Round(_, joint, bend, place) =>
      (bend_axis(rule, joint, bend, place, u, depth), bend.angle)
    Conical(c) => {
      let ring = c.circle(u, depth)
      guard ring.r > 0.0 else {
        raise Refused(
          "the cone's neutral surface would pass its apex inside the panel",
        )
      }
      (ring, c.sweep)
    }
    Level(_, _) => raise Broken("a turn on a panel")
  }
}

///|
/// A cubic through points at `stops` with the rates there, its knots there too.
fn[T] hermite(
  stops : Array[Double],
  at_ : (Double) -> (T, T),
  add : (T, T, Double) -> T,
) -> (Array[Double], Array[T]) {
  let knots = [0.0, 0.0]
  let points = []
  let n = stops.length()
  for i, x in stops {
    let (p, d) = at_(x)
    if i == 0 {
      points.push(p)
    } else {
      points.push(add(p, d, -(x - stops[i - 1]) / 3.0))
    }
    if i == n - 1 {
      points.push(p)
    } else {
      points.push(add(p, d, (stops[i + 1] - x) / 3.0))
    }
    knots.append([x, x])
  }
  knots.append([1.0, 1.0])
  (knots, points)
}

///|
fn wound(
  stops : Array[Double],
  at_ : (Double) -> (@values.Vec3, @values.Vec3),
) -> (Array[Double], Array[@values.Vec3]) {
  hermite(stops, at_, (p, d, k) => p + d.scale(k))
}

///|
/// The rate of change of an edge of the flat along its own parameter.
fn seg_rate(s : @values.Seg2, x : Double) -> @values.Vec2 {
  match s {
    Line(a~, b~) => b - a
    Arc(radius~, start~, sweep~, ..) => {
      let (sin, cos) = @det.sin_cos(start + sweep * x)
      v2(-sin, cos).scale(radius * sweep)
    }
    Cubic(p0~, p1~, p2~, p3~) => {
      let y = 1.0 - x
      ((p1 - p0).scale(y * y) +
      (p2 - p1).scale(2.0 * x * y) +
      (p3 - p2).scale(x * x)).scale(3.0)
    }
    Conic(a~, apex~, b~, w~) => {
      let y = 1.0 - x
      let d = y * y + 2.0 * w * x * y + x * x
      let p = s.point_at(x)
      // the rates of the point times its weight, and of the weight
      let n = ((apex.scale(w) - a).scale(y) + (b - apex.scale(w)).scale(x)).scale(
        2.0,
      )
      let r = 2.0 * ((w - 1.0) * y + (1.0 - w) * x)
      (n - p.scale(r)).scale(1.0 / d)
    }
    Bezier(ps) => {
      let n = ps.length() - 1
      let mut row = Array::makei(fmax(n.to_double(), 0.0).to_int(), i => {
        (ps[i + 1] - ps[i]).scale(n.to_double())
      })
      while row.length() > 1 {
        row = Array::makei(row.length() - 1, i => row[i].lerp2(row[i + 1], x))
      }
      row.get(0).unwrap_or(v2(0.0, 0.0))
    }
  }
}

///|
/// Where an edge wound on a bend is at `x` and how it changes there, in space at `depth`; and its
/// angle, its place along the bend and their rates.
fn winding(
  rule : Rule,
  lay : Lay,
  s : Stretch,
  x : Double,
  depth : Double,
) -> (@values.Vec3, @values.Vec3, (Double, Double), (Double, Double)) {
  let (frame, joint, bend, place) = match lay {
    Round(frame, joint, bend, place) => (frame, joint, bend, place)
    Level(back, place) => {
      let d = back.vector(s.rate(x))
      return (
        lay.point(rule, s.point_at(x), depth),
        place_dir(place, d),
        (0.0, 0.0),
        (0.0, 0.0),
      )
    }
    Conical(c) => {
      let (p, d) = (s.point_at(x), c.back.vector(s.rate(x)))
      let (rho, phi) = c.polar(p)
      let out = c.back.point(p).scale(1.0 / rho)
      let (drho, dphi) = (d.dot2(out), out.cross2(d) / (rho * c.sin))
      let ring = c.circle(rho, depth)
      let (sin, cos) = @det.sin_cos(phi)
      let away = ring.x.scale(cos) + ring.y.scale(sin)
      return (
        ring.o + away.scale(ring.r),
        away.scale(c.sin * drho) +
        c.place.z.scale(c.cos * drho) +
        (ring.x.scale(-sin) + ring.y.scale(cos)).scale(ring.r * dphi),
        (phi, rho),
        (dphi, drho),
      )
    }
  }
  let p = match s.one() {
    Line(a~, b~) => a.lerp2(b, x)
    Arc(center~, radius~, start~, sweep~) => {
      let (sin, cos) = @det.sin_cos(start + sweep * x)
      center + v2(cos, sin).scale(radius)
    }
    _ => s.point_at(x)
  }
  let rate = s.rate(x)
  let (u, v) = frame.coords(p)
  let neutral = bend.neutral(rule)
  let phi = fmax(0.0, fmin(bend.angle, (v + bend.setback(rule)) / neutral))
  let (du, dphi) = (rate.dot2(frame.along), rate.dot2(frame.toward_b) / neutral)
  let axis = bend_axis(rule, joint, bend, place, u, depth)
  let (sin, cos) = @det.sin_cos(phi)
  let q = axis.o + axis.x.scale(axis.r * cos) + axis.y.scale(axis.r * sin)
  let d = place_dir(place, joint.a.dir).scale(du) +
    (axis.x.scale(-sin) + axis.y.scale(cos)).scale(axis.r * dphi)
  (q, d, (phi, u), (dphi, du))
}

///|
/// Where the pieces of an edge wound on a bend meet: evenly, and where the bend's own form has
/// its knots.
fn wound_stops(rule : Rule, lay : Lay, s : Stretch) -> Array[Double] {
  let sweep = match lay {
    Round(_, _, bend, _) => bend.angle
    Conical(c) => c.sweep
    Level(_, _) => return s.stops
  }
  let phi = (x : Double) => winding(rule, lay, s, x, 0.0).2.0
  let turn = match s.one() {
    Arc(sweep~, ..) => sweep.abs()
    _ => (phi(1.0) - phi(0.0)).abs()
  }
  // a free curve turns on its own too
  let least = if s.one() is (Line(..) | Arc(..)) { 4.0 } else { 32.0 }
  let n = fmax((turn * 64.0).ceil(), least)
  let spans = arc_spans(sweep)
  let even = [0.0]
  for i in 1..<s.stops.length() {
    let (from, to) = (s.stops[i - 1], s.stops[i])
    let k = fmax((n * (to - from) - 1.0e-9).ceil(), 1.0).to_int()
    for j in 1..<k {
      even.push(from + (to - from) * j.to_double() / k.to_double())
    }
    even.push(to)
  }
  let out = [0.0]
  for i in 1..<even.length() {
    let (a, b) = (even[i - 1], even[i])
    let within = []
    for k in 1..<spans {
      let knot = sweep * k.to_double() / spans.to_double()
      let mut lo = a
      let mut hi = b
      let up = phi(a) < knot
      if up == (phi(b) < knot) {
        continue
      }
      for _ in 0..<60 {
        let m = (lo + hi) / 2.0
        if (phi(m) < knot) == up {
          lo = m
        } else {
          hi = m
        }
      }
      within.push((lo + hi) / 2.0)
    }
    within.sort()
    for x in within {
      if x - a > 1.0e-9 && b - x > 1.0e-9 {
        out.push(x)
      }
    }
    out.push(b)
  }
  out
}

///|
/// How fast `arc_param` grows with the angle.
fn arc_param_rate(sweep : Double, a : Double) -> Double {
  let n = arc_spans(sweep)
  let step = sweep / n.to_double()
  let k = fmax(0.0, fmin((a / step).floor(), n.to_double() - 1.0))
  let c = @det.cos((a - step * k - step / 2.0) / 2.0)
  step / (4.0 * c * c * @det.tan(step / 4.0))
}

///|
/// A bend's axis at `u` along it, its radius at `depth`, the direction where it starts and the
/// one square to that the way it turns.
priv struct Axis {
  o : @values.Vec3
  x : @values.Vec3
  y : @values.Vec3
  r : Double
}

///|
fn bend_axis(
  rule : Rule,
  joint : Joint,
  bend : Bend,
  place : @geom.Rigid3,
  u : Double,
  depth : Double,
) -> Axis {
  let sign = if bend.toward { 1.0 } else { -1.0 }
  let sheet = bend.surface_radius(rule)
  let foot = joint.a.point(u) + joint.a.dir.left().scale(bend.setback(rule))
  {
    o: place.point(lifted(foot, sign * sheet)),
    x: place.vector(v3(0.0, 0.0, -sign)),
    y: place_dir(place, -joint.a.dir.left()),
    r: sheet - sign * depth,
  }
}

///|
fn place_dir(place : @geom.Rigid3, d : @values.Vec2) -> @values.Vec3 {
  place.vector(lifted(d, 0.0))
}

///|
/// The box of trims' points.
fn uv_box(loops : Array[Array[NUse]]) -> ((Double, Double), (Double, Double)) {
  let points = []
  for l in loops {
    for u in l {
      match u.pcurve {
        Spline(points=p, ..) => points.append(p)
        RationalSpline(homogeneous~, ..) =>
          points.append(homogeneous.map(h => v2(h.x / h.z, h.y / h.z)))
      }
    }
  }
  let (lo, hi) = box_of(points)
  ((lo.x, hi.x), (lo.y, hi.y))
}

///|
/// A loop's uses run the other way round.
fn turned(loops : Array[Array[NUse]]) -> Array[Array[NUse]] {
  loops.map(l => l.rev().map(u => { ..u, forward: !u.forward, }))
}

///|
/// One of a piece's two faces, at `depth`.
fn Net::cap(
  self : Net,
  rule : Rule,
  cell : Cell,
  depth : Double,
  surface : Bool,
) -> Unit raise SheetError {
  match cell.lay {
    Level(back, place) => {
      let origin = placed(place, back.point(v2(0.0, 0.0)), depth)
      let u_axis = place_dir(place, back.vector(v2(1.0, 0.0)))
      let v_axis = place_dir(place, back.vector(v2(0.0, 1.0)))
      let loops = cell.loops.map(l => {
        l.map(s => {
          let e = self.laid(rule, cell.lay, s, depth)
          let interval = at(self.edges, e.edge).interval
          let pcurve : @brep.Curve2 = match e.round {
            None if !e.wound.is_empty() => {
              let curve = hermite(e.wound, x => (s.point_at(x), s.rate(x)), (
                p : @values.Vec2,
                d,
                k,
              ) => p + d.scale(k))
              Spline(knots=curve.0, points=curve.1)
            }
            Some((form, _)) => form.on_plane(origin, u_axis, v_axis)
            None if cell.lay.course(rule, s) is Free => {
              let (knots, points) = s.free_form()
              RationalSpline(
                knots~,
                homogeneous=points.map(p => v3(p.0.x * p.1, p.0.y * p.1, p.1)),
              )
            }
            None => {
              let (a, b) = if e.forward {
                (s.start(), s.end())
              } else {
                (s.end(), s.start())
              }
              uv_line(a, b, interval)
            }
          }
          ({ edge: e.edge, forward: e.forward, pcurve, } : NUse)
        })
      })
      self.faces.push({
        surface: Plane(origin~, u_axis~, v_axis~),
        nurbs: None,
        domain: uv_box(loops),
        loops,
        forward: !surface,
      })
    }
    Round(frame, joint, bend, place) => {
      // the bend's face: its first parameter round it, its second along it, so that their normal
      // leaves the axis
      let sign = if bend.toward { 1.0 } else { -1.0 }
      let setback = bend.setback(rule)
      let neutral = bend.neutral(rule)
      let param = (p : @values.Vec2) => {
        let (u, v) = frame.coords(p)
        let phi = fmax(0.0, fmin(bend.angle, (v + setback) / neutral))
        let phi = if phi <= 1.0e-8 {
          0.0
        } else if phi >= bend.angle - 1.0e-8 {
          bend.angle
        } else {
          phi
        }
        v2(arc_param(bend.angle, phi), -sign * u)
      }
      let loops = cell.loops.map(l => {
        l.map(s => {
          let e = self.laid(rule, cell.lay, s, depth)
          let interval = at(self.edges, e.edge).interval
          if !e.wound.is_empty() {
            let curve = hermite(
              e.wound,
              x => {
                let (_, _, (phi, u), (dphi, du)) = winding(
                  rule,
                  cell.lay,
                  s,
                  x,
                  depth,
                )
                (
                  v2(arc_param(bend.angle, phi), -sign * u),
                  v2(arc_param_rate(bend.angle, phi) * dphi, -sign * du),
                )
              },
              (p : @values.Vec2, d, k) => p + d.scale(k),
            )
            return {
              edge: e.edge,
              forward: true,
              pcurve: Spline(knots=curve.0, points=curve.1),
            }
          }
          let (a, b) = if e.forward {
            (s.start(), s.end())
          } else {
            (s.end(), s.start())
          }
          let (a, b) = (param(a), param(b))
          // along the bend and round it exactly
          let (a, b) = if e.round is None {
            (a, v2(a.x, b.y))
          } else {
            (v2(interval.0, a.y), v2(interval.1, a.y))
          }
          (
            {
              edge: e.edge,
              forward: e.forward,
              pcurve: uv_line(a, b, interval),
            } : NUse)
        })
      })
      // counter-clockwise in the flat is clockwise here where the bend turns toward the material
      let loops = if bend.toward { turned(loops) } else { loops }
      let ((t0, t1), (v0, v1)) = uv_box(loops)
      // a trim's control points may lie past the bend's ends, the trim doesn't
      let (t0, t1) = (fmax(t0, 0.0), fmin(t1, bend.angle))
      let axis = bend_axis(rule, joint, bend, place, 0.0, depth)
      let along = place_dir(place, joint.a.dir).scale(-sign)
      let form = arc_form(axis.o, axis.x, axis.y, axis.r, bend.angle).part(
        t0, t1,
      )
      let moved = (p : @geom.HPoint, v : Double) => {
        let d = along.scale(v * p.w)
        ({ x: p.x + d.x, y: p.y + d.y, z: p.z + d.z, w: p.w, } : @geom.HPoint)
      }
      self.faces.push({
        surface: Cylinder(
          frame={ origin: axis.o, x_axis: axis.x, y_axis: axis.y, },
          radius=axis.r,
        ),
        nurbs: Some(
          RationalSpline(
            u_knots=form.knots,
            v_knots=[v0, v0, v1, v1],
            homogeneous=form.points.map(p => [moved(p, v0), moved(p, v1)]),
          ),
        ),
        domain: ((t0, t1), (v0, v1)),
        loops,
        forward: surface == bend.toward,
      })
    }
    Conical(c) => self.cone_cap(rule, cell, c, depth, surface)
  }
}

///|
/// The wall along an edge of a piece.
fn Net::wall(
  self : Net,
  rule : Rule,
  cell : Cell,
  s : Stretch,
) -> Unit raise SheetError {
  let t = rule.thickness
  let lay = cell.lay
  let low = self.laid(rule, lay, s, 0.0)
  let high = self.laid(rule, lay, s, t)
  let corner = (p : @values.Vec2, depth : Double) => lay.point(rule, p, depth)
  let (a, b) = (s.start(), s.end())
  let (a0, a1) = (corner(a, 0.0), corner(a, t))
  let (b0, b1) = (corner(b, 0.0), corner(b, t))
  let up_b = self.line(b0, b1)
  let up_a = self.line(a0, a1)
  let straight = (
    e : (Int32, Bool),
    along : Bool,
    p : @values.Vec2,
    q : @values.Vec2,
  ) => {
    // the edge run from p to q where `along`, else from q to p
    let interval = at(self.edges, e.0).interval
    let (x, y) = if e.1 { (p, q) } else { (q, p) }
    (
      { edge: e.0, forward: e.1 == along, pcurve: uv_line(x, y, interval), } :
      NUse)
  }
  match (lay.course(rule, s), low.round, high.round) {
    (Straight, _, _) => {
      let l = a0.dist(b0)
      let u_axis = unit_of(b0 - a0)
      let v_axis = unit_of(a1 - a0)
      let flat = [v2(0.0, 0.0), v2(l, 0.0), v2(l, t), v2(0.0, t)]
      self.faces.push({
        surface: Plane(origin=a0, u_axis~, v_axis~),
        nurbs: None,
        domain: ((0.0, l), (0.0, t)),
        loops: [
          [
            straight((low.edge, low.forward), true, flat[0], flat[1]),
            straight(up_b, true, flat[1], flat[2]),
            straight((high.edge, high.forward), false, flat[3], flat[2]),
            straight(up_a, false, flat[0], flat[3]),
          ],
        ],
        forward: true,
      })
    }
    (Turning(u, _, _), Some((f0, ahead)), Some((f1, _))) => {
      if lay is Conical(c) {
        self.cone_end(
          c,
          u,
          t,
          (low, (f0, ahead)),
          (high, (f1, ahead)),
          up_a,
          up_b,
        )
        return
      }
      guard lay is Round(frame, joint, bend, place) else {
        raise Broken("a turn on a panel")
      }
      let axis = bend_axis(rule, joint, bend, place, u, 0.0)
      let on = (p : @values.Vec3) => {
        let q = p - axis.o
        v2(q.dot(axis.x), q.dot(axis.y))
      }
      let arc = (e : Laid, f : Form, along : Bool) => {
        (
          {
            edge: e.edge,
            forward: e.forward == along,
            pcurve: f.on_plane(axis.o, axis.x, axis.y),
          } : NUse)
      }
      let loops = [
        [
          arc(low, f0, true),
          straight(up_b, true, on(b0), on(b1)),
          arc(high, f1, false),
          straight(up_a, false, on(a0), on(a1)),
        ],
      ]
      let m = s.point_at(0.5)
      let around : @values.Loop2 = @values.Loop2::polygon([
        on(a0),
        on(corner(m, 0.0)),
        on(b0),
        on(b1),
        on(corner(m, t)),
        on(a1),
      ])
      let loops = if around.signed_area() > 0.0 { loops } else { turned(loops) }
      // the wall's outside: on the right of `s` in the flat
      let d = b - a
      let right = v2(d.y, -d.x)
      let out = place_dir(place, joint.a.dir).scale(right.dot2(frame.along))
      self.faces.push({
        surface: Plane(origin=axis.o, u_axis=axis.x, v_axis=axis.y),
        nurbs: None,
        domain: uv_box(loops),
        loops,
        forward: axis.x.cross(axis.y).dot(out) > 0.0,
      })
    }
    (Circling, Some((f0, ahead)), Some(_)) => {
      guard s.one() is Arc(radius~, sweep~, ..) &&
        at(self.edges, low.edge).curve is Circle(frame~, ..) else {
        raise Broken("a round wall on no circle")
      }
      let turn = sweep.abs()
      let z = a1 - a0
      let moved = (p : @geom.HPoint) => {
        (
          {
            x: p.x + z.x * p.w,
            y: p.y + z.y * p.w,
            z: p.z + z.z * p.w,
            w: p.w,
          } : @geom.HPoint)
      }
      let line = (e : (Int32, Bool), along : Bool, x : Double) => {
        straight(e, along, v2(x, 0.0), v2(x, t))
      }
      let (xa, xb) = if ahead { (0.0, turn) } else { (turn, 0.0) }
      let round = (e : Laid, along : Bool, v : Double) => {
        (
          {
            edge: e.edge,
            forward: e.forward == along,
            pcurve: uv_line(
              v2(0.0, v),
              v2(turn, v),
              at(self.edges, e.edge).interval,
            ),
          } : NUse)
      }
      let loops = [
        [
          round(low, true, 0.0),
          line(up_b, true, xb),
          round(high, false, t),
          line(up_a, false, xa),
        ],
      ]
      self.faces.push({
        surface: Cylinder(frame~, radius~),
        nurbs: Some(
          RationalSpline(
            u_knots=f0.knots,
            v_knots=[0.0, 0.0, t, t],
            homogeneous=f0.points.map(p => [p, moved(p)]),
          ),
        ),
        domain: ((0.0, turn), (0.0, t)),
        loops: if ahead {
          loops
        } else {
          turned(loops)
        },
        forward: ahead,
      })
    }
    (Free, _, _) => {
      guard at(self.edges, low.edge).curve
        is RationalSpline(knots~, homogeneous=p) &&
        at(self.edges, high.edge).curve is RationalSpline(homogeneous=q, ..) else {
        raise Broken("a wall along a curve on no curve")
      }
      let flat = [v2(0.0, 0.0), v2(1.0, 0.0), v2(1.0, t), v2(0.0, t)]
      self.faces.push({
        surface: RationalSpline(
          u_knots=knots,
          v_knots=[0.0, 0.0, t, t],
          homogeneous=p.mapi((i, x) => [x, q[i]]),
        ),
        nurbs: None,
        domain: ((0.0, 1.0), (0.0, t)),
        loops: [
          [
            straight((low.edge, low.forward), true, flat[0], flat[1]),
            straight(up_b, true, flat[1], flat[2]),
            straight((high.edge, high.forward), false, flat[3], flat[2]),
            straight(up_a, false, flat[0], flat[3]),
          ],
        ],
        forward: true,
      })
    }
    (Winding, _, _) => {
      guard at(self.edges, low.edge).curve is Spline(knots~, points=p) &&
        at(self.edges, high.edge).curve is Spline(points=q, ..) else {
        raise Broken("a wound wall on no curve")
      }
      let flat = [v2(0.0, 0.0), v2(1.0, 0.0), v2(1.0, t), v2(0.0, t)]
      self.faces.push({
        surface: Spline(
          u_knots=knots,
          v_knots=[0.0, 0.0, t, t],
          points=p.mapi((i, x) => [x, q[i]]),
        ),
        nurbs: None,
        domain: ((0.0, 1.0), (0.0, t)),
        loops: [
          [
            straight((low.edge, low.forward), true, flat[0], flat[1]),
            straight(up_b, true, flat[1], flat[2]),
            straight((high.edge, high.forward), false, flat[3], flat[2]),
            straight(up_a, false, flat[0], flat[3]),
          ],
        ],
        forward: true,
      })
    }
    _ => raise Broken("a wall whose two edges differ")
  }
}
