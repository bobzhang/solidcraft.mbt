// After `cornered` and `cut_back` of crates/kernel-solidcore/src/surfaces.rs: the walls along a line of a path
// with corners, carried on past each corner as far as would do for a profile square to the path, and
// cut back to the corner's mitre. Walls of a profile that leans on the path, or is drawn ahead of it or
// behind it, may end before the mitre on one side; they stay as they are there, and the sheet is open.

///|
/// The profile's reach: how far its farthest point is from the start of the path, from nine points of each
/// segment.
fn reach_of(
  plane : @values.Plane,
  chain : Array[@values.Seg2],
  start : @values.Vec3,
) -> Double {
  let mut reach = 0.0
  for s in chain {
    for i in 0..<=8 {
      let p = plane.to_world(seg_point(s, i.to_double() / 8.0))
      reach = fmax(reach, distance(p, start))
    }
  }
  reach
}

///|
/// How far the walls are carried on past the corner where `h` follows `g`; 0 where there is none.
fn carried_past(reach : Double, joint : Passing?, g : Leg, h : Leg) -> Double {
  guard joint is Some({ corner: true, .. }) else { return 0.0 }
  let turn = @det.acos(clamp(g.arriving.dot(h.leaving), -1.0, 1.0))
  reach * @det.tan(turn * 0.5) * 1.1 + reach * 1.0e-3 + 1.0e-6
}

///|
/// How far the walls of leg `i` are carried on before its start and past its end.
fn Route::carried_on(
  self : Route,
  i : Int32,
  reach : Double,
) -> (Double, Double) {
  let n = self.legs.length()
  let g = self.legs[i]
  (
    carried_past(reach, self.joints[i], self.legs[(i + n - 1) % n], g),
    carried_past(reach, self.joints[i + 1], g, self.legs[(i + 1) % n]),
  )
}

///|
/// Whether some of the walls of `chain` along leg `i`, carried on by `past`, end before a mitre, or leave no
/// room between the mitres at both ends, or lean by more than the line is long.
fn Route::wants_cutting(
  self : Route,
  i : Int32,
  chain : Array[@values.Seg2],
  past : (Double, Double),
) -> Bool {
  let g = self.legs[i]
  if g.arc is Some(_) {
    return false
  }
  let apart = g.apart(self.planes[i])
  let from = self.joints[i] is Some({ corner: true, .. })
  let to = self.joints[i + 1] is Some({ corner: true, .. })
  hull_of({ outer: { segs: chain, }, holes: [], })
  .iter()
  .any(q => {
    let p = self.planes[i].to_world(q)
    let first = if from { ahead(self.joints[i], p, g.leaving) } else { 0.0 }
    let last = if to {
      ahead(self.joints[i + 1], p, g.leaving)
    } else {
      g.length
    }
    // a leaning rim past the middle of a short line can't be told from the other end's; nor is there an offset
    // (0/0) where the path runs in the profile's plane
    let ahead_by = (p - g.start).dot(g.leaving) - apart
    ((from || to) && !(ahead_by.abs() <= 0.45 * g.length)) ||
    first < -past.0 ||
    last > g.length + past.1 ||
    !(last - first > 2.0 * BODY_TOL)
  })
}

///|
/// The walls of `chain` on `plane` along the line `g`, carried on by `past` and cut back to the mitres at
/// `before` and `after`. `finished` is what else is done to the walls before they are cut.
fn Leg::past_corners(
  self : Leg,
  plane : @values.Plane,
  chain : Array[@values.Seg2],
  one_curve : (@values.Seg2, @values.Seg2) -> Bool,
  before : Passing?,
  after : Passing?,
  past : (Double, Double),
  finished : (Walls, @values.Plane, Leg) -> Walls raise LoftError,
) -> Walls raise LoftError {
  let d = self.leaving
  if before is Some({ corner: true, .. }) && after is Some({ corner: true, .. }) {
    // Where the mitres at both ends cross within the first wall there is of an open chain, or within one of a
    // closed one, SolidCraft 0.70.0 leaves that wall running on past the second mitre; with a whole wall
    // before it in an open chain it is cut as here (measured on 60 designs).
    let mut whole = false
    for wall in chain {
      let rooms = hull_of({ outer: { segs: [wall], }, holes: [], }).map(q => {
        let p = plane.to_world(q)
        fmin(ahead(after, p, d), self.length + past.1) -
        fmax(ahead(before, p, d), -past.0)
      })
      let some = rooms.iter().any(r => r > 2.0 * BODY_TOL)
      if (
          !(whole && !chain_closes(chain)) &&
          some &&
          rooms.iter().any(r => r <= 2.0 * BODY_TOL)
        ) ||
        rooms.iter().any(r => r.abs() <= 2.0 * BODY_TOL) {
        raise Unsupported(
          "a line of the path too short for the mitres at its ends",
        )
      }
      if rooms.iter().all(r => r > 0.0) {
        whole = true
      }
    }
  }
  let g : Leg = {
    ..self,
    start: self.start - d.scale(past.0),
    finish: self.finish + d.scale(past.1),
    length: self.length + past.0 + past.1,
  }
  let from = { ..plane, origin: plane.origin - d.scale(past.0), }
  let walls = finished(g.sheet(from, chain, one_curve), from, g)
  walls.cut_back(before, d, false).cut_back(after, d, true)
}

///|
/// The walls cut at a corner's mitre, with what lies before it along `d` kept, or after it.
fn Walls::cut_back(
  self : Walls,
  joint : Passing?,
  d : @values.Vec3,
  before : Bool,
) -> Walls raise LoftError {
  guard joint is Some({ corner: true, place, normal: n, }) else { return self }
  guard unit3(
      n.cross(
        if n.x.abs() < 0.9 {
          v3(1.0, 0.0, 0.0)
        } else {
          v3(0.0, 1.0, 0.0)
        },
      ),
    )
    is Some(u) else {
    raise Invalid("mitre plane")
  }
  let side = if before { -1.0 } else { 1.0 }
  let made = @surfaces.trim(
    self.brep,
    Plane({ origin: place, x: u, y: n.cross(u), }),
    Side(place + d.scale(side)),
  ) catch {
    // none of the walls gets as far as the mitre
    Refused("the tool does not cross the selected faces") => return self
    e => raise sheet_trouble(e)
  }
  {
    brep: made.body,
    segments: made.faces.map(f => {
      match f.origins {
        [Face(face~, ..)] if self.segments.get(face) is Some(own) => own
        _ => []
      }
    }),
  }
}
