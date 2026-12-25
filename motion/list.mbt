// What there is to say of the design's studies (`motion.list`).

///|
/// Degrees in a radian, as Rust's `to_degrees` has it.
const DEGREES : Double = 57.29577951308232

///|
/// A key as it is shown, in degrees or mm.
pub(all) struct Listed {
  joint : UInt64
  joint_name : String
  index : Int32
  angle : Bool
  points : Array[(Double, Double)]
  expressions : Array[String?]
  easings : Array[Easing]
  curves : Array[String?]
}

///|
/// The studies, each with its keys, whose expressions have the values they have now, and what is
/// wrong with it.
pub fn list(
  model : @build.Model,
) -> Array[(Study, Array[Listed], Array[String])] raise @joints.JointError {
  let assembly = model.joints()
  let studies = studies_of(assembly)
  if studies.is_empty() {
    return []
  }
  let setting = model.joint_setting()
  studies.map(study => {
    let errors = study.curve_errors(model, setting, assembly)
    let keys = study.keys.map(key => {
      let joint = assembly.joint(key.joint)
      let angle = joint is Some(j) && j.kind.is_angle(key.index)
      let points = key.expressed(setting, study.name, joint, e => {
        errors.push(e.message())
      })
      let filled = (texts : Array[String?], n : Int32) => {
        if texts.is_empty() {
          []
        } else {
          Array::makei(n, i => texts.get(i).unwrap_or(None))
        }
      }
      let between = (points.length() - 1).max(0)
      {
        joint: key.joint,
        joint_name: joint.map_or(key.joint.to_string(), j => j.name),
        index: key.index,
        angle,
        points: points.map(p => (p.0, if angle { p.1 * DEGREES } else { p.1 })),
        expressions: filled(key.exprs, points.length()),
        easings: if key.easings.is_empty() {
          []
        } else {
          Array::makei(between, i => key.easings.get(i).unwrap_or(Linear))
        },
        curves: filled(key.curves, between),
      }
    })
    for c in study.configs {
      if !has_row(model, c.1) {
        errors.push(
          "motion study \{study.name}: missing configuration `\{c.1}`",
        )
      }
    }
    for step in study.model_steps() {
      let trial = model.design.copy() catch { e => raise in_joint_words(e) }
      let there = match study.config_at(step) {
        Some(name) => has_row(model, name)
        None => true
      }
      let study = if there { study } else { { ..study, configs: [], } }
      study.apply_model_keys(trial, step) catch {
        e =>
          errors.push(
            "motion study \{study.name}: step \{step}: \{e.message()}",
          )
      }
    }
    (study, keys, errors)
  })
}

///|
fn has_row(model : @build.Model, name : String) -> Bool {
  let root = model.design.root() catch { _ => return false }
  guard root.get("configs") is Some(Object(table)) else { return false }
  list_of(table, "rows").any(row => {
    row is Object(row) && text_of(row, "name") == name
  })
}
