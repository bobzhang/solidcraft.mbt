// The rounds beside drafted walls. The original takes the blends off the drafted faces, drafts
// them and puts the blends back at their sizes (`move_draft_onto` in solidcore's
// offset_faces.rs, asked by `draft` in solidcore-ops/src/offset.rs). Here a round between two
// flat faces is rolled again between them where they come to lie, its radius the same.

///|
/// The moves of the rounds between the drafted flat faces in `movers` and flat ones beside
/// them, drafted too or not.
fn Model::lean_rounds(
  self : Model,
  movers : Map[Int32, Mover],
) -> Unit raise FacesError {
  let users = self.users()
  let drafted = movers.keys().to_array()
  let small = 1.0e-7 * fmax(self.size, 1.0)
  for i in drafted {
    guard self.face(i).sup is Plane(_, _) else { continue }
    for l in self.face(i).loops {
      for u in l {
        for g in at(users, u.edge) {
          let f = self.face(g)
          guard g != i &&
            !movers.contains(g) &&
            self.smooth(u.edge, i, g) &&
            f.sup is Cyl(o, z, r) else {
            continue
          }
          let beside : Array[Int32] = []
          for l in f.loops {
            for u in l {
              for h in at(users, u.edge) {
                if h != g && !beside.contains(h) && self.smooth(u.edge, g, h) {
                  beside.push(h)
                }
              }
            }
          }
          guard beside is [a, b] &&
            self.face(a).sup is Plane(pa, na) &&
            self.face(b).sup is Plane(pb, nb) else {
            raise Unsupported(
              "a round beside a drafted wall that runs on into others",
            )
          }
          if !self.in_one_line(g, a, users) || !self.in_one_line(g, b, users) {
            raise Unsupported(
              "a round beside a drafted wall that touches it in pieces",
            )
          }
          // how far the round's axis lies from each
          let da = (o - pa).dot(na)
          let db = (o - pb).dot(nb)
          if (da.abs() - r).abs() > small || (db.abs() - r).abs() > small {
            raise Unsupported("a round beside a drafted wall")
          }
          let still = (self.face(a).sup, self.face(b).sup)
          let lean = (movers.get(a), movers.get(b))
          let place = (m : Mover?, sup : Sup, s : Double) => {
            match m {
              Some(m) => (m.sup)(s)
              None => Some(sup)
            }
          }
          let axis = (s : Double) => {
            guard place(lean.0, still.0, s) is Some(Plane(p, n)) &&
              place(lean.1, still.1, s) is Some(Plane(q, m)) else {
              return None
            }
            let d = n.cross(m)
            guard d.len() > 1.0e-6 else { return None }
            let d = unit_or(d)
            let d = if d.dot(z) < 0.0 { -d } else { d }
            guard three_planes(
                (p + n.scale(da), n),
                (q + m.scale(db), m),
                (o, z),
              )
              is Some(c) else {
              return None
            }
            Some((c, d))
          }
          movers[g] = {
            sup: s => axis(s).map(x => Sup::Cyl(x.0, x.1, r)),
            carry: (x, _) => x,
            surface: old => {
              match axis(1.0) {
                Some((o, z)) => {
                  let x = square_to(z)
                  Cylinder(
                    frame={ origin: o, x_axis: x, y_axis: z.cross(x), },
                    radius=r,
                  )
                }
                None => old
              }
            },
            rigid: None,
            slides: None,
          }
        }
      }
    }
  }
}
