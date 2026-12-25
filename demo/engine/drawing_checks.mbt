// Checking a drawing, bringing the model's own dimensions into a view, and a template from another
// program's sheet format.

///|
/// What is wrong or missing on a drawing, asked as `{drawing, sheet?}`, all sheets without one:
/// `{findings: [{kind, sheet, id, object, about, why}], coverage: [{step, name, covered, by, why}]}`
/// or `{error}`. `about` is the cell, field or row meant, and `by` says how many dimensions and
/// notes tell of the step.
#export_name("drawing_review")
pub fn drawing_review(text : String) -> String {
  let answer : Json = try {
    guard session.val is Some(s) && @json.parse(text) is Object(asked) else {
      raise Unfit("Nothing was asked.")
    }
    let d = asked_drawing(s, asked)
    let sheets = if asked.get("sheet") is None {
      d.sheets.map(sheet => sheet.id)
    } else {
      [asked_sheet(d, asked)]
    }
    let back = rolled_to_end(s)
    defer back()
    let check = d.review(
      sheets,
      s.model,
      () => Ok(bodies_to_draw(s)) catch { e => Err(e) },
      () => Ok(subject_of(s)) catch { e => Err(e) },
      match sheet_letters.val {
        Some(letters) => letters
        None =>
          raise Unfit(
            "The letters of the drawing are not there, so it can't be checked.",
          )
      },
    )
    {
      "findings": Json::array(
        check.findings.map(f => {
          let about = [f.cell, f.field, f.item].filter_map(x => x)
          {
            "kind": Json::string(f.kind.name()),
            "sheet": id_text(f.sheet),
            "id": id_text(f.id),
            "object": Json::string(f.object_name()),
            "about": Json::string(about.join(", ")),
            "why": Json::string(sentence(f.why)),
          }
        }),
      ),
      "coverage": Json::array(
        check.coverage.map(c => {
          "step": Json::string(c.feature.to_string()),
          "name": Json::string(c.name),
          "covered": match c.covered {
            Yes => "yes"
            No => "no"
            Unknown => "unknown"
            NotApplicable => "not_applicable"
          },
          "by": whole(c.by.length()),
          "why": Json::string(
            match c.why {
              Some(why) => sentence(why)
              None => ""
            },
          ),
        }),
      ),
    }
  } catch {
    e => Json::object({ "error": Json::string(reason(e)) })
  }
  answer.stringify()
}

///|
/// The model's own dimensions into the view asked for: of a step, `step`, or of all the design.
/// `made` gets `added`, how many came in, and `skipped`, `[{name, kind, why}]`.
fn model_dimensions(
  s : Session,
  d : @drawing.Drawing,
  asked : Map[String, Json],
  ids : @drawing.IdSource,
  made : Map[String, Json],
) -> @drawing.Drawing raise {
  let steps = s.model.features()
  let step = match asked_text(asked, "step") {
    None | Some("") => None
    Some(id) => {
      guard steps.iter().find_first(f => f.id.to_string() == id) is Some(step) else {
        raise Unfit("That step is not there any more.")
      }
      Some(step)
    }
  }
  let bodies = bodies_to_draw(s)
  let view = asked_id(asked, "view")
  let lettering = sheet_letters.val
  let (next, came) = match step {
    Some(step) if step.kind == "sketch" =>
      d.add_model_dimensions(
        view,
        s.model,
        bodies,
        ids,
        lettering?,
        sketch=step.id,
      )
    Some(step) =>
      d.add_model_dimensions(
        view,
        s.model,
        bodies,
        ids,
        lettering?,
        feature=step.id,
      )
    None => d.add_model_dimensions(view, s.model, bodies, ids, lettering?)
  }
  let named = (id : UInt64) => {
    match steps.iter().find_first(f => f.id == id) {
      Some(step) => step.name
      None => "a step"
    }
  }
  made["added"] = whole(came.added.length())
  made["skipped"] = Json::array(
    came.skipped.map(one => {
      let name = match one.0 {
        OfSketch(id, constraint) =>
          "\{named(id)}: \{dimension_named(s, id, constraint)}"
        OfFeature(id, label) => "\{named(id)}: \{label}"
      }
      {
        "name": Json::string(name),
        "kind": Json::string(one.1.name()),
        "why": Json::string(sentence(one.2)),
      }
    }),
  )
  next
}

///|
/// The parameter of a sketch's dimension, or its own id.
fn dimension_named(
  s : Session,
  sketch : UInt64,
  constraint : String,
) -> String raise {
  guard s.model.design.sketches.search_by(k => k.id == sketch) is Some(index) else {
    return constraint
  }
  for c in s.model.design.sketch(index).sketch.constraints {
    if c.id == constraint {
      return c.param.unwrap_or(constraint)
    }
  }
  constraint
}

///|
/// The sheet format that `drawing_import` read last.
let imported : Ref[@drawing.Drawing?] = Ref(None)

///|
/// Read another program's sheet format, an SVG file of `length` bytes from the memory, called
/// `name`: `{paper, size, curves, texts, fields: [{name, text, takes}], left_out: [{what, count}]}`
/// or `{error}`. `takes` says which text of the drawing or cell of the title block fills a field
/// in, or is "".
#export_name("drawing_import")
pub fn drawing_import(length : Int32, name : String) -> String {
  imported.val = None
  let answer : Json = try {
    let read = @drawing.import_template(received(length), name)
    let about : Json = {
      "paper": Json::string(read.paper.label()),
      "size": on_paper(read.paper.size_mm()),
      "curves": whole(read.curves),
      "texts": whole(read.texts),
      "fields": Json::array(
        read.fields.map(f => {
          "name": Json::string(f.name),
          "text": Json::string(f.text),
          "takes": Json::string(f.cell.unwrap_or(f.property.unwrap_or(""))),
        }),
      ),
      "left_out": Json::array(
        read.left_out.map(l => {
          "what": Json::string(l.0),
          "count": whole(l.1),
        }),
      ),
    }
    imported.val = Some(read.template)
    about
  } catch {
    e => Json::object({ "error": Json::string(reason(e)) })
  }
  answer.stringify()
}
