// The Tab of a sheet in the timeline: `SheetTab` of `crates/doc/src/eval_more.rs`.

///|
fn Run::sheet_tab_step(self : Run, f : Feature) -> Unit raise Failure {
  f.only("a tab", ["sketch", "profiles", "body"])
  let ss = self.profile_sketch(f)
  let picked = match field(f.fields, "profiles") {
    Some(json) => json
    None => { "type": "all" }
  }
  let regions = @regions.merge_regions(
    select_profiles(ss, Pick::read(Some(picked), 0), self.notes),
  )
  let body = body_field(f)
  // The named sheet, else the one sheet with a face that takes the profile: which is never a
  // matter of the sheets' order, so a tab two sheets would take is refused.
  let i = if body is Some(_) {
    guard self.sheet_for(body, _ => true) is Some(i) else {
      raise no_sheet(body)
    }
    i
  } else {
    let all = self.sheets()
    if all.any(s => self.bodies[s.0].component != f.component) {
      raise NotCovered("finding a sheet among several components'")
    }
    match all {
      [] => raise Invalid(@sheetmetal.TAB_OFF_SHEET)
      [(i, _)] => i
      _ => {
        if all.any(s => s.1.lost is Some(_)) {
          raise NotCovered("finding a sheet beside one that was changed")
        }
        let mut first = None
        let took = []
        for s in all {
          match s.1.sheet.refuses_tab(ss.plane, regions) {
            None => took.push(s.0)
            Some(NotCovered(_) as why) => raise metal_failure(why)
            Some(why) => if first is None { first = Some(why) }
          }
        }
        match (took, first) {
          ([i], _) => i
          ([], Some(why)) => raise metal_failure(why)
          _ => raise Invalid(@sheetmetal.TAB_SEVERAL)
        }
      }
    }
  }
  if self.bodies[i].component != f.component {
    raise NotCovered("sheet metal work on a body of another component")
  }
  let metal = self.workable(i)
  let key = "\{ss.revision}|\{plane_key(ss.plane)}|\{picked.stringify()}"
  self.change_sheet(f, i, metal, key, () => {
    metal.sheet.tab(ss.plane, regions, feature="F\{f.id}")
  })
}
