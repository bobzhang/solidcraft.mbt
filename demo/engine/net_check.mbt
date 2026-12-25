///|
/// `control_net_check`: the findings on the control net of the spline surface that `face` of
/// `body` lies on. `tolerance_mm`, by default 0.2 for print, is how far it may move. The answer
/// has the names the original's has.
fn control_net_check(s : Session, fields : Map[String, Json]) -> Json raise {
  let (_, body, brep) = s.body_meant(fields.get("body"))
  guard fields.get("face") is Some(Number(at, ..)) &&
    at == at.floor() &&
    at >= 0.0 &&
    at < brep.faces.length().to_double() else {
    raise Unfit(
      "\{body.title} has \{brep.faces.length()} faces, numbered from 0: say which `face`",
    )
  }
  let tolerance = match fields.get("tolerance_mm") {
    None | Some(Null) => 0.2
    Some(Number(t, ..)) if t > 0.0 && t <= 100.0 => t
    _ => raise Unfit("`tolerance_mm` is more than 0 and at most 100")
  }
  let found = @inspect.check_net(brep, at.to_int(), tolerance)
  let net = found.net
  let pair = (p : (Int32, Int32)) => Json::array([whole(p.0), whole(p.1)])
  let both = (p : (Int32, Int32)) => {
    Json::object({ "u": whole(p.0), "v": whole(p.1) })
  }
  let findings : Array[Json] = found.near.map(p => {
    "id": Json::string("near_coincident:\{p.a.0}.\{p.a.1}-\{p.b.0}.\{p.b.1}"),
    "kind": "near_coincident",
    "points": [pair(p.a), pair(p.b)],
    "distance_mm": Json::number(p.distance),
    "at": point_json(p.midpoint),
    "join_moves_at_most_mm": match p.join_bound {
      Some(b) => Json::number(b)
      None => Json::null()
    },
    "within_tolerance": match p.join_bound {
      Some(b) => Json::boolean(b <= tolerance)
      None => Json::null()
    },
  })
  for c in found.creases {
    let way = if c.across_u { "u" } else { "v" }
    findings.push({
      "id": Json::string(
        "uneven_crease:\{way}\{c.lines.0}-\{c.lines.1}:\{c.run.0}-\{c.run.1}",
      ),
      "kind": "uneven_crease",
      "direction": Json::string(way),
      "lines": pair(c.lines),
      "run": pair(c.run),
      "gaps": Json::array(
        c.gaps.map(g => {
          "index": whole(g.0),
          "position_mm": Json::number(g.1),
          "gap_mm": Json::number(g.2),
        }),
      ),
      "law": {
        "trend": match c.law.trend {
          Steady => "steady"
          Rising => "rising"
          Falling => "falling"
          Turning => "turning"
        },
        "start_mm": Json::number(c.law.start),
        "end_mm": Json::number(c.law.end),
        "hard": match c.law.hard {
          Some(stretch) => pair(stretch)
          None => Json::null()
        },
      },
      "outliers": Json::array(
        c.outliers.map(o => {
          "index": whole(o.index),
          "point": pair(o.point),
          "gap_mm": Json::number(o.gap),
          "law_gap_mm": Json::number(o.law_gap),
          "off_mm": Json::number(o.off),
          "along_mm": Json::number(o.along),
          "across_mm": Json::number(o.across),
          "along_run": Json::boolean(o.along_run()),
        }),
      ),
      "turns": whole(c.turns),
      "knot": {
        "value": Json::number(c.parameter),
        "multiplicity": whole(c.multiplicity),
      },
      "at": point_json(c.midpoint),
    })
  }
  let skipped : Array[Json] = []
  let count = (net.points.length(), net.points[0].length())
  match found.knots {
    Removable(u, v, left, bound) => {
      let list = (knots : Array[(Double, Int32)]) => {
        Json::array(
          knots.map(k => { "value": Json::number(k.0), "times": whole(k.1) }),
        )
      }
      findings.push({
        "id": "removable_knots",
        "kind": "removable_knots",
        "removed": { "u": list(u), "v": list(v) },
        "points_before": whole(count.0 * count.1),
        "points_after": whole(left.0 * left.1),
        "count_after": both(left),
        "bound_mm": Json::number(bound),
        "tolerance_mm": Json::number(tolerance),
      })
    }
    NoneRemovable => ()
    Skipped(why) =>
      skipped.push({ "check": "removable_knots", "reason": Json::string(why) })
  }
  {
    "body": Json::string(body.title),
    "face": whole(at.to_int()),
    "face_name": match body.faces.get(at.to_int()) {
      Some(named) if named.name != "" => Json::string(named.name)
      _ => Json::null()
    },
    "tolerance_mm": Json::number(tolerance),
    "net": {
      "surface": Json::string(
        if net.weights is None {
          "spline"
        } else {
          "rational_spline"
        },
      ),
      "count": both(count),
      "degree": both(net.degree),
      "trimmed": Json::boolean(net.trimmed),
    },
    "thresholds": {
      "typical_spacing_mm": Json::number(found.spacing),
      "near_mm": Json::number(found.near_limit),
      "crease_gap_mm": Json::number(found.crease_limit),
    },
    "findings": Json::array(findings),
    "near_truncated": Json::boolean(found.near_truncated),
    "skipped": Json::array(skipped),
    "note": "This checks the net of the surface as this port builds it. SolidCraft may span the same shape with other points.",
  }
}
