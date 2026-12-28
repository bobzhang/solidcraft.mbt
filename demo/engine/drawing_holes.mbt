// What a drawing says of a drilled hole.

///|
/// The most holes of a feature that are read one by one.
const HOLES_READ : Int32 = 50

///|
/// The callouts of Hole feature `feature`, asked as `{feature, units, decimals}`:
/// `{"callouts": [{"text", "check"}], "refused": [why]}`, each text once, or `{"error"}`. What
/// is under `check` has to be shown beside the text.
#export_name("drawing_holes")
pub fn drawing_holes(text : String) -> String {
  let answer : Json = try {
    guard session.val is Some(s) && @json.parse(text) is Object(asked) else {
      raise Unfit("No design is open.")
    }
    let feature = @string.parse_uint64(
      asked_text(asked, "feature").unwrap_or(""),
    ) catch {
      _ => raise Unfit("The step is not there any more.")
    }
    let points : Array[String?] = match
      s.model.design.feature_fields(feature).get("points") {
      Some({ "ids": Array(ids), .. } as given) if ids.length() > 1 &&
        !(given is { "single": True, .. }) =>
        ids.filter_map(id => {
          match id {
            String(id) => Some(Some(id))
            _ => None
          }
        })
      _ => [None]
    }
    let style : @drawing.CalloutStyle = {
      units: asked_text(asked, "units").unwrap_or("mm"),
      decimals: asked_whole(asked, "decimals").unwrap_or(2),
      language: "en",
      count_after: false,
    }
    let read : Map[String, Array[String]] = Map([])
    let refused : Set[String] = Set([])
    if points.length() > HOLES_READ {
      refused.insert(
        "Only the first \{HOLES_READ} of its \{points.length()} holes were read.",
      )
    }
    for point in points.iter().take(HOLES_READ) {
      let called = try @drawing.hole_callout(s.model, feature, point?) catch {
        e => {
          refused.insert(reason(e))
          continue
        }
      } noraise {
        called => called
      }
      match called {
        Called(callout) => {
          let text = callout.lines(style).join("\n")
          let check = read.get_or_init(text, () => [])
          for why in callout.to_check {
            if !check.contains(why) {
              check.push(why)
            }
          }
        }
        Suppressed => refused.insert("The hole is suppressed.")
        Failed(why) | Lost(why) => refused.insert(why)
      }
    }
    {
      "callouts": Json::array(
        read
        .to_array()
        .map(entry => {
          let (text, check) = entry
          {
            "text": Json::string(text),
            "check": Json::array(check.map(why => Json::string(why))),
          }
        }),
      ),
      "refused": Json::array(refused.to_array().map(why => Json::string(why))),
    }
  } catch {
    e => { "error": Json::string(reason(e)) }
  }
  answer.stringify()
}
