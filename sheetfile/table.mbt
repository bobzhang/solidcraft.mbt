// Ported from crates/engine/src/cmd/sheet.rs (`export_bend_table`): the bends of a flat pattern as
// a table.

///|
/// The bends of the body `name` as CSV, a row for each stretch, in millimetres and degrees.
pub fn bend_table(name : String, flat : @build.FlatDrawing) -> String {
  let out = StringBuilder()
  out.write_string(
    "body,rule,thickness_mm,k_factor,bend,angle_deg,direction,radius_mm,allowance_mm,length_mm,start_x_mm,start_y_mm,end_x_mm,end_y_mm,included_angle_deg\r\n",
  )
  let n = (v : Double) => @dxf.fixed(v, 9)
  let sheet = flat.sheet
  for b in sheet.bends {
    let angle = degrees(b.angle)
    out.write_string(
      [
        @paramtext.quoted(name),
        @paramtext.quoted(flat.rule),
        n(sheet.thickness),
        n(b.k_factor.unwrap_or(sheet.k_factor)),
        b.number.to_string(),
        n(angle),
        if b.up {
          "up"
        } else {
          "down"
        },
        n(b.radius),
        n(b.allowance),
        n(b.length),
        n(b.start.x),
        n(b.start.y),
        n(b.end.x),
        n(b.end.y),
        n(180.0 - angle),
      ].join(","),
    )
    out.write_string("\r\n")
  }
  out.to_string()
}
