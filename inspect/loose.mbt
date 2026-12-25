// The placed components that no joint holds. Ported from crates/engine/src/cmd/free_occurrences.rs
// and crates/doc/src/assembly.rs.

///|
/// The body nearest to a loose component.
#derive(Eq, Debug)
pub(all) struct Beside {
  /// The component of the design it is in, by its placement; 0 for a body of the design itself.
  occurrence : UInt64
  /// That component's name, or the body's.
  name : String
  distance : Double
  touching : Bool
}

///|
/// A component placed in the design that the joints leave free.
#derive(Eq, Debug)
pub(all) struct Loose {
  occurrence : UInt64
  name : String
  /// How many ways it can move, 1 to 6.
  freedom : Int32
  /// How many joints hold it to other components.
  joints : Int32
  beside : Beside?
  /// It is a standard part, and no bearing.
  fastener : Bool
  /// It is a fastener that no joint holds to anything it touches, or to what is nearest to it.
  unseated : Bool
}

///|
/// A component that moves only with another.
#derive(Eq, Debug)
pub(all) struct Led {
  occurrence : UInt64
  name : String
  by : UInt64
  by_name : String
  /// It is the mirror image of the other; else its copy in a pattern.
  mirrored : Bool
}

///|
pub(all) struct LooseParts {
  loose : Array[Loose]
  led : Array[Led]
  /// What could not be measured: a neighbour may be missing.
  unchecked : Array[Unchecked]
}

///|
/// How many nearest bodies of each body are looked at: a nut on a washer also touches the plate.
const BESIDE : Int32 = 8

///|
/// What is no further apart is in contact.
const SEATED : Double = 1.0e-6

///|
/// The components placed in the design itself, not grounded, that the joints leave free, in the
/// order of the design; with `only`, those of these placements.
pub fn loose_parts(
  model : @build.Model,
  only? : Array[UInt64],
) -> LooseParts raise Refused {
  let (setting, assembly, solution) = try {
    let assembly = model.joints()
    let setting = model.joint_setting()
    (setting, assembly, setting.solve(assembly))
  } catch {
    e => raise Refused(e.message())
  }
  let named = (id : UInt64) => {
    setting.parts.iter().find_first(p => p.id == id).map(p => p.name)
  }
  for id in only.unwrap_or([]) {
    if named(id) is None {
      raise Refused("There is no placed component \{id}.")
    }
  }
  let led = []
  let free = []
  for p in setting.parts {
    if p.parent != 0 ||
      p.grounded ||
      setting.inactive.contains(p.id) ||
      (only is Some(list) && !list.contains(p.id)) {
      continue
    }
    let freedom = solution.dof.get(p.id).unwrap_or(6)
    if freedom <= 0 {
      continue
    }
    let leader = match setting.images.get(p.id) {
      Some(source) => Some((source, true))
      None => setting.copies.get(p.id).map(seed => (seed, false))
    }
    match leader {
      Some((by, mirrored)) =>
        led.push({
          occurrence: p.id,
          name: p.name,
          by,
          by_name: named(by).unwrap_or(""),
          mirrored,
        })
      None => free.push((p, freedom))
    }
  }
  if free.is_empty() {
    return { loose: [], led, unchecked: [], }
  }
  // Which of the design's own components are joined, and how often each.
  let joined : Set[(UInt64, UInt64)] = Set([])
  let count : Map[UInt64, Int32] = Map([])
  for j in assembly.joints {
    let (a, b) = (
      top_of(setting, j.a.occurrence),
      top_of(setting, j.b.occurrence),
    )
    if j.suppressed || a == b {
      continue
    }
    joined.insert((a, b))
    joined.insert((b, a))
    count[a] = count.get(a).unwrap_or(0) + 1
    count[b] = count.get(b).unwrap_or(0) + 1
  }
  let place : Map[String, UInt64] = Map([])
  let titles = []
  let subjects = []
  for b in model.bodies() {
    let at = b.path.get(0).unwrap_or(0)
    place[b.title] = at
    titles.push(b.title)
    if free.iter().any(f => f.0.id == at) {
      subjects.push(b.title)
    }
  }
  let near : Map[UInt64, Array[(Double, String)]] = Map([])
  let unchecked = []
  if !subjects.is_empty() {
    let found = clearance(
      model,
      among={
        bodies: subjects,
        against: Some(titles),
        skip_within: Some(Component),
      },
      nearest=BESIDE,
    )
    unchecked.append(found.unchecked)
    for row in found.nearest {
      guard place.get(row.0) is Some(at) else { continue }
      let list = near.get(at).unwrap_or([])
      for n in row.1 {
        list.push((n.1, n.0))
      }
      near[at] = list
    }
  }
  let standard : Map[String, Json] = match written(model).get("parts") {
    Some(Object(parts)) => parts
    _ => Map([])
  }
  let loose = free.map(f => {
    let (p, freedom) = f
    let around = near.get(p.id).unwrap_or([])
    let owner = (body : String) => place.get(body).unwrap_or(0)
    let mut nearest : (Double, String)? = None
    for n in around {
      if !(nearest is Some(least) && least.0 <= n.0) {
        nearest = Some(n)
      }
    }
    let joints = count.get(p.id).unwrap_or(0)
    let fastener = match standard.get(p.component.to_string()) {
      Some({ "family": String("bearing"), .. }) | None => false
      Some(_) => true
    }
    let seated = match nearest {
      None => joints > 0
      Some((_, body)) =>
        joined.contains((p.id, owner(body))) ||
        around
        .iter()
        .any(n => n.0 <= SEATED && joined.contains((p.id, owner(n.1))))
    }
    {
      occurrence: p.id,
      name: p.name,
      freedom,
      joints,
      beside: nearest.map(n => {
        let occurrence = owner(n.1)
        {
          occurrence,
          name: named(occurrence).unwrap_or(n.1),
          distance: n.0,
          touching: n.0 <= SEATED,
        }
      }),
      fastener,
      unseated: fastener && !seated,
    }
  })
  { loose, led, unchecked, }
}

///|
/// The placement in the design itself that `id` is in; itself where it is one.
fn top_of(setting : @joints.Setting, id : UInt64) -> UInt64 {
  let mut current = id
  for _ in 0..<1000 {
    guard setting.parts.iter().find_first(p => p.id == current) is Some(p) &&
      p.parent != 0 &&
      setting.parts.iter().find_first(q => q.component == p.parent)
      is Some(above) else {
      return current
    }
    current = above.id
  }
  current
}
