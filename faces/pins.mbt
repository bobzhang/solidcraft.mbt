// New in this port, not ported: a round that follows a moved face and ends just touching what
// stands on the face beside it. The original puts such a round back round a pin or a hole, but
// not where its edge only touches it (`NotPutBack` of
// solidcore/crates/solidcore-offset/src/offset/offset_faces.rs).

///|
/// Raises where the new edge of a moved round touches the foot of a round boss or the mouth of a
/// round hole without crossing it.
fn Model::check_pins(
  self : Model,
  rim : Rim,
  movers : Map[Int32, Mover],
  scale : Double,
) -> Unit raise FacesError {
  let users = self.users()
  let near = 1.0e-7 * fmax(scale, 1.0)
  for e, path in rim.paths {
    let list = at(users, e)
    if list.length() != 2 ||
      movers.contains(list[0]) == movers.contains(list[1]) {
      continue
    }
    let (round, i) = if movers.contains(list[0]) {
      (list[0], list[1])
    } else {
      (list[1], list[0])
    }
    guard self.face(round).sup is (Cyl(_, _, _) | Ring(_, _, _, _)) &&
      self.face(i).sup is Plane(o, g) else {
      continue
    }
    let up = g.scale(self.face(i).outward())
    for l in self.face(i).loops {
      guard self.circle_of_loop(l) is Some((c, r)) && !l.any(u => u.edge == e) else {
        continue
      }
      // where on the new edge's own line or circle it is nearest the middle
      let foot = match path.shape {
        Line(a, b) => {
          let d = unit_of(b - a)
          let foot = a + d.scale((c - a).dot(d))
          if (foot - a).dot(foot - b) > 0.0 {
            continue
          }
          foot
        }
        Arc(k, _, _) if k.a == k.b && (c - k.o).len() > near =>
          k.o + unit_of(c - k.o).scale(k.a)
        _ => continue
      }
      if ((foot - c).len() - r).abs() > near {
        continue
      }
      // which side of it the round comes from
      let way = path.at(0.5).0 - self.edge(e).path.at(0.5).0
      let covers = way.dot(foot - c) > 0.0
      let boss = {
        let mut high = false
        for u in l {
          for k in at(users, u.edge) {
            if k != i {
              for w in self.face(k).loops {
                for u in w {
                  high = high ||
                    (self.edge(u.edge).path.at(0.5).0 - o).dot(up) > near
                }
              }
            }
          }
        }
        high
      }
      if covers && boss {
        let three = (x : Double) => {
          let n = (x.abs() * 1000.0).round().to_int64()
          let digits = "\{n % 1000L + 1000L}"[1:].to_owned()
          "\{if x < 0.0 && n > 0L { "-" } else { "" }}\{n / 1000L}.\{digits}"
        }
        raise Refused(
          "a fillet that follows the moved face would remove the boss at (\{three(c.x)}, \{three(c.y)}, \{three(c.z)}) and cannot be built round it yet: move the face less, or make the boss after moving it",
        )
      }
      raise Unsupported("a round that ends just touching a boss or a hole")
    }
  }
}

///|
/// The middle and radius of a loop that is one whole circle.
fn Model::circle_of_loop(
  self : Model,
  l : Array[MUse],
) -> (@values.Vec3, Double)? raise FacesError {
  let mut turn = 0.0
  let mut found : (@values.Vec3, Double)? = None
  for u in l {
    guard self.edge(u.edge).path.shape is Arc(k, a, b) && k.a == k.b else {
      return None
    }
    if found is Some((c, r)) &&
      (
        (c - k.o).len() > self.size * 1.0e-9 ||
        (r - k.a).abs() > self.size * 1.0e-9
      ) {
      return None
    }
    found = Some((k.o, k.a))
    turn += (b - a).abs()
  }
  if (turn - 2.0 * PI).abs() <= 1.0e-9 {
    found
  } else {
    None
  }
}
