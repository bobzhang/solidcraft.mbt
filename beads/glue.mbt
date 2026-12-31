// Pieces of a bead put together where they end in one and the same face, without intersecting
// them: a rounded face and the turned one that runs on from it touch along the whole of it.

///|
/// Points closer than this are one.
const SAME_POINT = 1.0e-6

///|
/// The points a face's outline is told by: its corners and the middle of each edge.
fn Part::outline_points(self : Part, face : Int32) -> Array[Vec3] raise Refusal {
  let out = []
  for i, e in self.edges() {
    if e.0.contains(face) && e.1 is [first, .., last] {
      out.push(first)
      out.push(last)
      out.push(self.edge_middle(i))
    }
  }
  out
}

///|
/// The flat faces with their outward normals and outlines.
fn Part::flat_faces(
  self : Part,
) -> Array[(Int32, Vec3, Array[Vec3])] raise Refusal {
  let out = []
  for f in 0..<self.brep.faces.length() {
    if self.flat(f) {
      let points = self.outline_points(f)
      if points is [p, ..] {
        out.push((f, self.normal(f, p), points))
      }
    }
  }
  out
}

///|
fn all_near(a : Array[Vec3], b : Array[Vec3]) -> Bool {
  a.all(p => b.any(q => length(p - q) <= SAME_POINT))
}

///|
/// The pieces as one body (or several apart), those that end in the same face glued there.
/// `None` where two of them share more than such a face and can't be proved apart.
fn glued(pieces : Array[Part]) -> Part? raise Refusal {
  let bodies : Array[Part] = []
  // what runs into another is united with it first
  for piece in pieces {
    let mut one = piece
    let mut k = 0
    while k < bodies.length() {
      if boxes_meet(one, bodies[k]) &&
        combined(one, bodies[k], Intersection) is Some(common) &&
        common.volume() > 1.0e-9 * one.volume() {
        guard combined(bodies[k], one, Union) is Some(both) else { return None }
        one = both
        bodies.remove(k) |> ignore
        k = 0
      } else {
        k += 1
      }
    }
    bodies.push(one)
  }
  let flats = []
  for body in bodies {
    flats.push(body.flat_faces())
  }
  let shut : Array[Array[Int32]] = bodies.map(_ => [])
  let group = Array::makei(bodies.length(), i => i)
  for i in 0..<bodies.length() {
    for j in 0..<i {
      for a in flats[i] {
        for b in flats[j] {
          if dot(a.1, b.1) < -1.0 + 1.0e-9 &&
            a.2.length() == b.2.length() &&
            all_near(a.2, b.2) &&
            all_near(b.2, a.2) {
            shut[i].push(a.0)
            shut[j].push(b.0)
            let (from, to) = (group[i], group[j])
            for k, g in group {
              if g == from {
                group[k] = to
              }
            }
          }
        }
      }
    }
  }
  let mut out : Part? = None
  for g in 0..<bodies.length() {
    let own = []
    let mut volume = 0.0
    for i, body in bodies {
      if group[i] == g {
        volume += body.volume()
        own.push(
          if shut[i].is_empty() {
            body.brep
          } else {
            made(() => {
              @surfaces.open_sheet(body.brep, f => {
                if shut[i].contains(f) {
                  None
                } else {
                  Some({ origins: [], change: Kept, })
                }
              })
            }).body
          },
        )
      }
    }
    let one = match own {
      [] => continue
      [alone] => Part::new("", alone)
      sheets =>
        Part::new("", made(() => @surfaces.stitch(sheets, SAME_POINT)).body)
    }
    if (one.volume() - volume).abs() > 1.0e-6 * volume {
      return None
    }
    out = match out {
      None => Some(one)
      Some(all) => combined(all, one, Union)
    }
  }
  if out is Some(whole) {
    whole.made_of = bodies
  }
  out
}

///|
/// Whether the boxes of two bodies share any room.
fn boxes_meet(a : Part, b : Part) -> Bool raise Refusal {
  let (lo, hi) = a.bounds()
  let (lo2, hi2) = b.bounds()
  hi.x.min(hi2.x) - lo.x.max(lo2.x) > SAME_POINT &&
  hi.y.min(hi2.y) - lo.y.max(lo2.y) > SAME_POINT &&
  hi.z.min(hi2.z) - lo.z.max(lo2.z) > SAME_POINT
}
