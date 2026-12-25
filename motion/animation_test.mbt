// Ported from the tests of `motion.export_animation` in crates/engine/src/cmd/motion_tests.rs.

///|
/// The rail with a study that moves B from 10 to 0 mm in 10 steps, B being at 10 mm, against A.
fn pushed() -> @build.Model raise {
  let model = rail()
  ignore(
    @motion.save(
      model,
      asked(
        "{\"name\":\"Push\",\"steps\":10,\"keys\":[{\"joint\":\"Rail\",\"points\":[[0,10],[10,0]]}]}",
      ),
    ),
  )
  ignore(@motion.play(model, Json::string("Push"), 0.0))
  model
}

///|
/// How far the one body that moves goes along x at each frame.
fn ways(film : @motion.Animation) -> Array[Double] raise {
  assert_eq(film.bodies, [1])
  film.moves.map(moves => (moves[0].columns()[3][0] * 1.0e6).round() / 1.0e6)
}

///|
test "an animation of a study, and of a joint" {
  let model = pushed()
  let before = model.save()
  let film = @motion.animation(
    model,
    asked(
      "{\"study\":\"Push\",\"path\":\"a.gif\",\"samples\":3,\"fps\":24,\"width\":16,\"height\":16}",
    ),
  )
  assert_eq(ways(film), [0, -5, -10])
  assert_eq((film.name, film.width, film.height), ("Push", 16, 16))
  assert_eq((film.step, film.delays), ([0, 5, 10], [4, 4, 5]))
  assert_true((film.fps - 300.0 / 13).abs() < 1.0e-12)
  // As many frames as the study has steps, and its first one; a joint has a hundred.
  let film = @motion.animation(
    model,
    asked("{\"study\":\"Push\",\"path\":\"Push.APNG\"}"),
  )
  assert_eq(
    (film.step.length(), film.width, film.height, film.fps),
    (11, 800, 500, 20),
  )
  assert_true(film.format is Apng)
  let joint = "\"joint\":\"Rail\",\"from\":10,\"to\":\"2.5*gap\",\"path\":\"a.gif\""
  let film = @motion.animation(model, asked("{\{joint},\"samples\":4}"))
  assert_eq(ways(film), [0, 5, 10, 15])
  let film = @motion.animation(model, asked("{\{joint}}"))
  assert_eq(film.step.length(), 100)
  // A large one gets fewer frames when nothing is said.
  let film = @motion.animation(
    model,
    asked("{\{joint},\"width\":1920,\"height\":1080}"),
  )
  assert_eq(film.step.length(), 32)
  assert_eq(model.save(), before)
}

///|
test "an animation goes on after a contact stops the motion" {
  let model = pushed()
  ignore(
    @motion.save(
      model,
      asked(
        "{\"study\":\"Push\",\"keys\":[{\"joint\":\"Rail\",\"points\":[[0,30],[5,5],[10,30]]}]}",
      ),
    ),
  )
  ignore(
    @motion.save_contacts(model, asked("{\"occurrences\":[\"A:1\",\"B:1\"]}")),
  )
  let film = @motion.animation(
    model,
    asked("{\"study\":\"Push\",\"path\":\"a.gif\",\"samples\":5}"),
  )
  assert_eq(ways(film), [20, 7.5, 0, 7.5, 20])
  assert_eq(film.stopped.at, Some(2))
  assert_true(film.stopped.by_contact is Some(_))
}

///|
test "a study that changes the model is drawn step by step" {
  let model = pushed()
  ignore(
    @motion.save(
      model,
      asked(
        "{\"study\":\"Push\",\"params\":[{\"step\":0,\"name\":\"gap\",\"value\":\"10\"},{\"step\":5,\"name\":\"gap\",\"value\":\"12\"}]}",
      ),
    ),
  )
  let film = @motion.animation(
    model,
    asked("{\"study\":\"Push\",\"path\":\"a.gif\",\"samples\":3}"),
  )
  assert_true(film.by_step && film.moves.is_empty())
  assert_eq(film.step, [0, 5, 10])
}

///|
test "what an animation refuses" {
  let model = pushed()
  let base = "\"study\":\"Push\",\"width\":16,\"height\":16"
  let out = []
  for
    more in [
      "", "\"path\":\"\"", "\"path\":null", "\"path\":\"one.png\"", "\"path\":\"a\\u0000b.gif\"",
      "\"path\":\"frames\"", "\"path\":\"a.gif\",\"samples\":1", "\"path\":\"a.gif\",\"samples\":1e9",
      "\"path\":\"a.gif\",\"samples\":\"many\"", "\"path\":\"a.gif\",\"width\":1e9",
      "\"path\":\"a.gif\",\"width\":-16", "\"path\":\"a.gif\",\"height\":3", "\"path\":\"a.gif\",\"fps\":0",
      "\"path\":\"a.gif\",\"fps\":1e9", "\"path\":\"a.gif\",\"study\":\"Nope\"",
      "\"path\":\"a.gif\",\"study\":null", "\"path\":\"a.gif\",\"joint\":\"Rail\"",
      "\"path\":\"a.gif\",\"back\":true", "\"path\":\"a.gif\",\"view\":\"Apart\"",
    ] {
    let text = if more == "" { "{\{base}}" } else { "{\{base},\{more}}" }
    out.push(refusal(() => ignore(@motion.animation(model, asked(text)))))
  }
  debug_inspect(
    out,
    content=(
      #|[
      #|  "`path` must name a .gif or .apng file, or a folder for PNG frames",
      #|  "`path` must name a .gif or .apng file, or a folder for PNG frames",
      #|  "`path` must name a .gif or .apng file, or a folder for PNG frames",
      #|  "`path` is a .gif or .apng file, or a folder for the PNG frames (frame-0001.png, …), not one .png",
      #|  "`path` must name a .gif or .apng file, or a folder for PNG frames",
      #|  "a folder of PNG frames is not available in the browser: give a .gif or .apng path",
      #|  "`samples` must be 2…1000 for 16 × 16 frames",
      #|  "`samples` must be 2…1000 for 16 × 16 frames",
      #|  "`samples` must be 2…1000 for 16 × 16 frames",
      #|  "`width` must be 16…4096 pixels",
      #|  "`width` must be 16…4096 pixels",
      #|  "`height` must be 16…4096 pixels",
      #|  "`fps` must be 1…50",
      #|  "`fps` must be 1…50",
      #|  "no motion study `Nope`",
      #|  "`study` must be an id or a name",
      #|  "give `study` or `joint`, not both",
      #|  "`back` goes with an exploded `view`",
      #|  "This port can't do that yet: an animation shows what the page shows, without `view`",
      #|]
    ),
  )
}
