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

///|
/// From `docs/screenshots/7452/revolve-edge-frame.solidcraft`: a bar extruded to a face, a sketch
/// on its start with the outline of a hole that isn't there, and a cut of the whole section.
/// Other lines end at the corners of the bar's profile, so where its end is measured from isn't
/// known; nothing has changed, so it is where it was saved.
test "an outline curve that is gone leaves a sketch whose frame is not known" {
  let model = Model::open(
    @utf8.encode(
      (
        #|{"components":[{"id":34,"identification_color_index":0,"name":"Body2 Combined","parent":0}],"features":[{"id":1,"name":"Sketch1","plane":{"name":"XY","type":"origin"},"sketch":{"constraints":[{"id":"k1","l":0,"type":"horizontal"},{"id":"k2","l":2,"type":"horizontal"},{"id":"k3","l":1,"type":"vertical"},{"id":"k4","l":3,"type":"vertical"},{"id":"k5","p":0,"q":1,"type":"coincident"},{"id":"k6","l":1,"param":"d1","type":"length","value":355.0},{"id":"k7","l":0,"param":"d2","type":"length","value":355.0}],"counters":{"k":7,"l":4,"p":4},"curves":[{"a":1,"b":2,"construction":false,"id":"l1","type":"line"},{"a":2,"b":3,"construction":false,"id":"l2","type":"line"},{"a":3,"b":4,"construction":false,"id":"l3","type":"line"},{"a":4,"b":1,"construction":false,"id":"l4","type":"line"}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[0.0,0.0]},{"fixed":false,"id":"p2","pos":[355.0,0.0]},{"fixed":false,"id":"p3","pos":[355.0,355.0]},{"fixed":false,"id":"p4","pos":[0.0,355.0]}]},"suppressed":false,"type":"sketch"},{"body_names":["Body1"],"extent":{"convention":"total_distance","direction":"positive","distance":"10 mm"},"id":2,"name":"Extrude1","operation":"new_body","param_names":["d3"],"profiles":{"loops":[["l1","l2","l3","l4"]],"type":"curves"},"sketch":1,"suppressed":false,"type":"extrude"},{"id":13,"name":"Sketch6","plane":{"anchor":{"author_path":[],"component":0,"coordinates":[0.0,0.0],"path":[],"target":{"body":"Body1","certificate":{"curve":"l2","kind":"extrude_side","sketch":1},"name":"F2:side:l2","origin_feature":2,"point":[355.0,0.0,0.0]},"x_axis":[1.0,0.0]},"at":[354.9999999999941,7.716847334331419,4.04984016305292],"name":"F2:side:l2","plane":{"origin":[354.9999999998603,0.0,0.0],"x_dir":[0.0,1.0,0.0],"y_dir":[0.0,0.0,1.0]},"type":"face"},"sketch":{"constraints":[{"a":2,"b":4,"id":"k1","type":"parallel"},{"a":3,"b":5,"id":"k2","type":"parallel"},{"a":1,"b":6,"id":"k3","type":"parallel"},{"a":0,"b":7,"id":"k4","type":"parallel"},{"id":"k5","output":"l5","param":"d15","reverse":false,"type":"offset_distance","value":0.2},{"id":"k6","l":8,"type":"vertical"},{"id":"k7","l":9,"type":"horizontal"},{"id":"k8","l":10,"type":"vertical"},{"id":"k9","l":11,"type":"horizontal"},{"c":6,"id":"k10","p":14,"type":"point_on_curve"},{"id":"k11","l":12,"type":"vertical"},{"c":4,"id":"k12","p":9,"type":"point_on_curve"},{"a":8,"b":12,"id":"k13","type":"collinear"},{"id":"k14","l":8,"p":1,"param":"d17","text":[-10.060078440670049,-2.812382900433457],"type":"point_line_distance","value":10.0},{"id":"k17","l":2,"p":10,"param":"d18","text":[-0.7999999999999972,-1.4999999997382734],"type":"point_line_distance","value":5.0},{"id":"k18","l":11,"p":2,"param":"d19","text":[-1.043679450839184,-13.599999999738275],"type":"point_line_distance","value":5.0},{"id":"k19","l":10,"p":1,"param":"d20","text":[-0.6529604718666295,-2.4423330411596886],"type":"point_line_distance","value":10.0},{"c":9,"id":"k20","p":15,"type":"point_on_curve"},{"id":"k21","l":13,"type":"vertical"},{"id":"k22","l":0,"p":16,"type":"midpoint"},{"id":"k23","l":10,"p":17,"type":"midpoint"},{"id":"k24","l":14,"type":"horizontal"},{"id":"k25","l":14,"p":18,"type":"midpoint"},{"c":15,"id":"k26","param":"d21","type":"diameter","value":6.0},{"c":9,"id":"k27","p":19,"type":"point_on_curve"},{"id":"k28","l":16,"type":"vertical"},{"c":4,"id":"k29","p":9,"type":"point_on_curve"},{"c":11,"id":"k30","p":20,"type":"point_on_curve"},{"id":"k31","l":17,"type":"vertical"}],"counters":{"c":1,"j":1,"k":31,"l":18,"p":15},"curves":[{"a":1,"b":2,"construction":false,"id":"l1","link":"j1","type":"line"},{"a":2,"b":3,"construction":false,"id":"l2","link":"j1","type":"line"},{"a":1,"b":4,"construction":false,"id":"l3","link":"j1","type":"line"},{"a":3,"b":4,"construction":false,"id":"l4","link":"j1","type":"line"},{"a":5,"b":6,"construction":false,"id":"l5","type":"line"},{"a":6,"b":7,"construction":false,"id":"l6","type":"line"},{"a":7,"b":8,"construction":false,"id":"l7","type":"line"},{"a":8,"b":5,"construction":false,"id":"l8","type":"line"},{"a":9,"b":10,"construction":false,"id":"l9","type":"line"},{"a":10,"b":11,"construction":false,"id":"l10","type":"line"},{"a":11,"b":12,"construction":false,"id":"l11","type":"line"},{"a":12,"b":13,"construction":false,"id":"l12","type":"line"},{"a":13,"b":14,"construction":false,"id":"l13","type":"line"},{"a":1,"b":15,"construction":true,"id":"l14","type":"line"},{"a":16,"b":17,"construction":true,"id":"l16","type":"line"},{"c":18,"construction":false,"id":"c1","r":3.0,"type":"circle"},{"a":5,"b":19,"construction":false,"id":"l17","type":"line"},{"a":8,"b":20,"construction":false,"id":"l18","type":"line"}],"links":[{"auto_face":true,"face_name":"F2:side:l2","id":"j1","kind":"project","source":{"at":[354.99999999990683,118.33333333350781,3.3333333333333326],"body":"Body1","type":"face"}}],"offsets":[{"closed":true,"distance":0.2,"outputs":["l5","l6","l7","l8"],"sources":[["l3",true],["l4",false],["l2",false],["l1",false]]}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":true,"id":"p1","link":"j1","pos":[2.617269956320306e-10,10.0]},{"fixed":true,"id":"p2","link":"j1","pos":[2.617269956320306e-10,0.0]},{"fixed":true,"id":"p3","link":"j1","pos":[355.0,0.0]},{"fixed":true,"id":"p4","link":"j1","pos":[355.0,10.0]},{"fixed":true,"id":"p5","pos":[-0.199999999738273,10.199999999999998]},{"fixed":true,"id":"p6","pos":[355.2,10.2]},{"fixed":true,"id":"p7","pos":[355.2,-0.1999999999999975]},{"fixed":true,"id":"p8","pos":[-0.19999999973828153,-0.2]},{"fixed":false,"id":"l9.start","pos":[10.000000000261727,10.199999999999998]},{"fixed":false,"id":"l9.end","pos":[10.000000000261727,15.0]},{"fixed":false,"id":"l10.end","pos":[-9.999999999738273,15.0]},{"fixed":false,"id":"l11.end","pos":[-9.999999999738273,-5.0]},{"fixed":false,"id":"l12.end","pos":[10.000000000261727,-5.0]},{"fixed":false,"id":"p9","pos":[10.000000000261727,-0.1999999999999993]},{"fixed":false,"id":"p10","pos":[2.617269956320306e-10,15.0]},{"fixed":false,"id":"p11","pos":[2.617269956320306e-10,5.0]},{"fixed":false,"id":"p12","pos":[-9.999999999738273,5.0]},{"fixed":false,"id":"p13","pos":[-4.999999999738273,5.0]},{"fixed":false,"id":"p14","pos":[-0.199999999738273,15.0]},{"fixed":false,"id":"p15","pos":[-0.19999999973828153,-5.0]}]},"suppressed":false,"type":"sketch"},{"body_names":["Body2"],"extent":{"convention":"total_distance","direction":"positive","distance":"-355.2","to":[-5.1727511163335294e-11,70.37081413632086,6.587669304377869]},"face_names":["F2:side:l4"],"id":14,"name":"Extrude5","operation":"new_body","param_names":["d22"],"profiles":{"loops":[["l8","l17","l10","l11","l12","l18"],["c1"]],"type":"curves"},"sketch":13,"suppressed":false,"targets":["Body1"],"type":"extrude"},{"id":22,"name":"Sketch7","plane":{"anchor":{"author_path":[],"component":0,"coordinates":[0.0,0.0],"path":[],"target":{"body":"Body2","certificate":{"high":true,"holes":[["c1"]],"kind":"extrude_cap","outer":["l10","l11","l12","l17","l18","l8"],"sketch":13},"name":"F14:cap:high:4d65cf02484aa150a5a221b693d033eed6ba2c57645bbe861492580f8e594aa8","origin_feature":14,"point":[355.0,0.0,0.0]},"x_axis":[1.0,0.0]},"at":[355.0,-4.667824157096921,9.84252456804149],"name":"F14:start","plane":{"origin":[354.99999999999994,0.0,0.0],"x_dir":[0.0,1.0,0.0],"y_dir":[0.0,0.0,1.0]},"type":"face"},"sketch":{"constraints":[{"driven":true,"id":"k1","l":0,"p":0,"text":[-9.800000000130865,-6.2],"type":"point_line_distance","value":9.999999999738273}],"counters":{"a":4,"j":2,"k":1,"l":8,"p":14},"curves":[{"a":1,"b":2,"construction":false,"id":"l1","type":"line"},{"a":3,"b":1,"construction":false,"id":"l2","type":"line"},{"a":2,"b":4,"construction":false,"id":"l3","type":"line"},{"a":4,"b":3,"construction":false,"id":"l4","type":"line"},{"a":5,"b":6,"construction":false,"id":"l5","link":"j2","type":"line"},{"a":7,"b":5,"construction":false,"id":"l6","link":"j2","type":"line"},{"a":6,"b":8,"construction":false,"id":"l7","link":"j2","type":"line"},{"a":8,"b":7,"construction":false,"id":"l8","link":"j2","type":"line"},{"a":10,"b":11,"c":9,"construction":false,"id":"a3","link":"j2","type":"arc"},{"a":11,"b":10,"c":9,"construction":false,"id":"a4","link":"j2","type":"arc"}],"links":[{"face_name":"F14:start","id":"j2","kind":"project","source":{"at":[355.0,-4.035127013001876,12.053249122759716],"body":"Body2","type":"face"}}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[-9.999999999738273,-5.0]},{"fixed":false,"id":"p2","pos":[-9.999999999738273,15.0]},{"fixed":false,"id":"p3","pos":[-0.19999999973828153,-5.0]},{"fixed":false,"id":"p4","pos":[-0.19999999973827265,15.0]},{"fixed":true,"id":"p8","link":"j2","pos":[-9.999999999738273,-5.0]},{"fixed":true,"id":"p9","link":"j2","pos":[-9.999999999738273,15.0]},{"fixed":true,"id":"p10","link":"j2","pos":[-0.19999999973828153,-5.0]},{"fixed":true,"id":"p11","link":"j2","pos":[-0.19999999973827265,15.0]},{"fixed":true,"id":"p12","link":"j2","pos":[-4.999999999738273,5.000000000000001]},{"fixed":true,"id":"p13","link":"j2","pos":[-7.999999999738273,5.000000000000001]},{"fixed":true,"id":"p14","link":"j2","pos":[-1.9999999997382734,4.999999999999997]}]},"suppressed":false,"type":"sketch"},{"extent":{"convention":"total_distance","direction":"positive","distance":"-10 mm"},"id":23,"name":"Extrude6","operation":"cut","param_names":["d25"],"profiles":{"loops":[["l1","l2","l4","l3"]],"type":"curves"},"sketch":22,"suppressed":false,"targets":["Body2"],"type":"extrude"}],"format":"solidcraft/39","name":"t","next_id":90,"occurrences":[{"component":34,"grounded":true,"id":35,"name":"Body2 Combined:1","parent":0,"transform":[[1.0,0.0,0.0,0.0],[0.0,1.0,0.0,0.0],[0.0,0.0,1.0,0.0],[0.0,0.0,0.0,1.0]]}],"params":[{"expr":"355","model":true,"name":"d1","unit":"mm"},{"expr":"355","model":true,"name":"d2","unit":"mm"},{"expr":"180","model":true,"name":"d4","unit":"mm"},{"expr":"=d4","model":true,"name":"d5","unit":"mm"},{"expr":"-(-10)","model":true,"name":"d6","unit":"mm"},{"expr":"4","model":true,"name":"d8","unit":"mm"},{"expr":"100","model":true,"name":"d12","unit":"mm"},{"expr":"4","model":true,"name":"d13","unit":"mm"},{"expr":".2","model":true,"name":"d15","unit":"mm"},{"expr":"10","model":true,"name":"d17","unit":"mm"},{"expr":"5","model":true,"name":"d18","unit":"mm"},{"expr":"d18","model":true,"name":"d19","unit":"mm"},{"expr":"10","model":true,"name":"d20","unit":"mm"},{"expr":"6","model":true,"name":"d21","unit":"mm"},{"expr":"5","model":true,"name":"d26","unit":"mm"},{"expr":"6","model":true,"name":"d27","unit":"mm"},{"expr":"3.5","model":true,"name":"d29","unit":"mm"},{"expr":"10","model":true,"name":"d31","unit":"mm"},{"expr":"6","model":true,"name":"d32","unit":"mm"},{"expr":"45","model":true,"name":"d34","unit":"deg"},{"expr":"10","model":true,"name":"d36","unit":"mm"},{"expr":"135","model":true,"name":"d35","unit":"deg"}],"units":"mm"}
      ),
    ),
  )
  for f in model.features() {
    assert_true(f.notes.is_empty())
  }
  let bar = @tess.measure(body_named(model, "Body2").shape.brep.unwrap())
  // 20 by 9.8, and 10 of its 355 cut off.
  assert_true((bar.volume - 20.0 * 9.8 * 345.0).abs() <= 1.0e-6)
}
