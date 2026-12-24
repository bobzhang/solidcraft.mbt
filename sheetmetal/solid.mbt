// The sheet's solid body, folded or flat, ported from crates/doc/src/sheet_surface_fold.rs
// (`solid_of`, `cells`): every piece of the flat gives its two faces, and a wall along each edge
// no other piece shares with it.

///|
/// Where a piece's points lie in space.
priv enum Lay {
  Level(@geom.Rigid2, @geom.Rigid3)
  Round(JointFrame, Joint, Bend, @geom.Rigid3)
}

///|
priv struct Cell {
  piece : Piece
  lay : Lay
  loops : Array[Array[@values.Seg2]]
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
  }
}

///|
/// The way an edge of the flat runs on a piece.
priv enum Course {
  Straight
  /// Round a bend, at `u` along it, between two angles.
  Turning(Double, Double, Double)
  /// Round a centre in a flat panel.
  Circling
  /// Slanted or round in the flat, on a bend.
  Winding
}

///|
fn Lay::course(
  self : Lay,
  rule : Rule,
  s : @values.Seg2,
) -> Course raise SheetError {
  match (self, s) {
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
    (Round(_, _, _, _), Arc(..)) => Winding
    _ => raise NotCovered("a sheet's outline with a spline in it")
  }
}

///|
/// The pieces with every straight edge split where another piece's corner lies on it.
fn split_cells(cells : Array[Cell]) -> Array[Cell] {
  let corners = []
  for c in cells {
    for l in c.loops {
      for s in l {
        corners.push(s.start())
      }
    }
  }
  cells.map(c => {
    ..c,
    loops: c.loops.map(l => {
      let out = []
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
      out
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
/// A wall of the solid and the edge of the flat it stands on, or one of a piece's two faces.
priv enum FaceRole {
  Side(surface~ : Bool)
  Wall(@values.Seg2)
}

///|
/// The body of the pieces, folded (`places`) or flat in panel 0's plane, and what each face is.
fn Sheet::solid(
  self : Sheet,
  flat : Flat,
  pieces : Array[(Piece, @values.Region2)],
) -> (@brep.Brep, Array[(Piece, FaceRole)]) raise SheetError {
  let rule = self.rule
  let t = rule.thickness
  let places = self.places()
  let level = (i : Int32) => Level(at(flat.places, i).inverse(), at(places, i))
  let cells = []
  for p in pieces {
    let lay = if self.unfolded {
      level(self.laid)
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
    let loops = [halved(p.1.outer.ccw().segs)]
    for h in p.1.holes {
      loops.push(halved(h.ccw().run_back().segs))
    }
    cells.push({ piece: p.0, lay, loops, })
  }
  let cells = split_cells(cells)
  let net : Net = { vertices: [], edges: [], faces: [], }
  let roles = []
  let owner = []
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
        guard s is Line(a~, b~) else { continue }
        let p = (q : @values.Vec2, z : Double) => cell.lay.point(rule, q, z)
        let m = a.lerp2(b, 0.5)
        lines.push((c, p(a, 0.0), p(b, 0.0), p(a, t), p(b, t), p(m, 0.0)))
      }
    }
  }
  let shared = (c : Int32, cell : Cell, s : @values.Seg2) => {
    guard s is Line(a~, b~) else { return false }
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
  for c, cell in cells {
    for side in 0..<2 {
      let depth = if side == 0 { t } else { 0.0 }
      net.cap(rule, cell, depth, side == 1)
      roles.push((cell.piece, Side(surface=side == 1)))
      owner.push(c)
    }
    for l in cell.loops {
      for s in l {
        if !shared(c, cell, s) {
          net.wall(rule, cell, s)
          roles.push((cell.piece, Wall(s)))
          owner.push(c)
        }
      }
    }
  }
  let (body, order) = net.parted(owner).finish()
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
  s : @values.Seg2,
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
      guard lay is Round(_, joint, bend, place) else {
        raise Broken("a turn on a panel")
      }
      let axis = bend_axis(rule, joint, bend, place, u, depth)
      let (lo, hi, ahead) = if a < b { (a, b, true) } else { (b, a, false) }
      let form = arc_form(axis.o, axis.x, axis.y, axis.r, bend.angle).part(
        arc_param(bend.angle, lo),
        arc_param(bend.angle, hi),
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
    Circling => {
      guard s is Arc(center~, radius~, start~, sweep~) &&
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
    _ => v2(0.0, 0.0)
  }
}

///|
/// Where an edge wound on a bend is at `x` and how it changes there, in space at `depth`; and its
/// angle, its place along the bend and their rates.
fn winding(
  rule : Rule,
  lay : Lay,
  s : @values.Seg2,
  x : Double,
  depth : Double,
) -> (@values.Vec3, @values.Vec3, (Double, Double), (Double, Double)) {
  guard lay is Round(frame, joint, bend, place) else {
    let o = v3(0.0, 0.0, 0.0)
    return (o, o, (0.0, 0.0), (0.0, 0.0))
  }
  let p = match s {
    Line(a~, b~) => a.lerp2(b, x)
    Arc(center~, radius~, start~, sweep~) => {
      let (sin, cos) = @det.sin_cos(start + sweep * x)
      center + v2(cos, sin).scale(radius)
    }
    s => s.point_at(x)
  }
  let rate = seg_rate(s, x)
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
fn wound_stops(rule : Rule, lay : Lay, s : @values.Seg2) -> Array[Double] {
  guard lay is Round(_, _, bend, _) else { return [0.0, 1.0] }
  let phi = (x : Double) => winding(rule, lay, s, x, 0.0).2.0
  let turn = match s {
    Arc(sweep~, ..) => sweep.abs()
    _ => (phi(1.0) - phi(0.0)).abs()
  }
  let n = fmax((turn * 64.0).ceil(), 4.0).to_int()
  let spans = arc_spans(bend.angle)
  let out = [0.0]
  for i in 0..<n {
    let a = i.to_double() / n.to_double()
    let b = (i + 1).to_double() / n.to_double()
    let within = []
    for k in 1..<spans {
      let knot = bend.angle * k.to_double() / spans.to_double()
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
            Some((form, _)) => form.on_plane(origin, u_axis, v_axis)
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
  }
}

///|
/// The wall along an edge of a piece.
fn Net::wall(
  self : Net,
  rule : Rule,
  cell : Cell,
  s : @values.Seg2,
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
    (Turning(u, _, _), Some((f0, _)), Some((f1, _))) => {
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
      guard s is Arc(radius~, sweep~, ..) &&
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
