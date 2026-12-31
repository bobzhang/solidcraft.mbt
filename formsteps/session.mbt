// What an edited Form needs the finished surface for: its dimensions, and the steps that Finish puts
// on the timeline. Ported from `parameters` and `commit_in_author` of
// `crates/engine/src/cmd/forms_prototype.rs`.

///|
/// The tolerance that Finish fits with unless told another, mm.
pub const FINISH_TOLERANCE : Double = 0.05

///|
/// The one that a Form's dimensions are measured with.
pub const EDIT_TOLERANCE : Double = 0.01

///|
/// Change what a Form was started as. One whose points were moved is stretched until its surface has
/// the dimensions asked for, within `tolerance`.
pub fn resize(
  form : @forms.Form,
  parameters : @forms.Parameters,
  tolerance~ : Double = EDIT_TOLERANCE,
) -> Unit raise @forms.FormError {
  if !(tolerance >= 1.0e-6 && tolerance <= 1.0) {
    no("Form CAD tolerance must be between 0.000001 and 1 mm")
  }
  form.set_parameters(parameters, tolerance, definition => {
    bounds(definition, tolerance)
  })
}

///|
/// Make any edit. A Form with a new face over an opening or with a collapsed side only keeps it when its
/// body can still be made within `tolerance`.
pub fn edit(
  form : @forms.Form,
  tolerance~ : Double = EDIT_TOLERANCE,
  change : (@forms.Form) -> Unit raise @forms.FormError,
) -> Unit raise @forms.FormError {
  form.edit_fitted(change, definition => ignore(convert(definition, tolerance)))
}

///|
/// Take a Form apart as `Form::unweld_parts` does; a refined one when its body comes apart along
/// the edges, within `tolerance`.
pub fn unweld_parts(
  form : @forms.Form,
  edges : Array[(Int32, Int32)],
  separate~ : Bool = true,
  name~ : String = "Unwelded Form",
  tolerance~ : Double = EDIT_TOLERANCE,
) -> Int32? raise @forms.FormError {
  form.unweld_parts(edges, separate~, name~, fitted=(whole, halves) => {
    check_halves(whole, halves, tolerance)
  })
}

///|
/// Use a tool of the Form as `Form::use_tool` does, and as `edit`. An opening of a refined Form is
/// filled and a side of it collapsed only when its body can be made within `tolerance`.
pub fn use_tool(
  form : @forms.Form,
  tool : @forms.Tool,
  picked : @forms.Picked,
  tolerance~ : Double = EDIT_TOLERANCE,
) -> Unit raise @forms.FormError {
  if !(tolerance >= 1.0e-6 && tolerance <= 1.0) {
    no("Form CAD tolerance must be between 0.000001 and 1 mm")
  }
  edit(form, tolerance~, form => {
    form.use_tool(tool, picked, fitted=definition => {
      ignore(convert(definition, tolerance))
    })
  })
}

///|
/// A Form as Finish leaves it.
pub struct Finished {
  /// The name of one that Unweld or Weld made beside the first.
  name : String?
  definition : @forms.Definition
  made : Conversion
  /// That it crosses itself, where it does.
  note : String?
}

///|
/// The Forms being edited with their bodies: the one that was opened first, then those that Unweld and
/// Weld made of it. Refused while a tool is previewed, and unless each can be what it is meant to be.
pub fn finish(
  form : @forms.Form,
  tolerance~ : Double = FINISH_TOLERANCE,
) -> Array[Finished] raise @forms.FormError {
  if form.has_preview() {
    no("apply or cancel the active Form tool first")
  }
  let out = []
  let add = (name : String?, definition : @forms.Definition) => {
    check_result(definition)
    let made = convert(definition, tolerance)
    out.push({ name, definition, made, note: crossing_note(made.body), })
  }
  add(None, form.definition())
  for part in form.parts() {
    add(Some(part.name), part.definition)
  }
  out
}

///|
/// The fields of the timeline step `form` for a finished Form. `tolerance` is an expression, and
/// `operation` one of `new_body`, `join`, `cut` and `intersect`, the last three with `targets`.
pub fn step_fields(
  definition : @forms.Definition,
  tolerance~ : String = "0.05 mm",
  operation~ : String = "new_body",
  targets~ : Array[String] = [],
) -> Map[String, Json] {
  let out = Map([
    ("definition", definition.to_json()),
    ("tolerance", Json::string(tolerance)),
    ("operation", Json::string(operation)),
  ])
  if !targets.is_empty() {
    out["targets"] = Json::array(targets.map(Json::string))
  }
  out
}
