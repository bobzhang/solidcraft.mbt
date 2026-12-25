// A sketch on a face that a changed value shifts within its own plane goes along with what made
// the face. The centres are SolidCraft 0.70.0's.

///|
/// A design, its parameter `a` as saved and changed, and the centre of a body as saved and after that change.
let shifted_faces : Array[
  (String, String, String, String, @values.Vec3, @values.Vec3, String),
] = [
  (
    "box-boss-box",
    "10 mm",
    "16 mm",
    "B",
    p3(4.0, 14.0, 11.5),
    p3(4.0, 14.0, 17.5),
    (
      #|{"format":"solidcraft/99","name":"t","units":"mm","next_id":95,"params":[{"name":"a","expr":"10 mm","unit":"mm"}],"features":[{"type":"box","corner":["-7","5","0"],"length":"24","width":"18","height":"a","operation":"new_body","body_names":["A"],"id":1,"name":"S1","suppressed":false},{"type":"cylinder","base":[9.2,14.0,9.0],"axis":[0.0,0,1.0],"radius":"0.6","height":"3","operation":"cut","id":2,"name":"S2","suppressed":false},{"type":"sketch","plane":{"type":"face","plane":{"origin":[5.0,13.0,10.0],"x_dir":[-1.0,0.0,0.0],"y_dir":[0.0,-1.0,0.0]},"at":[5.25,14.0,10.0],"name":"F1:+z","anchor":{"author_path":[],"component":0,"coordinates":[5.0,13.0],"path":[],"x_axis":[-1,0],"target":{"body":"A","certificate":{"kind":"box","axis":2,"high":true},"name":"F1:+z","origin_feature":1,"point":[5.25,14.0,10.0]}}},"sketch":{"constraints":[],"counters":{},"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[1.0,-1.0],"fixed":false}],"curves":[{"id":"o","type":"circle","c":1,"r":1.1,"construction":false}]},"id":3,"name":"S3","suppressed":false},{"type":"extrude","operation":"new_body","sketch":3,"profiles":{"type":"all"},"extent":{"convention":"total_distance","direction":"positive","distance":"3"},"body_names":["B"],"id":4,"name":"S4","suppressed":false}]}
    ),
  ),
  (
    "placed-boss-extrude_side",
    "5 mm",
    "9 mm",
    "B",
    p3(11.0, 26.5, 5.0),
    p3(15.0, 26.5, 5.0),
    (
      #|{"format":"solidcraft/99","name":"t","units":"mm","next_id":95,"params":[{"name":"a","expr":"5 mm","unit":"mm"},{"name":"w","expr":"20 mm","unit":"mm"},{"name":"h","expr":"14 mm","unit":"mm"},{"name":"o","expr":"3 mm","unit":"mm"}],"features":[{"type":"sketch","plane":{"type":"placed","origin":["a","2.0","3.0"],"x_dir":[0,1.0,0],"y_dir":[0,0,1.0]},"sketch":{"constraints":[],"counters":{},"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[3,-5],"fixed":false},{"id":"p2","pos":[23,-5],"fixed":false},{"id":"p3","pos":[23,9],"fixed":false},{"id":"p4","pos":[3,9],"fixed":false}],"curves":[{"id":"c1","type":"line","a":1,"b":2,"construction":false},{"id":"c2","type":"line","a":2,"b":3,"construction":false},{"id":"c3","type":"line","a":3,"b":4,"construction":false},{"id":"c4","type":"line","a":4,"b":1,"construction":false}]},"id":1,"name":"S1","suppressed":false},{"type":"extrude","operation":"new_body","sketch":1,"profiles":{"type":"all"},"extent":{"convention":"total_distance","direction":"positive","distance":"12"},"body_names":["A"],"id":2,"name":"S2","suppressed":false},{"type":"cylinder","base":[11.0,24.0,10.04],"axis":[0,1.0,0],"radius":"0.6","height":"3","operation":"cut","id":3,"name":"S3","suppressed":false},{"type":"sketch","plane":{"type":"face","plane":{"origin":[10.0,25.0,4.0],"x_dir":[-0.931791280280601,-0.0,-0.3629945040810377],"y_dir":[-0.3629945040810377,0.0,0.931791280280601]},"at":[11.0,25.0,5.25],"name":"F2:side:c2","anchor":{"author_path":[],"component":0,"coordinates":[1.0,5.0],"path":[],"x_axis":[-0.3629945040810377,-0.931791280280601],"target":{"body":"A","certificate":{"kind":"extrude_side","sketch":1,"curve":"c2"},"name":"F2:side:c2","origin_feature":2,"point":[11.0,25.0,5.25]}}},"sketch":{"constraints":[],"counters":{},"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[-1.2947857843616388,0.5687967761995633],"fixed":false}],"curves":[{"id":"o","type":"circle","c":1,"r":1.1,"construction":false}]},"id":4,"name":"S4","suppressed":false},{"type":"extrude","operation":"new_body","sketch":4,"profiles":{"type":"all"},"extent":{"convention":"total_distance","direction":"positive","distance":"3"},"body_names":["B"],"id":5,"name":"S5","suppressed":false}]}
    ),
  ),
  (
    "dim-hole-extrude_cap",
    "5 mm",
    "9 mm",
    "A",
    p3(6.792210208, 13.998313314, 17.402123201),
    p3(9.197472669, 13.998313314, 20.609139816),
    (
      #|{"format":"solidcraft/99","name":"t","units":"mm","next_id":95,"params":[{"name":"a","expr":"5 mm","unit":"mm"},{"name":"w","expr":"20 mm","unit":"mm"},{"name":"h","expr":"14 mm","unit":"mm"},{"name":"o","expr":"5 mm","unit":"mm"}],"features":[{"type":"sketch","plane":{"type":"custom","plane":{"origin":[1.0,2.0,3.0],"x_dir":[0.6,0,0.8],"y_dir":[0,1.0,0]}},"sketch":{"constraints":[{"id":"k1","type":"distance_x","p":0,"q":1,"param":"a","value":5.0},{"id":"k2","type":"horizontal","l":0},{"id":"k3","type":"vertical","l":1},{"id":"k4","type":"horizontal","l":2},{"id":"k5","type":"vertical","l":3},{"id":"k6","type":"distance_x","p":1,"q":2,"param":"w","value":20.0},{"id":"k7","type":"distance_y","p":2,"q":3,"param":"h","value":14.0},{"id":"k8","type":"distance_y","p":0,"q":1,"param":"o","value":5.0}],"counters":{},"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[5,5],"fixed":false},{"id":"p2","pos":[25,5],"fixed":false},{"id":"p3","pos":[25,19],"fixed":false},{"id":"p4","pos":[5,19],"fixed":false}],"curves":[{"id":"c1","type":"line","a":1,"b":2,"construction":false},{"id":"c2","type":"line","a":2,"b":3,"construction":false},{"id":"c3","type":"line","a":3,"b":4,"construction":false},{"id":"c4","type":"line","a":4,"b":1,"construction":false}]},"id":1,"name":"S1","suppressed":false},{"type":"extrude","operation":"new_body","sketch":1,"profiles":{"type":"all"},"extent":{"convention":"total_distance","direction":"positive","distance":"8"},"body_names":["A"],"id":2,"name":"S2","suppressed":false},{"type":"cylinder","base":[12.728,14.0,20.304000000000002],"axis":[0.8,-0.0,-0.6],"radius":"0.6","height":"3","operation":"cut","id":3,"name":"S3","suppressed":false},{"type":"sketch","plane":{"type":"face","plane":{"origin":[1.0000000000000007,2.0,2.9999999999999996],"x_dir":[0.0,1.0,0.0],"y_dir":[0.6,-0.0,0.8]},"at":[10.15,14.0,15.2],"name":"F2:start","anchor":{"author_path":[],"component":0,"coordinates":[0.0,0.0],"path":[],"x_axis":[0,-1],"target":{"body":"A","certificate":{"kind":"extrude_cap","sketch":1,"outer":["c1","c2","c3","c4"],"holes":[],"high":false},"name":"F2:cap:low:3d98a2493b880ba65b5c43a36786a99b29cb37bac0fc282eed8fc2d990e45086","origin_feature":2,"point":[10.15,14.0,15.2]}}},"sketch":{"constraints":[],"counters":{},"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[13.0,15.0],"fixed":false}],"curves":[]},"id":4,"name":"S4","suppressed":false},{"type":"hole","position":[1.0000000000000007,2.0,2.9999999999999996],"direction":[-0.8,0.0,0.6],"diameter":"2","depth":"1.2","points":{"sketch":4,"ids":["p1"]},"id":5,"name":"S5","suppressed":false}]}
    ),
  ),
  (
    "stack-plane-extrude_side",
    "10 mm",
    "16 mm",
    "B",
    p3(10.372156061, 11.327933523, 13.5),
    p3(10.372156061, 11.327933523, 19.5),
    (
      #|{"format":"solidcraft/99","name":"t","units":"mm","next_id":95,"params":[{"name":"a","expr":"10 mm","unit":"mm"}],"features":[{"type":"box","corner":["-7","5","0"],"length":"24","width":"18","height":"a","operation":"new_body","body_names":["A"],"id":1,"name":"S1","suppressed":false},{"type":"sketch","plane":{"type":"face","plane":{"origin":[0.0,0.0,10.0],"x_dir":[0.8953593435014691,-0.4453444127915139,0.0],"y_dir":[0.4453444127915139,0.8953593435014691,-0.0]},"at":[5.25,14.0,10.0],"name":"F1:+z","anchor":{"author_path":[],"component":0,"coordinates":[0.0,0.0],"path":[],"x_axis":[0.8953593435014691,-0.4453444127915139],"target":{"body":"A","certificate":{"kind":"box","axis":2,"high":true},"name":"F1:+z","origin_feature":1,"point":[5.25,14.0,10.0]}}},"sketch":{"constraints":[],"counters":{},"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[-6.258025061573849,11.261752872978136],"fixed":false},{"id":"p2","pos":[2.741974938426151,11.261752872978136],"fixed":false},{"id":"p3","pos":[2.741974938426151,18.261752872978136],"fixed":false},{"id":"p4","pos":[-6.258025061573849,18.261752872978136],"fixed":false}],"curves":[{"id":"c1","type":"line","a":1,"b":2,"construction":false},{"id":"c2","type":"line","a":2,"b":3,"construction":false},{"id":"c3","type":"line","a":3,"b":4,"construction":false},{"id":"c4","type":"line","a":4,"b":1,"construction":false}]},"id":2,"name":"S2","suppressed":false},{"type":"extrude","operation":"join","sketch":2,"profiles":{"type":"all"},"extent":{"convention":"total_distance","direction":"positive","distance":"7"},"body_names":[],"id":3,"name":"S3","suppressed":false},{"type":"cylinder","base":[9.44307027586219,15.073651025124018,13.5],"axis":[0.8953593435014691,-0.4453444127915139,0.0],"radius":"0.6","height":"3","operation":"cut","id":4,"name":"S4","suppressed":false},{"type":"construction_plane","plane":{"type":"face","plane":{"origin":[9.02911704575661,11.995950142438186,14.0],"x_dir":[0.39017809219568034,0.7844481494382789,0.48208106912987037],"y_dir":[-0.21469211064954732,-0.43163578957060705,0.8761266134449981]},"at":[9.140453148954489,12.219789978313553,13.5],"name":"F3:side:c2","anchor":{"author_path":[],"component":0,"coordinates":[14.761752872978136,4.0],"path":[],"x_axis":[0.8761266134449981,0.48208106912987037],"target":{"body":"A","certificate":{"kind":"extrude_side","sketch":2,"curve":"c2"},"name":"F3:side:c2","origin_feature":3,"point":[9.140453148954489,12.219789978313553,13.5]}}},"id":5,"name":"S5","suppressed":false},{"type":"sketch","plane":{"type":"construction","feature":5},"sketch":{"constraints":[],"counters":{},"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[-0.24104053456493518,-0.43806330672249905],"fixed":false}],"curves":[{"id":"o","type":"circle","c":1,"r":1.1,"construction":false}]},"id":6,"name":"S6","suppressed":false},{"type":"extrude","operation":"new_body","sketch":6,"profiles":{"type":"all"},"extent":{"convention":"total_distance","direction":"positive","distance":"3"},"body_names":["B"],"id":7,"name":"S7","suppressed":false}]}
    ),
  ),
  (
    "cyl-flip-cylinder_cap",
    "4 mm",
    "9 mm",
    "B",
    p3(14.5, -4.0, 1.0),
    p3(19.5, -4.0, 1.0),
    (
      #|{"format":"solidcraft/99","name":"t","units":"mm","next_id":95,"params":[{"name":"a","expr":"4 mm","unit":"mm"}],"features":[{"type":"cylinder","base":["a","-3","1"],"axis":[1.0,0,0],"radius":"9","height":"12","operation":"new_body","body_names":["A"],"id":1,"name":"S1","suppressed":false},{"type":"cylinder","base":[15.0,0.7799999999999998,1.0],"axis":[1.0,0,0],"radius":"0.6","height":"3","operation":"join","id":2,"name":"S2","suppressed":false},{"type":"sketch","plane":{"type":"flipped","base":{"type":"face","plane":{"origin":[16.0,-3.0,1.0],"x_dir":[0.0,1.0,0.0],"y_dir":[0.0,0.0,1.0]},"at":[16.0,-2.75,1.0],"name":"F1:top","anchor":{"author_path":[],"component":0,"coordinates":[0.0,0.0],"path":[],"x_axis":[1,0],"target":{"body":"A","certificate":{"kind":"cylinder_cap","high":true},"name":"F1:top","origin_feature":1,"point":[16.0,-2.75,1.0]}}},"about_y":true},"sketch":{"constraints":[],"counters":{},"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[1.0,0.0],"fixed":false}],"curves":[{"id":"o","type":"circle","c":1,"r":1.1,"construction":false}]},"id":3,"name":"S3","suppressed":false},{"type":"extrude","operation":"new_body","sketch":3,"profiles":{"type":"all"},"extent":{"convention":"total_distance","direction":"positive","distance":"3"},"body_names":["B"],"id":4,"name":"S4","suppressed":false}]}
    ),
  ),
  (
    "cyl-chainM-cylinder_cap",
    "4 mm",
    "9 mm",
    "B",
    p3(8.0, 7.2, 10.85),
    p3(18.0, 7.2, 10.85),
    (
      #|{"format":"solidcraft/99","name":"t","units":"mm","next_id":95,"params":[{"name":"a","expr":"4 mm","unit":"mm"}],"features":[{"type":"cylinder","base":["a","-3","1"],"axis":[0,0.6,0.8],"radius":"9","height":"12","operation":"new_body","body_names":["A"],"id":1,"name":"S1","suppressed":false},{"type":"move","bodies":["A"],"translate":["a","0","0"],"rotate_axis":[0,0,1],"angle":"0 deg","id":2,"name":"S2","suppressed":false},{"type":"sketch","plane":{"type":"face","plane":{"origin":[8.0,4.199999999999999,10.600000000000001],"x_dir":[1.0,0.0,0.0],"y_dir":[0.0,0.8,-0.6]},"at":[7.75,4.199999999999999,10.600000000000001],"name":"F1:top","anchor":{"author_path":[],"component":0,"coordinates":[0.0,0.0],"path":[],"x_axis":[-1,0],"target":{"body":"A","certificate":{"kind":"cylinder_cap","high":true},"name":"F1:top","origin_feature":1,"point":[7.75,4.199999999999999,10.600000000000001]}}},"sketch":{"constraints":[],"counters":{},"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[-1.25,-1.25],"fixed":false},{"id":"p2","pos":[1.25,-1.25],"fixed":false},{"id":"p3","pos":[1.25,1.25],"fixed":false},{"id":"p4","pos":[-1.25,1.25],"fixed":false}],"curves":[{"id":"c1","type":"line","a":1,"b":2,"construction":false},{"id":"c2","type":"line","a":2,"b":3,"construction":false},{"id":"c3","type":"line","a":3,"b":4,"construction":false},{"id":"c4","type":"line","a":4,"b":1,"construction":false}]},"id":3,"name":"S3","suppressed":false},{"type":"extrude","operation":"join","sketch":3,"profiles":{"type":"all"},"extent":{"convention":"total_distance","direction":"positive","distance":"4"},"body_names":[],"id":4,"name":"S4","suppressed":false},{"type":"sketch","plane":{"type":"face","plane":{"origin":[9.0,6.3999999999999995,11.450000000000001],"x_dir":[0.32986629657058547,-0.5664165971255171,-0.7552221295006896],"y_dir":[-0.9440276618758618,-0.19791977794235127,-0.2638930372564684]},"at":[7.75,6.3999999999999995,11.450000000000001],"name":"F4:side:c3","anchor":{"author_path":[],"component":0,"coordinates":[-1.0,2.0],"path":[],"x_axis":[-0.32986629657058547,-0.9440276618758618],"target":{"body":"A","certificate":{"kind":"extrude_side","sketch":3,"curve":"c3"},"name":"F4:side:c3","origin_feature":4,"point":[7.75,6.3999999999999995,11.450000000000001]}}},"sketch":{"constraints":[],"counters":{},"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[-0.32986629657058547,0.9440276618758618],"fixed":false}],"curves":[{"id":"o","type":"circle","c":1,"r":0.6,"construction":false}]},"id":5,"name":"S5","suppressed":false},{"type":"extrude","operation":"new_body","sketch":5,"profiles":{"type":"all"},"extent":{"convention":"total_distance","direction":"positive","distance":"2"},"body_names":["B"],"id":6,"name":"S6","suppressed":false}]}
    ),
  ),
  (
    "placed-hole-extrude_cap",
    "5 mm",
    "9 mm",
    "A",
    p3(-3.807526565, 12.0, 6.603167306),
    p3(-3.807526565, 16.001348364, 6.603167306),
    (
      #|{"format":"solidcraft/99","name":"t","units":"mm","next_id":95,"params":[{"name":"a","expr":"5 mm","unit":"mm"},{"name":"w","expr":"20 mm","unit":"mm"},{"name":"h","expr":"14 mm","unit":"mm"},{"name":"o","expr":"-10 mm","unit":"mm"}],"features":[{"type":"sketch","plane":{"type":"placed","origin":["1.0","a","3.0"],"x_dir":[0.6,0,0.8],"y_dir":[0,1.0,0]},"sketch":{"constraints":[],"counters":{},"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[-10,0],"fixed":false},{"id":"p2","pos":[10,0],"fixed":false},{"id":"p3","pos":[10,14],"fixed":false},{"id":"p4","pos":[-10,14],"fixed":false}],"curves":[{"id":"c1","type":"line","a":1,"b":2,"construction":false},{"id":"c2","type":"line","a":2,"b":3,"construction":false},{"id":"c3","type":"line","a":3,"b":4,"construction":false},{"id":"c4","type":"line","a":4,"b":1,"construction":false}]},"id":1,"name":"S1","suppressed":false},{"type":"extrude","operation":"new_body","sketch":1,"profiles":{"type":"all"},"extent":{"convention":"total_distance","direction":"positive","distance":"12"},"body_names":["A"],"id":2,"name":"S2","suppressed":false},{"type":"cylinder","base":[3.7280000000000006,12.0,8.304],"axis":[0.8,-0.0,-0.6],"radius":"0.6","height":"3","operation":"cut","id":3,"name":"S3","suppressed":false},{"type":"sketch","plane":{"type":"face","plane":{"origin":[1.0,12.0,3.0],"x_dir":[0.6,0.0,0.8],"y_dir":[0.0,-1.0,0.0]},"at":[1.15,12.0,3.2],"name":"F2:start","anchor":{"author_path":[],"component":0,"coordinates":[0.0,-7.0],"path":[],"x_axis":[1,0],"target":{"body":"A","certificate":{"kind":"extrude_cap","sketch":1,"outer":["c1","c2","c3","c4"],"holes":[],"high":false},"name":"F2:cap:low:3d98a2493b880ba65b5c43a36786a99b29cb37bac0fc282eed8fc2d990e45086","origin_feature":2,"point":[1.15,12.0,3.2]}}},"sketch":{"constraints":[],"counters":{},"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[0.0,0.0],"fixed":false}],"curves":[]},"id":4,"name":"S4","suppressed":false},{"type":"hole","position":[1.0,12.0,3.0],"direction":[-0.8,0.0,0.6],"diameter":"2","depth":"1.2","points":{"sketch":4,"ids":["p1"]},"id":5,"name":"S5","suppressed":false}]}
    ),
  ),
  (
    "dim-flip-extrude_side",
    "5 mm",
    "9 mm",
    "B",
    p3(7.632785625, 8.5, 17.997315215),
    p3(7.632785625, 12.5, 17.997315215),
    (
      #|{"format":"solidcraft/99","name":"t","units":"mm","next_id":95,"params":[{"name":"a","expr":"5 mm","unit":"mm"},{"name":"w","expr":"20 mm","unit":"mm"},{"name":"h","expr":"14 mm","unit":"mm"},{"name":"o","expr":"2 mm","unit":"mm"}],"features":[{"type":"sketch","plane":{"type":"custom","plane":{"origin":[1.0,2.0,3.0],"x_dir":[0.6,0,0.8],"y_dir":[0,1.0,0]}},"sketch":{"constraints":[{"id":"k1","type":"distance_y","p":0,"q":1,"param":"a","value":5.0},{"id":"k2","type":"horizontal","l":0},{"id":"k3","type":"vertical","l":1},{"id":"k4","type":"horizontal","l":2},{"id":"k5","type":"vertical","l":3},{"id":"k6","type":"distance_x","p":1,"q":2,"param":"w","value":20.0},{"id":"k7","type":"distance_y","p":2,"q":3,"param":"h","value":14.0},{"id":"k8","type":"distance_x","p":0,"q":1,"param":"o","value":2.0}],"counters":{},"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[2,5],"fixed":false},{"id":"p2","pos":[22,5],"fixed":false},{"id":"p3","pos":[22,19],"fixed":false},{"id":"p4","pos":[2,19],"fixed":false}],"curves":[{"id":"c1","type":"line","a":1,"b":2,"construction":false},{"id":"c2","type":"line","a":2,"b":3,"construction":false},{"id":"c3","type":"line","a":3,"b":4,"construction":false},{"id":"c4","type":"line","a":4,"b":1,"construction":false}]},"id":1,"name":"S1","suppressed":false},{"type":"extrude","operation":"new_body","sketch":1,"profiles":{"type":"all"},"extent":{"convention":"total_distance","direction":"positive","distance":"12"},"body_names":["A"],"id":2,"name":"S2","suppressed":false},{"type":"cylinder","base":[6.423999999999999,8.0,20.232000000000003],"axis":[-0.0,-1.0,-0.0],"radius":"0.6","height":"3","operation":"cut","id":3,"name":"S3","suppressed":false},{"type":"sketch","plane":{"type":"flipped","base":{"type":"face","plane":{"origin":[5.099999999999999,7.0,16.800000000000004],"x_dir":[-0.9204575812013461,0.0,-0.39084247620872453],"y_dir":[0.39084247620872453,0.0,-0.9204575812013461]},"at":[3.5499999999999985,7.0,16.400000000000002],"name":"F2:side:c1","anchor":{"author_path":[],"component":0,"coordinates":[13.500000000000002,5.000000000000003],"path":[],"x_axis":[-0.8649485296877872,0.5018605792358423],"target":{"body":"A","certificate":{"kind":"extrude_side","sketch":1,"curve":"c1"},"name":"F2:side:c1","origin_feature":2,"point":[3.5499999999999985,7.0,16.400000000000002]}}},"about_y":true},"sketch":{"constraints":[],"counters":{},"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[2.799283373767524,-0.11215766083402279],"fixed":false}],"curves":[{"id":"o","type":"circle","c":1,"r":1.1,"construction":false}]},"id":4,"name":"S4","suppressed":false},{"type":"extrude","operation":"new_body","sketch":4,"profiles":{"type":"all"},"extent":{"convention":"total_distance","direction":"positive","distance":"3"},"body_names":["B"],"id":5,"name":"S5","suppressed":false}]}
    ),
  ),
  (
    "shell-hole-shell_planar",
    "3 mm",
    "7 mm",
    "A",
    p3(14.975019854, 13.998626546, 3.918716752),
    p3(18.980753068, 14.0, 3.919305754),
    (
      #|{"format":"solidcraft/99","name":"t","units":"mm","next_id":95,"params":[{"name":"a","expr":"3 mm","unit":"mm"}],"features":[{"type":"box","corner":["a","5","0"],"length":"24","width":"18","height":"10","operation":"new_body","body_names":["A"],"id":1,"name":"S1","suppressed":false},{"type":"shell","faces":[[15.0,14.0,10]],"face_names":["F1:+z"],"thickness":"2","id":2,"name":"S2","suppressed":false},{"type":"cylinder","base":[26.0,16.52,5.0],"axis":[-1.0,-0.0,-0.0],"radius":"0.6","height":"3","operation":"cut","id":3,"name":"S3","suppressed":false},{"type":"sketch","plane":{"type":"face","plane":{"origin":[25.0,14.0,4.5],"x_dir":[0.0,0.0,1.0],"y_dir":[0.0,1.0,0.0]},"at":[25.0,14.25,5.0],"name":"F2:inner(F1:+x)","anchor":{"author_path":[],"component":0,"coordinates":[14.0,-4.5],"path":[],"x_axis":[0,-1],"target":{"body":"A","certificate":{"kind":"shell_planar","source_producer":1,"source":{"kind":"box","axis":0,"high":true},"inner":true},"name":"F2:shell:inner:box:+x","origin_feature":2,"point":[25.0,14.25,5.0]}}},"sketch":{"constraints":[],"counters":{},"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[1.5,0.0],"fixed":false}],"curves":[]},"id":4,"name":"S4","suppressed":false},{"type":"hole","position":[25.0,14.0,4.5],"direction":[1.0,0.0,0.0],"diameter":"2","depth":"1.2","points":{"sketch":4,"ids":["p1"]},"id":5,"name":"S5","suppressed":false}]}
    ),
  ),
  (
    "placed-flipMC-extrude_side",
    "5 mm",
    "9 mm",
    "B",
    p3(16.6, -1.5, -4.2),
    p3(20.6, -1.5, -4.2),
    (
      #|{"format":"solidcraft/99","name":"t","units":"mm","next_id":95,"params":[{"name":"a","expr":"5 mm","unit":"mm"},{"name":"w","expr":"20 mm","unit":"mm"},{"name":"h","expr":"14 mm","unit":"mm"},{"name":"o","expr":"0 mm","unit":"mm"}],"features":[{"type":"sketch","plane":{"type":"placed","origin":["a","2.0","3.0"],"x_dir":[0.6,0,0.8],"y_dir":[0,1.0,0]},"sketch":{"constraints":[],"counters":{},"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[0,-5],"fixed":false},{"id":"p2","pos":[20,-5],"fixed":false},{"id":"p3","pos":[20,9],"fixed":false},{"id":"p4","pos":[0,9],"fixed":false}],"curves":[{"id":"c1","type":"line","a":1,"b":2,"construction":false},{"id":"c2","type":"line","a":2,"b":3,"construction":false},{"id":"c3","type":"line","a":3,"b":4,"construction":false},{"id":"c4","type":"line","a":4,"b":1,"construction":false}]},"id":1,"name":"S1","suppressed":false},{"type":"extrude","operation":"new_body","sketch":1,"profiles":{"type":"all"},"extent":{"convention":"total_distance","direction":"negative","distance":"12"},"body_names":["A"],"id":2,"name":"S2","suppressed":false},{"type":"move","bodies":["A"],"translate":["2","0","0"],"rotate_axis":[0,0,1],"angle":"0 deg","id":3,"name":"S3","suppressed":false},{"type":"sketch","plane":{"type":"flipped","base":{"type":"face","plane":{"origin":[7.0,-3.0,3.0],"x_dir":[0.6,0.0,0.8],"y_dir":[-0.8,0.0,0.6]},"at":[17.950000000000003,-3.0,7.6000000000000005],"name":"F2:side:c1","anchor":{"author_path":[],"component":0,"coordinates":[0.0,0.0],"path":[],"x_axis":[1,0],"target":{"body":"A","certificate":{"kind":"extrude_side","sketch":1,"curve":"c1"},"name":"F2:side:c1","origin_feature":2,"point":[17.950000000000003,-3.0,7.6000000000000005]}},"centred":true},"about_y":true},"sketch":{"constraints":[],"counters":{},"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[10.0,-6.0],"fixed":false}],"curves":[{"id":"o","type":"circle","c":1,"r":1.1,"construction":false}]},"id":4,"name":"S4","suppressed":false},{"type":"extrude","operation":"new_body","sketch":4,"profiles":{"type":"all"},"extent":{"convention":"total_distance","direction":"positive","distance":"3"},"body_names":["B"],"id":5,"name":"S5","suppressed":false}]}
    ),
  ),
  (
    "dim-bossM-extrude_cap",
    "5 mm",
    "9 mm",
    "B",
    p3(11.490381057, 18.758330249, 1.5),
    p3(15.490381057, 18.758330249, 1.5),
    (
      #|{"format":"solidcraft/99","name":"t","units":"mm","next_id":95,"params":[{"name":"a","expr":"5 mm","unit":"mm"},{"name":"w","expr":"20 mm","unit":"mm"},{"name":"h","expr":"14 mm","unit":"mm"},{"name":"o","expr":"4 mm","unit":"mm"}],"features":[{"type":"sketch","plane":{"type":"custom","plane":{"origin":[1.0,2.0,3.0],"x_dir":[1.0,0,0],"y_dir":[0,1.0,0]}},"sketch":{"constraints":[{"id":"k1","type":"distance_x","p":0,"q":1,"param":"a","value":5.0},{"id":"k2","type":"horizontal","l":0},{"id":"k3","type":"vertical","l":1},{"id":"k4","type":"horizontal","l":2},{"id":"k5","type":"vertical","l":3},{"id":"k6","type":"distance_x","p":1,"q":2,"param":"w","value":20.0},{"id":"k7","type":"distance_y","p":2,"q":3,"param":"h","value":14.0},{"id":"k8","type":"distance_y","p":0,"q":1,"param":"o","value":4.0}],"counters":{},"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[5,4],"fixed":false},{"id":"p2","pos":[25,4],"fixed":false},{"id":"p3","pos":[25,18],"fixed":false},{"id":"p4","pos":[5,18],"fixed":false}],"curves":[{"id":"c1","type":"line","a":1,"b":2,"construction":false},{"id":"c2","type":"line","a":2,"b":3,"construction":false},{"id":"c3","type":"line","a":3,"b":4,"construction":false},{"id":"c4","type":"line","a":4,"b":1,"construction":false}]},"id":1,"name":"S1","suppressed":false},{"type":"extrude","operation":"new_body","sketch":1,"profiles":{"type":"all"},"extent":{"convention":"total_distance","direction":"positive","distance":"12"},"body_names":["A"],"id":2,"name":"S2","suppressed":false},{"type":"move","bodies":["A"],"translate":["a","0","0"],"rotate_axis":[0,0,1],"angle":"30 deg","id":3,"name":"S3","suppressed":false},{"type":"sketch","plane":{"type":"face","plane":{"origin":[13.155444566227679,20.87435565298214,3.0],"x_dir":[-0.8660254037844387,-0.49999999999999994,0.0],"y_dir":[-0.49999999999999994,0.8660254037844387,-0.0]},"at":[12.57291281149713,19.3833302491977,3.0],"name":"F2:bottom","anchor":{"author_path":[],"component":0,"coordinates":[16.5,-12.0],"path":[],"x_axis":[-1,0],"target":{"body":"A","certificate":{"kind":"extrude_cap","sketch":1,"outer":["c1","c2","c3","c4"],"holes":[],"high":false},"name":"F2:cap:low:3d98a2493b880ba65b5c43a36786a99b29cb37bac0fc282eed8fc2d990e45086","origin_feature":2,"point":[12.57291281149713,19.3833302491977,3.0]}}},"sketch":{"constraints":[],"counters":{},"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[2.5,-1.0],"fixed":false}],"curves":[{"id":"o","type":"circle","c":1,"r":1.1,"construction":false}]},"id":4,"name":"S4","suppressed":false},{"type":"extrude","operation":"new_body","sketch":4,"profiles":{"type":"all"},"extent":{"convention":"total_distance","direction":"positive","distance":"3"},"body_names":["B"],"id":5,"name":"S5","suppressed":false}]}
    ),
  ),
  (
    "shell-offsetC-shell_planar",
    "3 mm",
    "7 mm",
    "B",
    p3(29.988975564, 28.0, -1.0),
    p3(33.999475027, 28.0, -1.0),
    (
      #|{"format":"solidcraft/99","name":"t","units":"mm","next_id":95,"params":[{"name":"a","expr":"3 mm","unit":"mm"}],"features":[{"type":"box","corner":["a","5","2"],"length":"24","width":"18","height":"10","operation":"new_body","body_names":["A"],"id":1,"name":"S1","suppressed":false},{"type":"shell","faces":[[15.0,14.0,12]],"face_names":["F1:+z"],"thickness":"2","id":2,"name":"S2","suppressed":false},{"type":"cylinder","base":[19.2,14.0,3.0],"axis":[0.0,0,-1.0],"radius":"0.6","height":"3","operation":"join","id":3,"name":"S3","suppressed":false},{"type":"construction_plane","plane":{"type":"offset","base":{"type":"face","plane":{"origin":[0.0,0.0,2.0],"x_dir":[-1.0,0.0,0.0],"y_dir":[0.0,1.0,0.0]},"at":[15.25,14.0,2.0],"name":"F1:-z","anchor":{"author_path":[],"component":0,"coordinates":[0.0,0.0],"path":[],"x_axis":[-1,0],"target":{"body":"A","certificate":{"kind":"shell_planar","source_producer":1,"source":{"kind":"box","axis":2,"high":false},"inner":false},"name":"F2:shell:outer:box:-z","origin_feature":2,"point":[15.25,14.0,2.0]}},"centred":true},"distance":"1.5"},"id":4,"name":"S4","suppressed":false},{"type":"sketch","plane":{"type":"construction","feature":4},"sketch":{"constraints":[],"counters":{},"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[-15.0,14.0],"fixed":false}],"curves":[{"id":"o","type":"circle","c":1,"r":1.1,"construction":false}]},"id":5,"name":"S5","suppressed":false},{"type":"extrude","operation":"new_body","sketch":5,"profiles":{"type":"all"},"extent":{"convention":"total_distance","direction":"positive","distance":"3"},"body_names":["B"],"id":6,"name":"S6","suppressed":false}]}
    ),
  ),
  (
    "box-planeM-box",
    "-7 mm",
    "-3 mm",
    "B",
    p3(-21.0, 5.0, -1.5),
    p3(-17.0, 5.0, -1.5),
    (
      #|{"format":"solidcraft/99","name":"t","units":"mm","next_id":95,"params":[{"name":"a","expr":"-7 mm","unit":"mm"}],"features":[{"type":"box","corner":["a","5","0"],"length":"24","width":"18","height":"10","operation":"new_body","body_names":["A"],"id":1,"name":"S1","suppressed":false},{"type":"move","bodies":["A"],"translate":["a","0","0"],"rotate_axis":[0,0,1],"angle":"90 deg","id":2,"name":"S2","suppressed":false},{"type":"construction_plane","plane":{"type":"face","plane":{"origin":[-7.0,0.0,0.0],"x_dir":[6.123233995736766e-17,1.0,0.0],"y_dir":[1.0,-6.123233995736766e-17,0.0]},"at":[-21.0,5.250000000000001,0.0],"name":"F1:-z","anchor":{"author_path":[],"component":0,"coordinates":[0.0,0.0],"path":[],"x_axis":[1,0],"target":{"body":"A","certificate":{"kind":"box","axis":2,"high":false},"name":"F1:-z","origin_feature":1,"point":[-21.0,5.250000000000001,0.0]}}},"id":3,"name":"S3","suppressed":false},{"type":"sketch","plane":{"type":"construction","feature":3},"sketch":{"constraints":[],"counters":{},"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[5.0,-14.0],"fixed":false}],"curves":[{"id":"o","type":"circle","c":1,"r":1.1,"construction":false}]},"id":4,"name":"S4","suppressed":false},{"type":"extrude","operation":"new_body","sketch":4,"profiles":{"type":"all"},"extent":{"convention":"total_distance","direction":"positive","distance":"3"},"body_names":["B"],"id":5,"name":"S5","suppressed":false}]}
    ),
  ),
  (
    "shell-holeM-shell_planar",
    "10 mm",
    "16 mm",
    "A",
    p3(-3.998184252, 5.0, 3.929110794),
    p3(2.001517537, 8.004552611, 3.834483004),
    (
      #|{"format":"solidcraft/99","name":"t","units":"mm","next_id":95,"params":[{"name":"a","expr":"10 mm","unit":"mm"}],"features":[{"type":"box","corner":["-7","5","0"],"length":"a + 14 mm","width":"18","height":"10","operation":"new_body","body_names":["A"],"id":1,"name":"S1","suppressed":false},{"type":"shell","faces":[[5.0,14.0,10]],"face_names":["F1:+z"],"thickness":"2","id":2,"name":"S2","suppressed":false},{"type":"move","bodies":["A"],"translate":["a","0","0"],"rotate_axis":[0,0,1],"angle":"90 deg","id":3,"name":"S3","suppressed":false},{"type":"sketch","plane":{"type":"face","plane":{"origin":[-4.0,5.000000000000001,0.0],"x_dir":[-1.0,6.123233995736766e-17,0.0],"y_dir":[6.123233995736766e-17,1.0,0.0]},"at":[-4.0,5.250000000000001,0.0],"name":"F1:-z","anchor":{"author_path":[],"component":0,"coordinates":[5.0,-14.0],"path":[],"x_axis":[0,-1],"target":{"body":"A","certificate":{"kind":"shell_planar","source_producer":1,"source":{"kind":"box","axis":2,"high":false},"inner":false},"name":"F2:shell:outer:box:-z","origin_feature":2,"point":[-4.0,5.250000000000001,0.0]}}},"sketch":{"constraints":[],"counters":{},"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[1.0,0.0],"fixed":false}],"curves":[]},"id":4,"name":"S4","suppressed":false},{"type":"hole","position":[-4.0,5.000000000000001,0.0],"direction":[-0.0,-0.0,1.0],"diameter":"2","depth":"1.2","points":{"sketch":4,"ids":["p1"]},"id":5,"name":"S5","suppressed":false}]}
    ),
  ),
  (
    "contour-first-wall",
    "74.6788 mm",
    "83.64025600000001 mm",
    "B0",
    p3(28.8522, 37.34, -16.801770285),
    p3(28.8522, 37.34, -16.801770285),
    (
      #|{"format":"solidcraft/99","name":"t","units":"mm","next_id":300,"params":[{"name":"a","expr":"74.6788 mm","unit":"mm"}],"sheet":{"active":"M","rules":[{"name":"M","thickness":"2 mm","bend_radius":"2 mm","k_factor":"0.4","gap":"Thickness","relief_width":"2 mm","relief_depth":"1 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}]},"features":[{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XZ"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[31.8522,29.6],"fixed":false},{"id":"p1","pos":[31.8522,0],"fixed":false},{"id":"p2","pos":[0,0],"fixed":false},{"id":"p3","pos":[0,29.6],"fixed":false}],"curves":[{"id":"l1","type":"line","a":0,"b":1,"construction":false},{"id":"l2","type":"line","a":1,"b":2,"construction":false},{"id":"l3","type":"line","a":2,"b":3,"construction":false}]}},{"id":2,"name":"C2","type":"sheet_contour","suppressed":false,"sketch":1,"curves":["l1","l2","l3"],"distance":"a","body_names":["P"]},{"type":"sketch","plane":{"type":"face","plane":{"origin":[29.8522,37.34,-16.801770284974],"x_dir":[0.0,0.0,1.0],"y_dir":[0.0,1.0,0.0]},"at":[29.852200000000007,37.3394,-16.79999999997429],"name":"F2:bottom:l1","anchor":{"author_path":[],"component":0,"coordinates":[-13.2,37.34],"path":[],"x_axis":[1.0,0.0],"target":{"body":"P","certificate":{"kind":"lineage"},"name":"F2:bottom:l1","origin_feature":2,"point":[29.852200000000007,37.3394,-16.79999999997429]}}},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p1","pos":[0,0],"fixed":false}],"curves":[{"id":"o","type":"circle","c":0,"r":1,"construction":false}]},"id":200,"name":"Q0","suppressed":false},{"type":"extrude","operation":"new_body","sketch":200,"profiles":{"type":"all"},"extent":{"convention":"total_distance","direction":"positive","distance":"2"},"body_names":["B0"],"id":201,"name":"E0","suppressed":false}]}
    ),
  ),
  (
    "contour-equal-walls",
    "72.5557 mm",
    "81.26238400000001 mm",
    "B0",
    p3(0.0043, 3.0, 20.0),
    p3(-8.702384, 3.0, 20.0),
    (
      #|{"format":"solidcraft/99","name":"t","units":"mm","next_id":300,"params":[{"name":"a","expr":"72.5557 mm","unit":"mm"}],"sheet":{"active":"M","rules":[{"name":"M","thickness":"2 mm","bend_radius":"2 mm","k_factor":"0.4","gap":"Thickness","relief_width":"2 mm","relief_depth":"1 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}]},"features":[{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"YZ"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[22.0,36.0],"fixed":false},{"id":"p1","pos":[22.0,0],"fixed":false},{"id":"p2","pos":[0,0],"fixed":false},{"id":"p3","pos":[0,36.0],"fixed":false}],"curves":[{"id":"l1","type":"line","a":0,"b":1,"construction":false},{"id":"l2","type":"line","a":1,"b":2,"construction":false},{"id":"l3","type":"line","a":2,"b":3,"construction":false}]}},{"id":2,"name":"C2","type":"sheet_contour","suppressed":false,"sketch":1,"curves":["l1","l2","l3"],"distance":"a","body_names":["P"],"symmetric":true},{"type":"sketch","plane":{"type":"face","plane":{"origin":[0.0043,2.0,20.0],"x_dir":[0.0,0.0,1.0],"y_dir":[1.0,0.0,0.0]},"at":[0,2,20],"name":"F2:bottom:l3","anchor":{"author_path":[],"component":0,"coordinates":[20.0,72.56],"path":[],"x_axis":[1.0,0.0],"target":{"body":"P","certificate":{"kind":"lineage"},"name":"F2:bottom:l3","origin_feature":2,"point":[0,2,20]}}},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p1","pos":[0,0],"fixed":false}],"curves":[{"id":"o","type":"circle","c":0,"r":1,"construction":false}]},"id":200,"name":"Q0","suppressed":false},{"type":"extrude","operation":"new_body","sketch":200,"profiles":{"type":"all"},"extent":{"convention":"total_distance","direction":"positive","distance":"2"},"body_names":["B0"],"id":201,"name":"E0","suppressed":false}]}
    ),
  ),
]

///|
fn centre_of(model : Model, body : String) -> @values.Vec3 raise {
  let at = @tess.measure(body_named(model, body).shape.brep.unwrap()).centre
  p3(at.x, at.y, at.z)
}

///|
test "a sketch goes along with a face that shifts within its plane" {
  for row in shifted_faces {
    let (name, saved, value, body, was, now, text) = row
    let model = Model::open(@utf8.encode(text))
    let at = centre_of(model, body)
    guard at.dist(was) <= 1.0e-6 else {
      fail("\{name}, as saved: \{at.x} \{at.y} \{at.z}")
    }
    model.set_parameter("a", value) |> ignore
    let at = centre_of(model, body)
    guard at.dist(now) <= 1.0e-6 else {
      fail("\{name}, changed: \{at.x} \{at.y} \{at.z}")
    }
    for f in model.features() {
      for note in f.notes {
        guard !note.contains("as it was saved") else {
          fail("\{name}: \{note}")
        }
      }
    }
    // The changed file itself, with the planes it was saved with.
    let old = text.replace(
      old="\"name\":\"a\",\"expr\":\"\{saved}\"",
      new="\"name\":\"a\",\"expr\":\"\{value}\"",
    )
    let again = centre_of(Model::open(@utf8.encode(old)), body)
    guard again.dist(now) <= 1.0e-6 else { fail("\{name}, opened changed") }
  }
}

///|
test "a sketch on a face says when it may have been left behind" {
  let model = Model::open(
    @utf8.encode(
      (
        #|{"format":"solidcraft/99","name":"ex-side-5","units":"mm","next_id":90,"params":[{"name":"a","expr":"5 mm","unit":"mm"}],"features":[{"type":"sketch","plane":{"type":"placed","origin":["a","0","0"],"x_dir":[1,0,0],"y_dir":[0,1,0]},"sketch":{"constraints":[],"counters":{},"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[0,0],"fixed":false},{"id":"p2","pos":[20,0],"fixed":false},{"id":"p3","pos":[20,12],"fixed":false},{"id":"p4","pos":[0,12],"fixed":false}],"curves":[{"id":"c1","type":"line","a":1,"b":2,"construction":false},{"id":"c2","type":"line","a":2,"b":3,"construction":false},{"id":"c3","type":"line","a":3,"b":4,"construction":false},{"id":"c4","type":"line","a":4,"b":1,"construction":false}]},"id":1,"name":"S1","suppressed":false},{"type":"extrude","operation":"new_body","sketch":1,"profiles":{"type":"all"},"extent":{"convention":"total_distance","direction":"positive","distance":"6"},"body_names":["A"],"id":2,"name":"S2","suppressed":false},{"type":"scale","bodies":["A"],"factor":"1.5","center":[0,0,0],"id":30,"name":"X","suppressed":false},{"type":"sketch","plane":{"type":"face","plane":{"origin":[7.5,0,0],"x_dir":[1,0,0],"y_dir":[0,0,1]},"at":[22.5,0,4.5],"name":"F2:side:c1","anchor":{"author_path":[],"component":0,"coordinates":[0.0,0.0],"path":[],"x_axis":[1.0,0.0],"target":{"body":"A","certificate":{"kind":"extrude_side","sketch":1,"curve":"c1"},"name":"F2:side:c1","origin_feature":2,"point":[22.5,0,4.5]}}},"sketch":{"constraints":[],"counters":{},"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[10,3],"fixed":false}],"curves":[{"id":"o","type":"circle","c":1,"r":0.7,"construction":false}]},"id":3,"name":"S3","suppressed":false},{"type":"extrude","operation":"new_body","sketch":3,"profiles":{"type":"all"},"extent":{"convention":"total_distance","direction":"positive","distance":"2"},"body_names":["B"],"id":4,"name":"S4","suppressed":false}]}
      ),
    ),
  )
  let said = () => {
    model
    .features()
    .any(f => f.notes.any(note => note.contains("it is drawn as it was saved")))
  }
  assert_false(said())
  // How a Scale takes the frame of a face along isn't known here.
  model.set_parameter("a", "9 mm") |> ignore
  assert_true(said())
}
