// How flanges meet at a corner: `SheetCornerJoin` of `crates/doc/src/eval_more.rs`, and the
// `corners` of an edge flange.

///|
/// The bend of `sheet` whose flange the edge `name` of its body `shape` bounds
/// (`bend_joint_for_edge_name`); none where the name is no such edge's.
fn bend_named(
  shape : Shape,
  sheet : @sheetmetal.Sheet,
  name : String,
) -> Int32? raise Failure {
  guard EdgeTable::of(shape) is Some(table) else { return None }
  match overhearing(() => table.locate_by_name(name, @values.vec3_zero)).0 {
    One(hit) if hit.verified &&
      table.sides.get(hit.edge) is Some([a, b]) &&
      shape.faces.get(a) is Some(a) &&
      shape.faces.get(b) is Some(b) => {
      let names = (n : FaceName) => [n.name, ..n.synonyms, ..n.aliases]
      sheet.bend_between((names(a), names(b)))
    }
    One(_) | Gone => None
    Pieces(_) | Unsure =>
      raise NotCovered("finding the edge `\{elided(name)}` again")
  }
}

///|
/// How two bends' flanges meet, as a design has it (`CornerJoinParams`).
priv struct CornerChoice {
  covering : String
  covered : String
  join : @sheetmetal.Join
  gap : Double?
}

///|
fn Run::corner_choice(
  self : Run,
  own : Map[String, Json],
) -> CornerChoice raise Failure {
  let name = (key : String) => {
    match own.get(key) {
      Some(String(s)) => s
      _ => raise Failure::Invalid("damaged design: a corner has no `\{key}`")
    }
  }
  let length = (key : String) => {
    if field(own, key) is Some(_) {
      Some(self.value_of(own, key, Length))
    } else {
      None
    }
  }
  let join : @sheetmetal.Join = match field(own, "kind") {
    None | Some(String("butt" | "miter")) => Rip
    Some(String("partial_overlap")) => Partial(length("overlap"))
    Some(String("full_overlap")) => Full
    _ => raise Invalid("damaged design: a corner of no known kind")
  }
  {
    covering: name("covering"),
    covered: name("covered"),
    join,
    gap: length("gap"),
  }
}

///|
fn CornerChoice::key(self : CornerChoice) -> String {
  let join = match self.join {
    Rip => "rip"
    Partial(x) => "partial\{x.map_or("", bits)}"
    Full => "full"
  }
  "\{self.covering},\{self.covered},\{join},\{self.gap.map_or("", bits)}"
}

///|
/// The two bends a corner names, the covering one first (`joint_pair`).
fn CornerChoice::bends(
  self : CornerChoice,
  f : Feature,
  shape : Shape,
  sheet : @sheetmetal.Sheet,
) -> (Int32, Int32) raise Failure {
  let one = (name : String) => {
    match bend_named(shape, sheet, name) {
      Some(i) => i
      None => raise reselect(f, name)
    }
  }
  let (a, b) = (one(self.covering), one(self.covered))
  if a == b {
    raise Invalid("the two source edges resolve to the same bend joint")
  }
  (a, b)
}

///|
fn Run::sheet_corner_step(self : Run, f : Feature) -> Unit raise Failure {
  f.only("a corner join", [
    "body", "covering", "covered", "kind", "overlap", "gap",
  ])
  let corner = self.corner_choice(f.fields)
  let i = match body_field(f) {
    Some(name) =>
      match self.sheet_for(Some(name), _ => true) {
        Some(i) => i
        None => raise reselect(f, name)
      }
    None => {
      let on = []
      for s in self.sheets() {
        if s.1.lost is Some(_) {
          raise NotCovered("finding a sheet beside one that was changed")
        }
        let shape = self.bodies[s.0].shape
        let found = try corner.bends(f, shape, s.1.sheet) catch {
          NotCovered(why) => raise Failure::NotCovered(why)
          _ => false
        } noraise {
          _ => true
        }
        if found && !s.1.sheet.is_unfolded() {
          on.push(s.0)
        }
      }
      match on {
        [] => raise reselect(f, corner.covering)
        [i] => i
        _ =>
          raise Invalid(
            "select a sheet body; these corner sources match more than one sheet",
          )
      }
    }
  }
  if self.bodies[i].component != f.component {
    raise NotCovered("sheet metal work on a body of another component")
  }
  let metal = self.workable(i)
  if metal.sheet.is_unfolded() || metal.altered is Some(_) {
    raise reselect(f, corner.covering)
  }
  let (a, b) = corner.bends(f, self.bodies[i].shape, metal.sheet)
  self.change_sheet(f, i, metal, corner.key(), () => {
    metal.sheet.corner_join(a, b, corner.join, corner.gap, feature="F\{f.id}")
  })
}

///|
/// The sheet `made` by the edge flange `f` on body `body`, its corners meeting as the flange says.
fn Run::flange_corners(
  self : Run,
  f : Feature,
  body : String,
  metal : Metal,
  made : @sheetmetal.Made,
  corners : Array[CornerChoice],
) -> @sheetmetal.Made raise Failure {
  let shape = self.sheet_shape(f, body, made, metal.next(made.sheet))
  let sheet = made.sheet
  let mut out = made
  for corner in corners {
    let (a, b) = corner.bends(f, shape, sheet)
    if !(sheet.is_newer(a, metal.sheet) || sheet.is_newer(b, metal.sheet)) {
      raise Invalid(
        "a flange corner choice must include one of this feature's bends",
      )
    }
    let next = out.sheet.corner_join(
      a,
      b,
      corner.join,
      corner.gap,
      feature="F\{f.id}",
    ) catch {
      e => raise metal_failure(e)
    }
    out = { ..next, notes: made.notes, }
  }
  out
}
