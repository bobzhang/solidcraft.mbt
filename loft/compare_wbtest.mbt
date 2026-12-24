// New in this port: how the tests read the designs and compare a made body with the body
// SolidCraft made.

///|
fn unpacked(packed : String) -> Json raise {
  let bytes = @zip.inflate(@base64.decode(packed)[:], 100000000)
  @json.parse(@utf8.decode(bytes))
}

///|
fn numbers_of(j : Json) -> @values.Vec3 raise {
  guard j is [Number(x, ..), Number(y, ..), Number(z, ..)] else {
    fail("not a point")
  }
  v3(x, y, z)
}

///|
/// The profile of a design's sketch: all of it, or with `drawn` the region with its holes.
fn drawn(sketches : Json, id : Int32, whole~ : Bool = true) -> Profile raise {
  guard sketches is Object(all) &&
    all.get(id.to_string())
    is Some(Object({ "plane": Object(p), "sketch": s, .. })) &&
    p is { "origin": o, "x_dir": x, "y_dir": y, .. } else {
    fail("no sketch \{id}")
  }
  let sketch = @sketch.Sketch::from_json(s)
  let mut regions = @regions.find_profiles(sketch).map(p => p.region)
  if whole {
    regions = @regions.merge_regions(regions)
  } else {
    regions = regions.filter(r => !r.holes.is_empty())
  }
  guard regions is [region] else { fail("\{regions.length()} profiles") }
  let curve_of = (seg : @values.Seg2) => {
    for i, c in sketch.curves {
      if c.kind is (Line(..) | Arc(..) | Circle(..)) || c.construction {
        continue
      }
      for piece in sketch.exact_pieces(i) {
        if piece == seg || piece == seg_reversed(seg) {
          return Some(i)
        }
      }
    }
    None
  }
  let joins = [region.outer, ..region.holes].map(l => {
    let ids = l.segs.map(curve_of)
    let n = ids.length()
    Array::makei(n, i => {
      n > 1 && ids[i] is Some(a) && ids[(i + n - 1) % n] is Some(b) && a == b
    })
  })
  Profile::new(
    { origin: numbers_of(o), x: numbers_of(x), y: numbers_of(y), },
    region,
    joins~,
  )
}

///|
/// The largest difference between numbers of the two records, which must have the same
/// structure; `path` names the place.
fn record_apart(a : Json, b : Json, path : String) -> (Double, String) raise {
  match (a, b) {
    (Number(x, ..), Number(y, ..)) => ((x - y).abs(), path)
    (Array(x), Array(y)) => {
      guard x.length() == y.length() else {
        fail("\{path}: length \{x.length()}, want \{y.length()}")
      }
      let mut most = (0.0, path)
      for i, p in x {
        let d = record_apart(p, y[i], "\{path}[\{i}]")
        if d.0 > most.0 {
          most = d
        }
      }
      most
    }
    (Object(x), Object(y)) => {
      let mut most = (0.0, path)
      let keys = x.keys().collect()
      for k in y.keys() {
        if !keys.contains(k) {
          keys.push(k)
        }
      }
      for k in keys {
        match
          (x.get(k).unwrap_or(Json::null()), y.get(k).unwrap_or(Json::null())) {
          (Null, Null) => ()
          (p, q) => {
            let d = record_apart(p, q, "\{path}.\{k}")
            if d.0 > most.0 {
              most = d
            }
          }
        }
      }
      most
    }
    _ => {
      guard a == b else {
        fail("\{path}: \{a.stringify()}, want \{b.stringify()}")
      }
      (0.0, path)
    }
  }
}

///|
/// Checks the made body: valid, its volume and area, its counts.
fn checked(
  made : Solid,
  volume : Double,
  area : Double,
  counts : (Int32, Int32, Int32),
) -> Unit raise {
  made.brep.validate_built()
  let m = @tess.measure(made.brep)
  guard (m.volume - volume).abs() <= 1.0e-9 * volume &&
    (m.area - area).abs() <= 1.0e-9 * area else {
    fail("volume \{m.volume} want \{volume}, area \{m.area} want \{area}")
  }
  let got = (
    made.brep.faces.length(),
    made.brep.edges.length(),
    made.brep.vertices.length(),
  )
  guard got == counts else { fail("counts \{got.0} \{got.1} \{got.2}") }
}
