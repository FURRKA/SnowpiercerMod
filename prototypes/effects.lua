-- Custom arctic braking smoke, frost mist & wheel brake-shoe spark prototypes for SnowpiercerMod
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
  -- Glowing hot metallic wheel brake-shoe sparks
  {
    type = "trivial-smoke",
    name = "snowpiercer-brake-spark",
    animation = {
      filename = "__Snowpiercer__/graphics/effects/brake-sparks.png",
      priority = "high",
      width = 64,
      height = 64,
      frame_count = 16,
      line_length = 8,
      animation_speed = 0.85,
      scale = 0.7,
      blend_mode = "additive",
      draw_as_glow = true
    },
    render_layer = "object",
    affected_by_wind = false,
    cyclic = false,
    duration = 19,
    fade_away_duration = 6,
    start_scale = 0.85,
    end_scale = 1.25,
    movement_slow_down_factor = 0.92,
    show_when_smoke_off = true
  }
})
