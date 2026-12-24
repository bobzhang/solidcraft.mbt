// What each constraint leaves unsatisfied, as numbers that are zero when it
// holds. Ported from `residuals` and `block_residuals` in
// `crates/sketch/src/solver.rs`.

///|
/// Converged when every residual is below this (mm).
pub const TOL : Double = 1.0e-9

///|
/// A solution is accepted when every residual is below this (mm).
const ACCEPT : Double = 1.0e-6

///|
fn push2(out : Array[Double], d : @values.Vec2) -> Unit {
  out.push(d.x)
  out.push(d.y)
}

///|
fn State::level_scale(self : State, l : Int32) -> Double {
  if self.sk.is_infinite(l) {
    let (a, b) = self.line(l)
    fmax((b - a).len(), 1.0e-12)
  } else {
    1.0
  }
}

///|
fn State::residuals(
  self : State,
  k : ConstraintKind,
  out : Array[Double],
) -> Unit {
  let sk = self.sk
  match k {
    Coincident(p~, q~) => push2(out, self.p(p) - self.p(q))
    PointAlong(p~, c~, at~) => push2(out, self.p(p) - self.along(c, at))
    PointOnCurve(p~, c~) => {
      let pp = self.p(p)
      if sk.is_freeform(c) {
        out.push(self.freeform_dist(c, pp))
      } else if sk.is_line(c) {
        let (a, b) = self.line(c)
        out.push(line_dist(pp, a, b))
      } else {
        let (cc, r) = self.round(c)
        out.push(pp.dist(cc) - r)
      }
    }
    Horizontal(l~) => {
      let (a, b) = self.line(l)
      out.push((b.y - a.y) / self.level_scale(l))
    }
    Vertical(l~) => {
      let (a, b) = self.line(l)
      out.push((b.x - a.x) / self.level_scale(l))
    }
    HorizontalPoints(p~, q~) => out.push(self.p(q).y - self.p(p).y)
    VerticalPoints(p~, q~) => out.push(self.p(q).x - self.p(p).x)
    Perpendicular(a~, b~) if !(sk.is_line(a) && sk.is_line(b)) => {
      let (l, c) = if sk.is_line(a) { (a, b) } else { (b, a) }
      let (p0, p1) = self.line(l)
      out.push(line_dist(self.round(c).0, p0, p1))
    }
    Parallel(a~, b~) | Perpendicular(a~, b~) => {
      let (a0, a1) = self.line(a)
      let (b0, b1) = self.line(b)
      let (da, db) = (a1 - a0, b1 - b0)
      let scale = fmax(da.len() * db.len(), 1.0e-12)
      let v = if k is Parallel(..) { da.cross(db) } else { da.dot(db) }
      out.push(v / scale)
    }
    Collinear(a~, b~) => {
      let (a0, a1) = self.line(a)
      let (b0, b1) = self.line(b)
      out.push(line_dist(b0, a0, a1))
      out.push(line_dist(b1, a0, a1))
    }
    Tangent(a~, b~) =>
      if sk.is_freeform(a) || sk.is_freeform(b) {
        out.push(self.freeform_touch(a, b))
      } else if sk.is_line(a) || sk.is_line(b) {
        let (l, c) = if sk.is_line(a) { (a, b) } else { (b, a) }
        let (p0, p1) = self.line(l)
        let (cc, r) = self.round(c)
        out.push(line_dist(cc, p0, p1).abs() - r)
      } else {
        // From outside or from inside, whichever is nearer.
        let (c1, r1) = self.round(a)
        let (c2, r2) = self.round(b)
        let d = c1.dist(c2)
        let ext = d - (r1 + r2)
        let int = d - (r1 - r2).abs()
        out.push(if ext.abs() <= int.abs() { ext } else { int })
      }
    Equal(a~, b~) =>
      if sk.is_line(a) {
        let (a0, a1) = self.line(a)
        let (b0, b1) = self.line(b)
        out.push(a0.dist(a1) - b0.dist(b1))
      } else if (self.ellipse_axes(a), self.ellipse_axes(b))
        is (Some((major_a, minor_a)), Some((major_b, minor_b))) {
        out.push(major_a - major_b)
        out.push(minor_a - minor_b)
      } else {
        out.push(self.round(a).1 - self.round(b).1)
      }
    Smooth(a~, b~) => self.smooth_residuals(a, b, out)
    Concentric(a~, b~) => push2(out, self.round(a).0 - self.round(b).0)
    Midpoint(p~, l~) => {
      let middle = if sk.is_arc(l) {
        self.along(l, 0.5)
      } else {
        let (a, b) = self.line(l)
        (a + b).scale(0.5)
      }
      push2(out, self.p(p) - middle)
    }
    Symmetric(p~, q~, l~) => {
      let (a, b) = self.line(l)
      let (pp, qq) = (self.p(p), self.p(q))
      let dir = b - a
      let len = fmax(dir.len(), 1.0e-12)
      out.push(line_dist((pp + qq).scale(0.5), a, b))
      out.push((qq - pp).dot(dir) / len)
    }
    SymmetricLines(a~, b~, l~) => {
      let (o, e) = self.line(l)
      let (a0, a1) = self.line(a)
      let (b0, b1) = self.line(b)
      if ((e - o).normalized(), (a1 - a0).normalized(), (b1 - b0).normalized())
        is (Some(axis), Some(dir), Some(_)) &&
        sk.is_line(a) &&
        sk.is_line(b) &&
        sk.is_line(l) {
        let anchor = reflect_along(axis, a0 - o)
        let direction = reflect_along(axis, dir)
        out.push(direction.cross(b0 - o - anchor))
        out.push(direction.cross(b1 - o - anchor))
      } else {
        out.push(1.0)
        out.push(1.0)
      }
    }
    PatternPoint(p~, q~, center~, angle~, offset~, directions~) => {
      let mut offset = offset
      for d in directions {
        guard d is Some(d) else { continue }
        let (a, b) = self.line(d.0)
        let u = (b - a).normalized().unwrap_or(@values.vec2_zero)
        offset = offset + (u.scale(d.1.x) + u.perp().scale(d.1.y))
      }
      let c = match center {
        Some(c) => self.p(c)
        None => @values.vec2_zero
      }
      let d = self.p(p) - c
      let (sin, cos) = @det.sin_cos(angle)
      push2(
        out,
        self.p(q) -
        c -
        @values.vec2(d.x * cos - d.y * sin, d.x * sin + d.y * cos) -
        offset,
      )
    }
    PatternRadius(a~, b~) => out.push(self.radius_of(a) - self.radius_of(b))
    // A pierced point is put in its place before the solve and held there. A
    // pattern's spacing drives its relations or, driven, its block. An offset's distance
    // drives its curves in `refresh_offsets`, not its sources.
    Fix(..) | OffsetDistance(..) | Pierce(..) | PatternSpacing(..) => ()
    Distance(p~, q~, value~) =>
      if value.abs() <= TOL {
        push2(out, self.p(p) - self.p(q))
      } else {
        out.push(self.p(p).dist(self.p(q)) - value)
      }
    DistanceX(p~, q~, value~) => {
      let d = self.p(q).x - self.p(p).x
      out.push(if value == 0.0 { d } else { d.abs() - value })
    }
    DistanceY(p~, q~, value~) => {
      let d = self.p(q).y - self.p(p).y
      out.push(if value == 0.0 { d } else { d.abs() - value })
    }
    PointLineDistance(p~, l~, value~) => {
      let (a, b) = self.line(l)
      let d = line_dist(self.p(p), a, b)
      out.push(if value.abs() <= TOL { d } else { d.abs() - value })
    }
    LineCircleDistance(l~, c~, value~, inside~, far~) =>
      out.push(self.line_circle_gap(l, c, inside, far) - value)
    PointCircleDistance(p~, c~, value~, inside~, far~, axis~) =>
      out.push(self.point_circle_gap(p, c, inside, far, axis) - value)
    CircleCircleDistance(a~, b~, value~, circles~, axis~) => {
      let (ca, ra) = self.round(a)
      let (cb, rb) = self.round(b)
      out.push(circles.gap(apart_along(ca, cb, axis.dir()), ra, rb) - value)
    }
    Length(l~, value~) => {
      let (a, b) = self.line(l)
      if value.abs() <= TOL {
        push2(out, b - a)
      } else {
        out.push(a.dist(b) - value)
      }
    }
    LineAngle(l~, value~) => {
      let (a, b) = self.line(l)
      // By the length the line starts with, so that it reads as mm.
      let scale = match sk.curves.get(l) {
        Some({ kind: Line(a~, b~), .. }) =>
          match (sk.point(a), sk.point(b)) {
            (Some(a), Some(b)) => a.dist(b)
            _ => 1.0
          }
        _ => 1.0
      }
      out.push(wrap_angle((b - a).angle() - value) * fmax(scale, 1.0))
    }
    ArcSweep(c~, value~) =>
      out.push(
        (self.arc_sweep(c) - value) * fmax(sk.radius(c).unwrap_or(1.0), 1.0),
      )
    SlotOverallLength(a~, b~, value~) =>
      out.push(self.slot_length(a, b) - value)
    Radius(c~, value~) => out.push(self.radius_of(c) - value)
    Diameter(c~, value~) => out.push(2.0 * self.round(c).1 - value)
    Angle(a~, b~, value~, flip~) => {
      let (a0, a1) = self.line(a)
      let (b0, b1) = self.line(b)
      let (da, db) = (a1 - a0, b1 - b0)
      let ang = @det.atan2(da.cross(db), da.dot(db))
      let scale = 0.5 * (da.len() + db.len())
      let target = if flip { value + PI } else { value }
      out.push(wrap_angle(ang - target) * fmax(scale, 1.0e-6))
    }
    ArcLength(c~, value~) => out.push(self.arc_length(c) - value)
    LinearDiameter(p~, l~, value~) => {
      let (a, b) = self.line(l)
      out.push(2.0 * line_dist(self.p(p), a, b).abs() - value)
    }
  }
}

///|
/// A group of residuals that read the same unknowns.
priv enum Block {
  /// An arc's two ends are as far from its centre.
  ArcEnds(c~ : Int32, a~ : Int32, b~ : Int32)
  /// A closed fit spline ends where it starts.
  Closure(a~ : Int32, b~ : Int32)
  /// A group's member point at its place in the frame of the axis from `o` to
  /// `x`. `f` is the group, by its index in `Sketch::frame_rows`.
  Frame(
    p~ : Int32,
    o~ : Int32,
    x~ : Int32,
    u~ : Double,
    v~ : Double,
    f~ : Int32,
  )
  /// The axis of a group of fixed scale keeps its length.
  FrameLength(o~ : Int32, x~ : Int32, l0~ : Double)
  /// A member's radius is `k` times the group's length: `l0` for a fixed scale,
  /// else its axis' own.
  FrameRadius(
    r~ : Int32,
    o~ : Int32,
    x~ : Int32,
    k~ : Double,
    l0~ : Double?,
    f~ : Int32,
  )
  /// The members of a group that the solve leaves out: no rows, only damping.
  Carried(Moments)
  /// A rectangular pattern with a driven spacing, for all its relations.
  Pattern(DrivenPattern)
  /// A constraint, by its index.
  User(Int32, ConstraintKind)
  /// A tangency of two curves that meet at a point: their directions there.
  TangentAt(Int32, ConstraintKind, Int32)
  /// An offset whose distance is measured or whose ends are the solve's to place:
  /// its curves stay one offset of their sources.
  Offset(DrivenOffset)
}

///|
/// The index of the constraint the block is for.
fn Block::constraint(self : Block) -> Int32? {
  match self {
    User(ci, _) | TangentAt(ci, _, _) => Some(ci)
    ArcEnds(..)
    | Closure(..)
    | Offset(_)
    | Frame(..)
    | FrameLength(..)
    | FrameRadius(..)
    | Carried(_)
    | Pattern(_) => None
  }
}

///|
fn State::block_residuals(self : State, b : Block, out : Array[Double]) -> Unit {
  match b {
    ArcEnds(c~, a~, b~) => {
      let cc = self.p(c)
      out.push(cc.dist(self.p(b)) - cc.dist(self.p(a)))
    }
    Closure(a~, b~) => {
      let d = self.p(a) - self.p(b)
      out.push(d.x)
      out.push(d.y)
    }
    Frame(p~, o~, x~, u~, v~, ..) => {
      let origin = self.p(o)
      let d = self.p(x) - origin
      push2(out, self.p(p) - origin - d.scale(u) - d.perp().scale(v))
    }
    FrameLength(o~, x~, l0~) => out.push(self.p(o).dist(self.p(x)) - l0)
    FrameRadius(r~, o~, x~, k~, l0~, ..) => {
      let l = match l0 {
        Some(l) => l
        None => self.p(o).dist(self.p(x))
      }
      out.push(self.radius_of(r) - k * l)
    }
    Carried(_) => ()
    Pattern(p) => p.rows(self, out)
    User(_, k) => self.residuals(k, out)
    Offset(o) => o.rows(self, out)
    TangentAt(_, k, p) => {
      guard k is Tangent(a~, b~) else { return }
      let pt = self.p(p)
      if self.sk.is_freeform(a) || self.sk.is_freeform(b) {
        out.push(
          match (self.tangent_at(a, p), self.tangent_at(b, p)) {
            (Some(u), Some(v)) => u.cross(v) * 10.0
            _ => 0.0
          },
        )
      } else if self.sk.is_line(a) || self.sk.is_line(b) {
        let (l, c) = if self.sk.is_line(a) { (a, b) } else { (b, a) }
        let (p0, p1) = self.line(l)
        let (cc, _) = self.round(c)
        let d = p1 - p0
        out.push((pt - cc).dot(d) / fmax(d.len(), 1.0e-12))
      } else {
        let (c1, _) = self.round(a)
        let (c2, _) = self.round(b)
        let (u, v) = (pt - c1, pt - c2)
        out.push(u.cross(v) / fmax(u.len() + v.len(), 1.0e-12))
      }
    }
  }
}
