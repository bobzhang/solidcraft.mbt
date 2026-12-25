// The parts that go into each other along a study (`motion.interference`, ported from
// `crates/engine/src/cmd/motion_analysis.rs`).

///|
/// Two parts that go into each other along a study.
pub(all) struct Colliding {
  a : String
  b : String
  /// The steps where they do, from one to another.
  steps : Array[(Double, Double)]
  /// The most volume they share at a sample, in mm³, and the first step where.
  volume : Double
  deepest : Double
  /// The deepest they are in each other at a sample, in mm: the farthest any point of either's
  /// boundary inside the other is from that one's boundary. None where that isn't known, or wasn't asked.
  depth : Double?
}

///|
/// What going through a study's samples found.
pub(all) struct Collisions {
  study : Study
  collisions : Array[Colliding]
  /// Every sample was checked, and nothing collides.
  clear : Bool
  /// Pairs of bodies checked.
  pairs : Int32
  /// Samples checked.
  samples : Int32
  /// Pairs the design says are meant to meet, with why: not checked.
  intended : Array[(String, String, String)]
  /// Why two parts could not be compared at some step.
  unchecked : Array[String]
  stopped : Stopped
}

///|
/// Which parts go into each other at the samples of a study: `asked` has `study`, and may have
/// `occurrences` and `against` (ids or names, 0 for the bodies of the root; "*" is the rest of the
/// design) or `contact_sets` (the pairs of the design's), `exclude_pairs` (occurrences, or bodies by
/// their placed names), `samples` (2 to 1000) and `depth` (true: also how deep they are in each
/// other, which can take a second a sample for round parts). Contact doesn't stop the study.
pub fn interference(
  model : @build.Model,
  asked : Map[String, Json],
) -> Collisions raise @joints.JointError {
  let assembly = model.joints()
  let studies = studies_of(assembly)
  let study = studies[find(studies, asked.get("study"))]
  let setting = model.joint_setting()
  study.check(model, setting, assembly)
  if study.steps == 0 {
    raise Invalid("the study has no steps")
  }
  if asked.get("budget_s") is Some(value) && !(value is Null) {
    raise NotCovered("This port can't do that yet: `budget_s`")
  }
  let n = sample_count(asked, study.steps, 2, 1000)
  let checks_of = (model : @build.Model) => {
    let setting = model.joint_setting()
    let listed = (name : String) => {
      match asked.get(name) {
        None | Some(Null) => None
        Some(Array(list)) => Some(list.map(one => occurrence_of(setting, one)))
        Some(_) =>
          raise @joints.JointError::Invalid("`\{name}` must list occurrences")
      }
    }
    let among = listed("occurrences")
    let everything = match asked.get("against") {
      Some("*") => true
      Some(["*"]) =>
        try occurrence_of(setting, "*") catch {
          _ => true
        } noraise {
          _ => false
        }
      _ => false
    }
    let against = match among {
      Some(among) if everything => Some(@limits.rest_of(setting, among))
      None if everything => Some([])
      _ => listed("against")
    }
    let contact_sets = asked.get("contact_sets") is Some(True)
    // What is wrong with the parts is said before what is wrong with the pairs.
    let exclude : Result[_, @joints.JointError] = Ok(
      excluded(setting, asked.get("exclude_pairs")),
    ) catch {
      why => Err(why)
    }
    let checks = model.clash_checks(
      among?,
      against?,
      contact_sets~,
      exclude=exclude.unwrap_or([]),
    )
    match exclude {
      Ok(_) => checks
      Err(why) => raise why
    }
  }
  let mut checks = checks_of(model)
  let intended = checks.intended.copy()
  let mut state = study.state_at(0.0)
  let mut fresh = study.changes_model()
  let found : Map[String, (@limits.Clash, Array[Int32], Double, Int32)] = Map([])
  let deep = asked.get("depth") is Some(True)
  let depths : Map[String, Double?] = Map([])
  let unchecked : Array[String] = []
  let missed : Set[Int32] = Set([])
  let mut samples = 0
  let stopped = study.sampled(model, n, through=true, (copy, k, step) => {
    if fresh || study.state_at(step) != state {
      fresh = false
      state = study.state_at(step)
      checks = checks_of(copy)
      for pair in checks.intended {
        if !intended.any(p => {
            (p.0 == pair.0 && p.1 == pair.1) || (p.0 == pair.1 && p.1 == pair.0)
          }) {
          intended.push(pair)
        }
      }
    }
    let (clashes, unknown) = checks.clashes(copy.joint_setting(), copy.joints())
    samples += 1
    for why in unknown {
      missed.insert(k)
      if !unchecked.contains(why) {
        unchecked.push(why)
      }
    }
    for clash in clashes {
      if deep {
        depths[clash.key] = match depths.get(clash.key) {
          Some(None) => None
          known => {
            let over = known.unwrap_or(None).unwrap_or(0.0)
            try
              checks.depth(clash, copy.joint_setting(), copy.joints(), over~)
            catch {
              NotCovered(_) => None
              e => raise e
            } noraise {
              depth => Some(depth)
            }
          }
        }
      }
      match found.get(clash.key) {
        None => found[clash.key] = (clash, [k], clash.volume, k)
        Some((first, at, most, deepest)) => {
          at.push(k)
          if clash.volume > most + 1.0e-9 * most.max(1.0) {
            found[clash.key] = (first, at, clash.volume, k)
          } else {
            found[clash.key] = (first, at, most, deepest)
          }
        }
      }
    }
  })
  let list = found.values().to_array()
  list.sort_by_key(c => c.1[0])
  let collisions = list.map(c => {
    let (clash, at, volume, deepest) = c
    let steps : Array[(Int32, Int32)] = []
    for k in at {
      if steps.last() is Some((from, to)) && to + 1 == k {
        steps[steps.length() - 1] = (from, k)
      } else {
        steps.push((k, k))
      }
    }
    {
      a: clash.a,
      b: clash.b,
      steps: steps.map(s => {
        (study.sample_step(s.0, n), study.sample_step(s.1, n))
      }),
      volume,
      deepest: study.sample_step(deepest, n),
      depth: depths.get(clash.key).unwrap_or(None),
    }
  })
  {
    study,
    clear: collisions.is_empty() && missed.is_empty(),
    collisions,
    pairs: checks.pairs(),
    samples: samples - missed.length(),
    intended,
    unchecked,
    stopped,
  }
}

///|
/// Most pairs left out.
const MOST_EXCLUDED = 10000

///|
/// The pairs `exclude_pairs` lists: each side an occurrence, by id or name, or else a body.
fn excluded(
  setting : @joints.Setting,
  list : Json?,
) -> Array[(@limits.Excluded, @limits.Excluded)] raise @joints.JointError {
  let list = match list {
    None | Some(Null) => return []
    Some(Array(list)) => list
    Some(_) => raise Invalid("`exclude_pairs` must list pairs: [[a, b]…]")
  }
  if list.length() > MOST_EXCLUDED {
    raise Invalid("`exclude_pairs` lists more than \{MOST_EXCLUDED} pairs")
  }
  let side = (one : Json) => {
    @limits.Excluded::Part(occurrence_of(setting, one)) catch {
      e => if one is String(name) { Body(name) } else { raise e }
    }
  }
  list.map(pair => {
    guard pair is [a, b] else {
      raise @joints.JointError::Invalid(
        "each of `exclude_pairs` is a pair: [a, b]",
      )
    }
    (side(a), side(b))
  })
}
