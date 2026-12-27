-- Custom arctic braking smoke, frost mist & wheel brake-shoe spark particle prototypes for SnowpiercerMod
local base_stop_smoke = data.raw["trivial-smoke"]["smoke-train-stop"]

local function make_brake_smoke(name, opts)
  local smoke = table.deepcopy(base_stop_smoke)
  smoke.name = name
  smoke.color = opts.color
  smoke.duration = opts.duration or 50
  smoke.fade_away_duration = opts.fade_away_duration or 35
  smoke.start_scale = opts.start_scale or 0.5
  smoke.end_scale = opts.end_scale or 1.4
  smoke.movement_slow_down_factor = opts.movement_slow_down_factor or 0.94
  smoke.affected_by_wind = opts.affected_by_wind or false
  smoke.show_when_smoke_off = true
  smoke.render_layer = opts.render_layer or "lower-object"
  return smoke
end

data:extend({
  make_brake_smoke("snowpiercer-brake-frost", {
    color = { r = 0.78, g = 0.91, b = 1.0, a = 0.85 },
    duration = 55,
    fade_away_duration = 38,
    start_scale = 0.55,
    end_scale = 1.55,
    movement_slow_down_factor = 0.93
  }),
  make_brake_smoke("snowpiercer-brake-steam", {
    color = { r = 0.90, g = 0.94, b = 0.99, a = 0.72 },
    duration = 48,
    fade_away_duration = 32,
    start_scale = 0.45,
    end_scale = 1.35,
    movement_slow_down_factor = 0.95
  }),
  make_brake_smoke("big-alice-brake-exhaust", {
    color = { r = 0.58, g = 0.64, b = 0.70, a = 0.80 },
    duration = 62,
    fade_away_duration = 42,
    start_scale = 0.60,
    end_scale = 1.65,
    movement_slow_down_factor = 0.94
  }),
  -- Glowing wheel brake-shoe spark particles: spawned from control.lua via
  -- surface.create_particle and shot backwards along the rails while braking.
  {
    type = "optimized-particle",
    name = "snowpiercer-brake-spark-particle",
    life_time = 16,
    fade_away_duration = 6,
    pictures = {
      sheet = {
        filename = "__Snowpiercer__/graphics/effects/brake-spark-particle.png",
        width = 32,
        height = 32,
        frame_count = 8,
        variation_count = 1,
        line_length = 8,
        scale = 0.42,
        blend_mode = "normal",
        draw_as_glow = true
      }
    },
    -- Under the rolling-stock sprites (wheels are under the body), above rails/ties and shadows.
    render_layer = "lower-object-above-shadow",
    render_layer_when_on_ground = "lower-object-above-shadow",
    movement_modifier = 0.93,
    movement_modifier_when_on_ground = 0.8,
    vertical_acceleration = -0.004,
    ended_in_water_trigger_effect = nil
  }
})

-- Gentle metallic brake-pad screech played from control.lua while a Snowpiercer
-- train is decelerating (quiet, aggregated so it never stacks loudly).
data:extend({
  {
    type = "sound",
    name = "snowpiercer-brake-decel-screech",
    filename = "__Snowpiercer__/sound/brake-decel-screech.ogg",
    volume = 0.2,
    aggregation = { max_count = 2, remove = true, count_already_playing = true }
  }
})

-- Light cone shifted 120 px forward so the beam starts at the Connector's nose.
-- no-crop keeps the offset rotating together with the oriented light.
data:extend({
  {
    type = "sprite",
    name = "snowpiercer-connector-light-cone",
    filename = "__Snowpiercer__/graphics/effects/connector-light-cone.png",
    priority = "extra-high",
    flags = { "light", "no-crop" },
    width = 440,
    height = 440
  }
})
