// Ported from crates/engine/src/cmd/clearance.rs (`inspect.clearance`).

///|
/// Two bodies near each other. In contact they are 0 mm apart.
pub struct Near {
  a : String
  b : String
  distance : Double
  /// The nearest points.
  from : @values.Vec3
  to : @values.Vec3
  /// The volume they share, for less than counts.
  overlap : Double
  /// Whether the distance is exact, not from the meshes.
  exact : Bool
}

///|
/// Two bodies the design says are meant to meet, and why.
pub struct Intended {
  a : String
  b : String
  why : String
  /// The volume they share, or how far apart they are.
  volume : Double?
  distance : Double?
}

///|
pub struct Clearance {
  overlaps : Array[Overlap]
  /// Those nearer than asked for, the nearest first.
  near : Array[Near]
  intended : Array[Intended]
  /// What the threads on the bodies say of those that overlap or are near.
  threads : Threading
  /// The nearest bodies of each body asked for, and how far they are; none where that wasn't asked.
  nearest : Array[(String, Array[(String, Double)])]
  unchecked : Array[Unchecked]
  bodies : Int32
  pairs : Int32
  /// The pairs beyond those one call looks at.
  left_out : Int32
  note : String?
}

///|
/// The bodies that overlap by `least` mm³ or more and those nearer than `gap` mm. What is nearer
/// than `touching` is in contact. `nearest` lists so many neighbours of each body.
/// `ignore_threads` leaves out the screws in holes tapped with their thread. With `envelopes` a
/// component's envelope is compared in place of the bodies inside it.
pub fn clearance(
  model : @build.Model,
  among~ : Among = Among::all(),
  gap~ : Double = 0.0,
  least~ : Double = 0.01,
  touching~ : Double = 1.0e-6,
  nearest~ : Int32 = 0,
  ignore_threads~ : Bool = false,
  envelopes~ : Bool = false,
) -> Clearance raise Refused {
  let threaded = Threaded::of(model, {
    ignore: ignore_threads,
    from_drill: false,
  })
  let within = (what : String, x : Double, most : Double) => {
    if !(x >= 0.0 && x <= most) {
      raise Refused("\{what} must be a number from 0 to \{most}.")
    }
  }
  within("The clearance", gap, 1.0e6)
  if !(least >= 0.0) {
    raise Refused("The smallest overlap must be 0 or more.")
  }
  within("The tolerance", touching, 1.0)
  within("The number of neighbours", nearest.to_double(), 1000.0)
  let scene = Scene::of(model, among, standing=envelopes)
  let (all, close, left_out) = scene.pairs(gap)
  let overlaps = []
  let near = []
  let intended = []
  // How far apart two bodies are, or that it can't be told.
  let known : Map[(Int32, Int32), Double?] = Map([])
  for pair in close {
    let (a, b) = (scene.parts[pair.0], scene.parts[pair.1])
    let apart = (within : Double) => {
      match a.nearest(b, within) {
        Some((d, p, q, exact)) =>
          Some(
            (
              if d < touching {
                0.0
              } else {
                d
              },
              p,
              q,
              exact && !a.perforated && !b.perforated,
            ),
          )
        None => None
      }
    }
    let unknown = (why : String, distance : (Double, Bool)?) => {
      scene.unchecked.push({ a: a.title, b: Some(b.title), why, distance, })
      known[pair] = None
    }
    let mut sliver : Overlap? = None
    if may_overlap(a, b) {
      if a.sheet || b.sheet {
        match apart(a.solid().slack(b.solid())) {
          Some((d, _, _, true)) if d > 0.0 => ()
          Some((d, _, _, exact)) => {
            unknown(OPEN, Some((d, exact)))
            continue
          }
          None => {
            unknown(OPEN, None)
            continue
          }
        }
      } else {
        match shared(a, b) {
          Err(why) => {
            // What a thread explains needs no volume.
            if threaded.stays(a.title, b.title, None) {
              unknown(why, None)
            } else {
              known[pair] = Some(0.0)
            }
            continue
          }
          Ok(found) => sliver = found
        }
      }
    }
    if sliver is Some(overlap) && overlap.volume >= least {
      known[pair] = Some(0.0)
      if !threaded.stays(a.title, b.title, None) {
        continue
      }
      match scene.meant(a, b) {
        Some(why) =>
          intended.push({
            a: a.title,
            b: b.title,
            why,
            volume: Some(overlap.volume),
            distance: None,
          })
        None => overlaps.push(overlap)
      }
      continue
    }
    let found = match sliver {
      Some(overlap) if overlap.volume > 0.0 =>
        Some((0.0, overlap.centre, overlap.centre, true))
      _ => apart(gap)
    }
    guard found is Some((distance, from, to, exact)) else { continue }
    known[pair] = Some(distance)
    if distance >= gap || !threaded.stays(a.title, b.title, None) {
      continue
    }
    match scene.meant(a, b) {
      Some(why) =>
        intended.push({
          a: a.title,
          b: b.title,
          why,
          volume: None,
          distance: Some(distance),
        })
      None =>
        near.push({
          a: a.title,
          b: b.title,
          distance,
          from,
          to,
          overlap: match sliver {
            Some(overlap) => overlap.volume
            None => 0.0
          },
          exact,
        })
    }
  }
  near.sort_by_key(n => n.distance)
  let lists = []
  if nearest > 0 {
    for i, role in scene.roles {
      if role.0 {
        lists.push(
          (scene.parts[i].title, scene.neighbours(i, nearest, known, touching)),
        )
      }
    }
  }
  {
    overlaps,
    near,
    intended,
    threads: threaded.found,
    nearest: lists,
    unchecked: scene.unchecked,
    bodies: scene.roles.iter().filter(r => r.0).count(),
    pairs: close.length(),
    left_out,
    note: none_compared(all),
  }
}

///|
/// How many pairs of bodies `clearance` would measure, at least, without measuring them.
pub fn clearance_pairs(
  model : @build.Model,
  among~ : Among = Among::all(),
  gap~ : Double = 0.0,
  nearest~ : Int32 = 0,
  envelopes~ : Bool = false,
) -> Int32 raise Refused {
  let scene = Scene::of(model, among, standing=envelopes)
  let (all, close, _) = scene.pairs(gap)
  let subjects = scene.roles.iter().filter(r => r.0).count()
  let more = subjects.to_double() * nearest.to_double()
  // Two bodies that are each other's neighbours are measured once.
  close.length().max((0.5 * more).min(all.to_double()).to_int())
}

///|
/// The `count` bodies nearest to the part `i`; `known` keeps what was measured for other parts.
fn Scene::neighbours(
  self : Scene,
  i : Int32,
  count : Int32,
  known : Map[(Int32, Int32), Double?],
  touching : Double,
) -> Array[(String, Double)] {
  let a = self.parts[i]
  let others = []
  for j in 0..<self.parts.length() {
    if j != i && self.takes(i, j) {
      others.push((box_gap(a, self.parts[j]), j))
    }
  }
  others.sort()
  let found : Array[(Double, Int32)] = []
  for other in others {
    let (gap, j) = other
    // No further one can be among them.
    let bound = match found.get(count - 1) {
      Some(last) => last.0
      None => 1.0 / 0.0
    }
    if gap > bound {
      break
    }
    let pair = if i < j { (i, j) } else { (j, i) }
    if !known.contains(pair) {
      match a.nearest(self.parts[j], bound.clamp(min=0.0, max=1.0e300)) {
        Some((d, _, _, _)) =>
          known[pair] = Some(if d < touching { 0.0 } else { d })
        None => continue
      }
    }
    if known[pair] is Some(d) {
      found.push((d, j))
      found.sort()
    }
  }
  found.iter().take(count).map(f => (self.parts[f.1].title, f.0)).collect()
}
