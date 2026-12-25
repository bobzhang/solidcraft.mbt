// The parts that go into each other in one pose, as `motion.interference` looks for them along a
// study (`ContactGeometry::hits` of `crates/engine/src/cmd/contact_sweep.rs`).

///|
/// Which parts are checked against which.
pub struct Checks {
  priv geometry : Geometry
  /// Pairs of bodies the design says are meant to meet, with why: they are left out.
  intended : Array[(String, String, String)]
}

///|
/// Two parts that go into each other.
pub(all) struct Clash {
  a : String
  b : String
  /// Stands for the two, whatever they are called.
  key : String
  /// The volume they share, in mm³.
  volume : Double
  /// The bodies of the two that go into each other, by their pairs' places.
  priv pairs : Array[Int32]
}

///|
/// The pairs of `among` and `against` as a sweep has them (`checked_pairs`).
pub fn Scene::checks(
  self : Scene,
  among : Array[UInt64]?,
  against : Array[UInt64]?,
  contact_sets~ : Bool = false,
  exclude~ : Array[(Excluded, Excluded)] = [],
) -> Checks raise @joints.JointError {
  let ask = { ..Ask::of(0), among, against, contact_sets, exclude, }
  let (geometry, intended) = self.checked(ask).set_aside()
  { geometry, intended, }
}

///|
/// How many pairs of bodies are checked.
pub fn Checks::pairs(self : Checks) -> Int32 {
  self.geometry.pairs.length()
}

///|
fn Key::text(self : Key) -> String {
  match self {
    Occurrence(id) => "\{id}"
    RootBody(name) => "=\{name}"
  }
}

///|
/// The parts that go into each other where the joints are now, each two once, and why other two
/// could not be compared.
pub fn Checks::clashes(
  self : Checks,
  setting : @joints.Setting,
  assembly : @joints.Assembly,
) -> (Array[Clash], Array[String]) raise @joints.JointError {
  let geometry = self.geometry
  let frames = geometry.frames({ setting, assembly, })
  let found : Map[(Key, Key), (Pair, Double, Array[Int32])] = Map([])
  let unknown = []
  for i, pair in geometry.pairs {
    let volume = geometry.clash(pair, frames) catch {
      NotCovered(why) => {
        unknown.push("\{pair.ma.name} and \{pair.mb.name}: \{why}")
        continue
      }
      e => raise e
    }
    if volume > 0.0 {
      let key = pair.key()
      let (first, so_far, pairs) = found.get(key).unwrap_or((pair, 0.0, []))
      pairs.push(i)
      found[key] = (first, so_far + volume, pairs)
    }
  }
  let clashes = found
    .iter()
    .map(entry => {
      let (key, (pair, volume, pairs)) = entry
      let (a, b) = if pair.ma.key <= pair.mb.key {
        (pair.ma.name, pair.mb.name)
      } else {
        (pair.mb.name, pair.ma.name)
      }
      { a, b, volume, pairs, key: "\{key.0.text()} \{key.1.text()}", }
    })
    .to_array()
  (clashes, unknown)
}

///|
/// How deep the two parts are in each other where the joints are now: the farthest any point of
/// either's boundary inside the other is from that one's boundary, where that is more than
/// `over`; else `over`.
pub fn Checks::depth(
  self : Checks,
  clash : Clash,
  setting : @joints.Setting,
  assembly : @joints.Assembly,
  over~ : Double,
) -> Double raise @joints.JointError {
  let geometry = self.geometry
  let frames = geometry.frames({ setting, assembly, })
  let mut most = over
  for i in clash.pairs {
    let pair = geometry.pairs[i]
    let touch = 1.0e-4 *
      fmax(fmax(geometry.solid(pair.a).size, geometry.solid(pair.b).size), 1.0)
    most = geometry.deep(pair, frames, touch, most).0
  }
  most
}

///|
/// The volume the bodies of a pair share, 0 where they go no deeper into each other than parts
/// that only touch may.
fn Geometry::clash(
  self : Geometry,
  pair : Pair,
  frames : Array[@joints.Mat],
) -> Double raise @joints.JointError {
  let (a, b) = (self.solid(pair.a), self.solid(pair.b))
  let touch = 1.0e-4 * fmax(fmax(a.size, b.size), 1.0)
  let volume = self.shared(pair, frames, touch)
  let small = self.pair_size(pair)
  if volume <= 0.0 || volume > touch * small * small {
    return fmax(volume, 0.0)
  }
  // So little that it may be the skin of a face: then a short way out along a normal ends it.
  for body in [pair.a, pair.b] {
    for d in self.solid(body).normals() {
      let out = frames[body].vector(d).scale(touch)
      for by in [out, -out] {
        let away = frames.copy()
        let columns = frames[pair.b].columns()
        columns[3] = [
          columns[3][0] + by.x,
          columns[3][1] + by.y,
          columns[3][2] + by.z,
          1.0,
        ]
        guard @joints.Mat::from_columns(columns) is Some(moved) else {
          return volume
        }
        away[pair.b] = moved
        if self.shared(pair, away, 0.0) <= 1.0e-12 * small * small * small {
          return 0.0
        }
      }
    }
  }
  volume
}

///|
/// The directions a body's facets look in, the first 32, each with its opposite once.
fn Solid::normals(self : Solid) -> Array[@values.Vec3] {
  let directions : Array[@values.Vec3] = []
  for t in self.triangles {
    let (a, b, c) = (self.points[t.0], self.points[t.1], self.points[t.2])
    if directions.length() >= 32 {
      break
    }
    guard (b - a).cross(c - a).normalized() is Some(d) else { continue }
    if !directions.any(o => o.dot(d).abs() > 1.0 - 1.0e-6) {
      directions.push(d)
    }
  }
  directions
}
