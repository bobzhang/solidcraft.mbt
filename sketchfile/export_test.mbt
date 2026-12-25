// Sketches written to files, with the files SolidCraft 0.70.0 writes of them.

///|
/// A sketch a line, and of each file what was asked and the digest of its text. Of those with
/// splines only the files with every curve on its own: 0.70.0 leaves out the ends of splines that
/// run past an outline, which later versions keep.
let exported : String =
  #|{"name":"rect_hole","sketch":{"points":[{"id":"origin","pos":[0.0,0.0],"fixed":true},{"id":"p1","pos":[0.0,0.0],"fixed":false},{"id":"p2","pos":[40.0,0.0],"fixed":false},{"id":"p3","pos":[40.0,30.0],"fixed":false},{"id":"p4","pos":[0.0,30.0],"fixed":false},{"id":"c1.center","pos":[15.0,15.0],"fixed":false}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":4,"construction":false},{"id":"l4","type":"line","a":4,"b":1,"construction":false},{"id":"c1","type":"circle","c":5,"r":5.0,"construction":false}],"constraints":[{"id":"k1","type":"horizontal","l":0},{"id":"k2","type":"horizontal","l":2},{"id":"k3","type":"vertical","l":1},{"id":"k4","type":"vertical","l":3},{"id":"k5","type":"coincident","p":0,"q":1}],"counters":{"c":1,"k":5,"l":4,"p":4}},"files":[[{"format":"dxf"},"cda09f9df92cd75c"],[{"layer":" My layer ","format":"dxf"},"22c3277c89955ca1"],[{"layers":"roles","units":"in","format":"dxf"},"4e1460ff60643163"],[{"join":true,"format":"dxf"},"7d13a1b26ebcafbb"],[{"join":true,"layers":"roles","units":"cm","format":"dxf"},"d62e03695bd29dba"],[{"curves":"exact","format":"dxf"},"63f84856711993b3"],[{"curves":"exact","layers":"roles","units":"ft","format":"dxf"},"813519bcd93afa41"],[{"curves":"exact","join":true,"layers":"roles","format":"dxf"},"e6693ec1a40f6aa8"],[{"units":"m","join":true,"format":"dxf"},"15b6da4bdebf24cc"],[{"format":"svg"},"066cd0957f2ab3b6"],[{"units":"in","format":"svg"},"0a1e6522f3169071"],[{"units":"cm","format":"svg"},"353a4ce8d455c13c"]]}
  #|{"name":"nest","sketch":{"points":[{"id":"origin","pos":[0.0,0.0],"fixed":true},{"id":"p1","pos":[0.0,0.0],"fixed":false},{"id":"p2","pos":[60.0,0.0],"fixed":false},{"id":"p3","pos":[60.0,60.0],"fixed":false},{"id":"p4","pos":[0.0,60.0],"fixed":false},{"id":"p5","pos":[5.0,5.0],"fixed":false},{"id":"p6","pos":[55.0,5.0],"fixed":false},{"id":"p7","pos":[55.0,55.0],"fixed":false},{"id":"p8","pos":[5.0,55.0],"fixed":false},{"id":"c1.center","pos":[30.0,30.0],"fixed":false},{"id":"p9","pos":[28.0,28.0],"fixed":false},{"id":"p10","pos":[32.0,28.0],"fixed":false},{"id":"p11","pos":[32.0,32.0],"fixed":false},{"id":"p12","pos":[28.0,32.0],"fixed":false}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":4,"construction":false},{"id":"l4","type":"line","a":4,"b":1,"construction":false},{"id":"l5","type":"line","a":5,"b":6,"construction":false},{"id":"l6","type":"line","a":6,"b":7,"construction":false},{"id":"l7","type":"line","a":7,"b":8,"construction":false},{"id":"l8","type":"line","a":8,"b":5,"construction":false},{"id":"c1","type":"circle","c":9,"r":20.0,"construction":false},{"id":"c2","type":"circle","c":9,"r":10.0,"construction":false},{"id":"l9","type":"line","a":10,"b":11,"construction":false},{"id":"l10","type":"line","a":11,"b":12,"construction":false},{"id":"l11","type":"line","a":12,"b":13,"construction":false},{"id":"l12","type":"line","a":13,"b":10,"construction":false}],"constraints":[{"id":"k1","type":"horizontal","l":0},{"id":"k2","type":"horizontal","l":2},{"id":"k3","type":"vertical","l":1},{"id":"k4","type":"vertical","l":3},{"id":"k5","type":"coincident","p":0,"q":1},{"id":"k6","type":"horizontal","l":4},{"id":"k7","type":"horizontal","l":6},{"id":"k8","type":"vertical","l":5},{"id":"k9","type":"vertical","l":7},{"id":"k10","type":"horizontal","l":10},{"id":"k11","type":"horizontal","l":12},{"id":"k12","type":"vertical","l":11},{"id":"k13","type":"vertical","l":13}],"counters":{"c":2,"k":13,"l":12,"p":12}},"files":[[{"format":"dxf"},"1ae34435445e7eb1"],[{"layer":" My layer ","format":"dxf"},"4282b2436196a717"],[{"layers":"roles","units":"in","format":"dxf"},"9e109ccc1b34ff7f"],[{"join":true,"format":"dxf"},"a6cae771d0018edf"],[{"join":true,"layers":"roles","units":"cm","format":"dxf"},"9d0a5572deb00be6"],[{"curves":"exact","format":"dxf"},"9e2851521198b3ae"],[{"curves":"exact","layers":"roles","units":"ft","format":"dxf"},"d779a71da15ed6f0"],[{"curves":"exact","join":true,"layers":"roles","format":"dxf"},"321c4dd1b1e015b0"],[{"units":"m","join":true,"format":"dxf"},"1ab112698cd46042"],[{"format":"svg"},"d54d42935d9e8f28"],[{"units":"in","format":"svg"},"e771fd3b2ba3af99"],[{"units":"cm","format":"svg"},"5ebee6667b9c722e"]]}
  #|{"name":"slot","sketch":{"points":[{"id":"origin","pos":[0.0,0.0],"fixed":true},{"id":"p1","pos":[1.2649110640673518,-3.794733192202055],"fixed":false},{"id":"p2","pos":[31.264911064067352,6.205266807797945],"fixed":false},{"id":"p3","pos":[28.735088935932648,13.794733192202056],"fixed":false},{"id":"p4","pos":[-1.2649110640673518,3.794733192202055],"fixed":false},{"id":"a1.center","pos":[30.0,10.0],"fixed":false},{"id":"a2.center","pos":[0.0,0.0],"fixed":false},{"id":"p5","pos":[15.0,5.0],"fixed":false}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"a1","type":"arc","c":5,"a":2,"b":3,"construction":false},{"id":"l2","type":"line","a":3,"b":4,"construction":false},{"id":"a2","type":"arc","c":6,"a":4,"b":1,"construction":false},{"id":"l3","type":"line","a":6,"b":5,"construction":true}],"constraints":[{"id":"k1","type":"tangent","a":0,"b":1},{"id":"k2","type":"tangent","a":2,"b":1},{"id":"k3","type":"tangent","a":0,"b":3},{"id":"k4","type":"tangent","a":2,"b":3},{"id":"k5","type":"equal","a":3,"b":1},{"id":"k6","type":"midpoint","p":7,"l":4},{"id":"k7","type":"coincident","p":0,"q":6}],"counters":{"a":2,"k":7,"l":3,"p":5}},"files":[[{"format":"dxf"},"047c3d403bfa7414"],[{"layer":" My layer ","format":"dxf"},"4e4bd37802b1598a"],[{"layers":"roles","units":"in","format":"dxf"},"ba63c4c6cd0f30f8"],[{"join":true,"format":"dxf"},"45700ddd46e1866a"],[{"join":true,"layers":"roles","units":"cm","format":"dxf"},"d6c216a1a2b7830b"],[{"curves":"exact","format":"dxf"},"ef524d5375383416"],[{"curves":"exact","layers":"roles","units":"ft","format":"dxf"},"4f0bc36a50872497"],[{"curves":"exact","join":true,"layers":"roles","format":"dxf"},"3a2845067c1b2a79"],[{"units":"m","join":true,"format":"dxf"},"70dc37a9a48e8a0d"],[{"format":"svg"},"e876712bd8e05c4a"],[{"units":"in","format":"svg"},"d7fed422cbeffc70"],[{"units":"cm","format":"svg"},"90bf04a33f183dd2"]]}
  #|{"name":"round","sketch":{"points":[{"id":"origin","pos":[0.0,0.0],"fixed":true},{"id":"corner1","pos":[0.0,0.0],"fixed":false},{"id":"p5","pos":[4.0,0.0],"fixed":false},{"id":"p6","pos":[0.0,4.0],"fixed":false},{"id":"a1.center","pos":[4.0,4.0],"fixed":false},{"id":"p7","pos":[36.0,0.0],"fixed":false},{"id":"p8","pos":[40.0,4.000000000000001],"fixed":false},{"id":"a2.center","pos":[36.0,4.0],"fixed":false},{"id":"p9","pos":[40.0,16.0],"fixed":false},{"id":"p10","pos":[36.0,20.0],"fixed":false},{"id":"a3.center","pos":[36.0,16.0],"fixed":false},{"id":"p11","pos":[4.000000000000001,20.0],"fixed":false},{"id":"p12","pos":[0.0,16.0],"fixed":false},{"id":"a4.center","pos":[4.0,16.0],"fixed":false},{"id":"p13","pos":[20.0,10.0],"fixed":false},{"id":"p14","pos":[20.0,10.0],"fixed":false},{"id":"p15","pos":[28.0,13.0],"fixed":false},{"id":"p16","pos":[12.0,7.0],"fixed":false},{"id":"p17","pos":[18.595506233646432,13.745316710276178],"fixed":false},{"id":"p18","pos":[21.404493766353568,6.254683289723822],"fixed":false}],"curves":[{"id":"l1","type":"line","a":2,"b":5,"construction":false},{"id":"l2","type":"line","a":6,"b":8,"construction":false},{"id":"l3","type":"line","a":9,"b":11,"construction":false},{"id":"l4","type":"line","a":12,"b":3,"construction":false},{"id":"a1","type":"arc","c":4,"a":3,"b":2,"construction":false},{"id":"a2","type":"arc","c":7,"a":5,"b":6,"construction":false},{"id":"a3","type":"arc","c":10,"a":8,"b":9,"construction":false},{"id":"a4","type":"arc","c":13,"a":11,"b":12,"construction":false},{"id":"l5","type":"line","a":4,"b":10,"construction":true},{"id":"e1","type":"ellipse","c":15,"m":16,"r":4.0,"construction":false},{"id":"l6","type":"line","a":17,"b":16,"construction":true},{"id":"l7","type":"line","a":19,"b":18,"construction":true}],"constraints":[{"id":"k1","type":"horizontal","l":0},{"id":"k2","type":"horizontal","l":2},{"id":"k3","type":"vertical","l":1},{"id":"k4","type":"vertical","l":3},{"id":"k5","type":"coincident","p":0,"q":1},{"id":"k6","type":"point_on_curve","p":1,"c":0},{"id":"k7","type":"point_on_curve","p":1,"c":3},{"id":"k8","type":"tangent","a":0,"b":4},{"id":"k9","type":"tangent","a":3,"b":4},{"id":"k10","type":"radius","c":4,"value":4.0,"param":"d1"},{"id":"k11","type":"tangent","a":0,"b":5},{"id":"k12","type":"tangent","a":1,"b":5},{"id":"k13","type":"equal","a":4,"b":5},{"id":"k14","type":"tangent","a":1,"b":6},{"id":"k15","type":"tangent","a":2,"b":6},{"id":"k16","type":"equal","a":4,"b":6},{"id":"k17","type":"tangent","a":2,"b":7},{"id":"k18","type":"tangent","a":3,"b":7},{"id":"k19","type":"equal","a":4,"b":7},{"id":"k20","type":"midpoint","p":14,"l":8},{"id":"k21","type":"midpoint","p":15,"l":10},{"id":"k22","type":"midpoint","p":15,"l":11},{"id":"k23","type":"perpendicular","a":11,"b":10},{"id":"k24","type":"point_on_curve","p":18,"c":9}],"counters":{"a":4,"corner":1,"e":1,"k":24,"l":7,"p":18}},"files":[[{"format":"dxf"},"913faf88bacc7f1c"],[{"layer":" My layer ","format":"dxf"},"668a31b4605239a2"],[{"layers":"roles","units":"in","format":"dxf"},"78f765015fefa83d"],[{"join":true,"format":"dxf"},"e853abd787192a76"],[{"join":true,"layers":"roles","units":"cm","format":"dxf"},"77c992834156b49d"],[{"curves":"exact","format":"dxf"},"1ad8563f91df9f88"],[{"curves":"exact","layers":"roles","units":"ft","format":"dxf"},"c00ad00f48b2f21c"],[{"curves":"exact","join":true,"layers":"roles","format":"dxf"},"8f5365db1910d11b"],[{"units":"m","join":true,"format":"dxf"},"b50c1b39543bc54f"],[{"format":"svg"},"00cd549f6dc742d1"],[{"units":"in","format":"svg"},"b30b58f662b3222b"],[{"units":"cm","format":"svg"},"43f797b8ad9c6e2f"]]}
  #|{"name":"conic","sketch":{"points":[{"id":"origin","pos":[0.0,0.0],"fixed":true},{"id":"p1","pos":[0.0,0.0],"fixed":false},{"id":"p2","pos":[30.0,0.0],"fixed":false},{"id":"p3","pos":[12.0,20.0],"fixed":false},{"id":"p4","pos":[50.0,0.0],"fixed":false},{"id":"p5","pos":[90.0,0.0],"fixed":false},{"id":"p6","pos":[70.0,20.0],"fixed":false},{"id":"p7","pos":[0.0,50.0],"fixed":false},{"id":"p8","pos":[30.0,50.0],"fixed":false},{"id":"p9","pos":[12.0,70.0],"fixed":false}],"curves":[{"id":"n1","type":"conic","a":1,"b":2,"apex":3,"rho":0.4,"construction":false},{"id":"n2","type":"conic","a":4,"b":5,"apex":6,"rho":0.5,"construction":false},{"id":"n3","type":"conic","a":7,"b":8,"apex":9,"rho":0.7,"construction":false}],"constraints":[],"counters":{"n":3,"p":9}},"files":[[{"format":"dxf"},"5290e4ef94f4d17c"],[{"layer":" My layer ","format":"dxf"},"72566ba7869ab09e"],[{"layers":"roles","units":"in","format":"dxf"},"4447b53d7f298dea"],[{"join":true,"format":"dxf"},"279ebc2c0768a8a6"],[{"join":true,"layers":"roles","units":"cm","format":"dxf"},"ac0ecea3306f9b91"],[{"curves":"exact","format":"dxf"},"3127c62a2682358f"],[{"curves":"exact","layers":"roles","units":"ft","format":"dxf"},"1455988e08a8c84b"],[{"curves":"exact","join":true,"layers":"roles","format":"dxf"},"7ecb462c59668fdd"],[{"units":"m","join":true,"format":"dxf"},"d874849d10322847"],[{"format":"svg"},"391d6b526e113d22"],[{"units":"in","format":"svg"},"b7e4c0e589610463"],[{"units":"cm","format":"svg"},"f486ee4d409ddbee"]]}
  #|{"name":"constr","sketch":{"points":[{"id":"origin","pos":[0.0,0.0],"fixed":true},{"id":"p1","pos":[0.0,0.0],"fixed":false},{"id":"p2","pos":[10.0,0.0],"fixed":false},{"id":"p3","pos":[10.0,10.0],"fixed":false},{"id":"p4","pos":[0.0,10.0],"fixed":false},{"id":"l5.start","pos":[0.0,0.0],"fixed":false},{"id":"c1.center","pos":[5.0,5.0],"fixed":false}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":4,"construction":false},{"id":"l4","type":"line","a":4,"b":1,"construction":false},{"id":"l5","type":"line","a":5,"b":3,"construction":true},{"id":"c1","type":"circle","c":6,"r":2.0,"construction":true}],"constraints":[{"id":"k1","type":"horizontal","l":0},{"id":"k2","type":"horizontal","l":2},{"id":"k3","type":"vertical","l":1},{"id":"k4","type":"vertical","l":3},{"id":"k5","type":"coincident","p":0,"q":1},{"id":"k6","type":"coincident","p":0,"q":5}],"counters":{"c":1,"k":6,"l":5,"p":4}},"files":[[{"format":"dxf"},"78dd2d7e67ceeb4c"],[{"layer":" My layer ","format":"dxf"},"0254b9b90e9aeab4"],[{"layers":"roles","units":"in","format":"dxf"},"adbbcecbc1129f73"],[{"join":true,"format":"dxf"},"fc80da9716bde5c9"],[{"join":true,"layers":"roles","units":"cm","format":"dxf"},"d979498af62de298"],[{"curves":"exact","format":"dxf"},"6fc33e09e0e3375b"],[{"curves":"exact","layers":"roles","units":"ft","format":"dxf"},"2dcaa845b5735cb8"],[{"curves":"exact","join":true,"layers":"roles","format":"dxf"},"d2c7ff378cd98685"],[{"units":"m","join":true,"format":"dxf"},"9e39c35250b9fd3a"],[{"format":"svg"},"a7dfea8726999c80"],[{"units":"in","format":"svg"},"ba9c420e88e6a05c"],[{"units":"cm","format":"svg"},"7cd58e1d9f9cd6d6"]]}
  #|{"name":"crossing","sketch":{"points":[{"id":"origin","pos":[0.0,0.0],"fixed":true},{"id":"l1.start","pos":[0.0,0.0],"fixed":false},{"id":"l1.end","pos":[40.0,0.0],"fixed":false},{"id":"l2.start","pos":[30.0,-10.0],"fixed":false},{"id":"l2.end","pos":[30.0,40.0],"fixed":false},{"id":"l3.start","pos":[40.0,30.0],"fixed":false},{"id":"l3.end","pos":[-5.0,30.0],"fixed":false},{"id":"l4.start","pos":[5.0,35.0],"fixed":false},{"id":"l4.end","pos":[5.0,-7.0],"fixed":false},{"id":"c1.center","pos":[5.0,0.0],"fixed":false}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":3,"b":4,"construction":false},{"id":"l3","type":"line","a":5,"b":6,"construction":false},{"id":"l4","type":"line","a":7,"b":8,"construction":false},{"id":"c1","type":"circle","c":9,"r":4.0,"construction":false}],"constraints":[{"id":"k1","type":"coincident","p":0,"q":1}],"counters":{"c":1,"k":1,"l":4}},"files":[[{"format":"dxf"},"05a467ae4b93a128"],[{"layer":" My layer ","format":"dxf"},"1762144755d6a2ab"],[{"layers":"roles","units":"in","format":"dxf"},"31a4c0d3108512b0"],[{"join":true,"format":"dxf"},"1f69efa5c0d77a84"],[{"join":true,"layers":"roles","units":"cm","format":"dxf"},"53a7ed81cd36a6c3"],[{"curves":"exact","format":"dxf"},"be86bd771e44380a"],[{"curves":"exact","layers":"roles","units":"ft","format":"dxf"},"92e20525568b9edf"],[{"curves":"exact","join":true,"layers":"roles","format":"dxf"},"faab36466feaa80f"],[{"units":"m","join":true,"format":"dxf"},"8afbca17c213afe1"],[{"format":"svg"},"2f8a3ec265678ef2"],[{"units":"in","format":"svg"},"5c155b7956174dd4"],[{"units":"cm","format":"svg"},"2220e3af50391f2e"]]}
  #|{"name":"r0","sketch":{"points":[{"id":"origin","pos":[0.0,0.0],"fixed":true},{"id":"l1.start","pos":[-24.088,5.075],"fixed":false},{"id":"l1.end","pos":[-15.479,6.535],"fixed":false},{"id":"l2.end","pos":[-5.593,25.841],"fixed":false},{"id":"l3.end","pos":[-45.36,29.944],"fixed":false},{"id":"l4.end","pos":[-24.088,5.075],"fixed":false},{"id":"l5.start","pos":[-34.844,-36.797],"fixed":false},{"id":"l5.end","pos":[-56.892,-42.594],"fixed":false},{"id":"l6.end","pos":[-58.331,-58.197],"fixed":false},{"id":"l7.end","pos":[-26.16,-15.596],"fixed":false},{"id":"l8.end","pos":[-34.844,-36.797],"fixed":false},{"id":"l9.start","pos":[37.149,28.947],"fixed":false},{"id":"l9.end","pos":[43.055,28.745],"fixed":false},{"id":"l10.end","pos":[22.344,48.563],"fixed":false},{"id":"p1","pos":[-75.37,36.328],"fixed":false},{"id":"p2","pos":[-51.73,36.328],"fixed":false},{"id":"p3","pos":[-51.73,47.152],"fixed":false},{"id":"p4","pos":[-75.37,47.152],"fixed":false},{"id":"p5","pos":[28.655,43.586],"fixed":false},{"id":"p6","pos":[45.448,55.711],"fixed":false},{"id":"p7","pos":[5.465,35.536],"fixed":false},{"id":"p8","pos":[11.169,51.529],"fixed":false},{"id":"p9","pos":[22.809,33.557],"fixed":false}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":4,"construction":false},{"id":"l4","type":"line","a":4,"b":5,"construction":false},{"id":"l5","type":"line","a":6,"b":7,"construction":false},{"id":"l6","type":"line","a":7,"b":8,"construction":false},{"id":"l7","type":"line","a":8,"b":9,"construction":false},{"id":"l8","type":"line","a":9,"b":10,"construction":false},{"id":"l9","type":"line","a":11,"b":12,"construction":false},{"id":"l10","type":"line","a":12,"b":13,"construction":false},{"id":"l11","type":"line","a":14,"b":15,"construction":false},{"id":"l12","type":"line","a":15,"b":16,"construction":false},{"id":"l13","type":"line","a":16,"b":17,"construction":false},{"id":"l14","type":"line","a":17,"b":14,"construction":false},{"id":"s1","type":"spline","pts":[18,19,20,21,22],"control":true,"degree":3,"construction":false}],"constraints":[{"id":"k1","type":"horizontal","l":10},{"id":"k2","type":"horizontal","l":12},{"id":"k3","type":"vertical","l":11},{"id":"k4","type":"vertical","l":13}],"counters":{"k":4,"l":14,"p":9,"s":1}},"files":[[{"format":"dxf"},"14fc292d08657b73"],[{"layer":" My layer ","format":"dxf"},"f58ed65dd66bd05b"],[{"layers":"roles","units":"in","format":"dxf"},"ad84a1bfcfdfa132"],[{"curves":"exact","format":"dxf"},"39f02dcee0b587b4"],[{"curves":"exact","layers":"roles","units":"ft","format":"dxf"},"27be81701fc0107a"]]}
  #|{"name":"r3","sketch":{"points":[{"id":"origin","pos":[0.0,0.0],"fixed":true},{"id":"p1","pos":[29.29,47.834],"fixed":false},{"id":"p2","pos":[13.309,35.127],"fixed":false},{"id":"p3","pos":[21.324,25.301],"fixed":false},{"id":"p4","pos":[11.102,55.912],"fixed":false},{"id":"p5","pos":[45.063,34.61],"fixed":false}],"curves":[{"id":"s1","type":"spline","pts":[1,2,3,4,5],"control":true,"degree":3,"construction":false}],"constraints":[],"counters":{"p":5,"s":1}},"files":[[{"format":"dxf"},"81477c73a3330996"],[{"layer":" My layer ","format":"dxf"},"3e9463881024d4d4"],[{"layers":"roles","units":"in","format":"dxf"},"10549358c53631aa"],[{"curves":"exact","format":"dxf"},"d53f2a9c7d174d44"],[{"curves":"exact","layers":"roles","units":"ft","format":"dxf"},"e3b97b3edab20af9"]]}
  #|{"name":"r5","sketch":{"points":[{"id":"origin","pos":[0.0,0.0],"fixed":true},{"id":"p1","pos":[-42.825,-48.324],"fixed":false},{"id":"p2","pos":[-21.019,-48.324],"fixed":false},{"id":"p3","pos":[-21.019,-35.193],"fixed":false},{"id":"p4","pos":[-42.825,-35.193],"fixed":false},{"id":"l5.start","pos":[31.913,9.384],"fixed":false},{"id":"l5.end","pos":[27.251,25.136],"fixed":false},{"id":"l6.end","pos":[29.115,-6.457],"fixed":false},{"id":"p5","pos":[-33.57,-40.767],"fixed":false},{"id":"p6","pos":[-29.486,-50.195],"fixed":false},{"id":"p7","pos":[-25.672,-59.591],"fixed":false},{"id":"p8","pos":[-15.853,-60.301],"fixed":false},{"id":"c1.center","pos":[58.817,-43.214],"fixed":false},{"id":"p9","pos":[22.857,-7.517],"fixed":false},{"id":"p10","pos":[-0.561,-29.46],"fixed":false},{"id":"p11","pos":[46.275,14.426],"fixed":false},{"id":"p12","pos":[23.546906231457786,-8.25328146234692],"fixed":false},{"id":"p13","pos":[22.167093768542212,-6.780718537653082],"fixed":false},{"id":"l9.start","pos":[-45.566,-0.852],"fixed":false},{"id":"l9.end","pos":[-21.238,-10.185],"fixed":false},{"id":"l10.end","pos":[-62.928,-15.224],"fixed":false},{"id":"p14","pos":[-21.19,-3.94],"fixed":false},{"id":"p15","pos":[2.823,6.56],"fixed":false},{"id":"p16","pos":[-16.341,-21.051],"fixed":false},{"id":"p17","pos":[-32.044,10.728],"fixed":false}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":4,"construction":false},{"id":"l4","type":"line","a":4,"b":1,"construction":false},{"id":"l5","type":"line","a":5,"b":6,"construction":false},{"id":"l6","type":"line","a":6,"b":7,"construction":false},{"id":"s1","type":"spline","pts":[8,9,10,11],"degree":3,"construction":false},{"id":"c1","type":"circle","c":12,"r":3.602,"construction":false},{"id":"e1","type":"ellipse","c":13,"m":14,"r":1.009,"construction":false},{"id":"l7","type":"line","a":15,"b":14,"construction":true},{"id":"l8","type":"line","a":17,"b":16,"construction":true},{"id":"l9","type":"line","a":18,"b":19,"construction":false},{"id":"l10","type":"line","a":19,"b":20,"construction":false},{"id":"s2","type":"spline","pts":[21,22,23,24],"degree":3,"construction":false}],"constraints":[{"id":"k1","type":"horizontal","l":0},{"id":"k2","type":"horizontal","l":2},{"id":"k3","type":"vertical","l":1},{"id":"k4","type":"vertical","l":3},{"id":"k5","type":"midpoint","p":13,"l":9},{"id":"k6","type":"midpoint","p":13,"l":10},{"id":"k7","type":"perpendicular","a":10,"b":9},{"id":"k8","type":"point_on_curve","p":16,"c":8}],"counters":{"c":1,"e":1,"k":8,"l":10,"p":17,"s":2}},"files":[[{"format":"dxf"},"4ba61a9b875cd30d"],[{"layer":" My layer ","format":"dxf"},"aa8e7931532da1d2"],[{"layers":"roles","units":"in","format":"dxf"},"9f3028e139e04f2a"],[{"curves":"exact","format":"dxf"},"76b69eeeda9bc789"],[{"curves":"exact","layers":"roles","units":"ft","format":"dxf"},"4a512af7dd68d39b"]]}
  #|{"name":"r8","sketch":{"points":[{"id":"origin","pos":[0.0,0.0],"fixed":true},{"id":"p1","pos":[-3.254,51.766],"fixed":false},{"id":"p2","pos":[-27.242,36.355],"fixed":false},{"id":"p3","pos":[20.734,67.17699999999999],"fixed":false},{"id":"p4","pos":[5.000713656911058,38.91712119901483],"fixed":false},{"id":"p5","pos":[-11.508713656911057,64.61487880098517],"fixed":false},{"id":"p6","pos":[34.181,27.031],"fixed":false},{"id":"p7","pos":[29.619,4.072],"fixed":false},{"id":"p8","pos":[20.077,35.535],"fixed":false},{"id":"p9","pos":[43.675,24.393],"fixed":false},{"id":"p10","pos":[40.046,13.609],"fixed":false}],"curves":[{"id":"e1","type":"ellipse","c":1,"m":2,"r":15.272,"construction":false},{"id":"l1","type":"line","a":3,"b":2,"construction":true},{"id":"l2","type":"line","a":5,"b":4,"construction":true},{"id":"s1","type":"spline","pts":[6,7,8,9,10],"control":true,"degree":3,"construction":false}],"constraints":[{"id":"k1","type":"midpoint","p":1,"l":1},{"id":"k2","type":"midpoint","p":1,"l":2},{"id":"k3","type":"perpendicular","a":2,"b":1},{"id":"k4","type":"point_on_curve","p":4,"c":0}],"counters":{"e":1,"k":4,"l":2,"p":10,"s":1}},"files":[[{"format":"dxf"},"850142f8e9d731c9"],[{"layer":" My layer ","format":"dxf"},"e0e80364825d5abb"],[{"layers":"roles","units":"in","format":"dxf"},"edbeada1402af9be"],[{"curves":"exact","format":"dxf"},"60bbb828170a5006"],[{"curves":"exact","layers":"roles","units":"ft","format":"dxf"},"a79844ab50d61471"]]}

///|
/// A plate of 40 by 30 with a hole of 10, as DXF.
let plate_dxf : String =
  #|0
  #|SECTION
  #|2
  #|HEADER
  #|9
  #|$INSUNITS
  #|70
  #|4
  #|0
  #|ENDSEC
  #|0
  #|SECTION
  #|2
  #|ENTITIES
  #|0
  #|LINE
  #|8
  #|0
  #|10
  #|0.000000000
  #|20
  #|0.000000000
  #|11
  #|40.000000000
  #|21
  #|0.000000000
  #|0
  #|LINE
  #|8
  #|0
  #|10
  #|40.000000000
  #|20
  #|0.000000000
  #|11
  #|40.000000000
  #|21
  #|30.000000000
  #|0
  #|LINE
  #|8
  #|0
  #|10
  #|40.000000000
  #|20
  #|30.000000000
  #|11
  #|0.000000000
  #|21
  #|30.000000000
  #|0
  #|LINE
  #|8
  #|0
  #|10
  #|0.000000000
  #|20
  #|30.000000000
  #|11
  #|0.000000000
  #|21
  #|0.000000000
  #|0
  #|CIRCLE
  #|8
  #|0
  #|10
  #|15.000000000
  #|20
  #|15.000000000
  #|40
  #|5.000000000
  #|0
  #|ENDSEC
  #|0
  #|EOF
  #|

///|
/// The same as SVG.
let plate_svg : String =
  #|<?xml version="1.0" encoding="UTF-8"?>
  #|<svg xmlns="http://www.w3.org/2000/svg" width="40mm" height="30mm" viewBox="0 0 40 30">
  #|<g fill="none" stroke="#000000" stroke-width="0.1">
  #|<path d="M0 30L40 30L40 0L0 0L0 30ZM20 15A5 5 0 0 1 10 15A5 5 0 0 1 20 15Z"/>
  #|</g>
  #|</svg>
  #|

///|
/// The FNV-1a digest of a text.
fn digest(text : String) -> String {
  let mut h = 0xCBF29CE484222325UL
  for byte in @utf8.encode(text) {
    h = (h ^ byte.to_uint64()) * 0x100000001B3UL
  }
  h.to_string(radix=16).pad_start(16, '0')
}

///|
fn file_of(sk : @sketch.Sketch, asked : Map[String, Json]) -> String {
  let named = (key : String, otherwise : String) => {
    match asked.get(key) {
      Some(String(text)) => text
      _ => otherwise
    }
  }
  try {
    if named("format", "") == "svg" {
      @sketchfile.export_svg(sk, unit=named("units", "mm")).text
    } else {
      @sketchfile.export_dxf(
        sk,
        unit=match named("units", "mm") {
          "in" => Inch
          "ft" => Foot
          "cm" => Centimetre
          "m" => Metre
          _ => Millimetre
        },
        layer=named("layer", "0"),
        layers=if named("layers", "") == "roles" { Roles } else { Single },
        join=asked.get("join") is Some(True),
        curves=match named("curves", "") {
          "exact" => Exact
          "arcs" => Arcs
          _ => Lines
        },
      ).text
    }
  } catch {
    e => e.message()
  }
}

///|
test "files are those that SolidCraft writes, byte for byte" {
  let wrong = []
  let mut seen = 0
  for line in exported.split("\n") {
    guard @json.parse(line)
      is Object(
        { "name": String(name), "sketch": sketch, "files": Array(files), .. },
      ) else {
      fail("not a case")
    }
    let sk = @sketch.Sketch::from_json(sketch)
    for file in files {
      guard file is [Object(asked), String(expected)] else {
        fail("not a file")
      }
      seen += 1
      if digest(file_of(sk, asked)) != expected {
        wrong.push("\{name} \{Json::object(asked).stringify()}")
      }
    }
  }
  assert_eq(seen, 104)
  assert_eq(wrong, [])
}

///|
test "a plate with a hole as DXF and as SVG" {
  guard exported.split("\n").next() is Some(line) &&
    @json.parse(line) is Object({ "sketch": sketch, .. }) else {
    fail("no plate")
  }
  let sk = @sketch.Sketch::from_json(sketch)
  assert_eq(file_of(sk, { "format": "dxf" }), plate_dxf)
  assert_eq(file_of(sk, { "format": "svg" }), plate_svg)
}

///|
/// How long all curves of a sketch are, with chords.
fn length_of(sk : @sketch.Sketch, outside : (@values.Vec2) -> Bool) -> Double {
  let mut length = 0.0
  for c in 0..<sk.curves.length() {
    let line = match sk.curves[c].kind {
      Line(a~, b~) => {
        let (a, b) = (sk.points[a].pos, sk.points[b].pos)
        Array::makei(401, i => {
          let t = i.to_double() / 400.0
          @values.vec2(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t)
        })
      }
      _ => sk.polyline(c)
    }
    for i in 1..<line.length() {
      let (a, b) = (line[i - 1], line[i])
      if outside(@values.vec2((a.x + b.x) / 2.0, (a.y + b.y) / 2.0)) {
        let (x, y) = (b.x - a.x, b.y - a.y)
        length += (x * x + y * y).sqrt()
      }
    }
  }
  length
}

///|
/// Ported from `export_keeps_the_ends_of_splines_and_conics_that_run_past_an_outline`.
test "the ends of curves that run past an outline are in the file" {
  let v = @values.vec2
  let cases : Array[(Array[@values.Vec2], Bool)] = [
    ([v(10.0, -10.0), v(15.0, 10.0), v(30.0, 30.0)], false),
    ([v(10.0, -10.0), v(12.0, 12.0), v(28.0, 8.0), v(30.0, 30.0)], true),
    // From side to side: nothing runs past.
    ([v(0.0, 5.0), v(20.0, 12.0), v(40.0, 5.0)], false),
  ]
  let outside = (p : @values.Vec2) => {
    p.x < -1.0e-9 || p.x > 40.0 + 1.0e-9 || p.y < -1.0e-9 || p.y > 20.0 + 1.0e-9
  }
  for row in cases {
    let sk = @sketch.Sketch::new()
    let corners = [v(0.0, 0.0), v(40.0, 0.0), v(40.0, 20.0), v(0.0, 20.0)].map(p => {
      sk.add_point(p)
    })
    for i in 0..<4 {
      sk.add_curve(Line(a=corners[i], b=corners[(i + 1) % 4])) |> ignore
    }
    let pts = row.0.map(p => sk.add_point(p))
    sk.add_curve(@sketch.CurveKind::spline(pts, control=row.1)) |> ignore
    let expected = length_of(sk, outside)
    let file = @sketchfile.export_dxf(sk, join=true).text
    let back = @sketch.Sketch::new()
    @sketchfile.insert(back, @sketchfile.read_dxf(file), placing(Map([])))
    |> ignore
    assert_true((length_of(back, outside) - expected).abs() < 2.5)
    let svg = @sketchfile.export_svg(sk).text
    let back = @sketch.Sketch::new()
    @sketchfile.insert(back, @sketchfile.read_svg(@utf8.encode(svg)), {
      ..placing(Map([])),
      at: v(0.0, 0.0),
    })
    |> ignore
    assert_true(length_of(back, _ => true) > length_of(sk, _ => true) - 2.5)
  }
}

///|
test "what can't be written is refused in words" {
  let sk = @sketch.Sketch::new()
  assert_eq(
    file_of(sk, { "format": "dxf", "layer": "a,b" }),
    "`layer` \"a,b\" cannot be a DXF layer name: it holds ','; use letters, digits, spaces and - _ . $ ( ) # +",
  )
  assert_true(file_of(sk, { "format": "svg" }) != "")
  assert_true(file_of(sk, { "format": "svg", "units": "yd" }) != "")
}

///|
test "the layers of a file are in the order of their letters" {
  let sk = @sketch.Sketch::new()
  let at = [(0.0, 0.0), (10.0, 0.0), (10.0, 5.0), (0.0, 5.0)].map(p => {
    sk.add_point(@values.Vec2::{ x: p.0, y: p.1, })
  })
  for i in 0..<4 {
    sk.add_line_pts(at[i], at[(i + 1) % 4]) |> ignore
  }
  sk.add_line({ x: 20.0, y: 0.0, }, { x: 20.0, y: 5.0, }) |> ignore
  let text = @sketchfile.export_dxf(
      sk,
      layer="Marks of it",
      layers=Roles,
      curves=Exact,
    ).text
  let lines = text.split("\n").map(l => l.trim().to_owned()).to_array()
  let names = []
  for i, l in lines {
    if l == "AcDbLayerTableRecord" {
      names.push(lines[i + 2])
    }
  }
  assert_eq(names, ["0", "CUT", "Marks of it", "OUTLINE"])
}
