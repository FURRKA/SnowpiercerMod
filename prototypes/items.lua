data:extend({
  {
    type = "fuel-category",
    name = "snowpiercer-electric"
  },
  {
    type = "item",
    name = "snowpiercer-battery-energy",
    icon = "__Snowpiercer__/graphics/SnowpiercerBatteryWagon.png",
    icon_size = 64,
    fuel_categories = { "snowpiercer-electric" },
    fuel_value = "5GJ",
    fuel_acceleration_multiplier = 1.0,
    fuel_top_speed_multiplier = 1.0,
    hidden = true,
    subgroup = "raw-material",
    order = "z[snowpiercer-battery-energy]",
    stack_size = 1
  },
  {
    type = "item-with-entity-data",
    name = "Snowpierser",
    subgroup = "train-transport",
    icon = "__Snowpiercer__/graphics/SnowpiercerLoc.png",
    icon_size = 64,
    order = "h[train-system]-a[snowpiercer]",
    place_result = "Snowpierser",
    stack_size = 1
  },
  {
    type = "item-with-entity-data",
    name = "BigElice",
    subgroup = "train-transport",
    icon = "__Snowpiercer__/graphics/BigAliceLo.png",
    icon_size = 64,
    order = "h[train-system]-b[big-alice]",
    place_result = "BigElice",
    stack_size = 1
  },
  {
    type = "item-with-entity-data",
    name = "Snowcar",
    subgroup = "train-transport",
    icon = "__Snowpiercer__/graphics/Snowcar.png",
    icon_size = 64,
    order = "h[train-system]-c[snowcar]",
    place_result = "Snowcar",
    stack_size = 10
  },
  {
    type = "item-with-entity-data",
    name = "snowpiercer-connector",
    subgroup = "train-transport",
    icon = "__Snowpiercer__/graphics/SnowpiercerConnector.png",
    icon_size = 64,
    order = "h[train-system]-d[snowpiercer-connector]",
    place_result = "snowpiercer-connector",
    stack_size = 10
  },
  {
    type = "item-with-entity-data",
    name = "big-alice-wagon",
    subgroup = "train-transport",
    icon = "__Snowpiercer__/graphics/BigAliceWagon.png",
    icon_size = 64,
    order = "h[train-system]-e[big-alice-wagon]",
    place_result = "big-alice-wagon",
    stack_size = 10
  },
  {
    type = "item-with-entity-data",
    name = "snowpiercer-tail",
    subgroup = "train-transport",
    icon = "__Snowpiercer__/graphics/SnowpiercerTail.png",
    icon_size = 64,
    order = "h[train-system]-f[snowpiercer-tail]",
    place_result = "snowpiercer-tail",
    stack_size = 10
  },
  {
    type = "item-with-entity-data",
    name = "snowpiercer-battery-wagon",
    subgroup = "train-transport",
    icon = "__Snowpiercer__/graphics/SnowpiercerBatteryWagon.png",
    icon_size = 64,
    order = "h[train-system]-g[snowpiercer-battery-wagon]",
    place_result = "snowpiercer-battery-wagon",
    stack_size = 10
  },
  {
    type = "item",
    name = "perpetual-motion-cell",
    icon = "__Snowpiercer__/graphics/Energy-cell.png",
    icon_size = 32,
    hidden = true,
    fuel_categories = { "chemical" },
    fuel_value = "9999999GJ",
    subgroup = "raw-material",
    order = "h[battery]-a[perpetual-motion-cell]",
    stack_size = 1
  }
})
