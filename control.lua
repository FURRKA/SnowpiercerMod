local SNOW_ENTITIES = {
  Snowpierser = true,
  BigElice = true,
  Snowcar = true,
  ["snowpiercer-connector"] = true,
  ["big-alice-wagon"] = true,
  ["snowpiercer-tail"] = true
}

local TWO_PI = math.pi * 2

-- Braking spark tuning
local STOP_SPEED = 0.08          -- never emit sparks at/under this speed (full stop)
local MIN_DECEL = 0.002          -- speed drop per 2 ticks that counts as braking
local BOGIE_OFFSET = 1.75        -- bogie distance from carriage centre along the rail
local RAIL_HALF_GAUGE = 0.60     -- lateral distance from track centre to wheel/rail contact
local LATERAL_POS_SPREAD = 0.07   -- small sideways offset off the rail contact point (tiles)
local LATERAL_VEL_SPREAD = 0.018  -- small sideways velocity so the stream fans out slightly

-- Real recorded train brake screech while decelerating (once per train, not per carriage)
local SCREECH_SOUND = "snowpiercer-brake-decel-screech"
local SCREECH_COOLDOWN = 80     -- ticks (2.0 s; the real 2.4 s brake clip overlaps slightly so there are no gaps)
local SCREECH_MIN_SPEED = 0.12

local function play_brake_screech(train, spd, decel, tick)
  local carriages = train.carriages
  local anchor = nil
  for _, c in ipairs(carriages) do
    if c.valid then anchor = c; break end
  end
  if not anchor then return end
  local speed_factor = math.min(spd / 0.6, 1.0)
  local decel_factor = math.min(decel / 0.01, 1.0)
  local vol = math.min(0.85, 0.35 + 0.3 * speed_factor + 0.2 * decel_factor)
  anchor.surface.play_sound({
    path = SCREECH_SOUND,
    position = anchor.position,
    volume_modifier = vol
  })
end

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
      last_speed = math.abs(train.speed),
      last_pos = {}
    }
  end
end

local function rescan_all_trains()
  storage.snowpiercer_trains = {}
  for _, surface in pairs(game.surfaces) do
    local entities = surface.find_entities_filtered({ name = { "Snowpierser", "BigElice", "Snowcar", "snowpiercer-connector", "big-alice-wagon", "snowpiercer-tail" } })
    for _, ent in ipairs(entities) do
      if ent.valid and ent.train then
        register_train(ent.train)
      end
    end
  end
end

-- Emit bright spark streams from the bogie wheel/rail contact points,
-- flying backwards strictly along the rails.
local function spawn_bogie_sparks(carriage, tx, ty, abs_speed, decel)
  local surface = carriage.surface
  local pos = carriage.position
  local theta = carriage.orientation * TWO_PI
  -- Factorio orientation: 0 = North (0, -1), 0.25 = East (1, 0), clockwise
  local fx = math.sin(theta)
  local fy = -math.cos(theta)
  -- right-hand perpendicular to the carriage
  local rx = math.cos(theta)
  local ry = math.sin(theta)

  -- Faster trains and harder braking throw longer streams
  local speed_factor = math.min(abs_speed / 0.6, 1.5)
  local decel_factor = math.min(decel / 0.01, 2.0)
  local spark_speed = 0.07 + 0.11 * speed_factor + 0.03 * decel_factor
  local per_contact = 1
  if speed_factor > 0.5 then per_contact = per_contact + 1 end
  if decel_factor > 1.0 then per_contact = per_contact + 1 end

  for _, bv in ipairs({ -BOGIE_OFFSET, BOGIE_OFFSET }) do
    for _, bu in ipairs({ -RAIL_HALF_GAUGE, RAIL_HALF_GAUGE }) do
      for _ = 1, per_contact do
        local along = bv + (math.random() - 0.5) * 0.3
        -- slight sideways offset, biased outward from the track centre
        local outward = (bu >= 0) and 1 or -1
        local lat = bu + outward * math.random() * LATERAL_POS_SPREAD + (math.random() - 0.5) * LATERAL_POS_SPREAD
        local wx = pos.x + fx * along + rx * lat
        local wy = pos.y + fy * along + ry * lat
        local sp = spark_speed * (0.85 + math.random() * 0.3)
        -- main velocity stays backwards along the rails; small random sideways component
        local side = (math.random() - 0.5) * 2 * LATERAL_VEL_SPREAD + outward * math.random() * LATERAL_VEL_SPREAD * 0.5
        surface.create_particle({
          name = "snowpiercer-brake-spark-particle",
          position = { wx, wy },
          movement = { -tx * sp + rx * side, -ty * sp + ry * side },
          height = 0.05 + math.random() * 0.13,
          vertical_speed = 0.02 + math.random() * 0.04,
          frame_speed = 1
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

-- Active deceleration wheel brake-shoe sparks (checked every 2 ticks, no-op if no Snowpiercer trains)
script.on_nth_tick(2, function()
  local tracked = storage.snowpiercer_trains
  if not tracked then return end

  for id, entry in pairs(tracked) do
    local train = entry.train
    if not (train and train.valid) then
      tracked[id] = nil
    else
      entry.last_pos = entry.last_pos or {}
      local signed = train.speed
      local spd = math.abs(signed)
      local prev = entry.last_speed or spd
      local decel = prev - spd
      local braking = (spd > STOP_SPEED and decel > MIN_DECEL)

      if spd > SCREECH_MIN_SPEED and decel > MIN_DECEL then
        local tick = game.tick
        if not entry.last_screech or tick - entry.last_screech >= SCREECH_COOLDOWN then
          entry.last_screech = tick
          play_brake_screech(train, spd, decel, tick)
        end
      end

      for _, carriage in ipairs(train.carriages) do
        if carriage.valid and SNOW_ENTITIES[carriage.name] then
          local un = carriage.unit_number
          local pos = carriage.position
          local lp = un and entry.last_pos[un]
          if braking then
            local tx, ty
            if lp then
              local dx = pos.x - lp.x
              local dy = pos.y - lp.y
              local dist = math.sqrt(dx * dx + dy * dy)
              if dist > 0.005 then
                tx = dx / dist
                ty = dy / dist
              end
            end
            if not tx then
              local theta = carriage.orientation * TWO_PI
              local dir = (signed >= 0) and 1 or -1
              tx = math.sin(theta) * dir
              ty = -math.cos(theta) * dir
            end
            spawn_bogie_sparks(carriage, tx, ty, spd, decel)
          end
          if un then
            entry.last_pos[un] = { x = pos.x, y = pos.y }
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
