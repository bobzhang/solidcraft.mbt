// The flat pattern of a sheet metal body as files, for the page.

///|
/// `{"body", "format": "dxf"|"csv"}` and for a DXF the options of `sheet.export_dxf`: the flat
/// pattern as a DXF file or its bends as a table, `{"text", "bends"}` with the bends in the
/// pattern or the rows of the table and a `"warning"` to show beside a file that lacks something, or
/// `{"error"}`.
#export_name("sheet_file")
pub fn sheet_file(asked : String) -> String {
  let answer : Json = try {
    guard session.val is Some(s) else { raise Unfit("No design is open.") }
    guard @json.parse(asked) is (Object(fields) as asked) &&
      fields.get("body") is Some(String(body)) else {
      raise Unfit("Pick a sheet metal body.")
    }
    let flat = match s.model.flat_drawing(body) {
      Ok(flat) => flat
      Err(why) => raise Unfit(why)
    }
    let answer : Map[String, Json] = Map([])
    match fields.get("format") {
      Some(String("csv")) => {
        answer["text"] = Json::string(@sheetfile.bend_table(body, flat))
        answer["bends"] = Json::number(flat.sheet.bends.length().to_double())
        if !flat.left_out.is_empty() {
          answer["warning"] = Json::string(
            "The flat pattern it is made from lacks \{flat.left_out.join(", ")}.",
          )
        }
      }
      Some(String("dxf")) => {
        let options = @sheetfile.Options::read(asked)
        let file = @sheetfile.export_dxf(body, flat, options)
        answer["text"] = Json::string(file.text)
        answer["bends"] = Json::number(@sheetfile.bend_count(flat).to_double())
        let lacks = if options.bend_lines && !writes_rolls(body, flat) {
          "This file lacks the lines where the rolls of the sheet begin and end."
        } else {
          ""
        }
        let why = [file.warning.unwrap_or(""), lacks].filter(w => w != "")
        if !why.is_empty() {
          answer["warning"] = Json::string(why.join(" "))
        }
      }
      _ => raise Unfit("`format` must be dxf or csv")
    }
    Json::object(answer)
  } catch {
    e => { "error": Json::string(reason(e)) }
  }
  answer.stringify()
}

///|
/// Whether a DXF of the flat pattern has the lines of its rolls, if there are any: they have a
/// layer of their own unless told otherwise.
fn writes_rolls(body : String, flat : @build.FlatDrawing) -> Bool raise {
  flat.sheet.rolls.is_empty() ||
  @sheetfile.export_dxf(body, flat, @sheetfile.Options::new()).text.contains(
    "ROLL",
  )
}
