///|
test "joins and halves paths" {
  let p = [0, 1, 2, 3, 4, 5]
  @union_find.union(p, 0, 1)
  @union_find.union(p, 1, 2)
  @union_find.union(p, 4, 5)
  assert_eq(@union_find.find(p, 0), @union_find.find(p, 2))
  assert_not_eq(@union_find.find(p, 0), @union_find.find(p, 4))
  assert_eq(@union_find.find(p, 3), 3)
  assert_eq(@union_find.find(p, 99), 99)
}
