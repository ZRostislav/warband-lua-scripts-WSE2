print("hi")

event_mgr.subscribe("spr_apple_a:ti_on_init_scene_prop", 
  function() 
    print("apple") 
  end)

event_mgr.subscribe("itm_birch_trunk:ti_on_weapon_attack", 
  function() 
    print("attack")
  end)

