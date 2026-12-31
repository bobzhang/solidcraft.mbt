// Forms made from the curves of a sketch, and made anew.
// Ported from `create` of `crates/engine/src/cmd/forms_prototype/pipe.rs` and `extrude.rs`.

///|
/// How many levels a new Form is shown with.
const SHOWN_LEVELS : Int32 = 2

///|
/// The solved sketch a Form's curves lie in.
pub(all) struct Source {
  sketch : @sketch.Sketch
  /// Its plane, as the Form's component has it.
  plane : @values.Plane
  id : UInt64
  /// Its curves; none for all that aren't construction.
  curves : Array[String]
}

///|
/// Extrude a closed outline into a Form (Form Extrude). `form` is the Form being worked on, which is
/// made anew as one step, or `None` for a new one at `placement`, the frame of its component. One whose
/// cage was edited is only made anew when `regenerate`.
pub fn extrude_form(
  form : @forms.Form?,
  source : Source,
  settings : @forms.ExtrudeSettings,
  placement~ : @forms.Placement = @forms.Placement::new(),
  regenerate~ : Bool = false,
) -> @forms.Form raise @forms.FormError {
  let from = sketch_source(source.sketch, source.id, source.curves)
  let pipe : @forms.Pipe = {
    source: from,
    settings: @forms.PipeSettings::new(),
    follow_path: true,
    extrude: Some(settings),
  }
  let size = @cmp.maximum(settings.distance.abs(), 0.1)
  adopt(form, source, pipe, placement, size, regenerate)
}

///|
/// Make a round pipe along curves into a Form (Form Pipe), as `extrude_form` does for an outline.
pub fn pipe_form(
  form : @forms.Form?,
  source : Source,
  settings : @forms.PipeSettings,
  placement~ : @forms.Placement = @forms.Placement::new(),
  regenerate~ : Bool = false,
) -> @forms.Form raise @forms.FormError {
  let from = sketch_source(source.sketch, source.id, source.curves)
  let pipe : @forms.Pipe = {
    source: from,
    settings,
    follow_path: true,
    extrude: None,
  }
  adopt(form, source, pipe, placement, settings.diameter, regenerate)
}

///|
fn adopt(
  form : @forms.Form?,
  source : Source,
  pipe : @forms.Pipe,
  placement : @forms.Placement,
  size : Double,
  regenerate : Bool,
) -> @forms.Form raise @forms.FormError {
  let made = () => source.cage(pipe)
  match form {
    Some(form) => {
      form.adopt_pipe(pipe, made, placement, size, regenerate~)
      form
    }
    None => {
      pipe.validate()
      let definition = @forms.Definition::of_pipe(pipe, made(), placement, size)
      @forms.Form::new(definition, levels=SHOWN_LEVELS)
    }
  }
}

///|
/// The cage `pipe` makes of the curves it names in this sketch: what a Form that follows its curves
/// has after they changed.
pub fn Source::cage(
  self : Source,
  pipe : @forms.Pipe,
) -> @forms.Cage raise @forms.FormError {
  pipe.validate()
  guard pipe.source is Sketch(sketch=id, curves~) && id == self.id else {
    refuse_source("this Form isn't made from this sketch")
  }
  let { sketch, plane, .. } = self
  match pipe.extrude {
    Some(settings) =>
      sketch_profile(sketch, plane, id, curves).extruded(
        settings,
        toward=plane.x.cross(plane.y),
      )
    None => sketch_path(sketch, plane, id, curves).pipe(pipe.settings).0
  }
}

///|
/// The segments of the pipe `pipe` makes of this sketch: their names, which its settings can give a
/// diameter and a number of stations of their own, and their faces in the cage.
pub fn Source::segments(
  self : Source,
  pipe : @forms.Pipe,
) -> Array[Segment] raise @forms.FormError {
  pipe.validate()
  guard pipe.source is Sketch(sketch=id, curves~) && id == self.id else {
    refuse_source("this Form isn't made from this sketch")
  }
  if pipe.extrude is Some(_) {
    return []
  }
  sketch_path(self.sketch, self.plane, id, curves).pipe(pipe.settings).1
}
