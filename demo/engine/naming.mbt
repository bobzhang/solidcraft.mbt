// Another name for a body, and other units for the design: `body.rename` and `document.units`.

///|
/// Call the body at `index` by another name; what refers to it follows. For one of several
/// placed copies this names the body they all show.
#export_name("rename_body")
pub fn rename_body(index : Int32, name : String) -> String {
  changed(s => {
    guard index >= 0 && index < s.shown.length() else {
      raise Unfit("The body is not there any more.")
    }
    @timeline.rename_body(s.model, s.shown[index].name, name) |> ignore
  })
}

///|
/// Give the design's lengths in mm, cm, m, in or ft from now on. Its size stays as it is.
#export_name("change_units")
pub fn change_units(units : String) -> String {
  changed(s => s.model.design.change_units(units) |> ignore)
}
