// What a reader is told of the schema a STEP file declares. Ported from
// `solidcore-record/src/step/protocol.rs`. A file is read the same whatever it declares.

///|
/// The longest text of the file a warning repeats.
const MAX_SHOWN : Int32 = 80

///|
/// Why the application protocol a file's FILE_SCHEMA declares is not fully known; `None` when
/// it is AP203, AP214 or an edition of AP242.
fn schema_warning(schemas : Array[String]) -> String? {
  let shown = (text : String) => {
    let chars = text.iter().take(MAX_SHOWN + 1).to_array()
    if chars.length() > MAX_SHOWN {
      "\{String::from_array(chars[:MAX_SHOWN])}…"
    } else {
      text
    }
  }
  for i, schema in schemas {
    if i == 16 {
      break
    }
    let (name, rest) = match schema.find("{") {
      Some(k) => (schema[:k], Some(schema[k + 1:]))
      None => (schema[:], None)
    }
    match name.trim().to_owned().to_upper() {
      "CONFIG_CONTROL_DESIGN"
      | "AP203_CONFIGURATION_CONTROLLED_3D_DESIGN_OF_MECHANICAL_PARTS_AND_ASSEMBLIES_MIM_LF"
      | "CONFIGURATION_CONTROL_3D_DESIGN_MIM_LF"
      | "AUTOMOTIVE_DESIGN"
      | "AUTOMOTIVE_DESIGN_CC2" => return None
      "AP242_MANAGED_MODEL_BASED_3D_ENGINEERING_MIM_LF" => {
        guard rest is Some(rest) else {
          return Some(
            "the file declares AP242 without its edition; it is read as AP242",
          )
        }
        let (id, closed) = match rest.find("}") {
          Some(k) => (rest[:k].trim().to_owned(), true)
          None => (rest.trim().to_owned(), false)
        }
        let arcs = id
          .replace_all(old="\t", new=" ")
          .replace_all(old="\n", new=" ")
          .replace_all(old="\r", new=" ")
          .split(" ")
          .filter(a => !a.is_empty())
          .map(a => a.to_owned())
          .take(17)
          .to_array()
        if closed &&
          arcs
          is ["1", "0", "10303", "442", "1" | "3" | "4" | "5" | "7", "1", "4"] {
          return None
        }
        return Some(
          "the file declares AP242 with the identifier { \{shown(id)} }, which names no edition known here; it is read as AP242",
        )
      }
      _ => ()
    }
  }
  let first = match schemas {
    [first, ..] => first.trim().to_owned()
    [] => ""
  }
  if first.is_empty() {
    Some("the file declares no schema; it is read as far as it goes")
  } else {
    Some(
      "the file's schema \{shown(first)} is not AP203, AP214 or AP242; it is read as far as it goes",
    )
  }
}
