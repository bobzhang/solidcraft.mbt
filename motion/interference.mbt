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
/// `occurrences` and `against` (ids or names, 0 for the bodies of the root) and `samples` (2 to
/// 1000). Contact doesn't stop the study.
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
  for name in ["contact_sets", "exclude_pairs", "budget_s"] {
    if asked.get(name) is Some(value) && !(value is (Null | False)) {
      raise NotCovered("This port can't do that yet: `\{name}`")
    }
  }
  let n = sample_count(asked, study.steps, 2, 1000)
  let listed = (name : String) => {
    match asked.get(name) {
      None | Some(Null) => None
      Some(Array(list)) => Some(list.map(one => occurrence_of(setting, one)))
      Some("*") =>
        raise @joints.JointError::NotCovered(
          "This port can't check against the rest of the design yet: list the parts",
        )
      Some(_) => raise @joints.JointError::Invalid("`\{name}` must be a list")
    }
  }
  let among = listed("occurrences")
  let against = listed("against")
  let checks_of = (model : @build.Model) => model.clash_checks(among?, against?)
  let mut checks = checks_of(model)
  let intended = checks.intended.copy()
  let mut state = study.state_at(0.0)
  let mut fresh = study.changes_model()
  let found : Map[String, (@limits.Clash, Array[Int32], Double, Int32)] = Map([])
  let unchecked : Array[String] = []
  let missed : Set[Int32] = Set([])
  let mut samples = 0
  let stopped = study.sampled(model, n, (copy, k, step) => {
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
