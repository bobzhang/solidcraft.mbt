// New in this port, not ported: rounds that are shifted whole stay the rounds they were, each
// the rolled ball it was, so that two pieces of a ring that were faces of their own still are.

///|
/// A round to be shifted whole.
priv struct RolledWhole {
  face : Int32
  /// Its definition and form after the shift.
  definition : Json
  net : @brep.Surface
  /// Its edges' places on it.
  places : Array[Array[@brep.Curve2?]]
  /// Its edges, with points along each after the shift.
  along : Array[(Int32, Array[@values.Vec3])]
}

///|
let spots : Array[Double] = [0.0, 0.3, 0.5, 0.8, 1.0]

///|
/// `rim`, or where rounds go with a face the same one made by shifting its edges, which keeps
/// how each runs.
fn Model::as_glided(
  self : Model,
  rim : Rim,
  movers : Map[Int32, Mover],
  scale : Double,
) -> Rim raise FacesError {
  let mut rolled = false
  for i, _ in movers {
    if self.face(i).surface is Blend(..) {
      rolled = true
    }
  }
  guard rolled &&
    (self.glided(movers, scale) catch { _ => None }) is Some(alike) &&
    alike.points.length() == rim.points.length() else {
    return rim
  }
  for v, p in rim.points {
    guard alike.points.get(v) is Some(q) &&
      (p - q).len() <= 1.0e-9 * (1.0 + self.size) else {
      return rim
    }
  }
  alike
}

///|
/// The rounds that `movers` shifts whole.
fn Model::rolled_whole(
  self : Model,
  movers : Map[Int32, Mover],
) -> Array[RolledWhole] raise FacesError {
  let rounds = []
  for i, m in movers {
    let f = self.face(i)
    if f.surface is Blend(definition~) &&
      f.nurbs is Some(net) &&
      m.slides is Some(t) &&
      shifted_round(definition, t) is Some(definition) {
      let along = []
      for l in f.loops {
        for u in l {
          let path = self.edge(u.edge).path
          along.push((u.edge, spots.map(s => path.at(s).0 + t)))
        }
      }
      let places = f.loops.map(l => l.map(u => u.pcurve))
      rounds.push({
        face: i,
        definition,
        net: shifted_net(net, t),
        places,
        along,
      })
    }
  }
  rounds
}

///|
/// Puts back what they were on those whose edges all went with them.
fn Model::keep_rolled(
  self : Model,
  rounds : Array[RolledWhole],
) -> Unit raise FacesError {
  for r in rounds {
    let mut whole = true
    for e in r.along {
      let path = self.edge(e.0).path
      for i, p in e.1 {
        if (path.at(at(spots, i)).0 - p).len() > 1.0e-9 {
          whole = false
        }
      }
    }
    if !whole {
      continue
    }
    let f = self.face(r.face)
    f.surface = Blend(definition=r.definition)
    f.nurbs = Some(r.net)
    for k, l in f.loops {
      for j, u in l {
        u.pcurve = at(at(r.places, k), j)
      }
    }
  }
}
