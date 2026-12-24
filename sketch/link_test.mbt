///|
test "a link is made, saved and broken" {
  let sk = @sketch.Sketch::new()
  let id = sk.add_link({
    "kind": "project",
    "source": { "type": "edge", "body": "Body1", "at": [0, 0, 0] },
    "edge_name": "a|b",
  })
  assert_eq(id, "j1")
  let a = sk.add_point(@values.vec2(0.0, 0.0))
  let b = sk.add_point(@values.vec2(5.0, 0.0))
  let l = sk.add_line_pts(a, b)
  for p in [a, b] {
    sk.points[p].link = Some(id)
    sk.points[p].fixed = true
  }
  sk.curves[l].link = Some(id)
  let read = @sketch.Sketch::from_json(
    @json.parse(sk.to_json().stringify(), preserve_number_repr=true),
  )
  assert_true(read.link("j1") is Some({ kind: Project, .. }))
  assert_true(read.is_linked_curve(l))
  assert_true(sk.break_link(id))
  assert_true(sk.links.is_empty() && !sk.is_linked_curve(l))
  assert_true(sk.points.all(p => p.link is None))
  assert_true(!sk.points[b].fixed)
  assert_true(!sk.break_link(id))
}
