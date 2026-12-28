///|
/// Two boxes 20 mm apart along x, the first grounded, and a slider between them (`rail`).
fn rail(joint~ : String = "") -> @build.Model raise {
  @build.Model::open(
    @utf8.encode(
      "{\"format\":\"solidcraft/99\",\"name\":\"m\",\"units\":\"mm\",\"next_id\":60,\"params\":[{\"name\":\"gap\",\"expr\":\"10 mm\",\"unit\":\"mm\"}],\"components\":[{\"id\":1,\"name\":\"A\",\"parent\":0},{\"id\":2,\"name\":\"B\",\"parent\":0}],\"occurrences\":[{\"id\":20,\"component\":1,\"parent\":0,\"name\":\"A:1\",\"grounded\":true,\"transform\":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[0,0,0,1]]},{\"id\":21,\"component\":2,\"parent\":0,\"name\":\"B:1\",\"transform\":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[20,0,0,1]]}],\"assembly\":{\"joints\":[{\"id\":50,\"name\":\"Rail\",\"kind\":\"slider\",\"a\":{\"occurrence\":20,\"snap\":{\"type\":\"frame\",\"origin\":[10,5,5],\"z\":[1,0,0],\"x\":[0,1,0]}},\"b\":{\"occurrence\":21,\"snap\":{\"type\":\"frame\",\"origin\":[0,5,5],\"z\":[1,0,0],\"x\":[0,1,0]}},\"values\":[10]\{joint}}]},\"features\":[{\"id\":10,\"name\":\"A\",\"type\":\"box\",\"component\":1,\"corner\":[0,0,0],\"length\":\"gap\",\"width\":\"10\",\"height\":\"10\",\"operation\":\"new_body\",\"body_names\":[\"A\"]},{\"id\":11,\"name\":\"B\",\"type\":\"box\",\"component\":2,\"corner\":[0,0,0],\"length\":\"10\",\"width\":\"10\",\"height\":\"10\",\"operation\":\"new_body\",\"body_names\":[\"B\"]}]}",
    ),
  )
}

///|
fn asked(text : String) -> Map[String, Json] raise {
  guard @json.parse(text) is Object(asked) else { fail(text) }
  asked
}

///|
fn refusal(act : () -> Unit raise) -> String {
  try act() catch {
    @joints.JointError::Invalid(why) | @joints.JointError::NotCovered(why) =>
      why
    e => "\{e}"
  } noraise {
    _ => ""
  }
}

///|
/// Where B is along x.
fn b_x(model : @build.Model) -> Double raise {
  guard model.joint_setting().parts.iter().find_first(p => p.id == 21)
    is Some(p) else {
    fail("no B")
  }
  (p.transform.columns()[3][0] * 1.0e6).round() / 1.0e6
}

///|
test "a study plays its keys, and a suppressed joint stays as it was" {
  let model = rail()
  let saved = @motion.save(
    model,
    asked(
      "{\"name\":\"  Push \",\"steps\":100,\"keys\":[{\"joint\":\"Rail\",\"points\":[[0,10],[100,-5]]}]}",
    ),
  )
  assert_eq((saved.name, saved.steps, saved.keys), ("Push", 100, 1))
  let start = b_x(model)
  let at = []
  for step in [0.0, 50.0, 100.0, 500.0] {
    let done = @motion.play(model, Json::string("Push"), step)
    at.push((done.step, b_x(model) - start, done.moved, done.values[0].1))
  }
  debug_inspect(
    at,
    content=(
      #|[
      #|  (0, 0, true, [10]),
      #|  (50, -7.5, true, [2.5]),
      #|  (100, -15, true, [-5]),
      #|  (100, -15, false, [-5]),
      #|]
    ),
  )
  let model = rail(joint=",\"suppressed\":true")
  ignore(
    @motion.save(
      model,
      asked(
        "{\"steps\":10,\"keys\":[{\"joint\":50,\"points\":[[0,10],[10,30]]}]}",
      ),
    ),
  )
  let done = @motion.play(model, Json::string("Motion Study1"), 10.0)
  debug_inspect(
    (done.moved, done.unmoved, done.values),
    content=(
      #|(false, [(50, "Rail is suppressed")], [(50, [10])])
    ),
  )
}

///|
test "what a study refuses" {
  let model = rail()
  let try_ = text => refusal(() => ignore(@motion.save(model, asked(text))))
  let points = "\"points\":[[0,10],[10,30]]"
  debug_inspect(
    [
      try_(
        "{\"name\":\"Push\",\"steps\":10,\"keys\":[{\"joint\":\"Rail\",\{points}},{\"joint\":50,\"index\":0,\{points}}]}",
      ),
      try_("{\"steps\":0}"),
      try_("{\"steps\":5,\"keys\":[{\"joint\":50,\{points}}]}"),
      try_("{\"steps\":10,\"keys\":[{\"joint\":50,\"index\":1,\{points}}]}"),
      try_("{\"steps\":10,\"keys\":[{\"joint\":\"None\",\{points}}]}"),
      try_("{\"steps\":10,\"configs\":[{\"step\":0,\"config\":\"C\"}]}"),
      try_(
        "{\"steps\":10,\"params\":[{\"step\":0,\"name\":\"gap\",\"value\":\"gap\"}]}",
      ),
      try_(
        "{\"steps\":10,\"keys\":[{\"joint\":50,\{points},\"curves\":[\"nope*t\"]}]}",
      ),
      refusal(() => ignore(@motion.play(model, Json::string("None"), 1.0))),
    ],
    content=(
      #|[
      #|  "motion study `Push`: keys 1 and 2 both drive value 0 of joint `Rail`; give each joint value one key",
      #|  "`steps` must be 1…100000",
      #|  "",
      #|  "joint 50 has no moving value 1",
      #|  "no joint `None`",
      #|  "no configuration `C`",
      #|  "parameter `gap`: circular reference: gap → gap",
      #|  "motion study study: joint Rail step 5 `nope*t`: expression: unknown parameter `nope`",
      #|  "no motion study `None`",
      #|]
    ),
  )
  // A key may go on past the end.
  assert_eq(@motion.list(model).length(), 1)
}

///|
test "names that are numbers, and studies deleted" {
  let model = rail()
  let save = text => @motion.save(model, asked(text)).study
  let first = save("{\"name\":\"3\",\"steps\":10}")
  let second = save("{\"name\":\"3\",\"steps\":20}")
  debug_inspect(
    refusal(() => ignore(save("{\"study\":\"3\",\"steps\":40}"))),
    content=(
      #|"ambiguous motion study `3`; matching IDs: 60, 61; use a numeric motion study ID"
    ),
  )
  assert_eq(@motion.delete(model, Json::number(second.to_double())), "3")
  assert_eq(save("{\"study\":\"3\",\"steps\":50}"), first)
  debug_inspect(
    @motion.list(model).map(s => (s.0.id, s.0.name, s.0.steps)),
    content=(
      #|[(60, "3", 50)]
    ),
  )
}

///|
test "a study that changes a parameter is played on the design it was first played on" {
  let model = rail()
  ignore(
    @motion.save(
      model,
      asked(
        "{\"name\":\"S\",\"steps\":10,\"keys\":[{\"joint\":50,\"points\":[[0,\"gap*2\"],[10,0]]}],\"params\":[{\"step\":0,\"name\":\"gap\",\"value\":12},{\"step\":5,\"name\":\"gap\",\"value\":\"14\"}]}",
      ),
    ),
  )
  let seen = []
  let mut playing = None
  for step in [0.0, 5.0, 10.0, 0.0] {
    let done = @motion.play(model, Json::string("S"), step, playing?)
    playing = done.playing
    guard model.bodies()[0].brep is Some(a) else { fail("no A") }
    let length = a.vertices
      .iter()
      .map(v => v.point.x)
      .fold(init=0.0, (a, b) => a.max(b))
    seen.push((step, length, done.values[0].1))
  }
  debug_inspect(
    seen,
    content=(
      #|[(0, 12, [24]), (5, 14, [14]), (10, 14, [0]), (0, 12, [24])]
    ),
  )
}

///|
test "a plot, a trace and a table of a study leave the design as it is" {
  let model = rail()
  ignore(
    @motion.save(
      model,
      asked(
        "{\"name\":\"Push\",\"steps\":4,\"keys\":[{\"joint\":50,\"points\":[[0,10],[4,2]]}]}",
      ),
    ),
  )
  let before = model.design.save()
  let plot = @motion.plot(
    model,
    asked(
      "{\"study\":\"Push\",\"duration\":2,\"occurrence\":\"B\",\"point\":[20,0,0]}",
    ),
  )
  debug_inspect(
    (
      plot.step,
      plot.time,
      plot.joints.map(j => (j.name, j.dof, j.value, j.velocity, j.acceleration)),
      plot.point.map(p => (p.occurrence, p.position.map(v => v.x))),
    ),
    content=(
      #|(
      #|  [0, 1, 2, 3, 4],
      #|  Some([0, 0.5, 1, 1.5, 2]),
      #|  [
      #|    (
      #|      "Rail",
      #|      "distance",
      #|      [10, 8, 6, 4, 2],
      #|      [-4, -4, -4, -4, -4],
      #|      [0, 0, 0, 0, 0],
      #|    ),
      #|  ],
      #|  Some(("B:1", [20, 18, 16, 14, 12])),
      #|)
    ),
  )
  let trace = @motion.trace(
    model,
    asked(
      "{\"joint\":\"Rail\",\"from\":0,\"to\":\"gap\",\"samples\":3,\"occurrence\":21,\"point\":[20,0,0]}",
    ),
  )
  debug_inspect(
    trace.points.map(v => (v.x, v.y, v.z)),
    content=(
      #|[(10, 0, 10), (15, 0, 10), (20, 0, 10)]
    ),
  )
  let (_, samples, unmoved) = @motion.placements(
    model,
    asked("{\"study\":\"Push\",\"samples\":2}"),
  )
  assert_true(unmoved.is_empty())
  debug_inspect(
    @motion.csv(samples),
    content=(
      #|"step,occurrence,x,y,z,xx,xy,xz,yx,yy,yz,zx,zy,zz\n0.0,A:1,0,0,0,1,0,0,0,1,0,0,0,1\n0.0,B:1,20,0,10,-1,0,0,0,1,0,0,0,-1\n4.0,A:1,0,0,0,1,0,0,0,1,0,0,0,1\n4.0,B:1,12,0,10,-1,0,0,0,1,0,0,0,-1\n"
    ),
  )
  assert_eq(model.design.save(), before)
}

///|
test "names in a table stay one field and are never formulas" {
  let place = @joints.Mat::identity()
  let lines = @motion.csv([
      {
        step: 0.5,
        stopped_by_loop: None,
        stopped_by_contact: None,
        places: [("=B, \"x\"", place), ("-5", place), ("+a", place)],
      },
    ])
    .split("\n")
    .map(l => l.to_owned())
    .to_array()
  debug_inspect(
    lines,
    content=(
      #|[
      #|  "step,occurrence,x,y,z,xx,xy,xz,yx,yy,yz,zx,zy,zz",
      #|  "0.5,\"'=B, \"\"x\"\"\",0,0,0,1,0,0,0,1,0,0,0,1",
      #|  "0.5,-5,0,0,0,1,0,0,0,1,0,0,0,1",
      #|  "0.5,'+a,0,0,0,1,0,0,0,1,0,0,0,1",
      #|  "",
      #|]
    ),
  )
}

///|
test "which parts go into each other along a study" {
  let model = rail()
  ignore(
    @motion.save(
      model,
      asked(
        "{\"name\":\"Push\",\"steps\":4,\"keys\":[{\"joint\":50,\"points\":[[0,12],[4,8]]}]}",
      ),
    ),
  )
  let done = @motion.interference(model, asked("{\"study\":\"Push\"}"))
  debug_inspect(
    (
      done.clear,
      done.pairs,
      done.samples,
      done.collisions.map(c => (c.a, c.b, c.steps, c.volume, c.deepest)),
    ),
    content=(
      #|(false, 1, 5, [("A:1", "B:1", [(3, 4)], 200, 4)])
    ),
  )
  // How deep, where it is asked: one end 2 mm in the other part.
  assert_true(done.collisions[0].depth is None)
  let deep = @motion.interference(
      model,
      asked("{\"study\":\"Push\",\"depth\":true}"),
    ).collisions[0].depth
  assert_true(deep is Some(d) && (d - 2).abs() < 1.0e-4)
  // Parts that only touch are clear.
  ignore(
    @motion.save(
      model,
      asked(
        "{\"name\":\"Touch\",\"steps\":2,\"keys\":[{\"joint\":50,\"points\":[[0,14],[2,10]]}]}",
      ),
    ),
  )
  assert_true(@motion.interference(model, asked("{\"study\":\"Touch\"}")).clear)
  debug_inspect(
    refusal(() => {
      ignore(
        @motion.interference(
          model,
          asked("{\"study\":\"Push\",\"occurrences\":[\"B\"]}"),
        ),
      )
    }),
    content=(
      #|"list two or more occurrences to check against each other"
    ),
  )
}

///|
test "the pairs checked along a study: contact sets, the rest of the design, pairs left out" {
  let model = rail()
  ignore(
    @motion.save(
      model,
      asked(
        "{\"name\":\"Push\",\"steps\":4,\"keys\":[{\"joint\":50,\"points\":[[0,12],[4,8]]}]}",
      ),
    ),
  )
  let with_ = (more : String) => {
    @motion.interference(model, asked("{\"study\":\"Push\",\{more}}"))
  }
  let said = (more : String) => refusal(() => ignore(with_(more)))
  assert_eq(said("\"contact_sets\":true"), "the design has no contact sets")
  ignore(@motion.save_contacts(model, asked("{\"occurrences\":[\"A\",\"B\"]}")))
  // The set doesn't stop the study here.
  for
    more in [
      "\"contact_sets\":true", "\"occurrences\":[\"B\"],\"against\":\"*\"", "\"occurrences\":[\"B\"],\"against\":[\"*\"]",
    ] {
    let done = with_(more)
    assert_true(
      done.pairs == 1 && !done.clear && done.collisions.length() == 1,
      msg=more,
    )
  }
  for pair in ["[\"A\",\"B\"]", "[\"B:1\",\"A:1\"]"] {
    let done = with_("\"exclude_pairs\":[\{pair}]")
    assert_true(done.pairs == 0 && done.clear, msg=pair)
  }
  assert_true(with_("\"exclude_pairs\":[[\"A\",0]]").pairs == 1)
  debug_inspect(
    [
      said("\"contact_sets\":true,\"occurrences\":[\"A\"]"),
      said("\"against\":\"*\""),
      said("\"occurrences\":[],\"against\":\"*\""),
      said("\"exclude_pairs\":\"A\""),
      said("\"exclude_pairs\":[[\"A\"]]"),
      said("\"exclude_pairs\":[[\"A\",\"A:1\"]]"),
      said("\"exclude_pairs\":[[\"A\",\"Nobody\"]]"),
      said("\"budget_s\":5"),
    ],
    content=(
      #|[
      #|  "give `occurrences` or `contact_sets`, not both",
      #|  "`against` checks the `occurrences` against other parts: list them too",
      #|  "list the occurrences to check against the rest of the design",
      #|  "`exclude_pairs` must list pairs: [[a, b]…]",
      #|  "each of `exclude_pairs` is a pair: [a, b]",
      #|  "each of `exclude_pairs` names two different occurrences",
      #|  "`exclude_pairs`: \"Nobody\" names neither an occurrence nor a body in the check",
      #|  "This port can't do that yet: `budget_s`",
      #|]
    ),
  )
}

///|
test "how the bodies move along a study, in one answer" {
  let model = rail()
  ignore(
    @motion.save(
      model,
      asked(
        "{\"name\":\"Push\",\"steps\":2,\"keys\":[{\"joint\":50,\"points\":[[0,10],[2,4]]}]}",
      ),
    ),
  )
  ignore(@motion.play(model, Json::string("Push"), 1.0))
  let frames = @motion.frames(model, asked("{\"study\":\"Push\"}"))
  debug_inspect(
    (frames.step, frames.bodies, frames.moves.map(m => m[0].columns())),
    content=(
      #|(
      #|  [0, 1, 2],
      #|  [1],
      #|  [
      #|    [[1, 0, 0, 0], [0, 1, 0, 0], [0, 0, 1, 0], [3, 0, 0, 1]],
      #|    [[1, 0, 0, 0], [0, 1, 0, 0], [0, 0, 1, 0], [0, 0, 0, 1]],
      #|    [[1, 0, 0, 0], [0, 1, 0, 0], [0, 0, 1, 0], [-3, 0, 0, 1]],
      #|  ],
      #|)
    ),
  )
}

///|
/// The rail, and a second one that nothing grounds.
fn loose_rail() -> @build.Model raise {
  let text = @utf8.decode(rail().design.save())
  let place = "\"transform\":[[1,0,0,0],[0,1,0,0],[0,0,1,0],"
  let more = text
    .replace(
      old="\"occurrences\":[",
      new="\"occurrences\":[{\"id\":22,\"component\":1,\"parent\":0,\"name\":\"A:2\",\{place}[0,50,0,1]]},{\"id\":23,\"component\":2,\"parent\":0,\"name\":\"B:2\",\{place}[20,50,0,1]]},",
    )
    .replace(
      old="\"joints\":[",
      new="\"joints\":[{\"id\":51,\"name\":\"Loose\",\"kind\":\"slider\",\"a\":{\"occurrence\":22,\"snap\":{\"type\":\"frame\",\"origin\":[10,5,5],\"z\":[1,0,0],\"x\":[0,1,0]}},\"b\":{\"occurrence\":23,\"snap\":{\"type\":\"frame\",\"origin\":[0,5,5],\"z\":[1,0,0],\"x\":[0,1,0]}},\"values\":[10]},",
    )
  @build.Model::open(@utf8.encode(more))
}

///|
test "a chart shows the value wanted of a joint whose parts nothing grounds" {
  let model = loose_rail()
  ignore(
    @motion.save(model, {
      "name": "Push",
      "steps": 2,
      "keys": [{ "joint": 51, "points": [[0, 12], [2, 8]] }],
    }),
  )
  let done = @motion.plot(model, { "study": "Push" })
  debug_inspect(
    (done.joints.map(s => s.value), done.stopped.unmoved),
    content=(
      #|(
      #|  [[12, 10, 8], [10, 10, 10]],
      #|  [
      #|    (
      #|      51,
      #|      "A:2 is not connected to anything grounded (ground it, or join it to a grounded part)",
      #|    ),
      #|  ],
      #|)
    ),
  )
  // Playing leaves the joint as it is.
  let played = @motion.play(model, "Push", 2.0)
  debug_inspect(
    (played.values, played.unmoved.length()),
    content=(
      #|([(51, [10])], 1)
    ),
  )
}
