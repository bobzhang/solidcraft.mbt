///|
test "occurrences go with the joints and other records on them" {
  let text =
    #|{"occurrences":[{"id":1},{"id":2},{"id":3}],
    #| "assembly":{
    #|  "joints":[
    #|   {"id":10,"a":{"occurrence":1},"b":{"occurrence":2}},
    #|   {"id":11,"a":{"occurrence":1},"b":{"origin":{"inside":[3]}}},
    #|   {"id":12,"a":{"occurrence":2},"b":{"occurrence":0}}],
    #|  "links":[{"a":10,"b":12},{"a":11,"b":12}],
    #|  "origins":[{"id":5,"occurrence":3}],
    #|  "contact_sets":[{"occurrences":[1,2,3]}],
    #|  "studies":[{"keys":[{"joint":10},{"joint":11}]}],
    #|  "exploded":[{"moves":[[3,1],[1,1]]}],
    #|  "rigid_groups":[{"members":[1,3]}]},
    #| "links":{"7":{"tree":{"flexible":{"3":{}},"nested":[3,4]}}},
    #| "timeline_groups":[{"id":1,"joints":[11,12]}],
    #| "configs":{"suppressed_occurrences":[3],
    #|  "columns":[{"suppress_joint":11},{"suppress_joint":10},{"suppress_occurrence":3}],
    #|  "rows":[{"cells":["a","b","c"]}]}}
  guard @json.parse(text) is Object(root) else { fail("not an object") }
  assert_eq(@design.remove_occurrences(root, Set([])), [])
  assert_eq(@design.remove_occurrences(root, Set([3])), [11])
  let wanted =
    #|{"occurrences":[{"id":1},{"id":2}],
    #| "assembly":{
    #|  "joints":[
    #|   {"id":10,"a":{"occurrence":1},"b":{"occurrence":2}},
    #|   {"id":12,"a":{"occurrence":2},"b":{"occurrence":0}}],
    #|  "links":[{"a":10,"b":12}],
    #|  "contact_sets":[{"occurrences":[1,2]}],
    #|  "studies":[{"keys":[{"joint":10}]}],
    #|  "exploded":[{"moves":[[1,1]]}],
    #|  "rigid_groups":[{"members":[1]}]},
    #| "links":{"7":{"tree":{"nested":[4]}}},
    #| "timeline_groups":[{"id":1,"joints":[12]}],
    #| "configs":{"columns":[{"suppress_joint":10}],"rows":[{"cells":["b"]}]}}
  assert_eq(Json::object(root), @json.parse(wanted))
}
