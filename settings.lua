data:extend({
  {
    type = "double-setting",
    name = "Snowpiercer-speed-coefficient",
    setting_type = "startup",
    default_value = 1.0,
    minimum_value = 0.1,
    order = "a"
  },
  {
    type = "bool-setting",
    name = "snowpiercer-speed-charge-enabled",
    setting_type = "runtime-global",
    default_value = true,
    order = "b-a"
  },
  {
    type = "int-setting",
    name = "snowpiercer-charge-speed-min-percent",
    setting_type = "runtime-global",
    default_value = 40,
    minimum_value = 1,
    maximum_value = 95,
    order = "b-b"
  },
  {
    type = "int-setting",
    name = "snowpiercer-charge-speed-max-percent",
    setting_type = "runtime-global",
    default_value = 80,
    minimum_value = 5,
    maximum_value = 99,
    order = "b-c"
  },
  {
    type = "double-setting",
    name = "snowpiercer-cruise-charge-mw",
    setting_type = "runtime-global",
    default_value = 2.5,
    minimum_value = 0.0,
    maximum_value = 50.0,
    order = "b-d"
  },
  {
    type = "double-setting",
    name = "snowpiercer-standstill-drain-mw",
    setting_type = "runtime-global",
    default_value = 0.5,
    minimum_value = 0.0,
    maximum_value = 50.0,
    order = "b-e"
  },
  {
    type = "double-setting",
    name = "snowpiercer-overspeed-drain-mw",
    setting_type = "runtime-global",
    default_value = 3.0,
    minimum_value = 0.0,
    maximum_value = 100.0,
    order = "b-f"
  }
})
