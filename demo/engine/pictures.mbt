///|
/// How well the outline of bodies matches the part in a picture (`inspect.compare_picture`): `length`
/// bytes from the memory, four for each of `width` by `height` pixels. `text` says which bodies and
/// from where as `silhouette` takes it, and `fit` ("width" or "height"), `whole` (the picture, or
/// what `crop` leaves of it, is the part) and `crop` (`[left, top, width, height]` as shares of the
/// picture). The answer is `{overlap, edges: {top, bottom, left, right}, aspect_mismatch, mm_per_px,
/// overlay: {width, height, rows}}`, or `{error}`: each edge how far, in mm, the bodies reach past
/// the picture at nine places, null where one of the two has nothing; each row of the overlay a
/// list of stretches `[pixels, what]`, `what` 0 for nothing, 1 for the picture's part, 2 for the bodies.
#export_name("compare_picture")
pub fn compare_picture(
  length : Int32,
  width : Int32,
  height : Int32,
  text : String,
) -> String {
  let answer : Json = try {
    guard session.val is Some(s) && @json.parse(text) is Object(fields) else {
      raise Unfit("Nothing was asked.")
    }
    let (model, _, plain) = outlined(s, fields)
    let crop = match fields.get("crop") {
      None | Some(Null) => None
      Some([Number(x, ..), Number(y, ..), Number(w, ..), Number(h, ..)]) =>
        Some(@inspect.Crop::Fraction(x, y, w, h))
      _ => raise Unfit("The part of the picture is four numbers.")
    }
    let fit : @inspect.PictureFit = match fields.get("fit") {
      None | Some("width") => Width
      Some("height") => Height
      _ => raise Unfit("The size is taken from the width or the height.")
    }
    let found = @inspect.compare_picture(
      model,
      received(length),
      width,
      height,
      crop?,
      whole=flag_in(fields, "whole"),
      fit~,
    )
    let short = (x : Double) => Json::number((x * 1.0e4).round() / 1.0e4 + 0.0)
    let side = (all : Array[Double?]) => {
      Json::array(all.map(x => x.map(short).unwrap_or(Json::null())))
    }
    let (w, h, pixels) = found.overlay()
    let rows = Array::makei(h, y => {
      let row = []
      let mut run = 0
      let mut was = 0
      for x in 0..<w {
        let at = (y * w + x) * 4
        // The bodies are red, the picture's part blue, the rest nearly white.
        let what = match (pixels[at].to_int(), pixels[at + 2].to_int()) {
          (r, b) if r > 200 && b > 200 => 0
          (r, b) if r < b => 1
          _ => 2
        }
        if what != was && run > 0 {
          row.push(Json::array([whole(run), whole(was)]))
          run = 0
        }
        was = what
        run += 1
      }
      row.push(Json::array([whole(run), whole(was)]))
      Json::array(row)
    })
    let size = found.size()
    let out : Map[String, Json] = {
      "overlap": short(found.overlap),
      "edges": {
        "top": side(found.top),
        "bottom": side(found.bottom),
        "left": side(found.left),
        "right": side(found.right),
      },
      "aspect_mismatch": short(found.aspect_mismatch),
      "mm_per_px": [short(found.mm_per_px.0), short(found.mm_per_px.1)],
      "part": [whole(size.0), whole(size.1)],
      "overlay": {
        "width": whole(w),
        "height": whole(h),
        "rows": Json::array(rows),
      },
    }
    if !plain.is_empty() {
      out["perforations_left_out"] = Json::array(plain)
    }
    Json::object(out)
  } catch {
    e => Json::object({ "error": Json::string(reason(e)) })
  }
  answer.stringify()
}
