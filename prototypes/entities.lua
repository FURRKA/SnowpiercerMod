-- Max_Speed = 216 * Max_speed_coefficient
local Max_speed_coefficient = settings.startup["Snowpiercer-speed-coefficient"].value

local function make_train_pictures(folder, prefix, direction_count, num_files, back_equals_front)
  local fg_files = {}
  local sh_files = {}
  for i = 1, num_files do
    fg_files[i] = "__Snowpiercer__/graphics/entity/" .. folder .. "/" .. prefix .. "-" .. i .. ".png"
    sh_files[i] = "__Snowpiercer__/graphics/entity/" .. folder .. "/" .. prefix .. "-shadow-" .. i .. ".png"
  end

  return {
    rotated = {
      layers = {
        {
          priority = "very-low",
          allow_low_quality_rotation = true,
          back_equals_front = back_equals_front or false,
          direction_count = direction_count,
          width = 640,
          height = 640,
          line_length = 4,
          lines_per_file = 4,
          filenames = fg_files,
          shift = util.by_pixel(0, -16),
          scale = 0.5,
          usage = "train"
        },
        {
          priority = "very-low",
          flags = { "shadow" },
          draw_as_shadow = true,
          allow_low_quality_rotation = true,
          back_equals_front = back_equals_front or false,
          direction_count = direction_count,
          width = 640,
          height = 640,
          line_length = 4,
          lines_per_file = 4,
          filenames = sh_files,
          shift = util.by_pixel(22, -10),
          scale = 0.5,
          usage = "train"
        }
      }
    }
  }
end

-- Warm lit windows: same sheet layout/shift/scale as the main layer, drawn as a glow
-- so the windows stay lit at night.
local function add_window_glow(pictures, folder, prefix, direction_count, num_files, back_equals_front)
  local glow_files = {}
  for i = 1, num_files do
    glow_files[i] = "__Snowpiercer__/graphics/entity/" .. folder .. "/" .. prefix .. "-glow-" .. i .. ".png"
  end
  table.insert(pictures.rotated.layers, {
    priority = "very-low",
    draw_as_glow = true,
    allow_low_quality_rotation = true,
    back_equals_front = back_equals_front or false,
    direction_count = direction_count,
    width = 640,
    height = 640,
    line_length = 4,
    lines_per_file = 4,
    filenames = glow_files,
    shift = util.by_pixel(0, -16),
    scale = 0.5,
    usage = "train"
  })
  return pictures
end

local function make_locomotive_working_sound(volume_scale)
  return {
    main_sounds = {
      {
        sound = {
          filename = "__Snowpiercer__/sound/working-sound.ogg",
          volume = 0.85 * (volume_scale or 1.0)
        },
        match_volume_to_activity = true,
        activity_to_volume_modifiers = {
          multiplier = 1.4,
          offset = 0.9
        },
        match_speed_to_activity = true,
        activity_to_speed_modifiers = {
          multiplier = 0.5,
          minimum = 0.95,
          maximum = 1.18,
          offset = 0.2
        }
      },
      {
        sound = {
          filename = "__base__/sound/train-wheels.ogg",
          volume = 0.85
        },
        match_volume_to_activity = true,
        activity_to_volume_modifiers = {
          multiplier = 1.5,
          maximum = 1.0,
          offset = 1.1
        },
        match_speed_to_activity = true,
        activity_to_speed_modifiers = {
          multiplier = 0.6,
          minimum = 1.0,
          maximum = 1.2,
          offset = 0.2
        }
      }
    },
    max_sounds_per_prototype = 2,
    activate_sound = {
      filename = "__Snowpiercer__/sound/engine-start.ogg",
      volume = 0.85
    },
    deactivate_sound = {
      filename = "__Snowpiercer__/sound/stop_engeen.ogg",
      volume = 0.35
    }
  }
end

local function make_bilateral_smoke(smoke_name, count, speed_x)
  return {
    -- left side
    {
      type = "create-trivial-smoke",
      repeat_count = count,
      smoke_name = smoke_name,
      initial_height = 0,
      speed = { -speed_x, 0 },
      speed_multiplier = 0.8,
      speed_multiplier_deviation = 1.15,
      offset_deviation = { { -0.75, -2.4 }, { -0.30, 2.4 } }
    },
    -- right side
    {
      type = "create-trivial-smoke",
      repeat_count = count,
      smoke_name = smoke_name,
      initial_height = 0,
      speed = { speed_x, 0 },
      speed_multiplier = 0.8,
      speed_multiplier_deviation = 1.15,
      offset_deviation = { { 0.30, -2.4 }, { 0.75, 2.4 } }
    }
  }
end

-- ============================================================
-- 1. Прототип Рассекающего (Snowpiercer — 256 directions)
-- ============================================================
local Snowpiercer = table.deepcopy(data.raw["locomotive"]["locomotive"])
Snowpiercer.name = "Snowpierser"
Snowpiercer.icon = "__Snowpiercer__/graphics/SnowpiercerLoc.png"
Snowpiercer.icon_size = 64
Snowpiercer.minable.result = "Snowpierser"
Snowpiercer.factoriopedia_simulation = nil
Snowpiercer.energy_source = {
  type = "burner",
  fuel_categories = { "snowpiercer-electric" },
  effectivity = 1,
  fuel_inventory_size = 0,
  burnt_inventory_size = 0
}
Snowpiercer.max_power = "50MW"
Snowpiercer.max_speed = Max_speed_coefficient
Snowpiercer.braking_force = 18
Snowpiercer.reversing_power_modifier = 1
Snowpiercer.weight = 3000
Snowpiercer.color = { r = 0.65, g = 0.72, b = 0.80, a = 1 }
Snowpiercer.alert_when_damaged = true
Snowpiercer.pictures = make_train_pictures("snowpiercer", "snowpiercer", 256, 16, false)
Snowpiercer.front_light_pictures = nil
Snowpiercer.front_light = {
  -- Central roof cyclops headlight beam
  {
    type = "oriented",
    minimum_darkness = 0.25,
    picture = {
      filename = "__core__/graphics/light-cone.png",
      priority = "extra-high",
      flags = { "light" },
      scale = 2.4,
      width = 200,
      height = 200
    },
    shift = { 0, -18 },
    size = 2.6,
    intensity = 0.85,
    color = { r = 0.85, g = 0.94, b = 1.0 }
  },
  -- Left lower headlight
  {
    type = "oriented",
    minimum_darkness = 0.3,
    picture = {
      filename = "__core__/graphics/light-cone.png",
      priority = "extra-high",
      flags = { "light" },
      scale = 1.6,
      width = 200,
      height = 200
    },
    shift = { -0.65, -14 },
    size = 1.6,
    intensity = 0.55,
    color = { r = 0.90, g = 0.96, b = 1.0 }
  },
  -- Right lower headlight
  {
    type = "oriented",
    minimum_darkness = 0.3,
    picture = {
      filename = "__core__/graphics/light-cone.png",
      priority = "extra-high",
      flags = { "light" },
      scale = 1.6,
      width = 200,
      height = 200
    },
    shift = { 0.65, -14 },
    size = 1.6,
    intensity = 0.55,
    color = { r = 0.90, g = 0.96, b = 1.0 }
  }
}
Snowpiercer.working_sound = make_locomotive_working_sound(1.0)
Snowpiercer.stop_trigger = {}
for _, eff in ipairs(make_bilateral_smoke("snowpiercer-brake-frost", 85, 0.04)) do
  table.insert(Snowpiercer.stop_trigger, eff)
end
for _, eff in ipairs(make_bilateral_smoke("snowpiercer-brake-steam", 50, 0.025)) do
  table.insert(Snowpiercer.stop_trigger, eff)
end
table.insert(Snowpiercer.stop_trigger, {
  type = "play-sound",
  sound = {
    filename = "__Snowpiercer__/sound/snowpiercer-brake-hiss.ogg",
    volume = 0.32
  }
})
table.insert(Snowpiercer.stop_trigger, {
  type = "play-sound",
  sound = {
    filename = "__Snowpiercer__/sound/snowpiercer-brake-screech.ogg",
    volume = 0.22
  }
})

-- ============================================================
-- 2. Прототип Большой Элис (Big Alice — 256 directions)
-- ============================================================
local BigElice = table.deepcopy(data.raw["locomotive"]["locomotive"])
BigElice.name = "BigElice"
BigElice.icon = "__Snowpiercer__/graphics/BigAliceLo.png"
BigElice.icon_size = 64
BigElice.minable.result = "BigElice"
BigElice.factoriopedia_simulation = nil
BigElice.energy_source = {
  type = "burner",
  fuel_categories = { "snowpiercer-electric" },
  effectivity = 1,
  fuel_inventory_size = 0,
  burnt_inventory_size = 0
}
BigElice.max_power = "30MW"
BigElice.max_speed = Max_speed_coefficient
BigElice.braking_force = 20
BigElice.reversing_power_modifier = 5
BigElice.weight = 5000
BigElice.color = { r = 0.45, g = 0.45, b = 0.48, a = 1 }
BigElice.alert_when_damaged = true
BigElice.pictures = make_train_pictures("big-alice", "big-alice", 256, 16, false)
BigElice.front_light_pictures = nil
BigElice.front_light = {
  -- Central roof cyclops headlight beam
  {
    type = "oriented",
    minimum_darkness = 0.25,
    picture = {
      filename = "__core__/graphics/light-cone.png",
      priority = "extra-high",
      flags = { "light" },
      scale = 2.4,
      width = 200,
      height = 200
    },
    shift = { 0, -18 },
    size = 2.6,
    intensity = 0.85,
    color = { r = 0.85, g = 0.94, b = 1.0 }
  },
  -- Left lower headlight
  {
    type = "oriented",
    minimum_darkness = 0.3,
    picture = {
      filename = "__core__/graphics/light-cone.png",
      priority = "extra-high",
      flags = { "light" },
      scale = 1.6,
      width = 200,
      height = 200
    },
    shift = { -0.65, -14 },
    size = 1.6,
    intensity = 0.55,
    color = { r = 0.90, g = 0.96, b = 1.0 }
  },
  -- Right lower headlight
  {
    type = "oriented",
    minimum_darkness = 0.3,
    picture = {
      filename = "__core__/graphics/light-cone.png",
      priority = "extra-high",
      flags = { "light" },
      scale = 1.6,
      width = 200,
      height = 200
    },
    shift = { 0.65, -14 },
    size = 1.6,
    intensity = 0.55,
    color = { r = 0.90, g = 0.96, b = 1.0 }
  }
}
BigElice.working_sound = make_locomotive_working_sound(1.0)
BigElice.stop_trigger = {}
for _, eff in ipairs(make_bilateral_smoke("snowpiercer-brake-frost", 85, 0.04)) do
  table.insert(BigElice.stop_trigger, eff)
end
for _, eff in ipairs(make_bilateral_smoke("snowpiercer-brake-steam", 50, 0.025)) do
  table.insert(BigElice.stop_trigger, eff)
end
table.insert(BigElice.stop_trigger, {
  type = "play-sound",
  sound = {
    filename = "__Snowpiercer__/sound/big-alice-brake.ogg",
    volume = 0.35
  }
})
table.insert(BigElice.stop_trigger, {
  type = "play-sound",
  sound = {
    filename = "__Snowpiercer__/sound/snowpiercer-brake-screech.ogg",
    volume = 0.22
  }
})

-- ============================================================
-- 3. Прототип грузовых вагонов (Snowcar — 128 symmetric = 256 effective)
-- ============================================================
local SCargowagon = table.deepcopy(data.raw["cargo-wagon"]["cargo-wagon"])
SCargowagon.name = "Snowcar"
SCargowagon.icon = "__Snowpiercer__/graphics/Snowcar.png"
SCargowagon.icon_size = 64
SCargowagon.minable.result = "Snowcar"
SCargowagon.factoriopedia_simulation = nil
SCargowagon.inventory_size = 100
SCargowagon.color = { r = 0.62, g = 0.68, b = 0.76, a = 1 }
SCargowagon.weight = 2000
SCargowagon.max_speed = Max_speed_coefficient
SCargowagon.braking_force = 4
SCargowagon.alert_when_damaged = true
SCargowagon.max_health = 1000
SCargowagon.pictures = add_window_glow(make_train_pictures("snowcar", "snowcar", 128, 8, true), "snowcar", "snowcar", 128, 8, true)
SCargowagon.horizontal_doors = nil
SCargowagon.vertical_doors = nil
SCargowagon.resistances = {
  { type = "physical", decrease = 6, percent = 50 },
  { type = "explosion", decrease = 20, percent = 50 },
  { type = "acid", decrease = 3, percent = 50 }
}
SCargowagon.stop_trigger = {}
for _, eff in ipairs(make_bilateral_smoke("snowpiercer-brake-frost", 60, 0.032)) do
  table.insert(SCargowagon.stop_trigger, eff)
end
table.insert(SCargowagon.stop_trigger, {
  type = "play-sound",
  sound = {
    filename = "__Snowpiercer__/sound/snowcar-brake.ogg",
    volume = 0.26
  }
})


-- ============================================================
-- 4. Коннектор Рассекающего (snowpiercer-connector — 256 directions)
-- ============================================================
local Connector = table.deepcopy(data.raw["cargo-wagon"]["cargo-wagon"])
Connector.name = "snowpiercer-connector"
Connector.icon = "__Snowpiercer__/graphics/SnowpiercerConnector.png"
Connector.icon_size = 64
Connector.minable.result = "snowpiercer-connector"
Connector.factoriopedia_simulation = nil
Connector.inventory_size = 120
Connector.color = { r = 0.85, g = 0.42, b = 0.12, a = 1 }
Connector.weight = 2600
Connector.max_speed = Max_speed_coefficient
Connector.braking_force = 6
Connector.alert_when_damaged = true
Connector.max_health = 2000
Connector.pictures = add_window_glow(make_train_pictures("connector", "connector", 256, 16, false), "connector", "connector", 256, 16, false)
Connector.horizontal_doors = nil
Connector.vertical_doors = nil
Connector.resistances = {
  { type = "physical", decrease = 10, percent = 60 },
  { type = "explosion", decrease = 30, percent = 60 },
  { type = "acid", decrease = 6, percent = 55 }
}
Connector.stop_trigger = {}
for _, eff in ipairs(make_bilateral_smoke("snowpiercer-brake-frost", 65, 0.034)) do
  table.insert(Connector.stop_trigger, eff)
end
for _, eff in ipairs(make_bilateral_smoke("snowpiercer-brake-steam", 35, 0.028)) do
  table.insert(Connector.stop_trigger, eff)
end
table.insert(Connector.stop_trigger, {
  type = "play-sound",
  sound = {
    filename = "__Snowpiercer__/sound/snowcar-brake.ogg",
    volume = 0.28
  }
})

-- ============================================================
-- 5. Технический вагон Большой Элис (big-alice-wagon — 128 symmetric = 256 effective)
-- ============================================================
local BigAliceWagon = table.deepcopy(data.raw["cargo-wagon"]["cargo-wagon"])
BigAliceWagon.name = "big-alice-wagon"
BigAliceWagon.icon = "__Snowpiercer__/graphics/BigAliceWagon.png"
BigAliceWagon.icon_size = 64
BigAliceWagon.minable.result = "big-alice-wagon"
BigAliceWagon.factoriopedia_simulation = nil
BigAliceWagon.inventory_size = 180
BigAliceWagon.color = { r = 0.90, g = 0.72, b = 0.14, a = 1 }
BigAliceWagon.weight = 3000
BigAliceWagon.max_speed = Max_speed_coefficient
BigAliceWagon.braking_force = 6
BigAliceWagon.alert_when_damaged = true
BigAliceWagon.max_health = 1600
BigAliceWagon.pictures = add_window_glow(make_train_pictures("big-alice-wagon", "big-alice-wagon", 128, 8, true), "big-alice-wagon", "big-alice-wagon", 128, 8, true)
BigAliceWagon.horizontal_doors = nil
BigAliceWagon.vertical_doors = nil
BigAliceWagon.resistances = {
  { type = "physical", decrease = 8, percent = 55 },
  { type = "explosion", decrease = 25, percent = 55 },
  { type = "acid", decrease = 5, percent = 50 }
}
BigAliceWagon.stop_trigger = {}
for _, eff in ipairs(make_bilateral_smoke("snowpiercer-brake-frost", 65, 0.034)) do
  table.insert(BigAliceWagon.stop_trigger, eff)
end
for _, eff in ipairs(make_bilateral_smoke("big-alice-brake-exhaust", 40, 0.030)) do
  table.insert(BigAliceWagon.stop_trigger, eff)
end
table.insert(BigAliceWagon.stop_trigger, {
  type = "play-sound",
  sound = {
    filename = "__Snowpiercer__/sound/big-alice-brake.ogg",
    volume = 0.28
  }
})

-- ============================================================
-- 6. Хвостовой вагон Рассекающего (snowpiercer-tail — 256 directions)
-- ============================================================
local Tail = table.deepcopy(data.raw["cargo-wagon"]["cargo-wagon"])
Tail.name = "snowpiercer-tail"
Tail.icon = "__Snowpiercer__/graphics/SnowpiercerTail.png"
Tail.icon_size = 64
Tail.minable.result = "snowpiercer-tail"
Tail.factoriopedia_simulation = nil
Tail.inventory_size = 100
Tail.color = { r = 0.30, g = 0.32, b = 0.36, a = 1 }
Tail.weight = 2200
Tail.max_speed = Max_speed_coefficient
Tail.braking_force = 5
Tail.alert_when_damaged = true
Tail.max_health = 1500
Tail.pictures = add_window_glow(make_train_pictures("snowpiercer-tail", "snowpiercer-tail", 256, 16, false), "snowpiercer-tail", "snowpiercer-tail", 256, 16, false)
Tail.horizontal_doors = nil
Tail.vertical_doors = nil
Tail.resistances = {
  { type = "physical", decrease = 8, percent = 55 },
  { type = "explosion", decrease = 25, percent = 55 },
  { type = "acid", decrease = 5, percent = 50 }
}
Tail.stop_trigger = {}
for _, eff in ipairs(make_bilateral_smoke("snowpiercer-brake-frost", 60, 0.032)) do
  table.insert(Tail.stop_trigger, eff)
end
for _, eff in ipairs(make_bilateral_smoke("snowpiercer-brake-steam", 35, 0.026)) do
  table.insert(Tail.stop_trigger, eff)
end
table.insert(Tail.stop_trigger, {
  type = "play-sound",
  sound = {
    filename = "__Snowpiercer__/sound/snowcar-brake.ogg",
    volume = 0.26
  }
})


-- ============================================================
-- 7. Аккумуляторный вагон (snowpiercer-battery-wagon — 128 symmetric = 256 effective)
--    Ёмкость: 1.5 GJ на вагон (30-40 вагонов = 45-60 GJ -> 15-20 мин при 50 МВт)
--    Зарядка от сети подстанций/столбов: до 10 МВт на вагон (35 вагонов = 350 МВт)
-- ============================================================
local BatteryWagon = table.deepcopy(data.raw["cargo-wagon"]["cargo-wagon"])
BatteryWagon.name = "snowpiercer-battery-wagon"
BatteryWagon.icon = "__Snowpiercer__/graphics/SnowpiercerBatteryWagon.png"
BatteryWagon.icon_size = 64
BatteryWagon.minable.result = "snowpiercer-battery-wagon"
BatteryWagon.factoriopedia_simulation = nil
BatteryWagon.inventory_size = 0
BatteryWagon.color = { r = 0.15, g = 0.78, b = 0.98, a = 1 }
BatteryWagon.weight = 2600
BatteryWagon.max_speed = Max_speed_coefficient
BatteryWagon.braking_force = 5
BatteryWagon.alert_when_damaged = true
BatteryWagon.max_health = 1600
BatteryWagon.pictures = make_train_pictures("snowpiercer-battery-wagon", "snowpiercer-battery-wagon", 128, 8, true)
BatteryWagon.horizontal_doors = nil
BatteryWagon.vertical_doors = nil
BatteryWagon.resistances = {
  { type = "physical", decrease = 8, percent = 55 },
  { type = "explosion", decrease = 25, percent = 55 },
  { type = "acid", decrease = 5, percent = 50 }
}
BatteryWagon.stop_trigger = {}
for _, eff in ipairs(make_bilateral_smoke("snowpiercer-brake-frost", 60, 0.032)) do
  table.insert(BatteryWagon.stop_trigger, eff)
end
table.insert(BatteryWagon.stop_trigger, {
  type = "play-sound",
  sound = {
    filename = "__Snowpiercer__/sound/snowcar-brake.ogg",
    volume = 0.26
  }
})

-- Скрытый интерфейс зарядки от электросети (столбы/подстанции) для аккумуляторного вагона
local BatteryCharger = {
  type = "electric-energy-interface",
  name = "snowpiercer-battery-charger",
  icon = "__Snowpiercer__/graphics/SnowpiercerBatteryWagon.png",
  icon_size = 64,
  hidden = true,
  selectable_in_game = false,
  allow_copy_paste = false,
  collision_box = { { -0.4, -0.4 }, { 0.4, 0.4 } },
  selection_box = { { 0, 0 }, { 0, 0 } },
  collision_mask = { layers = {} },
  flags = {
    "not-on-map",
    "placeable-off-grid",
    "not-blueprintable",
    "not-deconstructable",
    "not-flammable",
    "no-automated-item-removal",
    "no-automated-item-insertion",
    "not-in-kill-statistics"
  },
  energy_source = {
    type = "electric",
    buffer_capacity = "50GJ",
    usage_priority = "secondary-input",
    input_flow_limit = "50GW",
    output_flow_limit = "0W",
    render_no_power_icon = false,
    render_no_network_icon = false
  },
  energy_production = "0W",
  energy_usage = "0W",
  gui_mode = "none",
  picture = util.empty_sprite()
}

data:extend({ Snowpiercer, BigElice, SCargowagon, Connector, BigAliceWagon, Tail, BatteryWagon, BatteryCharger })

