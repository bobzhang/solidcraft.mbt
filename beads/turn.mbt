// Beads whose ends meet: wrapped round an outside corner or mitred there, joined as they are
// elsewhere. Ported from `corner_beads` in
// `solidcore/crates/solidcore-blend/src/blend/weld_bead.rs`.

///|
/// The sine of an angle that counts as none.
const NO_ANGLE = 1.7453292519943296e-6

///|
/// How far apart two ends may lie and still meet, and a section turned onto another be off it.
const FIT = 0.01

///|
/// A stretch of a joint and how its bead is made.
priv struct Laying {
  one : Placed
  legs : (Double, Double)
  frame : Plane
  region : Region2
  from : Double
  to : Double
  /// Whether it reaches the ends of its edge: only there does it meet others.
  reaches : (Bool, Bool)
  /// How far it is run on past each end, for a mitre.
  mut before : Double
  mut after : Double
  /// The planes it is cut at: a point, and the normal towards what is cut away.
  cuts : Array[(Vec3, Vec3, Double)]
}

///|
/// An end of a bead at a corner.
priv struct End {
  laying : Int32
  at_start : Bool
  at : Vec3
  away : Vec3
}

///|
fn Laying::end(self : Laying, index : Int32, at_start : Bool) -> End {
  let along = self.one.along
  let t = if at_start { self.from } else { self.to }
  {
    laying: index,
    at_start,
    at: self.one.root + along.scale(t),
    away: if at_start {
      along
    } else {
      -along
    },
  }
}

///|
/// The face on side 0 or 1: its part and number, the way out along it, the leg on it.
fn Laying::side(self : Laying, side : Int32) -> ((Int32, Int32), Vec3, Double) {
  let one = self.one
  if side == 0 {
    ((one.a.part, one.a.face), one.ta, self.legs.0)
  } else {
    ((one.b.part, one.b.face), one.tb, self.legs.1)
  }
}

///|
/// Whether bead `b` lies against the back of `a`'s wall, which parts the two.
fn behind_wall(
  a : End,
  floor : Vec3,
  wall : Vec3,
  b : End,
  feet : Array[Vec3],
) -> Bool {
  guard unit(cross(a.away, wall)) is Some(n) else { return false }
  let n = if dot(n, floor) < 0.0 { -n } else { n }
  feet.any(f => length(cross(f, a.away)) <= NO_ANGLE && dot(f, a.away) > 0.0) &&
  dot(b.away, n) < -NO_ANGLE &&
  feet.all(f => dot(f, n) <= NO_ANGLE)
}

///|
/// How the weld asks the outside corner at `p` to be turned.
fn mitred_at(s : @weld.Settings, p : Vec3) -> Bool {
  for c in s.corners_at {
    if length(c.at - p) <= FIT {
      return c.corners == "mitred"
    }
  }
  s.corners == "mitred"
}

///|
/// The ends that meet, each group of two beads or more; `None` where some of a group are farther
/// apart than others of it let pass.
fn meetings(layings : Array[Laying]) -> Array[Array[End]]? {
  let ends = []
  for i, one in layings {
    if one.reaches.0 {
      ends.push(one.end(i, true))
    }
    if one.reaches.1 {
      ends.push(one.end(i, false))
    }
  }
  let taken = Array::make(ends.length(), false)
  let out = []
  for i in 0..<ends.length() {
    if taken[i] {
      continue
    }
    taken[i] = true
    let group = [ends[i]]
    let mut k = 0
    while k < group.length() {
      for j in 0..<ends.length() {
        if !taken[j] && length(ends[j].at - group[k].at) <= FIT {
          taken[j] = true
          group.push(ends[j])
        }
      }
      k += 1
    }
    if group.any(a => group.any(b => length(a.at - b.at) > FIT)) {
      return None
    }
    group.sort_by_key(e => (e.laying, !e.at_start))
    if group.any(e => e.laying != group[0].laying) {
      out.push(group)
    }
  }
  Some(out)
}

///|
/// The beads as one body, closed at the corners where they meet; what is told of the corners
/// goes to `told`. `None` where the original has no bead for a corner either.
fn turned(
  s : @weld.Settings,
  layings : Array[Laying],
  face : Face,
  told : Array[Notice],
) -> Part? raise Refusal {
  guard meetings(layings) is Some(groups) else { return None }
  let pieces : Array[Part] = []
  for group in groups {
    let vertex = group.fold(init=group[0].at, (p, e) => {
      let q = e.at
      if (q.x, q.y, q.z) < (p.x, p.y, p.z) {
        q
      } else {
        p
      }
    })
    for i in 0..<group.length() {
      for j in (i + 1)..<group.length() {
        let (a, b) = (group[i], group[j])
        if a.laying == b.laying {
          return None
        }
        let (la, lb) = (layings[a.laying], layings[b.laying])
        let sine = length(cross(a.away, b.away))
        // one runs on into the other
        if sine <= NO_ANGLE && dot(a.away, b.away) < 0.0 {
          continue
        }
        let shared = []
        for x in 0..<2 {
          for y in 0..<2 {
            if la.side(x).0 == lb.side(y).0 {
              shared.push((x, y))
            }
          }
        }
        // they cross, each running through whole
        if shared.is_empty() && sine > NO_ANGLE {
          continue
        }
        guard shared is [(ja, jb)] else { return None }
        let (_, ua, floor_a) = la.side(ja)
        let (_, ub, floor_b) = lb.side(jb)
        let (_, va, wall_a) = la.side(1 - ja)
        let (_, vb, wall_b) = lb.side(1 - jb)
        if sine <= NO_ANGLE {
          // back to back on the two sides of one wall
          if length(cross(va, vb)) <= NO_ANGLE &&
            dot(va, vb) > 0.0 &&
            dot(cross(va, ua), cross(va, ub)) < 0.0 {
            continue
          }
          return None
        }
        if behind_wall(a, ua, va, b, [ub, vb]) ||
          behind_wall(b, ub, vb, a, [ua, va]) {
          continue
        }
        let inside = dot(b.away, ua) > 0.0
        if inside != (dot(a.away, ub) > 0.0) {
          return None
        }
        if inside {
          if dot(a.away, b.away) > NO_ANGLE {
            uncovered("beads that meet in a corner sharper than 90°")
          }
          continue
        }
        // how far each wall's foot stands off the floor's normal: over its bead, or back from it
        let (off_a, off_b) = (wall_a * dot(va, ua), wall_b * dot(vb, ub))
        let same_legs = floor_a == floor_b && wall_a == wall_b
        let mitre_builds = same_legs && off_a.abs() + off_b.abs() <= FIT
        let mitred = group.length() > 2 || mitred_at(s, vertex)
        if group.length() == 2 {
          told.push(
            Corner(
              at=vertex,
              corners=if mitred { "mitred" } else { "wrapped" },
              swaps=mitre_builds,
            ),
          )
        }
        let lead = [floor_a, wall_a, floor_b, wall_b].fold(init=0.0, (m, x) => {
            m.max(x)
          }) +
          face.rise()
        if mitred {
          if !mitre_builds {
            return None
          }
          let cos = dot(a.away, b.away)
          let carry = 2.0 * lead * ((1.0 + cos) / (1.0 - cos)).sqrt()
          for pair in [(la, a, b), (lb, b, a)] {
            let (laying, mine, other) = pair
            guard unit(other.away - mine.away) is Some(n) else { return None }
            laying.cuts.push((vertex, n, 2.0 * (carry + lead)))
            if mine.at_start {
              laying.before = laying.before.max(carry)
            } else {
              laying.after = laying.after.max(carry)
            }
          }
          continue
        }
        if off_a < -FIT || off_b < -FIT {
          return None
        }
        if (floor_a - floor_b).abs() > 1.0e-9 ||
          (wall_a - wall_b).abs() > 1.0e-9 ||
          (off_a - off_b).abs() > 1.0e-9 {
          uncovered("a corner between beads of different sections")
        }
        let wrap = la.wrap(
          a,
          ja,
          @det.acos(dot(ua, ub).clamp(min=-1.0, max=1.0)),
        )
        if off_a <= FIT {
          pieces.push(wrap)
          continue
        }
        // a wall leaning out over its bead: without the part's own corner
        guard unit(cross(a.away, va)) is Some(na) &&
          unit(cross(b.away, vb)) is Some(nb) else {
          return None
        }
        let na = if dot(na, ua) < 0.0 { -na } else { na }
        let nb = if dot(nb, ub) < 0.0 { -nb } else { nb }
        guard corner_block(a.at, na, nb, 4.0 * lead) is Some(block) else {
          return None
        }
        guard combined(wrap, block, Difference) is Some(piece) else {
          return None
        }
        pieces.push(piece)
      }
    }
  }
  let all : Array[Part] = []
  for one in layings {
    let mut bead = extruded(
      one.frame,
      one.region,
      one.from - one.before,
      one.to + one.after,
    )
    for cut in one.cuts {
      let (at, n, reach) = cut
      let (x, y) = square_to(n)
      let block = extruded(
        { origin: at, x, y, },
        rectangle(-2.0 * reach, -2.0 * reach, 2.0 * reach, 2.0 * reach),
        0.0,
        reach,
      )
      guard combined(bead, block, Difference) is Some(left) else { return None }
      bead = left
    }
    all.push(bead)
  }
  all.append(pieces)
  as_one(all)
}

///|
/// The pieces as one body; where the union of two isn't covered, glued at the faces they share.
fn as_one(pieces : Array[Part]) -> Part? raise Refusal {
  let united = () => {
    let mut body : Part? = None
    for piece in pieces {
      body = match body {
        None => Some(piece)
        Some(all) => {
          guard combined(all, piece, Union) is Some(both) else {
            uncovered("beads that meet at a corner")
          }
          Some(both)
        }
      }
    }
    body
  }
  united() catch {
    NotCovered(_) as why =>
      match glued(pieces) {
        None => raise why
        body => body
      }
    e => raise e
  }
}

///|
/// The bead's section at `end` turned by `angle` about the normal of its face on `side`.
fn Laying::wrap(
  self : Laying,
  end : End,
  side : Int32,
  angle : Double,
) -> Part raise Refusal {
  let frame = { ..self.frame, origin: end.at, }
  // the floor's normal in the section
  let out = self.side(side).1
  let axis : Vec2 = { x: -dot(out, frame.y), y: dot(out, frame.x), }
  let turned = made(() => {
    @primitives.revolve_region(
      frame,
      self.region,
      { x: 0.0, y: 0.0, },
      axis,
      angle,
      start=if end.at_start { -angle } else { 0.0 },
    ).brep
  })
  Part::new("", turned)
}

///|
/// What lies behind both of two walls that meet in a line through `at`, within `reach` of it.
fn corner_block(
  at : Vec3,
  na : Vec3,
  nb : Vec3,
  reach : Double,
) -> Part? raise Refusal {
  guard unit(cross(na, nb)) is Some(e) else { return None }
  let ta = cross(e, na)
  let ta = if dot(ta, nb) > 0.0 { -ta } else { ta }
  let tb = cross(e, nb)
  let tb = if dot(tb, na) > 0.0 { -tb } else { tb }
  let y = cross(e, ta)
  let flat = (v : Vec3) => {
    ({ x: dot(v, ta) * reach, y: dot(v, y) * reach, } : Vec2)
  }
  let corners = [flat(ta.scale(0.0)), flat(ta), flat(ta + tb), flat(tb)]
  if dot(tb, y) < 0.0 {
    corners.rev_in_place()
  }
  Some(
    extruded(
      { origin: at, x: ta, y, },
      { outer: @values.Loop2::polygon(corners), holes: [], },
      -reach,
      reach,
    ),
  )
}

///|
/// Two unit directions square to `n` and to each other, `n` their cross product.
fn square_to(n : Vec3) -> (Vec3, Vec3) {
  let least = if n.x.abs() <= n.y.abs() && n.x.abs() <= n.z.abs() {
    vec3(1.0, 0.0, 0.0)
  } else if n.y.abs() <= n.z.abs() {
    vec3(0.0, 1.0, 0.0)
  } else {
    vec3(0.0, 0.0, 1.0)
  }
  let x = unit(cross(least, n)).unwrap_or(least)
  (x, cross(n, x))
}
