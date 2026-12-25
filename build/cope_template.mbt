// The cut of a coped round tube unwrapped onto its outside, as a paper template at 1:1. Ported from `export` of
// `crates/engine/src/cmd/frame_cope.rs` (`frame.export_cope_dxf`) and `template` of
// `crates/doc/src/frame_cope.rs`; the curve is `frame`'s (`tube_cope.mbt`), the file `dxf`'s. The caller writes the
// file. A seam given as an expression is the caller's too.

///|
/// Most segments an exported template profile may have.
pub const MAX_TEMPLATE_SEGMENTS : Int32 = 65536

///|
pub(all) suberror TemplateError {
  TemplateError(String)
}

///|
pub fn TemplateError::message(self : TemplateError) -> String {
  let TemplateError(why) = self
  why
}

///|
/// A cope's template, lengths in millimetres.
pub struct CopeTemplate {
  /// The cut: how far round the tube's outside from the seam, and how far into the tube.
  profile : Array[(Double, Double)]
  outer_diameter : Double
  circumference : Double
  /// The end's own point and the way into the tube there.
  origin : @values.Vec3
  axis : @values.Vec3
  seam_direction : @values.Vec3
  dxf : String
}

///|
/// The template of the cope at the start or the end of `member_`, `seam` radians round from the end's x,
/// its cut within `tolerance` mm of the true one. Changes nothing.
pub fn Model::cope_template(
  self : Model,
  member_ : String,
  at_end : Bool,
  seam~ : Double = 0.0,
  tolerance~ : Double = 0.01,
) -> CopeTemplate raise TemplateError {
  self.run.cope_template(member_, at_end, seam, tolerance) catch {
    e => raise TemplateError(e.message())
  }
}

///|
fn Run::cope_template(
  self : Run,
  member_ : String,
  at_end : Bool,
  seam : Double,
  tolerance : Double,
) -> CopeTemplate raise Failure {
  guard self.find(member_) is Some(at) else {
    raise Unknown("member `\{member_}`")
  }
  if object_in(self.document.root.get("body_offsets")).contains(member_) {
    raise Invalid("not supported yet: export of an offset member")
  }
  let body = self.bodies[at]
  let data = self.round_member(body)
  if !seam.is_finite() ||
    seam.abs() > 1.0e6 ||
    !(tolerance >= 0.001 && tolerance <= 1.0) {
    raise Invalid(
      "seam must be a finite angle within +/-1e6 rad; tolerance must be 0.001..1 mm",
    )
  }
  guard (if at_end { data.end } else { data.start }) is Some((t, _)) else {
    raise Invalid(
      "not supported yet: this end has no straight cylindrical terminal",
    )
  }
  guard data.cuts.search_by(c => c.0 == at_end) is Some(k) else {
    raise Invalid("this member end has no retained cope")
  }
  let (_, depth, mates) = data.cuts[k]
  let made = t.template(
    data.radius,
    mates,
    depth,
    seam,
    tolerance,
    MAX_TEMPLATE_SEGMENTS,
  ) catch {
    _ => raise Failure::Invalid("invalid retained cope geometry")
  }
  let cut = match made {
    Ok(cut) => cut
    Err(TooManySegments) =>
      raise Invalid(
        "the sampling bound needs more than \{MAX_TEMPLATE_SEGMENTS} segments; increase tolerance",
      )
    Err(OutsideDepth) =>
      raise Invalid("the cope station is outside its retained terminal")
  }
  let mut height = 0.0
  for p in cut.points {
    height = fmax(height, p.1)
  }
  let v2 = (x, y) => ({ x, y, } : @values.Vec2)
  let on = (layer, shape) => ({ layer, shape, weight: None, } : @dxf.Entity)
  let line = (layer, a, b) => on(layer, @dxf.Shape::Line(a, b))
  let round = cut.circumference
  let entities = [
    on(
      "CUT_PROFILE",
      Plain(
        vertices=cut.points.map(p => { at: v2(p.0, p.1), bulge: 0.0, }),
        closed=false,
      ),
    ),
    line("DATUM", v2(0.0, 0.0), v2(round, 0.0)),
    line("SEAM", v2(0.0, 0.0), v2(0.0, height + 5.0)),
    line("SEAM", v2(round, 0.0), v2(round, height + 5.0)),
    line("SCALE_CHECK", v2(0.0, -12.0), v2(100.0, -12.0)),
    line("SCALE_CHECK", v2(0.0, -14.0), v2(0.0, -10.0)),
    line("SCALE_CHECK", v2(100.0, -14.0), v2(100.0, -10.0)),
  ]
  let six = (p : @values.Vec3) => {
    "(\{fixed(p.x, 6)}, \{fixed(p.y, 6)}, \{fixed(p.z, 6)})"
  }
  let end = if at_end { "end" } else { "start" }
  let labels = [
    "SolidCraft | \{member_} | \{end} end | mm | 1:1 | OD \{fixed(cut.outer_diameter, 6)} | circumference \{fixed(round, 6)} mm",
    "Datum: component \{body.component} original endpoint \{six(t.origin)}; +Y inward \{six(t.axis)}",
    "Seam \{fixed(seam, 9)} rad; radial \{six(cut.seam_direction)}; +X right-hand wrap about inward axis",
    "CUT_PROFILE: keep +Y side; interpolation error <= \{tolerance} mm; no kerf allowance",
    "Scale check: 100 mm between end ticks. Print at 100%; disable fit-to-page.",
  ]
  for i, text in labels {
    entities.push(
      on(
        "NOTES",
        Text(
          at=v2(0.0, -20.0 - i.to_double() * 5.0),
          height=2.5,
          angle=0.0,
          text~,
        ),
      ),
    )
  }
  let layer = (name, color) => {
    ({ name, color, linetype: Continuous, weight: None, } : @dxf.Layer)
  }
  let dxf = @dxf.write(
    [
      layer("CUT_PROFILE", 7),
      layer("DATUM", 8),
      layer("SEAM", 3),
      layer("SCALE_CHECK", 5),
      layer("NOTES", 8),
    ],
    entities,
    unit=Millimetre,
  ) catch {
    e => raise Invalid(e.message())
  }
  {
    profile: cut.points,
    outer_diameter: cut.outer_diameter,
    circumference: round,
    origin: t.origin,
    axis: t.axis,
    seam_direction: cut.seam_direction,
    dxf,
  }
}
