// The beads of welds as bodies of the design (`to_bodies` and `bead_base` of
// `crates/engine/src/cmd/weld.rs`; the colour from `crates/feature-weld/src/weld_process.rs`).

///|
/// A bead that is a body now: its weld, the feature that holds it and the body's name.
#derive(Eq, Debug)
pub(all) struct BodyMade {
  weld : UInt64
  feature : UInt64
  body : String
}

///|
/// A weld left as it is.
#derive(Eq, Debug)
pub(all) struct NotConverted {
  id : UInt64
  name : String
  why : String
}

///|
/// Keep the beads of welds as bodies, each in a feature of its own; of every weld where none is
/// named. The welds stay, and lay no beads of their own while those bodies are there.
pub fn beads_to_bodies(
  model : @build.Model,
  ids : Array[UInt64],
) -> (Array[BodyMade], Array[NotConverted]) raise @timeline.Refused {
  let root = root_of(model)
  let welds = records_in(root)
  let ids = named(
    welds,
    if ids.is_empty() {
      welds.map(w => w.id)
    } else {
      ids
    },
  )
  let stands = weld_status(model)
  let taken : Set[String] = Set([])
  for body in World::of(model).shown {
    taken.insert(body.name)
  }
  for f in model.features() {
    taken.insert(f.name)
  }
  let skipped = []
  let kept = []
  for id in ids {
    guard welds.iter().find_first(w => w.id == id) is Some(weld) &&
      stands.iter().find_first(s => s.id == id) is Some(stand) else {
      continue
    }
    let why = match stand.status {
      Built if stand.beads.is_empty() => Some("it has no bead")
      Built => None
      _ if weld.suppressed => Some("it is suppressed")
      Converted(_) => Some("it is converted already")
      other => Some(other.told().1.unwrap_or("it has no bead"))
    }
    if why is Some(why) {
      skipped.push({ id, name: weld.name(), why, })
      continue
    }
    for k, bead in stand.beads {
      let own = "\{weld.name()} \{weld.settings.weld_type} \{k + 1}"
      let name = if taken.contains(own) {
        @design.copy_name(own, n => taken.contains(n))
      } else {
        own
      }
      taken.insert(name)
      kept.push((id, name, base_of(own, bead, bead_colour(weld.settings))))
    }
  }
  if kept.is_empty() {
    refuse(skipped.map(w => "\{w.name}: \{w.why}").join("; "))
  }
  let marker = model.marker()
  let made = @timeline.changing(model, () => {
    let features = model.design.add_features(
      kept.map(b => {
        (
          { kind: "import", title: b.1, fields: b.2, inputs: 0, bodies: 0, },
          Some(b.1),
        )
      }),
    )
    let made = kept.mapi((i, b) => {
      weld: b.0,
      feature: features[i],
      body: b.1,
    })
    model.design.keep_body_names(
      Map::from_array(made.map(b => (b.feature, [b.body]))),
    )
    let root = model.design.root()
    // bodies made before of these welds are gone: their entries say nothing more
    let entries = match root.get("weld_bodies") {
      Some(Array(items)) =>
        items.filter(item => {
          !(item is Object({ "weld": weld, .. }) &&
          whole(weld) is Some(weld) &&
          made.any(b => b.weld == weld))
        })
      _ => []
    }
    for b in made {
      entries.push({ "weld": of_id(b.weld), "feature": of_id(b.feature) })
    }
    root["weld_bodies"] = Json::array(entries)
    model.design.take_root(root)
    model.update()
    model.set_marker(marker + made.length())
    for f in model.features() {
      if f.reason() is Some(why) &&
        made.iter().find_first(b => b.feature == f.id) is Some(b) {
        refuse("\{b.body} did not come out as a body: \{why}")
      }
    }
    made
  })
  (made, skipped)
}

///|
/// The fields of a feature that holds a body as SolidCraft's own record, in its colour.
fn base_of(
  name : String,
  body : @brep.Brep,
  colour : (Byte, Byte, Byte),
) -> Map[String, Json] {
  let first : Json = Json::array([Json::number(0.0)])
  let (r, g, b) = colour
  {
    "file": Json::string(name),
    "step": "",
    "records": {
      "bodies": [
        {
          "name": Json::string(name),
          "path": [Json::string(name)],
          "color": [share(r), share(g), share(b)],
          "brep": body.to_json(),
          "face_origin": Json::array(
            body.faces.mapi((i, _) => Json::number(i.to_double())),
          ),
        },
      ],
      "tree": [
        {
          "name": Json::string(name),
          "transform": [
            [1.0, 0.0, 0.0, 0.0],
            [0.0, 1.0, 0.0, 0.0],
            [0.0, 0.0, 1.0, 0.0],
            [0.0, 0.0, 0.0, 1.0],
          ],
          "bodies": first,
          "items": first,
        },
      ],
      "native": true,
    },
  }
}

///|
/// A colour's part as a share of 255: the shortest number that is the same in single precision.
fn share(part : Byte) -> Json {
  let exact = part.to_double() / 255.0
  let single = Float::from_double(exact)
  let mut scale = 1.0
  for _ in 0..<12 {
    let short = (exact * scale).round() / scale
    if Float::from_double(short) == single {
      return Json::number(short)
    }
    scale *= 10.0
  }
  Json::number(exact)
}

///|
/// The colour a weld's beads are shown in: its own, else weld blue, with a tint of slag for the
/// processes that leave it.
pub fn bead_colour(settings : @weld.Settings) -> (Byte, Byte, Byte) {
  if settings.bead_colour is Some(own) {
    return own
  }
  let process = settings.process.unwrap_or("")
  let first = process.split("+").next().unwrap_or(process[:])
  let number = first.split("-").next().unwrap_or(first).to_owned()
  if settings.plain_texture || !(number is ("114" | "132" | "136")) {
    return (b'\x2f', b'\x6f', b'\xbf')
  }
  let mix = (a : Int32, b : Int32) => {
    (a.to_double() + (b - a).to_double() * 0.55).round().to_int().to_byte()
  }
  (mix(0x2f, 0x2c), mix(0x6f, 0x3e), mix(0xbf, 0x55))
}
