// Designs that link designs, brought up to date in order. Ported from
// `crates/engine/src/cmd/where_used_tests.rs`.

///|
/// A 10 x 20 x `height` plate, saved at `path`.
fn plate(files : Files, path : String, height : Int32) -> Unit raise {
  let model = opened(
    "\"features\":[{\"id\":1,\"name\":\"Box1\",\"type\":\"box\",\"corner\":[0,0,0],\"length\":\"10\",\"width\":\"20\",\"height\":\"\{height}\",\"operation\":\"new_body\",\"param_names\":[\"a\",\"b\",\"c\"],\"component\":0,\"body_names\":[\"Plate\"]}]",
  )
  files.0[path] = model.save()
}

///|
/// A design linking each of `children`, given by its file and by the path the link has.
fn assembly(
  files : Files,
  path : String,
  children : Array[(String, String)],
) -> Unit raise {
  let model = empty()
  for n, child in children {
    @components.insert_design(
      model,
      @components.Active::design(),
      files.read(child.0),
      path=child.1,
      place=@joints.Mat::from_columns([
        [1.0, 0.0, 0.0, 0.0],
        [0.0, 1.0, 0.0, 0.0],
        [0.0, 0.0, 1.0, 0.0],
        [n.to_double() * 50.0, 0.0, 0.0, 1.0],
      ]).unwrap(),
    )
    |> ignore
  }
  files.0[path] = model.save()
}

///|
/// `parts/child.sc` linked by `parts/sub.sc`, linked by `asm/master.sc`.
fn tree() -> Files raise {
  let files = Files(Map([]))
  plate(files, "parts/child.sc", 30)
  assembly(files, "parts/sub.sc", [("parts/child.sc", "child.sc")])
  assembly(files, "asm/master.sc", [("parts/sub.sc", "../parts/sub.sc")])
  files
}

///|
/// The top of the plate in a design.
fn height(files : Files, path : String) -> Double raise {
  boxes(@build.Model::open(files.read(path)))[0][5]
}

///|
test "direct and transitive parents, children first" {
  let files = tree()
  let r = @components.where_used(files.0, "parts/child.sc")
  assert_eq(r.order, ["parts/sub.sc", "asm/master.sc"])
  assert_eq(r.parents.map(p => (p.path, p.depth, p.uses)), [
    ("parts/sub.sc", 1, ["parts/child.sc"]),
    ("asm/master.sc", 2, ["parts/sub.sc"]),
  ])
  assert_eq(
    (r.scanned, r.truncated, r.unreadable.length(), r.warnings.length()),
    (3, false, 0, 0),
  )
  assert_eq(@components.where_used(files.0, "parts/sub.sc").order, [
    "asm/master.sc",
  ])
  assert_eq(@components.where_used(files.0, "asm/master.sc").order, [])
  let near = @components.where_used(files.0, "parts/child.sc", max_depth=1)
  assert_eq(near.order, ["parts/sub.sc"])
  assert_eq(near.warnings, [
    "designs more than 1 level(s) above the design are not listed (max_depth)",
  ])
}

///|
test "a diamond lists each design once after what it links" {
  let files = tree()
  assembly(files, "parts/sub2.sc", [("parts/child.sc", "child.sc")])
  assembly(files, "asm/master.sc", [
    ("parts/sub.sc", "../parts/sub.sc"),
    ("parts/sub2.sc", "../parts/sub2.sc"),
  ])
  assembly(files, "asm/top.sc", [
    ("asm/master.sc", "master.sc"),
    ("parts/sub.sc", "../parts/sub.sc"),
  ])
  let r = @components.where_used(files.0, "parts/child.sc")
  assert_eq(r.order, [
    "parts/sub.sc", "parts/sub2.sc", "asm/master.sc", "asm/top.sc",
  ])
  assert_eq(r.parents.map(p => (p.path, p.depth)), [
    ("parts/sub.sc", 1),
    ("parts/sub2.sc", 1),
    ("asm/master.sc", 2),
    ("asm/top.sc", 2),
  ])
}

///|
fn states(
  r : @components.Propagated,
) -> Array[(String, @components.StepStatus, Int32)] {
  r.steps.map(s => (s.path, s.status, s.updated.length()))
}

///|
test "the subassembly and the master follow the part" {
  let files = tree()
  plate(files, "parts/child.sc", 45)
  // A dry run shows the first level and writes nothing.
  let dry = @components.propagate(files.0, "parts/child.sc")
  assert_eq(states(dry), [
    ("parts/sub.sc", Planned, 1),
    ("asm/master.sc", Planned, 0),
  ])
  assert_eq(
    (dry.files.length(), dry.direct, dry.transitive, dry.problems),
    (0, 1, 1, 0),
  )
  assert_eq(height(files, "asm/master.sc"), 30.0)
  let r = @components.propagate(files.0, "parts/child.sc", dry_run=false)
  assert_eq(states(r), [
    ("parts/sub.sc", Updated, 1),
    ("asm/master.sc", Updated, 1),
  ])
  assert_eq((r.files.length(), r.problems, r.warnings.length()), (2, 0, 0))
  for path, bytes in r.files {
    files.0[path] = bytes
  }
  assert_eq(height(files, "parts/sub.sc"), 45.0)
  assert_eq(height(files, "asm/master.sc"), 45.0)
  let again = @components.propagate(files.0, "parts/child.sc", dry_run=false)
  assert_eq(states(again), [
    ("parts/sub.sc", Unchanged, 0),
    ("asm/master.sc", Unchanged, 0),
  ])
  assert_eq(again.files.length(), 0)
}

///|
test "the design that is open is left alone and the rest go on" {
  let files = tree()
  plate(files, "parts/child.sc", 45)
  let r = @components.propagate(
    files.0,
    "parts/child.sc",
    dry_run=false,
    open="asm/master.sc",
  )
  assert_eq(states(r), [
    ("parts/sub.sc", Updated, 1),
    ("asm/master.sc", Skipped, 0),
  ])
  assert_eq(
    r.steps[1].error,
    Some(
      "this is the design open in the session: update its links there (component.update_links)",
    ),
  )
  assert_eq(r.files.keys().to_array(), ["parts/sub.sc"])
}

///|
test "the designs above a failed one are not updated" {
  let files = tree()
  plate(files, "parts/other.sc", 12)
  assembly(files, "parts/sub.sc", [
    ("parts/child.sc", "child.sc"),
    ("parts/other.sc", "other.sc"),
  ])
  files.0["parts/other.sc"] = b"not a design"
  plate(files, "parts/child.sc", 45)
  for dry_run in [true, false] {
    let r = @components.propagate(files.0, "parts/child.sc", dry_run~)
    assert_eq(r.steps.map(s => s.status), [Failed, Skipped])
    assert_eq(
      r.steps[1].error,
      Some(
        "not updated: it links parts/sub.sc, which failed or was not updated, so it would read it as it is on disk",
      ),
    )
    assert_eq((r.files.length(), r.problems, r.unreadable.length()), (0, 2, 1))
    assert_eq(
      r.warnings[0],
      "1 design(s) above a design that failed or was not updated were not updated: asm/master.sc",
    )
  }
}

///|
test "designs that link each other come last" {
  let files = Files(Map([]))
  plate(files, "child.sc", 30)
  assembly(files, "a.sc", [("child.sc", "child.sc")])
  assembly(files, "b.sc", [("a.sc", "a.sc")])
  assembly(files, "a.sc", [("child.sc", "child.sc"), ("b.sc", "b.sc")])
  assembly(files, "top.sc", [("child.sc", "./child.sc")])
  let r = @components.where_used(files.0, "child.sc")
  assert_eq(r.parents.map(p => (p.path, p.depth, p.cycle)), [
    ("a.sc", 1, true),
    ("top.sc", 1, false),
    ("b.sc", 2, true),
  ])
  assert_eq(r.order, ["top.sc", "a.sc", "b.sc"])
  let near = @components.where_used(files.0, "child.sc", max_depth=1)
  assert_eq(near.order, ["a.sc", "top.sc"])
  // A design that links back to the one asked about is not its own parent.
  assembly(files, "child.sc", [("a.sc", "a.sc")])
  assert_false(
    @components.where_used(files.0, "child.sc").order.contains("child.sc"),
  )
}
