// New in this port, not ported: rounds and chamfers of a straight edge beside a cylinder that
// runs along it. The section square to the edge is one and the same all along, of lines and
// circles. The original's engine is solidcore-ops/src/blend.rs over solidcore-blend; a
// chamfer's distances are the straight ones from the edge to its feet, as its
// chamfer_section.rs says.

///|
/// What such a strip has besides one between flat faces.
priv struct Bent {
  /// Where the tangents at a round's two contacts meet, from the edge.
  mid : @values.Vec3
  /// What each side's face is; `None` for a flat one.
  axes : (RunsAlong?, RunsAlong?)
}

///|
/// A face beside a straight edge along `d` at `p`: its outward normal there, and what it is
/// where it isn't flat.
fn Draft::beside(
  self : Draft,
  face : Int32,
  edge : Int32,
  p : @values.Vec3,
  d : @values.Vec3,
) -> (@values.Vec3, RunsAlong?) raise DressError {
  match at(self.faces, face).surface {
    Cylinder(frame~, radius~) => {
      guard frame.x_axis.cross(frame.y_axis).cross(d).len() < 1.0e-9 else {
        raise NotCovered("a blend beside a curved face")
      }
      let to = frame.origin - p
      let to = to - d.scale(to.dot(d))
      guard (to.len() - radius).abs() < 1.0e-6 else {
        raise NotCovered("a blend beside a curved face")
      }
      let n = unit_of(to)
      let n = if self.normal_of(face, edge).dot(n) > 0.0 { n } else { -n }
      (n, Some(Axis(to)))
    }
    Spline(..) | RationalSpline(..) =>
      (self.normal_of(face, edge), Some(Wave(self.wave(face, edge, p, d))))
    _ => (self.flat_face(face).1, None)
  }
}

///|
/// The section between two such faces, in the order `section_of` gives the sides.
fn bent_section(
  d : @values.Vec3,
  na : @values.Vec3,
  nb : @values.Vec3,
  axis_a : RunsAlong?,
  axis_b : RunsAlong?,
  cut : Cut,
) -> (Slice, Bent) raise DressError {
  let s = section_of(d, na, nb, cut)
  let swapped = s.concave && cut is Round(_)
  let axes = if swapped { (axis_b, axis_a) } else { (axis_a, axis_b) }
  let origin = v3(0.0, 0.0, 0.0)
  match cut {
    Round(r) => {
      let out = if s.concave { 1.0 } else { -1.0 }
      let plan = (n : @values.Vec3, into : @values.Vec3, axis : RunsAlong?) => {
        match axis {
          None => Plan::Along(p=origin, d=into, rate=n.scale(out))
          // the material inside: it grows outward
          Some(Axis(c)) =>
            Round(
              center=c,
              radius=c.len(),
              rate=if n.dot(c) < 0.0 { out } else { -out },
            )
          Some(Wave(_)) => raise Broken("a plan of a free-form wall")
        }
      }
      let waves = axes.0 is Some(Wave(_)) || axes.1 is Some(Wave(_))
      let ((center, feet, outs), axes) = if waves {
        let (c, feet, outs, sides) = between_waves(
          axes,
          s.normals,
          s.into,
          (r, r),
          out,
        )
        // the ball goes through neither wall
        for side in [sides.0, sides.1] {
          if side is Some(Wave(w)) {
            guard w.nearest(c).1 > r - 1.0e-7 * (1.0 + r) else {
              raise too_large()
            }
          }
        }
        ((c, feet, outs), sides)
      } else {
        let center = plan(s.normals.0, s.into.0, axes.0).crossing(
          plan(s.normals.1, s.into.1, axes.1),
          d,
          origin,
        )(r)
        let contact = (n : @values.Vec3, axis : RunsAlong?) => {
          match axis {
            None => (center - n.scale(out * r), n)
            Some(Wave(_)) => raise Broken("a contact of a free-form wall")
            Some(Axis(c)) => {
              let away = center - c
              // a ball about the cylinder's own axis rests on it everywhere
              guard away.len() > 1.0e-6 else { raise too_large() }
              let m = away.scale(1.0 / away.len())
              (c + m.scale(c.len()), if n.dot(c) < 0.0 { m } else { -m })
            }
          }
        }
        let (p, n0) = contact(s.normals.0, axes.0)
        let (q, n1) = contact(s.normals.1, axes.1)
        ((center, (p, q), (n0, n1)), axes)
      }
      let (p, q) = feet
      let (n0, n1) = outs
      guard p.dot(s.into.0) > 0.0 &&
        q.dot(s.into.1) > 0.0 &&
        ((p - center).len() - r).abs() < 1.0e-9 * (1.0 + r) &&
        ((q - center).len() - r).abs() < 1.0e-9 * (1.0 + r) else {
        raise too_large()
      }
      let x = (p - center).scale(1.0 / r)
      let y = (q - center).scale(1.0 / r)
      let turn = @det.atan2(x.cross(y).len(), x.dot(y))
      let weight = @det.cos(0.5 * turn)
      guard weight > 1.0e-3 else { raise too_large() }
      (
        {
          ..s,
          normals: (n0, n1),
          into: (unit_of(p), unit_of(q)),
          back: (p.len(), q.len()),
          weight,
          center,
          turn,
        },
        { mid: center + unit_of(x + y).scale(r / weight), axes, },
      )
    }
    Flat(a, b) => {
      if axes.0 is Some(Wave(_)) || axes.1 is Some(Wave(_)) {
        let out = if s.concave { 1.0 } else { -1.0 }
        let ((p, q), axes) = chamfered_between(
          axes,
          s.normals,
          s.into,
          (a, b),
          out,
        )
        guard unit_of(p).cross(unit_of(q)).dot(s.into.0.cross(s.into.1)) >
          1.0e-6 else {
          raise too_large()
        }
        return (
          { ..s, into: (unit_of(p), unit_of(q)), back: (p.len(), q.len()), },
          { mid: origin, axes, },
        )
      }
      let foot = (into : @values.Vec3, axis : RunsAlong?, far : Double) => {
        match axis {
          None => into
          Some(Wave(_)) => raise Broken("a foot on a free-form wall")
          Some(Axis(c)) => {
            // the place of the circle so far from the edge, on `into`'s side
            let rise = far / (2.0 * c.len())
            guard rise < 0.7 else { raise too_large() }
            into.scale((1.0 - rise * rise).sqrt()) + c.scale(rise / c.len())
          }
        }
      }
      let p = foot(s.into.0, axes.0, a)
      let q = foot(s.into.1, axes.1, b)
      // still a wedge between the two feet
      guard p.cross(q).dot(s.into.0.cross(s.into.1)) > 1.0e-6 else {
        raise too_large()
      }
      ({ ..s, into: (p, q), }, { mid: origin, axes, })
    }
  }
}

///|
/// The volume between the edge and the strip: over the section, the length between the planes
/// of its two ends.
fn Strip::bent_volume(self : Strip, bent : Bent) -> Double raise DressError {
  let mut area = 0.0
  let mut moment = v3(0.0, 0.0, 0.0)
  // fans from the edge under a curve and its slope, times `sign`
  let fan = (b : @values.Vec3, db : @values.Vec3, w : Double) => {
    let k = 0.5 * w * b.cross(db).dot(self.d)
    area += k
    moment = moment + b.scale(k * 2.0 / 3.0)
  }
  let arc = (
    c : @values.Vec3,
    from : @values.Vec3,
    to : @values.Vec3,
    sign : Double,
  ) => {
    let x = from - c
    let e = to - c
    let axis = x.cross(e)
    guard axis.len() > 0.0 else { return }
    let y = unit_of(axis).cross(x)
    let angle = @det.atan2(axis.len(), x.dot(e))
    gauss(0.0, angle, (t, w) => {
      let co = @det.cos(t)
      let si = @det.sin(t)
      fan(c + x.scale(co) + y.scale(si), y.scale(co) - x.scale(si), sign * w)
    })
  }
  let along = (w : Wave, sign : Double) => {
    for piece in w.pieces(0.0, w.foot) {
      let (a, b) = piece
      for i in 0..<4 {
        let part = (b - a) / 4.0
        let from = a + part * i.to_double()
        gauss(from, from + part, (t, weight) => {
          let (p, slope) = (w.at_)(t)
          fan(p, slope, sign * weight)
        })
      }
    }
  }
  let origin = v3(0.0, 0.0, 0.0)
  let p = self.into.0.scale(self.back.0)
  let q = self.into.1.scale(self.back.1)
  match bent.axes.0 {
    Some(Axis(c)) => arc(c, origin, p, 1.0)
    Some(Wave(w)) => along(w, 1.0)
    None => ()
  }
  if self.cut is Round(_) {
    arc(self.center, p, q, 1.0)
  } else {
    // a straight line's fan, exactly
    let k = 0.5 * p.cross(q).dot(self.d)
    area += k
    moment = moment + (p + q).scale(k / 3.0)
  }
  match bent.axes.1 {
    Some(Axis(c)) => arc(c, origin, q, -1.0)
    Some(Wave(w)) => along(w, -1.0)
    None => ()
  }
  guard area.abs() > 1.0e-12 else { raise Broken("a blend of no section") }
  let x = self.start + moment.scale(1.0 / area)
  let reach = (e : StripEnd) => {
    (e.point - x).dot(e.normal) / e.normal.dot(self.d)
  }
  area.abs() * (reach(at(self.ends, 1)) - reach(at(self.ends, 0)))
}
