// What counts as drawn in a sketch with links and text: the test of
// `crates/sketch/src/profiles.rs` for letters' counters and the part of
// `crates/sketch/src/tests.rs` on text beside other curves. Laying out text is not
// ported, so the outlines are given their links in the saved sketch.

///|
/// The sketch with the curves whose place in the list `kind_of` names linked so.
fn linked(
  sk : @sketch.Sketch,
  kind_of : (Int32) -> String?,
) -> @sketch.Sketch raise {
  guard! @json.parse(sk.save()) is Object(json)
  guard! json.get("curves") is Some(Array(curves))
  let kinds = []
  for i, c in curves {
    if kind_of(i) is Some(kind) {
      guard! c is Object(c)
      c["link"] = Json::string("j-\{kind}")
      if !kinds.contains(kind) {
        kinds.push(kind)
      }
    }
  }
  json["links"] = Json::array(
    kinds.map(kind => {
      (
        {
          "id": Json::string("j-\{kind}"),
          "kind": Json::string(kind),
          "source": { "type": "origin" },
        } : Json)
    }),
  )
  @sketch.Sketch::from_json(Json::object(json))
}

///|
fn sorted(areas : Array[Double]) -> Array[Double] {
  areas.sort_by((a, b) => a.compare(b))
  areas
}

///|
fn assert_areas(got : Array[Double], want : Array[Double]) -> Unit raise {
  let got = sorted(got)
  assert_eq(got.length(), want.length())
  for i, a in want {
    assert_true((got[i] - a).abs() < 1.0e-6, msg="\{got[i]} for \{a}")
  }
}

///|
/// The original's rectangle beside a letter I, here a bar.
test "text beside other curves is drawn geometry" {
  let sk = @sketch.Sketch::new()
  polygon(sk, box_of(40.0, 0.0, 41.0, 10.0)) |> ignore
  polygon(sk, box_of(0.0, 0.0, 30.0, 20.0)) |> ignore
  polygon(sk, box_of(100.0, 0.0, 105.0, 5.0)) |> ignore
  polygon(sk, box_of(110.0, 0.0, 117.0, 7.0)) |> ignore
  let kind = (i : Int32) => {
    match i / 4 {
      0 => Some("text")
      2 => Some("project")
      3 => Some("intersect")
      _ => None
    }
  }
  let all = linked(sk, kind)
  assert_eq(@regions.find_profiles(all).length(), 4)
  assert_areas(areas_of(@regions.find_drawn_profiles(all)), [10.0, 49.0, 600.0])
  let text = linked(sk, i => if i < 4 { Some("text") } else { None })
  assert_true(@regions.drawn_sketch(text) is None)
}

///|
/// Whether each profile is a counter, each compared with every other.
fn text_counters_naive(
  sk : @sketch.Sketch,
  profiles : Array[@regions.Profile],
) -> Array[Bool] {
  let text_only = profiles.map(p => {
    !p.outer_curves.is_empty() &&
    p.outer_curves.all(id => {
      sk.curve_index(id) is Some(c) && sk.is_text_curve(c)
    })
  })
  let outlines = profiles.map(p => {
    @profile.Loop2Geom::polyline(p.region.outer, 1.0e-3)
  })
  let areas = profiles.map(p => {
    @profile.Loop2Geom::signed_area(p.region.outer).abs()
  })
  Array::makei(profiles.length(), i => {
    if !text_only[i] {
      return false
    }
    let probe = @profile.Seg2Geom::mid(profiles[i].region.outer.segs[0])
    let mut depth = 0
    for j in 0..<profiles.length() {
      if j != i &&
        text_only[j] &&
        areas[j] > areas[i] &&
        outlines[j].contains(probe) {
        depth += 1
      }
    }
    depth % 2 == 1
  })
}

///|
test "text counters match the naive count on nested rings, islands and mixed profiles" {
  let small = @sketch.Sketch::new()
  assert_eq(@regions.text_counters(small, []), [])
  small.add_circle(v(0.0, 0.0), 5.0) |> ignore
  let small = linked(small, _ => Some("text"))
  let found = @regions.find_profiles(small)
  assert_eq(@regions.text_counters(small, found), [false])
  let sk = @sketch.Sketch::new()
  let plain = []
  // Rings about (0, 0), of which the one of 17 is no text.
  for r in [20.0, 14.0, 8.0, 3.0] {
    sk.add_circle(v(0.0, 0.0), r) |> ignore
  }
  plain.push(sk.add_circle(v(0.0, 0.0), 17.0))
  // A box of text with two counters side by side.
  polygon(sk, box_of(30.0, -12.0, 50.0, 12.0)) |> ignore
  sk.add_circle(v(40.0, 5.0), 3.0) |> ignore
  sk.add_circle(v(40.0, -5.0), 3.0) |> ignore
  // A ring of text above it.
  sk.add_circle(v(40.0, 30.0), 6.0) |> ignore
  sk.add_circle(v(40.0, 30.0), 3.0) |> ignore
  // A rectangle around all of it, which is no text.
  plain.append(polygon(sk, box_of(-30.0, -30.0, 100.0, 50.0)))
  // A square half of text around a circle of text.
  let square = polygon(sk, box_of(-50.0, 0.0, -40.0, 10.0))
  plain.append([square[2], square[3]])
  sk.add_circle(v(-45.0, 5.0), 2.0) |> ignore
  let sk = linked(sk, i => if plain.contains(i) { None } else { Some("text") })
  let profiles = @regions.find_profiles(sk)
  assert_eq(profiles.length(), 13)
  let got = @regions.text_counters(sk, profiles)
  assert_eq(got, text_counters_naive(sk, profiles))
  assert_eq(got.iter().filter(c => c).count(), 5)
  assert_eq(@regions.without_text_counters(sk, profiles).length(), 8)
  // A counter twice counts neither itself nor its double.
  guard! got.search(true) is Some(counter)
  let doubled = [..profiles, profiles[counter]]
  let got = @regions.text_counters(sk, doubled)
  assert_eq(got, text_counters_naive(sk, doubled))
  assert_true(got[counter] && got[got.length() - 1])
}
