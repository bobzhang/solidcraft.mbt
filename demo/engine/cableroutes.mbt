// Cable routes: lines through anchors on the parts, how long the cable is as they move, and what it
// runs into. The page's side is demo/web/parts/cables.js. Lengths cross in mm, anchors count from 0.

///|
fn point_of(p : @values.Vec3) -> Json {
  Json::array([p.x, p.y, p.z].map(v => Json::number(v)))
}

///|
fn count_of(n : Int32) -> Json {
  Json::number(n.to_double())
}

///|
fn maybe_point(p : @values.Vec3?) -> Json {
  match p {
    Some(p) => point_of(p)
    None => Json::null()
  }
}

///|
/// The design's cable routes with their anchors and the line of each, or `{error}`.
#export_name("cable_routes")
pub fn cable_routes() -> String {
  guard session.val is Some(s) else { return "[]" }
  let answer : Json = try {
    let lines = @routes.drawn(s.model)
    let setting = s.model.joint_setting() catch { e => raise unjointed(e) }
    Json::array(
      @routes.listed(s.model).map(one => {
        let (route, seen) = one
        let anchors = route.anchors.mapi((i, a) => {
          let told : Map[String, Json] = {
            "path": Json::array(a.path.map(whole_id)),
            "part": Json::string(copy_name(setting, a.path)),
            "radius": number(a.radius),
            "round": Json::boolean(a.round),
            "slides": Json::boolean(a.slides),
          }
          match seen[i] {
            Ok(at) => {
              told["at"] = point_of(at.at)
              told["direction"] = maybe_point(at.direction)
              told["normal"] = maybe_point(at.normal)
            }
            Err(why) => told["broken"] = Json::string(sentence(why.said()))
          }
          Json::object(told)
        })
        Json::object({
          "id": Json::string("\{route.id}"),
          "name": Json::string(route.name),
          "od": number(route.od),
          "flat": match route.ribbon {
            Some(r) =>
              Json::array([number(Some(r.width)), number(Some(r.thickness))])
            None => Json::null()
          },
          "lengths": match route.lengths {
            Some(list) => Json::array(list.map(v => number(Some(v))))
            None => Json::null()
          },
          "accepted": Json::boolean(route.accepted is Some(_)),
          "anchors": Json::array(anchors),
          "line": match lines.iter().find_first(l => l.0 == route.id) {
            Some(line) => Json::array(line.2.map(point_of))
            None => Json::null()
          },
        })
      }),
    )
  } catch {
    e => { "error": Json::string(reason(e)) }
  }
  answer.stringify()
}

///|
fn where_of(path : Json?) -> @routes.Where raise Unfit {
  guard path is Some(Array(list)) else {
    raise Unfit("Click a part for the anchor.")
  }
  Along(
    list.filter_map(id => {
      if id is Number(x, ..) {
        Some(x.to_uint64())
      } else {
        None
      }
    }),
  )
}

///|
fn anchors_of(value : Json?) -> Array[@routes.NewAnchor] raise Unfit {
  guard value is Some(Array(list)) else {
    raise Unfit("The route has no anchors.")
  }
  let out = []
  for json in list {
    guard json is Object(a) && vec(a.get("at")) is Some(point) else {
      raise Unfit("An anchor has no place.")
    }
    out.push(@routes.NewAnchor::{
      on: where_of(a.get("path")),
      point,
      radius: double_of(a.get("radius")),
      round: a.get("round") is Some(True),
      slides: a.get("slides") is Some(True),
      direction: vec(a.get("direction")),
      normal: vec(a.get("normal")),
    })
  }
  out
}

///|
/// The lengths asked for: `cut` as one of the whole cable, `lengths` as one for each stretch.
fn length_of(asked : Map[String, Json]) -> @routes.CableLength? {
  match (asked.get("cut"), asked.get("lengths")) {
    (Some(Number(x, ..)), _) => Some(Cut(x))
    (_, Some(Array(list))) =>
      Some(Spans(list.filter_map(v => double_of(Some(v)))))
    _ => None
  }
}

///|
fn ribbon_of(asked : Map[String, Json]) -> @cables.Ribbon? {
  if asked.get("flat") is Some([Number(width, ..), Number(thickness, ..)]) {
    Some({ width, thickness, })
  } else {
    None
  }
}

///|
/// Changes the cable routes: `{do: "create" or "edit", name, od, flat, cut, lengths, anchors?}`, where
/// what an edit leaves out of `anchors` stays and an empty size or length is taken off; `"accept"`
/// keeps the shape that the cable has now; `"delete"`. All but create with the `route`.
#export_name("route_do")
pub fn route_do(text : String) -> String {
  changed(solve=false, shapes=false, s => {
    guard @json.parse(text) is Object({ "do": String(what), .. } as asked) else {
      raise Unfit("Nothing was asked.")
    }
    let name = string_of(asked.get("name"))
    if what == "create" {
      @routes.create(
        s.model,
        anchors_of(asked.get("anchors")),
        name?,
        od?=double_of(asked.get("od")),
        length?=length_of(asked),
        ribbon?=ribbon_of(asked),
      )
      |> ignore
      return
    }
    let id = @routes.find(
      s.model.design,
      string_of(asked.get("route")).unwrap_or(""),
    )
    match what {
      "accept" => @routes.accept(s.model, id) |> ignore
      "delete" => @routes.delete(s.model, id)
      "rename" => @routes.edit(s.model, id, name?) |> ignore
      "edit" => {
        let anchors = if asked.get("anchors") is Some(Array(_)) {
          Some(anchors_of(asked.get("anchors")))
        } else {
          None
        }
        // Lengths that stay the same keep the installation that was accepted.
        let kept = asked.get("keep_lengths") is Some(True)
        @routes.edit(
          s.model,
          id,
          anchors?,
          name?,
          od=double_of(asked.get("od")),
          length?=if kept { None } else { Some(length_of(asked)) },
          ribbon=ribbon_of(asked),
        )
        |> ignore
      }
      _ => raise Unfit("Nothing was asked.")
    }
  })
}

///|
/// Checks a route, saved (`route`) or as it is drawn (`anchors`, `lengths`), where the parts are now or
/// along a `motion` (`{study}` or `{joint, from, to}`, with `samples`): `radius` for anchors without
/// their own, `od`, `cut` to tell what is spare, `against` as the paths of parts with `body` for the
/// cable's own shape instead of the straight tube. Nothing changes.
#export_name("route_check")
pub fn route_check(text : String) -> String {
  let answer : Json = try {
    guard session.val is Some(s) else { raise Unfit("No design is open.") }
    guard @json.parse(text) is Object(asked) else {
      raise Unfit("Nothing was asked.")
    }
    let what : @routes.Checking = match string_of(asked.get("route")) {
      Some(id) => Saved(@routes.find(s.model.design, id))
      None =>
        Unsaved(
          anchors_of(asked.get("anchors")),
          lengths=match length_of(asked) {
            Some(Spans(list)) => Some(list)
            _ => None
          },
        )
    }
    let against : @routes.Against? = match asked.get("against") {
      Some(Array([_, ..] as list)) => {
        let parts = []
        for path in list {
          parts.push(where_of(Some(path)))
        }
        Some(
          if asked.get("body") is Some(True) {
            Cable(parts)
          } else {
            Tube(parts)
          },
        )
      }
      _ => None
    }
    let motion = match asked.get("motion") {
      Some(Object(motion)) => Some(motion)
      _ => None
    }
    route_told(
      @routes.check(
        s.model,
        what,
        radius?=double_of(asked.get("radius")),
        od?=double_of(asked.get("od")),
        cut_length?=if what is Saved(_) {
          None
        } else {
          double_of(asked.get("cut"))
        },
        against?,
        motion?,
      ),
    )
  } catch {
    e => { "error": Json::string(reason(e)) }
  }
  answer.stringify()
}

///|
fn route_told(c : @routes.Checked) -> Json {
  let m = c.measured
  let told : Map[String, Json] = {
    "poses": count_of(c.points.length()),
    "shortest": number(Some(m.shortest)),
    "longest": number(Some(m.longest)),
    "shortest_at": count_of(m.shortest_sample),
    "longest_at": count_of(m.longest_sample),
    "folding": Json::array(c.folding.map(count_of)),
    "turns": Json::array(
      m.turns.map(t => {
        Json::object({
          "anchor": count_of(t.anchor),
          "degrees": number(Some(t.degrees)),
          "at": count_of(t.at_sample),
          "radius": number(t.radius),
        })
      }),
    ),
  }
  if m.excess is Some(spare) && !spare.is_empty() {
    told["spare"] = Json::array([
      number(Some(spare.iter().minimum().unwrap_or(0.0))),
      number(Some(spare.iter().maximum().unwrap_or(0.0))),
    ])
  }
  if !c.corners.is_empty() {
    told["rounded"] = match c.rounded_lengths() {
      Some((a, b)) => Json::array([number(Some(a)), number(Some(b))])
      None => Json::null()
    }
  }
  if c.rounded is Some(poses) {
    // The first pose where the corners don't fit.
    for k, pose in poses {
      let why = match pose {
        Fits(_) => continue
        Short(span~, by~) =>
          "between anchors \{span + 1} and \{span + 2} there is \{(by * 100.0).round() / 100.0} mm too little for the rounded corners"
        SpanUnclear(span~, ..) =>
          "whether the rounded corners fit between anchors \{span + 1} and \{span + 2} is too close to tell"
        FoldBack(i) | NearFoldBack(i) =>
          "at anchor \{i + 1} the cable turns straight back"
        Coincident(i) | NearCoincident(i) =>
          "anchors \{i + 1} and \{i + 2} are at one place"
      }
      told["unrounded"] = {
        "at": count_of(k),
        "why": Json::string(sentence(why)),
      }
      break
    }
  }
  if c.cable is Some(cable) {
    let found = (f : @routes.Found?) => {
      match f {
        Some(f) =>
          Json::object({
            "at": count_of(f.sample),
            "mm": number(Some(f.mm)),
            "place": point_of(f.at),
          })
        None => Json::null()
      }
    }
    let failed = []
    let mut line = None
    for k, pose in cable.poses {
      match pose {
        Solved(shape, ..) => if line is None { line = Some((k, shape)) }
        Failed(why) =>
          failed.push(
            Json::array([count_of(k), Json::string(sentence(why.said()))]),
          )
      }
    }
    told["cable"] = {
      "tightest": found(cable.tightest),
      "below_radius": match cable.below_radius {
        Some(n) => count_of(n)
        None => Json::null()
      },
      "self_contact": found(cable.self_contact),
      "failed": Json::array(failed),
      "followed_accepted": match cable.followed_accepted {
        Some(yes) => Json::boolean(yes)
        None => Json::null()
      },
      "line": match line {
        Some((_, shape)) =>
          Json::array(
            shape.spans.map(span => Json::array(span.points.map(point_of))),
          )
        None => Json::null()
      },
    }
  }
  if c.ribbon is Some(r) {
    told["flat"] = {
      "bends": Json::array(
        r.bends.map(b => {
          Json::object({
            "anchor": count_of(b.anchor),
            "degrees": number(Some(b.degrees)),
            "edgewise": Json::boolean(b.edgewise),
            "folds": Json::boolean(b.folds),
          })
        }),
      ),
      "twists": Json::array(
        r.twists.map(t => {
          Json::object({
            "from": count_of(t.from),
            "to": count_of(t.to),
            "degrees": number(Some(t.degrees)),
            "length": number(Some(t.length)),
          })
        }),
      ),
      "unlaid": Json::array(
        r.unlaid.map(u => {
          Json::array([count_of(u.0), Json::string(sentence(u.1))])
        }),
      ),
    }
  }
  if c.clearance is Some(clear) {
    told["clearance"] = {
      "nearest": match clear.nearest {
        Some((at, body, mm, place)) =>
          Json::object({
            "at": count_of(at),
            "body": Json::string(body),
            "mm": number(Some(mm)),
            "place": point_of(place),
          })
        None => Json::null()
      },
      "stopped_at": match clear.stopped_at {
        Some(k) => count_of(k)
        None => Json::null()
      },
    }
  }
  if c.overlaps is Some(o) {
    // For each body the worst that any pose says: a shared volume, then what can't be told.
    told["overlaps"] = Json::array(
      o.bodies.mapi((i, body) => {
        let told : Map[String, Json] = {
          "body": Json::string(body),
          "verdict": "apart",
        }
        let mut most = 0.0
        for k, sample in o.samples {
          match sample.get(i) {
            Some(Overlaps(volume)) if volume >= most => {
              most = volume
              told["verdict"] = "overlaps"
              told["volume"] = number(Some(volume))
              told["at"] = count_of(k)
            }
            Some(Unsure(why)) if told.get("verdict") is Some(String("apart")) => {
              told["verdict"] = "unsure"
              told["why"] = Json::string(sentence(why))
              told["at"] = count_of(k)
            }
            Some(Unchecked(why)) if told.get("verdict") is Some(String("apart")) => {
              told["verdict"] = "unchecked"
              told["why"] = Json::string(sentence(why))
              told["at"] = count_of(k)
            }
            _ => ()
          }
        }
        if o.samples.is_empty() {
          told["verdict"] = "unchecked"
        }
        Json::object(told)
      }),
    )
  }
  if c.stopped is Some(stopped) {
    stopped_words(stopped, told)
  }
  Json::object(told)
}
