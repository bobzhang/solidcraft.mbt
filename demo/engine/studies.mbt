// Motion studies, for the page.

///|
/// What the steps of a study that changes the model are played on.
let playing : Ref[@motion.Playing?] = Ref(None)

///|
fn optional_texts(texts : Array[String?]) -> Json {
  Json::array(
    texts.map(text => {
      match text {
        Some(text) => Json::string(text)
        None => Json::null()
      }
    }),
  )
}

///|
/// The motion studies: `[{id, name, steps, keys, configs, params, errors}]`, the keys with values in
/// degrees and mm as `study` takes them: `{joint, joint_name, index, unit, points: [[step, value]],
/// expressions?, easings?, curves?}`. Or `{"error"}`.
#export_name("studies")
pub fn studies() -> String {
  let answer : Json = try {
    guard session.val is Some(s) else { raise Unfit("No design is open.") }
    let list = @motion.list(s.model) catch { e => raise unjointed(e) }
    let step = (n : Int32) => Json::number(n.to_double())
    Json::array(
      list.map(one => {
        let (study, keys, errors) = one
        Json::object({
          "id": Json::number(study.id.to_double()),
          "name": Json::string(study.name),
          "steps": step(study.steps),
          "keys": Json::array(
            keys.map(key => {
              let out : Map[String, Json] = {
                "joint": Json::number(key.joint.to_double()),
                "joint_name": Json::string(key.joint_name),
                "index": step(key.index),
                "unit": Json::string(if key.angle { "deg" } else { "mm" }),
                "points": Json::array(
                  key.points.map(p => {
                    Json::array([Json::number(p.0), Json::number(p.1)])
                  }),
                ),
              }
              if !key.expressions.is_empty() {
                out["expressions"] = optional_texts(key.expressions)
              }
              if !key.easings.is_empty() {
                out["easings"] = texts(key.easings.map(e => e.name()))
              }
              if !key.curves.is_empty() {
                out["curves"] = optional_texts(key.curves)
              }
              Json::object(out)
            }),
          ),
          "configs": Json::array(
            study.configs.map(c => {
              "step": step(c.0),
              "config": Json::string(c.1),
            }),
          ),
          "params": Json::array(
            study.params.map(p => {
              "step": step(p.0),
              "name": Json::string(p.1),
              "value": Json::string(p.2),
            }),
          ),
          "errors": texts(errors),
        })
      }),
    )
  } catch {
    e => { "error": Json::string(reason(e)) }
  } noraise {
    out => out
  }
  answer.stringify()
}

///|
/// The study and the step asked for.
fn play_asked(s : Session, asked : Map[String, Json]) -> @motion.Played raise {
  guard asked.get("step") is Some(Number(step, ..)) else {
    raise Unfit("`step` must be a number")
  }
  @motion.play(
    s.model,
    asked.get("study").unwrap_or(Json::null()),
    step,
    playing?=playing.val,
  ) catch {
    e => raise unjointed(e)
  }
}

///|
/// Does something with the motion studies; `text` is an object with `act`:
/// - `save`: makes one, or with `study` (its id or name) changes that: `name`, `steps`, `keys`
///   (`[{joint, index, points: [[step, value]], easings?, curves?, expressions?}]`, values in
///   degrees and mm or as expressions), `configs` (`[{step, config}]`), `params`
///   (`[{step, name, value}]`). Answers `{study, name, steps, keys, warnings}`;
/// - `play`: `study` and `step`, puts the joints where they are at that step. Answers
///   `{step, values: [{joint, values}], moved, notes, conflicts}`;
/// - `delete`: `study`. Answers `{deleted}`.
/// Or `{"error"}`.
#export_name("study")
pub fn study(text : String) -> String {
  joint_change(s => {
    guard @json.parse(text) is Object(asked) else {
      raise Unfit("This is not a request for a motion study.")
    }
    match asked.get("act") {
      Some("save") => {
        let saved = @motion.save(s.model, asked) catch {
          e => raise unjointed(e)
        }
        {
          "study": Json::number(saved.study.to_double()),
          "name": Json::string(saved.name),
          "steps": Json::number(saved.steps.to_double()),
          "keys": Json::number(saved.keys.to_double()),
          "warnings": texts(saved.warnings),
        }
      }
      Some("play") => {
        let done = play_asked(s, asked)
        playing.val = done.playing
        let notes = done.unmoved.map(u => u.1)
        if done.stopped_by_contact is Some((a, b, _)) {
          notes.push("The parts stop where \{a} and \{b} touch.")
        }
        if done.stopped_by_loop is Some((name, far)) {
          notes.push(
            "The parts stop \{(far * 100.0).round().to_int()} % of the way: the loop at \{name} can't close further",
          )
        }
        {
          "step": Json::number(done.step),
          "values": Json::array(
            done.values.map(v => {
              "joint": Json::number(v.0.to_double()),
              "values": Json::array(v.1.map(x => Json::number(x))),
            }),
          ),
          "moved": Json::boolean(done.moved),
          "notes": texts(notes.map(sentence)),
          "conflicts": Json::number(done.conflicts.to_double()),
        }
      }
      Some("delete") => {
        let name = @motion.delete(
          s.model,
          asked.get("study").unwrap_or(Json::null()),
        ) catch {
          e => raise unjointed(e)
        }
        { "deleted": Json::string(name) }
      }
      _ => raise Unfit("`act` must be `save`, `play` or `delete`")
    }
  })
}

///|
/// Shows a step of a study only, until `untry`: `text` is `{study, step}`, or `{draft, step}` as
/// `study_look` takes it. Of a study that changes
/// the model too.
#export_name("study_try")
pub fn study_try(text : String) -> String {
  joint_try(s => {
    guard @json.parse(text) is Object(asked) else {
      raise Unfit("This is not a step of a motion study.")
    }
    if asked.get("draft") is Some(Object(draft)) {
      let saved = @motion.save(s.model, draft) catch { e => raise unjointed(e) }
      asked["study"] = Json::number(saved.study.to_double())
    }
    ignore(play_asked(s, asked))
  })
}

///|
fn number_list(list : Array[Double]) -> Json {
  Json::array(list.map(x => Json::number(x)))
}

///|
fn vectors(list : Array[@values.Vec3]) -> Json {
  Json::array(list.map(v => number_list([v.x, v.y, v.z])))
}

///|
/// Where the samples ended early and why, and what can't move.
fn stopped_words(stopped : @motion.Stopped, into : Map[String, Json]) -> Unit {
  if stopped.at is Some(k) {
    into["stopped_at"] = Json::number(k.to_double())
  }
  if stopped.by_loop is Some((name, far)) {
    into["stopped_by_loop"] = {
      "joint": Json::string(name),
      "fraction": Json::number(far),
    }
  }
  if stopped.by_contact is Some((a, b, far)) {
    into["stopped_by_contact"] = {
      "a": Json::string(a),
      "b": Json::string(b),
      "fraction": Json::number(far),
    }
  }
  into["notes"] = texts(stopped.unmoved.map(u => sentence(u.1)))
}

///|
/// Samples a motion on a copy: the design stays as it is. `text` is an object with `act`:
/// - `frames`: `study`, maybe `samples` (2 to 1000): an animation in one call. Answers `{study,
///   step, bodies, moves, notes}`: `bodies` are the places in `state().bodies` of those that move,
///   and `moves[k][n]` the 16 numbers, column by column, that take `bodies[n]` from where it is
///   drawn now to where it is at `step[k]`. Refused for a study that changes the model;
/// - `plot`: `study`; maybe `joints` (ids or names), `occurrence` and `point` (a world point of
///   that part), `samples` (3 to 1000), `duration` in seconds. Answers `{study, steps, samples,
///   step, time?, joints: [{joint, name, index, dof, unit, value, velocity, acceleration}],
///   point?: {occurrence, position, velocity, acceleration, speed}, notes}`, per second with a
///   duration, else per step;
/// - `trace`: `occurrence` and `point`, with `study`, or `joint`, `from`, `to` and maybe `index`;
///   `samples` (2 to 500). Answers `{occurrence, points, notes}`;
/// - `interference`: `study`, maybe `occurrences` and `against` (ids or names), `samples` (2 to
///   1000), `depth` (true: also how deep). Answers `{study, steps, clear, pairs, samples,
///   collisions: [{a, b, steps: [[from, to]], volume, depth, deepest}], intended: [[a, b, why]],
///   unchecked?, notes}`; `depth` in mm, null when not asked for or not known;
/// - `export`: `study`, maybe `samples` (2 to 10000). Answers `{study, steps, samples, csv, notes}`.
/// In place of `study`, `draft` has the fields that `study` takes with `save`: one that isn't kept yet.
/// Where a loop can't close further, plots and traces end, with `stopped_at` and
/// `stopped_by_loop`. Or `{"error"}`.
#export_name("study_look")
pub fn study_look(text : String) -> String {
  let answer : Json = try {
    guard session.val is Some(s) else { raise Unfit("No design is open.") }
    guard @json.parse(text) is Object(asked) else {
      raise Unfit("This is not a request for a motion study.")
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
    let out : Map[String, Json] = Map([])
    match asked.get("act") {
      Some("plot") => {
        let plot = @motion.plot(s.model, asked) catch {
          e => raise unjointed(e)
        }
        out["study"] = Json::string(plot.study.name)
        out["steps"] = Json::number(plot.study.steps.to_double())
        out["samples"] = Json::number(plot.step.length().to_double())
        out["step"] = number_list(plot.step)
        if plot.time is Some(time) {
          out["time"] = number_list(time)
        }
        out["joints"] = Json::array(
          plot.joints.map(j => {
            "joint": Json::number(j.joint.to_double()),
            "name": Json::string(j.name),
            "index": Json::number(j.index.to_double()),
            "dof": Json::string(j.dof),
            "unit": Json::string(if j.angle { "deg" } else { "mm" }),
            "value": number_list(j.value),
            "velocity": number_list(j.velocity),
            "acceleration": number_list(j.acceleration),
          }),
        )
        if plot.point is Some(p) {
          out["point"] = {
            "occurrence": Json::string(p.occurrence),
            "position": vectors(p.position),
            "velocity": vectors(p.velocity),
            "acceleration": vectors(p.acceleration),
            "speed": number_list(p.velocity.map(@motion.long)),
          }
        }
        stopped_words(plot.stopped, out)
      }
      Some("frames") => {
        let done = @motion.frames(s.model, asked) catch {
          e => raise unjointed(e)
        }
        out["study"] = Json::string(done.study.name)
        out["step"] = number_list(done.step)
        out["bodies"] = Json::array(
          done.bodies.map(i => Json::number(i.to_double())),
        )
        out["moves"] = Json::array(
          done.moves.map(moves => {
            Json::array(moves.map(m => number_list(m.columns().flatten())))
          }),
        )
        stopped_words(done.stopped, out)
      }
      Some("trace") => {
        let trace = @motion.trace(s.model, asked) catch {
          e => raise unjointed(e)
        }
        out["occurrence"] = Json::string(trace.occurrence)
        out["points"] = vectors(trace.points)
        stopped_words(trace.stopped, out)
      }
      Some("export") => {
        let (study, samples, unmoved) = @motion.placements(s.model, asked) catch {
          e => raise unjointed(e)
        }
        out["study"] = Json::string(study.name)
        out["steps"] = Json::number(study.steps.to_double())
        out["samples"] = Json::number(samples.length().to_double())
        out["csv"] = Json::string(@motion.csv(samples))
        out["notes"] = texts(unmoved.map(u => sentence(u.1)))
      }
      Some("interference") => {
        let done = @motion.interference(s.model, asked) catch {
          e => raise unjointed(e)
        }
        out["study"] = Json::string(done.study.name)
        out["steps"] = Json::number(done.study.steps.to_double())
        out["clear"] = Json::boolean(done.clear)
        out["pairs"] = Json::number(done.pairs.to_double())
        out["samples"] = Json::number(done.samples.to_double())
        out["collisions"] = Json::array(
          done.collisions.map(c => {
            "a": Json::string(c.a),
            "b": Json::string(c.b),
            "steps": Json::array(c.steps.map(s => number_list([s.0, s.1]))),
            "volume": Json::number(c.volume),
            "depth": c.depth.map_or(Json::null(), d => Json::number(d)),
            "deepest": Json::number(c.deepest),
          }),
        )
        out["intended"] = Json::array(
          done.intended.map(i => texts([i.0, i.1, i.2])),
        )
        stopped_words(done.stopped, out)
        if !done.unchecked.is_empty() {
          out["unchecked"] = texts(done.unchecked)
        }
      }
      _ =>
        raise Unfit(
          "`act` must be `frames`, `plot`, `trace`, `export` or `interference`",
        )
    }
    Json::object(out)
  } catch {
    e => { "error": Json::string(reason(e)) }
  }
  answer.stringify()
}

///|
/// Does something with contact sets: parts that stop each other when joints move them. `text` is an
/// object with `act`:
/// - `list`: answers the state;
/// - `save`: makes a set of `occurrences` (ids or names, two or more), or with `set` (its id or
///   name) changes that: `name`, `occurrences`, `suppressed`. A new one turns contact on;
/// - `delete`: `set`;
/// - `use`: `which` is `sets`, `all` (every part stops every other) or `off`;
/// - `check`: adds `collisions`, `[[name, name]]`: the parts of the sets that are in each other now.
/// Answers `{enabled, all, sets: [{id, name, occurrences, suppressed}]}` or `{"error"}`.
#export_name("contact")
pub fn contact(text : String) -> String {
  let asked = @json.parse(text) catch { _ => Json::null() }
  let act = match asked {
    Object({ "act": String(act), .. }) => act
    _ => ""
  }
  if act == "list" || act == "check" {
    let answer : Json = try {
      guard session.val is Some(s) else { raise Unfit("No design is open.") }
      let out = contact_state(s)
      if act == "check" {
        let found = s.model.contacts() catch { e => raise unjointed(e) }
        out["collisions"] = Json::array(found.map(two => texts([two.0, two.1])))
      }
      Json::object(out)
    } catch {
      e => { "error": Json::string(reason(e)) }
    }
    return answer.stringify()
  }
  joint_change(s => {
    guard asked is Object(asked) else {
      raise Unfit("This is not a request for contact sets.")
    }
    let which = asked.get("which")
    try {
      match act {
        "save" => ignore(@motion.save_contacts(s.model, asked))
        "delete" =>
          ignore(
            @motion.delete_contacts(
              s.model,
              asked.get("set").unwrap_or(Json::null()),
            ),
          )
        "use" =>
          @motion.use_contacts(
            s.model,
            match which {
              Some(String("sets")) => Sets
              Some(String("all")) => All
              Some(String("off")) => Off
              _ =>
                raise @joints.JointError::Invalid(
                  "`which` must be `sets`, `all` or `off`",
                )
            },
          )
        _ =>
          raise @joints.JointError::Invalid(
            "`act` must be `list`, `save`, `delete`, `use` or `check`",
          )
      }
    } catch {
      e => raise unjointed(e)
    }
    Json::object(contact_state(s))
  })
}

///|
fn contact_state(s : Session) -> Map[String, Json] raise {
  let now = @motion.contacts(s.model) catch { e => raise unjointed(e) }
  {
    "enabled": Json::boolean(now.enabled),
    "all": Json::boolean(now.all),
    "sets": Json::array(
      now.sets.map(set => {
        "id": Json::number(set.id.to_double()),
        "name": Json::string(set.name),
        "occurrences": Json::array(
          set.occurrences.map(id => Json::number(id.to_double())),
        ),
        "suppressed": Json::boolean(set.suppressed),
      }),
    ),
  }
}
