// Ported from crates/engine/src/cmd/interference.rs (`inspect.interference`).

///|
/// The bodies that overlap.
pub struct Interference {
  overlaps : Array[Overlap]
  /// Why each of `overlaps` is meant to be there, as the design says; none where it isn't.
  intended : Array[String?]
  /// What is not known: nothing found does not mean that these are clear.
  unchecked : Array[Unchecked]
  bodies : Int32
  /// What the threads on the bodies say of the overlaps.
  threads : Threading
  /// The pairs that could meet, and how many of them share too little to count.
  pairs : Int32
  below : Int32
  /// The pairs beyond those one call looks at.
  left_out : Int32
  /// Why nothing was compared.
  note : String?
}

///|
/// The volumes that bodies share, in the order of the bodies. Bodies that only touch share none.
/// With `envelopes` a component's envelope is compared in place of the bodies inside it.
pub fn interference(
  model : @build.Model,
  among~ : Among = Among::all(),
  threads~ : ThreadRules = ThreadRules::plain(),
  envelopes~ : Bool = false,
) -> Interference raise Refused {
  let threaded = Threaded::of(model, threads)
  let scene = Scene::of(model, among, standing=envelopes)
  let (all, close, left_out) = scene.pairs(0.0)
  let combines = combined(model)
  let overlaps = []
  let intended = []
  let mut below = 0
  for pair in close {
    let (a, b) = (scene.parts[pair.0], scene.parts[pair.1])
    if !may_overlap(a, b) {
      continue
    }
    let unknown = (why : String) => {
      scene.unchecked.push({
        a: a.title,
        b: Some(b.title),
        why,
        distance: None,
      })
    }
    if a.sheet || b.sheet {
      // Those whose surfaces are apart after all are clear.
      if a.nearest(b, a.solid().slack(b.solid())) is Some((d, _, _, true)) &&
        d > 1.0e-6 {
        continue
      }
      unknown(OPEN)
      continue
    }
    match shared(a, b) {
      Err(why) =>
        // What a thread explains needs no volume.
        if threaded.stays(a.title, b.title, None) {
          unknown(why)
        }
      Ok(None) => ()
      Ok(Some(overlap)) => {
        let boxed = scene.envelopes.paths.contains(a.title) ||
          scene.envelopes.paths.contains(b.title)
        let size = (if boxed { -(-a.size).fmax(-b.size) } else { a.size }).fmax(
          1.0,
        )
        if overlap.volume > 1.0e-9 * size * size * size {
          if !threaded.stays(a.title, b.title, Some(overlap.volume)) {
            continue
          }
          overlaps.push(overlap)
          intended.push(
            match scene.meant(a, b) {
              Some(reason) => Some("declared (\{reason})")
              None =>
                match combines(a.title, b.title) {
                  Some(why) => Some(why)
                  None => threaded.reason(a.title, b.title)
                }
            },
          )
        } else if overlap.volume > 0.0 && boxed {
          unknown(
            "the envelopes share too little to tell from a contact at their size: check the parts inside",
          )
        } else if overlap.volume > 0.0 {
          below += 1
        }
      }
    }
  }
  {
    overlaps,
    intended,
    unchecked: scene.unchecked,
    bodies: scene.parts.length(),
    threads: threaded.found,
    pairs: close.length(),
    below,
    left_out,
    note: none_compared(all),
  }
}

///|
fn none_compared(all : Int32) -> String? {
  if all > 0 {
    None
  } else {
    Some(
      "There are no two bodies to compare, so nothing was checked: that nothing was found does not mean that the bodies are clear.",
    )
  }
}

///|
/// The Combine that takes two bodies, wherever it is in the timeline.
fn combined(
  model : @build.Model,
) -> ((String, String) -> String?) raise Refused {
  let taken = []
  if written(model).get("features") is Some(Array(features)) {
    for f in features {
      guard f
        is Object(
          {
            "type": "combine",
            "name": String(name),
            "target": String(target),
            "tools": Array(tools),
            ..
          } as fields,
        ) &&
        !(fields.get("suppressed") is Some(True)) else {
        continue
      }
      let bodies = [target]
      for tool in tools {
        if tool is String(tool) {
          bodies.push(tool)
        }
      }
      taken.push((name, bodies))
    }
  }
  let names = Map([])
  for b in model.bodies() {
    names[b.title] = b.name
  }
  (a, b) => {
    let has = (bodies : Array[String], title : String) => {
      bodies.contains(title) ||
      (names.get(title) is Some(name) && bodies.contains(name))
    }
    for combine in taken {
      if has(combine.1, a) && has(combine.1, b) {
        return Some("combined by \{combine.0}")
      }
    }
    None
  }
}
