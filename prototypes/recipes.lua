data:extend({
  -- Рассекающий (Snowpiercer)
  {
    type = "recipe",
    name = "Snowpierser",
    energy_required = 0.5,
    enabled = true,
    ingredients = {
      { type = "item", name = "steel-plate", amount = 200 },
      { type = "item", name = "iron-gear-wheel", amount = 500 },
      { type = "item", name = "fission-reactor-equipment", amount = 1 },
      { type = "item", name = "electronic-circuit", amount = 200 },
      { type = "item", name = "advanced-circuit", amount = 100 },
      { type = "item", name = "processing-unit", amount = 20 }
    },
    results = {
      { type = "item", name = "Snowpierser", amount = 1 }
    },
    subgroup = "train-transport",
    icon = "__Snowpiercer__/graphics/SnowpiercerLoc.png",
    icon_size = 64,
    order = "aaa"
  },
  -- Большая Элис (Big Alice)
  {
    type = "recipe",
    name = "BigElice",
    energy_required = 0.5,
    enabled = true,
    ingredients = {
      { type = "item", name = "steel-plate", amount = 100 },
      { type = "item", name = "iron-gear-wheel", amount = 250 },
      { type = "item", name = "fission-reactor-equipment", amount = 1 },
      { type = "item", name = "electronic-circuit", amount = 200 },
      { type = "item", name = "advanced-circuit", amount = 100 },
      { type = "item", name = "processing-unit", amount = 20 }
    },
    results = {
      { type = "item", name = "BigElice", amount = 1 }
    },
    subgroup = "train-transport",
    icon = "__Snowpiercer__/graphics/BigAliceLo.png",
    icon_size = 64,
    order = "aab"
  },
  -- Укреплённый грузовой вагон (Snowcar)
  {
    type = "recipe",
    name = "Snowcar",
    energy_required = 0.5,
    enabled = true,
    ingredients = {
      { type = "item", name = "iron-plate", amount = 100 },
      { type = "item", name = "steel-plate", amount = 50 },
      { type = "item", name = "iron-gear-wheel", amount = 100 }
    },
    results = {
      { type = "item", name = "Snowcar", amount = 1 }
    },
    subgroup = "train-transport",
    icon = "__Snowpiercer__/graphics/Snowcar.png",
    icon_size = 64,
    order = "aac"
  },
  -- Энергоячейка (Perpetual Motion Cell)
  {
    type = "recipe",
    name = "perpetual-motion-cell",
    energy_required = 0.5,
    enabled = true,
    ingredients = {
      { type = "item", name = "uranium-fuel-cell", amount = 10 },
      { type = "item", name = "nuclear-reactor", amount = 1 }
    },
    results = {
      { type = "item", name = "perpetual-motion-cell", amount = 1 }
    },
    subgroup = "raw-material",
    icon = "__Snowpiercer__/graphics/Energy-cell.png",
    icon_size = 32,
    order = "aaa"
  }
})
