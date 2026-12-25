///|
/// The control nets of the spline surfaces `faces` lie on, each `{body, face}`: for each its
/// `degree`, `count`, `knots`, `domain`, `clamped` along u and v, `control_points[i][j]` in mm,
/// `weights` alike or null, `ties` (`[i, j]` places that are one point), whether the face is
/// `trimmed` on its surface and has the `same_sense`.
fn control_nets(s : Session, fields : Map[String, Json]) -> Json raise {
  let faces = s.parts_meant(fields, "faces", "face")
  if faces.is_empty() || faces.length() > 100 {
    raise Unfit("Pick 1 to 100 faces.")
  }
  let numbers = (list : Array[Double]) => {
    Json::array(list.map(x => Json::number(x)))
  }
  let range = (r : (Double, Double)) => numbers([r.0, r.1])
  let nets : Array[Json] = faces.map(f => {
    let net = @inspect.control_net(f.2, f.3)
    {
      "body": Json::string(f.1.title),
      "face": whole(f.3),
      "surface": Json::string(
        if net.weights is None {
          "spline"
        } else {
          "rational_spline"
        },
      ),
      "degree": { "u": whole(net.degree.0), "v": whole(net.degree.1) },
      "count": {
        "u": whole(net.points.length()),
        "v": whole(net.points[0].length()),
      },
      "knots": { "u": numbers(net.knots.0), "v": numbers(net.knots.1) },
      "domain": { "u": range(net.domain.0), "v": range(net.domain.1) },
      "clamped": {
        "u": Json::boolean(net.clamped.0),
        "v": Json::boolean(net.clamped.1),
      },
      "trimmed": Json::boolean(net.trimmed),
      "same_sense": match net.forward {
        Some(forward) => Json::boolean(forward)
        None => Json::null()
      },
      "control_points": Json::array(
        net.points.map(row => Json::array(row.map(point_json))),
      ),
      "weights": match net.weights {
        Some(rows) => Json::array(rows.map(numbers))
        None => Json::null()
      },
      "ties": Json::array(
        net.ties.map(g => Json::array(g.map(p => [whole(p.0), whole(p.1)]))),
      ),
    }
  })
  {
    "nets": Json::array(nets),
    "note": "This is the net of the surface as this port builds it. SolidCraft may span the same shape with other points.",
  }
}
