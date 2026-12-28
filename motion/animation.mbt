// What an animation of a motion study, or of one joint driven, has to show: how large and how fast
// its frames are, and where the parts are at each. Ported from
// `crates/engine/src/cmd/motion_animation.rs`; the frames are drawn by who asks.

///|
/// An animation to draw.
pub(all) struct Animation {
  /// The study's name, or the joint's.
  name : String
  format : @animation.Format
  width : Int32
  height : Int32
  /// The rate it plays at: its frames over the time they last.
  fps : Double
  /// How long each frame shows, in hundredths of a second.
  delays : Array[Int32]
  /// The study's step at each frame; for a joint, the frame's number.
  step : Array[Double]
  /// The study changes the model, so that its frames can only be had by playing each step: then
  /// there are no moves, and nothing of where it stops.
  by_step : Bool
  /// The bodies that move, by their places in the model's list.
  bodies : Array[Int32]
  /// At each frame, for each of `bodies`, what takes it there from where it is now.
  moves : Array[Array[@joints.Mat]]
  /// Where the motion stopped short. The frames go on.
  stopped : Stopped
}

///|
/// The largest side of a frame, in pixels.
const MOST_SIDE : Double = 4096

///|
/// The most pixels of all frames together, and of a GIF's when no number of frames is asked for.
const MOST_PIXELS : Int32 = 1073741824

///|
const USUAL_GIF_PIXELS : Int32 = 67108864

///|
const MOST_FRAMES : Int32 = 1000

///|
/// The file's format by its name.
fn format_of(
  asked : Map[String, Json],
) -> @animation.Format raise @joints.JointError {
  guard asked.get("path") is Some(String(path)) &&
    !path.trim().is_empty() &&
    @utf8.encode(path).length() <= 4096 &&
    !path.iter().any(c => c.is_control()) else {
    raise Invalid(
      "`path` must name a .gif or .apng file, or a folder for PNG frames",
    )
  }
  let path = path.to_lower()
  if path.has_suffix(".png") {
    raise Invalid(
      "`path` is a .gif or .apng file, or a folder for the PNG frames (frame-0001.png, …), not one .png",
    )
  }
  if path.has_suffix(".gif") {
    Gif
  } else if path.has_suffix(".apng") {
    Apng
  } else {
    raise Invalid(
      "a folder of PNG frames is not available in the browser: give a .gif or .apng path",
    )
  }
}

///|
/// How an animation is made (`motion.export_animation`): `asked` has `path`, a .gif or .apng
/// file, and `study`, or `joint`, `from`, `to` and maybe `index`; and may have `width` and `height`
/// (16 to 4096; 800 by 500), `fps` (1 to 50; 20) and `samples`, the number of frames.
pub fn animation(
  model : @build.Model,
  asked : Map[String, Json],
) -> Animation raise @joints.JointError {
  let format = format_of(asked)
  let side = (name : String, usual) => {
    match asked.get(name) {
      None => usual
      Some(Number(n, ..)) if n >= 16 && n <= MOST_SIDE => n.round().to_int()
      _ =>
        raise @joints.JointError::Invalid("`\{name}` must be 16…4096 pixels")
    }
  }
  let width = side("width", 800)
  let height = side("height", 500)
  let fps = match asked.get("fps") {
    None => 20.0
    Some(Number(n, ..)) if n >= 1 && n <= 50 => n
    _ => raise Invalid("`fps` must be 1…50")
  }
  for name in ["view", "camera", "camera_keys", "background", "grid", "axes"] {
    if asked.contains(name) {
      raise Invalid(
        "This port can't do that yet: an animation shows what the page shows, without `\{name}`",
      )
    }
  }
  if asked.contains("back") {
    raise Invalid("`back` goes with an exploded `view`")
  }
  let assembly = model.joints()
  let (name, frames, play) = match (asked.get("study"), asked.get("joint")) {
    (Some(_), Some(_)) => raise Invalid("give `study` or `joint`, not both")
    (None, None) =>
      raise Invalid(
        "give a `study`, a `joint` with `from` and `to`, or an exploded `view`",
      )
    (Some(which), None) => {
      let studies = studies_of(assembly)
      let study = studies[find(studies, Some(which))]
      study.check(model, model.joint_setting(), assembly)
      (study.name, study.steps + 1, Study(study))
    }
    (None, Some(which)) => {
      let line = line_of(model, assembly, which, asked)
      let name = assembly.joint(line.joint).map_or("", j => j.name)
      (name, 100, Joint(line))
    }
  }
  let pixels = width * height
  let most = MOST_FRAMES.min(MOST_PIXELS / pixels)
  let n : Int32 = match asked.get("samples") {
    None => {
      let usual = if format is Gif { USUAL_GIF_PIXELS } else { MOST_PIXELS }
      frames.min(MOST_FRAMES.min(usual / pixels)).max(2)
    }
    Some(Number(n, ..)) if n >= 2 && n <= most.to_double() => n.round().to_int()
    _ =>
      raise Invalid(
        "`samples` must be 2…\{most} for \{width} × \{height} frames",
      )
  }
  let delays = @animation.delays(n, fps)
  let total = delays.fold(init=0, (a, b) => a + b)
  let by_step = play is Study(study) && study.changes_model()
  let { step, bodies, moves, stopped, } = match play {
    Study(study) if by_step =>
      {
        step: Array::makei(n, k => study.sample_step(k, n)),
        bodies: [],
        moves: [],
        stopped: { at: None, by_loop: None, by_contact: None, unmoved: [], },
      }
    Study(study) =>
      moving(model, each => study.sampled(model, n, each, on=true))
    Joint(line) => moving(model, each => line.sampled(model, n, each, on=true))
  }
  {
    name,
    format,
    width,
    height,
    fps: n.to_double() * 100 / total.to_double(),
    delays,
    step,
    by_step,
    bodies,
    moves,
    stopped,
  }
}

///|
priv enum Shown {
  Study(Study)
  Joint(Line)
}
