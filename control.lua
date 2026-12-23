local SNOW_ENTITIES = {
  Snowpierser = true,
  BigElice = true,
  Snowcar = true
}

local TWO_PI = math.pi * 2

local function ensure_storage()
  storage.snowpiercer_trains = storage.snowpiercer_trains or {}
end

local function is_snowpiercer_train(train)
  if not (train and train.valid) then return false end
  for _, carriage in ipairs(train.carriages) do
    if carriage.valid and SNOW_ENTITIES[carriage.name] then
      return true
    end
  end
  return false
end

local function register_train(train)
  if not is_snowpiercer_train(train) then return end
  ensure_storage()
  local id = train.id
  if not storage.snowpiercer_trains[id] then
    storage.snowpiercer_trains[id] = {
      train = train,
      last_speed = math.abs(train.speed)
    }
  end
end

local function rescan_all_trains()
  storage.snowpiercer_trains = {}
  for _, surface in pairs(game.surfaces) do
    local entities = surface.find_entities_filtered({ name = { "Snowpierser", "BigElice", "Snowcar" } })
    for _, ent in ipairs(entities) do
      if ent.valid and ent.train then
        register_train(ent.train)
      end
    end
  end
end

local function spawn_bogie_sparks(carriage)
  local surface = carriage.surface
  local pos = carriage.position
  local theta = carriage.orientation * TWO_PI
  -- Factorio orientation: 0 = North (-Y), clockwise
  local fx = math.sin(theta)
  local fy = -math.cos(theta)
  local rx = math.cos(theta)
  local ry = math.sin(theta)

  -- Front & rear bogie wheelsets (v = ±1.75, u = ±0.72)
  for _, bv in ipairs({ -1.75, 1.75 }) do
    for _, bu in ipairs({ -0.72, 0.72 }) do
      -- 2-3 bright spark bursts per bogie side
      local puffs = 2 + (math.random() < 0.5 and 1 or 0)
      for _ = 1, puffs do
        local jitter_v = (math.random() - 0.5) * 0.6
        local jitter_u = (math.random() - 0.5) * 0.2
        local wx = pos.x + fx * (bv + jitter_v) + rx * (bu + jitter_u)
        local wy = pos.y + fy * (bv + jitter_v) + ry * (bu + jitter_u)
        surface.create_trivial_smoke({
          name = "snowpiercer-brake-spark",
          position = { wx, wy }
        })
      end
    end
  end
end

script.on_init(rescan_all_trains)
script.on_configuration_changed(rescan_all_trains)

script.on_event(defines.events.on_train_created, function(event)
  if event.train then
    register_train(event.train)
  end
end)

local function on_entity_built(event)
  local ent = event.entity
  if ent and ent.valid and SNOW_ENTITIES[ent.name] and ent.train then
    register_train(ent.train)
  end
end

script.on_event(defines.events.on_built_entity, on_entity_built)
script.on_event(defines.events.on_robot_built_entity, on_entity_built)
script.on_event(defines.events.script_raised_built, on_entity_built)
script.on_event(defines.events.script_raised_revive, on_entity_built)

-- Lightweight active deceleration wheel brake-shoe spark emitter (30 Hz, no-op if no Snowpiercer trains)
script.on_nth_tick(2, function()
  local tracked = storage.snowpiercer_trains
  if not tracked then return end

  for id, entry in pairs(tracked) do
    local train = entry.train
    if not (train and train.valid) then
      tracked[id] = nil
    else
      local spd = math.abs(train.speed)
      local prev = entry.last_speed or spd
      -- Actively braking / decelerating while still moving
      if spd > 0.05 and (prev - spd) > 0.002 then
        for _, carriage in ipairs(train.carriages) do
          if carriage.valid and SNOW_ENTITIES[carriage.name] then
            spawn_bogie_sparks(carriage)
          end
        end
      end
      entry.last_speed = spd
    end
  end
end)

-- Return perpetual-motion-cell when player mines Snowpierser or BigElice
script.on_event(defines.events.on_player_mined_entity, function(event)
  local player = game.get_player(event.player_index)
  if player and player.valid then
    player.insert({ name = "perpetual-motion-cell", count = 1 })
  end
end, {
  { filter = "name", name = "Snowpierser" },
  { filter = "name", name = "BigElice" }
})
