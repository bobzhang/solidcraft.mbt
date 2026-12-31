// Point clouds: scanned points in the design, to look at, to draw over and to measure a body against.
// The page's side is demo/web/parts/clouds.js.

///|
/// The clouds as they were read last, so that their numbers needn't be read again.
let clouds_read : Ref[Array[@clouds.PointCloud]] = Ref([])

///|
/// The numbers of the clouds in `clouds_read`: another one wherever the points are others.
let clouds_stamps : Ref[Array[Int32]] = Ref([])

///|
let cloud_stamp : Ref[Int32] = Ref(0)

///|
/// What reading a file said beside the cloud.
let clouds_said : Ref[Array[String]] = Ref([])

///|
fn clouds_of(s : Session) -> Array[@clouds.PointCloud] raise {
  let list = @clouds.point_clouds(s.model.design, known=clouds_read.val)
  let stamps = list.map(c => {
    match
      clouds_read.val.search_by(old => physical_equal(old.points, c.points)) {
      Some(at) => clouds_stamps.val[at]
      None => {
        cloud_stamp.val += 1
        cloud_stamp.val
      }
    }
  })
  clouds_read.val = list
  clouds_stamps.val = stamps
  list
}

///|
fn cloud_at(s : Session, id : Json?) -> @clouds.PointCloud raise {
  guard clouds_of(s).iter().find_first(c => id == Some(Json::string("\{c.id}")))
    is Some(c) else {
    raise Unfit("That point cloud is not there any more.")
  }
  c
}

///|
fn pair_of(value : (Double, Double)?) -> Json {
  match value {
    Some((lo, hi)) => Json::array([number(Some(lo)), number(Some(hi))])
    None => Json::null()
  }
}

///|
/// The design's point clouds, or `{error}`.
#export_name("clouds")
pub fn clouds() -> String {
  guard session.val is Some(s) else { return "[]" }
  let list = clouds_of(s) catch {
    e => return Json::object({ "error": Json::string(reason(e)) }).stringify()
  }
  Json::array(list.mapi((i, c) => cloud_told(c, clouds_stamps.val[i]))).stringify()
}

///|
fn cloud_told(c : @clouds.PointCloud, stamp : Int32) -> Json {
  let point = (p : @values.Vec3) => {
    Json::array([p.x, p.y, p.z].map(v => Json::number(v)))
  }
  let bytes = (r : Byte, g : Byte, b : Byte) => {
    Json::array([r, g, b].map(v => Json::number(v.to_int().to_double())))
  }
  let keep = (f : @clouds.Filter) => {
    let told : Map[String, Json] = { "property": Json::string(f.property) }
    match f.keep {
      Range(lo, hi) => told["range"] = pair_of(Some((lo, hi)))
      Values(list) =>
        told["values"] = Json::array(list.map(v => Json::number(v.to_double())))
    }
    Json::object(told)
  }
  let property = (name : String) => {
    let told : Map[String, Json] = {
      "name": Json::string(name),
      "span": pair_of(c.span(name)),
    }
    if c.complex.names(name) is Some(names) {
      told["labels"] = Json::array(
        names.values.map(v => {
          Json::array([
            Json::number(v.0.to_double()),
            Json::string(v.1),
            {
              let (r, g, b) = @clouds.label_color(v.0.to_double())
              bytes(r, g, b)
            },
          ])
        }),
      )
    }
    Json::object(told)
  }
  Json::object({
    "id": Json::string("\{c.id}"),
    "stamp": Json::number(stamp.to_double()),
    "matrix": Json::array(c.matrix().map(v => Json::number(v))),
    "name": Json::string(c.name),
    "file": Json::string(c.file),
    "points": Json::number(c.length().to_double()),
    "in_file": Json::number(c.source_points.to_double()),
    "lines": Json::number(c.complex.segment_count().to_double()),
    "triangles": Json::number(c.complex.triangle_count().to_double()),
    "units": Json::string(c.units),
    "up": Json::string(if c.up == Y { "Y" } else { "Z" }),
    "visible": Json::boolean(c.visible),
    "size": Json::number(c.point_size),
    "by": Json::string(
      match c.color_by {
        Property => c.color_property.unwrap_or("height")
        other => other.key()
      },
    ),
    "own": Json::boolean(c.colors.length() > 0),
    "color": match c.color {
      Some(k) => {
        let byte = (v : Float) => (v.to_double() * 255.0).round()
        Json::array([k.r, k.g, k.b].map(v => Json::number(byte(v))))
      }
      None => Json::null()
    },
    "range": pair_of(c.height_range),
    "shown_range": pair_of(c.color_range()),
    "properties": Json::array(c.property_names().map(property)),
    "filters": Json::array(c.filters.map(keep)),
    "bounds": match c.bounds() {
      Some((lo, hi)) => Json::array([point(lo), point(hi)])
      None => Json::null()
    },
    "precision": Json::number(c.precision()),
  })
}

///|
/// Puts what there is to draw of a cloud into the memory: the number of dots, lines and triangles, where
/// the positions are measured from (x, y and z, each as a coarse number and what is missing of it), the
/// positions of each kind, then their colours, three bytes each.
#export_name("cloud_drawn")
pub fn cloud_drawn(id : String) -> String {
  exported_size.val = 0
  guard session.val is Some(s) else { return "No design is open." }
  try {
    let d = cloud_at(s, Some(Json::string(id))).drawn()
    let kinds = [
      (d.dots, d.dot_colors),
      (d.lines, d.line_colors),
      (d.triangles, d.triangle_colors),
    ]
    let mut size = 36
    for kind in kinds {
      size += kind.0.length() * 4 + kind.1.length()
    }
    guard reserve(size) else {
      raise Unfit("The cloud has too many points for the browser's memory.")
    }
    let out = Writer::{ at: 0, }
    out.int(d.dots.length() / 3)
    out.int(d.lines.length() / 6)
    out.int(d.triangles.length() / 9)
    for v in [d.origin.x, d.origin.y, d.origin.z] {
      let whole = (v / 262144.0).round() * 262144.0
      out.float(whole)
      out.float(v - whole)
    }
    for kind in kinds {
      for v in kind.0 {
        out.float(v.to_double())
      }
    }
    for kind in kinds {
      for v in kind.1 {
        store_byte(out.at, v)
        out.at += 1
      }
    }
    exported_size.val = size
    ""
  } catch {
    e => reason(e)
  }
}

///|
/// What reading the last file said, as a list of sentences.
#export_name("clouds_told")
pub fn clouds_told() -> String {
  Json::array(clouds_said.val.map(t => Json::string(sentence(t)))).stringify()
}

///|
fn double_of(value : Json?) -> Double? {
  if value is Some(Number(x, ..)) {
    Some(x)
  } else {
    None
  }
}

///|
fn string_of(value : Json?) -> String? {
  if value is Some(String(x)) {
    Some(x)
  } else {
    None
  }
}

///|
/// How the page says that a cloud is to look; what is left out stays.
priv struct Looks {
  size : Double?
  by : String?
  color : @clouds.Color??
  range : (Double, Double)??
  filters : Array[@clouds.Filter]?
}

///|
fn Looks::of(asked : Map[String, Json]) -> Looks raise Unfit {
  let color = match asked.get("color") {
    Some(Array([Number(r, ..), Number(g, ..), Number(b, ..)])) => {
      let part = v => Float::from_double(v / 255.0)
      Some(Some(@clouds.Color::{ r: part(r), g: part(g), b: part(b), }))
    }
    Some(Null) => Some(None)
    _ => None
  }
  let range = match asked.get("range") {
    Some(Array([Number(lo, ..), Number(hi, ..)])) => Some(Some((lo, hi)))
    Some(Null) => Some(None)
    _ => None
  }
  let filters = match asked.get("filters") {
    Some(Array(list)) => {
      let filters = []
      for json in list {
        match json {
          {
            "property": String(property),
            "range": [Number(lo, ..), Number(hi, ..)],
            ..
          } => filters.push(@clouds.Filter::{ property, keep: Range(lo, hi), })
          { "property": String(property), "values": Array(values), .. } =>
            filters.push(@clouds.Filter::{
              property,
              keep: Values(
                values.filter_map(v => {
                  if v is Number(x, ..) {
                    Some(x.to_int())
                  } else {
                    None
                  }
                }),
              ),
            })
          _ => raise Unfit("A filter needs a property and what to keep of it.")
        }
      }
      Some(filters)
    }
    _ => None
  }
  {
    size: double_of(asked.get("size")),
    by: string_of(asked.get("by")),
    color,
    range,
    filters,
  }
}

///|
/// Changes the clouds: `{do: "insert" or "reload"}` with the file's `length` bytes in the memory and its
/// name as `file`, `"edit"` or `"delete"`; all but insert with the `cloud`.
#export_name("cloud_do")
pub fn cloud_do(length : Int32, text : String) -> String {
  let bytes = received(length)
  clouds_said.val = []
  changed(solve=false, shapes=false, s => {
    guard @json.parse(text) is Object({ "do": String(what), .. } as asked) else {
      raise Unfit("Nothing was asked.")
    }
    let design = s.model.design
    let file = string_of(asked.get("file")).unwrap_or("")
    let up : @clouds.Up? = match asked.get("up") {
      Some(String("Y")) => Some(Y)
      Some(String("Z")) => Some(Z)
      _ => None
    }
    if what == "insert" {
      let read = @clouds.insert(
        design,
        bytes,
        file,
        unit?=string_of(asked.get("unit")),
        up=up.unwrap_or(Z),
        center=asked.get("center") is Some(True),
        most=match double_of(asked.get("most")) {
          Some(n) => n.to_int()
          None => @clouds.USUAL_POINTS
        },
      ) catch {
        // Its words begin with the name of the file.
        @timeline.Refused(why) => raise Unfit("The file \{why}")
      }
      clouds_said.val = read.said
      return
    }
    let id = cloud_at(s, asked.get("cloud")).id
    match what {
      "reload" => {
        let read = @clouds.reload(design, id, bytes, file~)
        clouds_said.val = read.said
      }
      "delete" => @clouds.delete(design, id)
      "edit" => {
        let looks = Looks::of(asked)
        @clouds.edit(
          design,
          id,
          name?=string_of(asked.get("name")),
          visible?=match asked.get("visible") {
            Some(True) => Some(true)
            Some(False) => Some(false)
            _ => None
          },
          unit?=string_of(asked.get("unit")),
          up?,
          matrix?=asked.get("matrix"),
          point_size?=looks.size,
          color_by?=looks.by,
          color?=looks.color,
          color_range?=looks.range,
          filters?=looks.filters,
          known=clouds_read.val,
        )
        |> ignore
      }
      _ => raise Unfit("Nothing was asked.")
    }
  })
}

///|
/// How far a cloud's points are from a body, or from its `faces`: `{cloud, body, faces?, tolerance?,
/// signed?}`, lengths in mm. `points` are those measured, each with its distance.
#export_name("cloud_deviation")
pub fn cloud_deviation(text : String) -> String {
  try {
    guard session.val is Some(s) else { raise Unfit("No design is open.") }
    guard @json.parse(text) is Object(asked) else {
      raise Unfit("Nothing was asked.")
    }
    let cloud = cloud_at(s, asked.get("cloud"))
    guard asked.get("body") is Some(String(key)) &&
      s.shown.iter().find_first(b => b.key == key) is Some(body) else {
      raise Unfit("Choose a body to compare it with.")
    }
    let faces : ArrayView[Int32]? = match asked.get("faces") {
      Some(Array([_, ..] as list)) =>
        Some(
          list.filter_map(v => {
            if v is Number(x, ..) {
              Some(x.to_int())
            } else {
              None
            }
          }),
        )
      _ => None
    }
    let d = cloud.deviation(
      s.model,
      body.name,
      faces?,
      tolerance=double_of(asked.get("tolerance")).unwrap_or(
        @inspect.SCAN_TOLERANCE,
      ),
      signed?=match asked.get("signed") {
        Some(True) => Some(true)
        Some(False) => Some(false)
        _ => None
      },
    )
    let point = (p : @values.Vec3) => {
      Json::array([p.x, p.y, p.z].map(v => Json::number(v)))
    }
    let whole = (n : Int32) => Json::number(n.to_double())
    let maybe = (n : Int32?) => {
      match n {
        Some(n) => whole(n)
        None => Json::null()
      }
    }
    Json::object({
      "signed": Json::boolean(d.signed),
      "tolerance": number(Some(d.tolerance)),
      "step": whole(d.step),
      "sampled": whole(d.sampled),
      "measured": whole(d.measured),
      "failed": whole(d.failed),
      "mean_abs": number(d.mean_abs),
      "mean_signed": number(d.mean_signed),
      "rms": number(d.rms),
      "max_abs": number(d.max_abs),
      "within": whole(d.within),
      "outside": maybe(d.outside),
      "inside": maybe(d.inside),
      "on_boundary": maybe(d.on_boundary),
      "worst": Json::array(
        d.worst.map(w => {
          Json::object({
            "point": point(w.point),
            "closest": point(w.closest),
            "distance": number(Some(w.distance)),
          })
        }),
      ),
      "said": Json::array(d.said.map(t => Json::string(sentence(t)))),
      "points": Json::array(
        d.distances.mapi((i, away) => {
          let p = cloud.point(i * d.step)
          Json::array([
            number(Some(p.x)),
            number(Some(p.y)),
            number(Some(p.z)),
            number(away),
          ])
        }),
      ),
    }).stringify()
  } catch {
    e => Json::object({ "error": Json::string(reason(e)) }).stringify()
  }
}
