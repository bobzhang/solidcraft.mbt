// Round cuts across a bend: the note where a groove would keep a floor, and steps after a hole
// centred beside a bend line. Volumes and areas are the app's.

///|
/// The one body's measures, and whether the cut's step and the body say that a floor is lost.
fn cut_across(
  features : Array[String],
  volume : Double,
  area : Double,
  floor~ : Bool,
) -> Unit raise {
  let model = @build.Model::open(design(features))
  let mut said = false
  for f in model.features() {
    if f.reason() is Some(why) {
      fail("\{f.name}: \{why}")
    }
    said = said || f.notes.any(n => n.contains("goes right through there"))
  }
  guard! model.bodies() is [shown]
  guard! shown.brep is Some(brep)
  let got = @tess.measure(brep)
  guard (got.volume - volume).abs() <= 1.0e-6 * volume &&
    (got.area - area).abs() <= 1.0e-4 * area else {
    fail("\{got.volume}, \{got.area}, not \{volume}, \{area}")
  }
  @debug.assert_eq((said, shown.remark is Some(_)), (floor, floor))
}

///|
test "a groove that would keep a floor across a bend goes through and says so" {
  cut_across(
    [
      (
        #|{"id":1,"name":"Sk1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[0,0],"fixed":false},{"id":"p1","pos":[120,0],"fixed":false},{"id":"p2","pos":[120,60],"fixed":false},{"id":"p3","pos":[0,60],"fixed":false}],"curves":[{"id":"e0","type":"line","a":0,"b":1,"construction":false},{"id":"e1","type":"line","a":1,"b":2,"construction":false},{"id":"e2","type":"line","a":2,"b":3,"construction":false},{"id":"e3","type":"line","a":3,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":2,"name":"S2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      ),
      (
        #|{"id":3,"name":"S3","type":"sheet_fold","suppressed":false,"a":[0,36.0,0],"b":[120,36.0,0],"angle":"90 deg","position":"centerline","fixed":[60.0,2,0],"radius":"8"}
      ),
      (
        #|{"id":4,"name":"C4","type":"cylinder","suppressed":false,"base":["60.0","32.0","-90"],"axis":[0,0,1],"radius":"5","height":"180","operation":"cut"}
      ),
    ],
    17675.068197978144,
    15219.847676843587,
    floor=true,
  )
  cut_across(
    [
      (
        #|{"id":1,"name":"Sk1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[0,0],"fixed":false},{"id":"p1","pos":[80,0],"fixed":false},{"id":"p2","pos":[80,60],"fixed":false},{"id":"p3","pos":[0,60],"fixed":false}],"curves":[{"id":"e0","type":"line","a":0,"b":1,"construction":false},{"id":"e1","type":"line","a":1,"b":2,"construction":false},{"id":"e2","type":"line","a":2,"b":3,"construction":false},{"id":"e3","type":"line","a":3,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":2,"name":"S2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      ),
      (
        #|{"id":3,"name":"S3","type":"sheet_flange","suppressed":false,"edges":[[40.0,60,0]],"height":"25","angle":"90 deg","position":"outside","radius":"3"}
      ),
      (
        #|{"id":4,"name":"C4","type":"cylinder","suppressed":false,"base":["40.0","62","-90"],"axis":[0,0,1],"radius":"3","height":"180","operation":"cut"}
      ),
    ],
    16854.987077067988,
    14445.520418399614,
    floor=true,
  )
}

///|
test "a step after a round cut beside a bend line" {
  cut_across(
    [
      (
        #|{"id":1,"name":"Sk1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[0,0],"fixed":false},{"id":"p1","pos":[80,0],"fixed":false},{"id":"p2","pos":[80,60],"fixed":false},{"id":"p3","pos":[0,60],"fixed":false}],"curves":[{"id":"e0","type":"line","a":0,"b":1,"construction":false},{"id":"e1","type":"line","a":1,"b":2,"construction":false},{"id":"e2","type":"line","a":2,"b":3,"construction":false},{"id":"e3","type":"line","a":3,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":2,"name":"S2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      ),
      (
        #|{"id":3,"name":"S3","type":"sheet_flange","suppressed":false,"edges":[[40.0,60,0]],"height":"25","angle":"60 deg","position":"outside","radius":"3"}
      ),
      (
        #|{"id":4,"name":"C4","type":"cylinder","base":["36","60.001","-90"],"axis":[0,0,1],"radius":"4","height":"180","operation":"cut"}
      ),
      (
        #|{"type":"cylinder","base":["10","20","-20"],"axis":[0,0,1],"radius":"2","height":"40","operation":"cut","id":5,"name":"X5"}
      ),
    ],
    17050.096441125435,
    14579.025208066394,
    floor=false,
  )
  cut_across(
    [
      (
        #|{"id":1,"name":"Sk1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[0,0],"fixed":false},{"id":"p1","pos":[80,0],"fixed":false},{"id":"p2","pos":[80,60],"fixed":false},{"id":"p3","pos":[0,60],"fixed":false}],"curves":[{"id":"e0","type":"line","a":0,"b":1,"construction":false},{"id":"e1","type":"line","a":1,"b":2,"construction":false},{"id":"e2","type":"line","a":2,"b":3,"construction":false},{"id":"e3","type":"line","a":3,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":2,"name":"S2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      ),
      (
        #|{"id":3,"name":"S3","type":"sheet_flange","suppressed":false,"edges":[[40.0,60,0]],"height":"25","angle":"90 deg","position":"outside","radius":"3"}
      ),
      (
        #|{"id":4,"name":"C4","type":"cylinder","base":["36","60.001","-90"],"axis":[0,0,1],"radius":"4","height":"180","operation":"cut"}
      ),
      (
        #|{"type":"cylinder","base":["10","20","-20"],"axis":[0,0,1],"radius":"2","height":"40","operation":"cut","id":5,"name":"X5"}
      ),
    ],
    16770.786429695232,
    14428.83388403396,
    floor=true,
  )
  cut_across(
    [
      (
        #|{"id":1,"name":"Sk1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[0,0],"fixed":false},{"id":"p1","pos":[80,0],"fixed":false},{"id":"p2","pos":[80,60],"fixed":false},{"id":"p3","pos":[0,60],"fixed":false}],"curves":[{"id":"e0","type":"line","a":0,"b":1,"construction":false},{"id":"e1","type":"line","a":1,"b":2,"construction":false},{"id":"e2","type":"line","a":2,"b":3,"construction":false},{"id":"e3","type":"line","a":3,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":2,"name":"S2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      ),
      (
        #|{"id":3,"name":"S3","type":"sheet_flange","suppressed":false,"edges":[[40.0,60,0]],"height":"25","angle":"90 deg","position":"outside","radius":"1"}
      ),
      (
        #|{"id":4,"name":"C4","type":"cylinder","base":["36","59","-90"],"axis":[0,0,1],"radius":"4","height":"180","operation":"cut"}
      ),
      (
        #|{"type":"cylinder","base":["10","20","-20"],"axis":[0,0,1],"radius":"2","height":"40","operation":"cut","id":5,"name":"X5"}
      ),
    ],
    16456.20360121963,
    14166.021542210648,
    floor=true,
  )
}

///|
test "a groove that leans in a flange says so where it ends inside its thickness" {
  cut_across(
    [
      (
        #|{"id":1,"name":"Sk1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[0,0],"fixed":false},{"id":"p1","pos":[80,0],"fixed":false},{"id":"p2","pos":[80,60],"fixed":false},{"id":"p3","pos":[0,60],"fixed":false}],"curves":[{"id":"e0","type":"line","a":0,"b":1,"construction":false},{"id":"e1","type":"line","a":1,"b":2,"construction":false},{"id":"e2","type":"line","a":2,"b":3,"construction":false},{"id":"e3","type":"line","a":3,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":2,"name":"S2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      ),
      (
        #|{"id":3,"name":"S3","type":"sheet_flange","suppressed":false,"edges":[[40.0,60,0]],"height":"25","angle":"89 deg","position":"outside","radius":"3"}
      ),
      (
        #|{"id":4,"name":"C4","type":"cylinder","base":["36","60.01","-90"],"axis":[0,0,1],"radius":"4","height":"180","operation":"cut"}
      ),
    ],
    16825.762,
    14443.743,
    floor=true,
  )
  cut_across(
    [
      (
        #|{"id":1,"name":"Sk1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[0,0],"fixed":false},{"id":"p1","pos":[80,0],"fixed":false},{"id":"p2","pos":[80,60],"fixed":false},{"id":"p3","pos":[0,60],"fixed":false}],"curves":[{"id":"e0","type":"line","a":0,"b":1,"construction":false},{"id":"e1","type":"line","a":1,"b":2,"construction":false},{"id":"e2","type":"line","a":2,"b":3,"construction":false},{"id":"e3","type":"line","a":3,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":2,"name":"S2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      ),
      (
        #|{"id":3,"name":"S3","type":"sheet_flange","suppressed":false,"edges":[[40.0,60,0]],"height":"25","angle":"88 deg","position":"outside","radius":"3"}
      ),
      (
        #|{"id":4,"name":"C4","type":"cylinder","base":["36","60.01","-90"],"axis":[0,0,1],"radius":"4","height":"180","operation":"cut"}
      ),
    ],
    16855.407,
    14470.957,
    floor=true,
  )
}
