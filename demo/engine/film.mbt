// Saving a motion study, or one joint driven, as an animated GIF or PNG: the page draws the
// frames, this says what they show and writes the file.

///|
/// The animation being made.
let filming : Ref[@animation.Film?] = Ref(None)

///|
/// Begins an animation. `text` is an object with `path` (a name that ends in .gif or .apng) and
/// `study`, or `draft` with the fields that `study` takes with `save`, or `joint`, `from`, `to`
/// and maybe `index`; maybe `width` and `height` (16 to 4096; 800 by 500), `fps` (1 to 50; 20)
/// and `samples`, how many frames. Answers `{name, format, width, height, fps, frames, step,
/// bodies, moves, count, notes, by_step?, stopped_at?, stopped_by_loop?, stopped_by_contact?}`:
/// `bodies` and `moves` as `study_look` has them with `frames`, a move for every frame, also
/// after a stop. `count` are the numbers of the frames to draw and give to `film_count`, then
/// every frame goes to `film_frame`, in order; `film_end` has the file. With `by_step` the study
/// changes the model: there are no moves, and each frame is the design played at `step[k]`. The
/// design stays as it is. Or `{"error"}`.
#export_name("film")
pub fn film(text : String) -> String {
  filming.val = None
  let answer : Json = try {
    guard session.val is Some(s) else { raise Unfit("No design is open.") }
    guard @json.parse(text) is Object(asked) else {
      raise Unfit("This is not a request for an animation.")
    }
    let mut kept = None
    defer (if kept is Some(design) {
      s.model.design.restore(design) catch {
        _ => ()
      }
      s.model.update() catch {
        _ => ()
      }
    })
    if asked.get("draft") is Some(Object(draft)) {
      kept = Some(s.model.design.copy())
      let saved = @motion.save(s.model, draft) catch { e => raise unjointed(e) }
      asked["study"] = Json::number(saved.study.to_double())
    }
    let done = @motion.animation(s.model, asked) catch {
      e => raise unjointed(e)
    }
    guard @animation.Film::new(
        done.format,
        done.width,
        done.height,
        done.delays,
      )
      is Some(film) else {
      raise Unfit("The animation can't have this size.")
    }
    filming.val = Some(film)
    let out : Map[String, Json] = {
      "name": Json::string(done.name),
      "format": Json::string(if done.format is Gif { "gif" } else { "apng" }),
      "width": Json::number(done.width.to_double()),
      "height": Json::number(done.height.to_double()),
      "fps": Json::number(done.fps),
      "frames": Json::number(done.delays.length().to_double()),
      "step": number_list(done.step),
      "bodies": Json::array(done.bodies.map(i => Json::number(i.to_double()))),
      "moves": Json::array(
        done.moves.map(moves => {
          Json::array(moves.map(m => number_list(m.columns().flatten())))
        }),
      ),
      "count": Json::array(film.counted().map(k => Json::number(k.to_double()))),
    }
    if done.by_step {
      out["by_step"] = true
    }
    stopped_words(done.stopped, out)
    Json::object(out)
  } catch {
    e => { "error": Json::string(reason(e)) }
  }
  answer.stringify()
}

///|
/// Looks at the colours of a frame: the first `length` bytes of the memory are its pixels, RGBA,
/// rows from top to bottom. What went wrong, or "".
#export_name("film_count")
pub fn film_count(length : Int32) -> String {
  if filming.val is Some(film) && film.count(received(length)) {
    ""
  } else {
    "A frame of the animation has another size."
  }
}

///|
/// Writes the next frame, given as to `film_count`. What went wrong, or "".
#export_name("film_frame")
pub fn film_frame(length : Int32) -> String {
  if filming.val is Some(film) && film.push(received(length)) {
    ""
  } else {
    "A frame of the animation has another size, or is one too many."
  }
}

///|
/// Puts the finished file into the memory. What went wrong, or "". The animation is over either
/// way.
#export_name("film_end")
pub fn film_end() -> String {
  guard filming.val is Some(film) else { return "There is no animation." }
  filming.val = None
  guard film.finish() is Some(bytes) else {
    return "Frames of the animation are missing."
  }
  put(bytes) catch {
    e => return reason(e)
  }
  ""
}
