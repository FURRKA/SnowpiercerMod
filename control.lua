local SNOW_ENTITIES = {
  Snowpierser = true,
  BigElice = true,
  Snowcar = true,
  ["snowpiercer-connector"] = true,
  ["big-alice-wagon"] = true,
  ["snowpiercer-tail"] = true,
  ["snowpiercer-battery-wagon"] = true
}

local ELECTRIC_LOCOS = {
  Snowpierser = true,
  BigElice = true
}

local BATTERY_WAGON_NAME = "snowpiercer-battery-wagon"
local BATTERY_CHARGER_NAME = "snowpiercer-battery-charger"
local BATTERY_FUEL_NAME = "snowpiercer-battery-energy"

-- ============================================================
-- Pooled Train Battery System Constants
-- ============================================================
-- Reference sizing: Snowpiercer consumes 50 MW pulling 1,000 wagons,
-- of which 30-40 wagons are battery wagons.
--   WAGON_CAPACITY = 1.5 GJ (1,500 MJ) per battery wagon
--   -> 30 wagons = 45.0 GJ (15.0 min at 50 MW full draw)
--   -> 35 wagons = 52.5 GJ (17.5 min at 50 MW full draw)
--   -> 40 wagons = 60.0 GJ (20.0 min at 50 MW full draw)
-- Grid charge rate (via hidden EEI under poles/substations):
--   10 MW per wagon -> 35 wagons charge at up to 350 MW (0->100% in 2.5 min)
local WAGON_CAPACITY = 1.5e9         -- 1.5 GJ per battery wagon (Joules)
local CHARGER_BUFFER = 20e6          -- 20 MJ per hidden EEI charger buffer
local LOCO_FUEL_BUFFER = 50e6        -- 50 MJ internal burner buffer per locomotive
local BATTERY_UPDATE_TICKS = 15      -- 0.25 s update period (fast UPS for 1,000-car trains)
local BATTERY_DT = BATTERY_UPDATE_TICKS / 60.0
local CHARGER_MOVE_DIST_SQ = 2.25    -- re-sync hidden EEI when wagon moves > 1.5 tiles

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

-- Charge indicator bar colors
local COLOR_BG        = { r = 0.06, g = 0.08, b = 0.11, a = 0.80 }
local COLOR_CHARGING  = { r = 0.15, g = 0.92, b = 0.55, a = 0.92 }
local COLOR_DRAINING  = { r = 0.95, g = 0.65, b = 0.15, a = 0.92 }
local COLOR_OVERSPEED = { r = 0.95, g = 0.25, b = 0.18, a = 0.95 }
local COLOR_IDLE_FULL = { r = 0.22, g = 0.75, b = 1.00, a = 0.88 }

local function ensure_storage()
  storage.snowpiercer_trains = storage.snowpiercer_trains or {}
  storage.battery_wagons = storage.battery_wagons or {}
  storage.loco_fuel = storage.loco_fuel or {}
end

local function destroy_render(obj)
  if obj and obj.valid then
    obj.destroy()
  end
end

local function spawn_charger(wagon)
  if not (wagon and wagon.valid) then return nil end
  local charger = wagon.surface.create_entity({
    name = BATTERY_CHARGER_NAME,
    position = wagon.position,
    force = wagon.force,
    create_build_effect_smoke = false
  })
  if charger and charger.valid then
    charger.destructible = false
    charger.minable_flag = false
    charger.electric_buffer_size = CHARGER_BUFFER
    charger.energy = 0
  end
  return charger
end

local function register_battery_wagon(wagon)
  if not (wagon and wagon.valid and wagon.name == BATTERY_WAGON_NAME) then return nil end
  ensure_storage()
  local un = wagon.unit_number
  if not un then return nil end

  local data = storage.battery_wagons[un]
  if not data then
    local pos = wagon.position
    data = {
      entity = wagon,
      energy = 0,
      charger = spawn_charger(wagon),
      last_x = pos.x,
      last_y = pos.y,
      bg_rect = nil,
      bar_rect = nil
    }
    storage.battery_wagons[un] = data
  else
    data.entity = wagon
    if not (data.charger and data.charger.valid) then
      data.charger = spawn_charger(wagon)
      local pos = wagon.position
      data.last_x = pos.x
      data.last_y = pos.y
    end
  end
  return data
end

local function unregister_battery_wagon(unit_number)
  ensure_storage()
  local data = storage.battery_wagons[unit_number]
  if not data then return end
  if data.charger and data.charger.valid then
    data.charger.destroy()
  end
  destroy_render(data.bg_rect)
  destroy_render(data.bar_rect)
  storage.battery_wagons[unit_number] = nil
end

local function update_charge_bar(data, ratio, color)
  local wagon = data.entity
  if not (wagon and wagon.valid) then return end

  local clamped = math.max(0.0, math.min(1.0, ratio))
  local left_x = -0.82
  local right_x = 0.82
  local top_y = -1.68
  local bot_y = -1.52

  if not (data.bg_rect and data.bg_rect.valid) then
    data.bg_rect = rendering.draw_rectangle({
      color = COLOR_BG,
      filled = true,
      left_top = { entity = wagon, offset = { left_x - 0.04, top_y - 0.03 } },
      right_bottom = { entity = wagon, offset = { right_x + 0.04, bot_y + 0.03 } },
      surface = wagon.surface,
      only_in_alt_mode = false
    })
  end

  local fill_x = left_x + (right_x - left_x) * math.max(0.02, clamped)
  if not (data.bar_rect and data.bar_rect.valid) then
    data.bar_rect = rendering.draw_rectangle({
      color = color,
      filled = true,
      left_top = { entity = wagon, offset = { left_x, top_y } },
      right_bottom = { entity = wagon, offset = { fill_x, bot_y } },
      surface = wagon.surface,
      only_in_alt_mode = false
    })
  else
    data.bar_rect.color = color
    data.bar_rect.right_bottom = { entity = wagon, offset = { fill_x, bot_y } }
  end
end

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

local function is_snowpiercer_train(train)
  if not (train and train.valid) then return false end
  for _, carriage in ipairs(train.carriages) do
    if carriage.valid and SNOW_ENTITIES[carriage.name] then
      return true
    end
  end
  return false
end

local function refresh_train_cache(entry)
  local train = entry.train
  local bat_wagons = {}
  local locos = {}
  if train and train.valid then
    for _, carriage in ipairs(train.carriages) do
      if carriage.valid then
        local name = carriage.name
        if name == BATTERY_WAGON_NAME then
          register_battery_wagon(carriage)
          bat_wagons[#bat_wagons + 1] = carriage
        elseif ELECTRIC_LOCOS[name] then
          locos[#locos + 1] = carriage
        end
      end
    end
  end
  entry.bat_wagons = bat_wagons
  entry.locos = locos
end

local function register_train(train)
  if not is_snowpiercer_train(train) then return end
  ensure_storage()
  local id = train.id
  local entry = storage.snowpiercer_trains[id]
  if not entry then
    entry = {
      train = train,
      last_speed = math.abs(train.speed),
      last_pos = {},
      bat_wagons = {},
      locos = {}
    }
    storage.snowpiercer_trains[id] = entry
  else
    entry.train = train
  end
  refresh_train_cache(entry)
end

local function rescan_all_trains()
  ensure_storage()
  storage.snowpiercer_trains = {}

  -- Remove any orphaned hidden battery chargers before rebuilding
  local active_chargers = {}
  for un, data in pairs(storage.battery_wagons) do
    if not (data.entity and data.entity.valid) then
      unregister_battery_wagon(un)
    elseif data.charger and data.charger.valid then
      active_chargers[data.charger.unit_number] = true
    end
  end

  for _, surface in pairs(game.surfaces) do
    local chargers = surface.find_entities_filtered({ name = BATTERY_CHARGER_NAME })
    for _, ch in ipairs(chargers) do
      if ch.valid and not active_chargers[ch.unit_number] then
        ch.destroy()
      end
    end

    local entities = surface.find_entities_filtered({
      name = {
        "Snowpierser",
        "BigElice",
        "Snowcar",
        "snowpiercer-connector",
        "big-alice-wagon",
        "snowpiercer-tail",
        BATTERY_WAGON_NAME
      }
    })
    for _, ent in ipairs(entities) do
      if ent.valid then
        if ent.name == BATTERY_WAGON_NAME then
          register_battery_wagon(ent)
        end
        if ent.train then
          register_train(ent.train)
        end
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
  local fx = math.sin(theta)
  local fy = -math.cos(theta)
  local rx = -fy
  local ry = fx

  local intensity = math.min(decel / 0.008, 2.0) * math.min(abs_speed / 0.35, 1.5)
  local count = math.max(1, math.min(5, math.floor(1 + intensity * 2.2)))
  local spark_speed = math.min(0.15, math.max(0.04, abs_speed * 0.24))

  for _, bv in ipairs({ -BOGIE_OFFSET, BOGIE_OFFSET }) do
    for _, bu in ipairs({ -RAIL_HALF_GAUGE, RAIL_HALF_GAUGE }) do
      local outward = (bu > 0) and 1 or -1
      for _ = 1, count do
        local along = bv + (math.random() - 0.5) * 0.55
        local lat = bu + outward * math.random() * LATERAL_POS_SPREAD + (math.random() - 0.5) * LATERAL_POS_SPREAD
        local wx = pos.x + fx * along + rx * lat
        local wy = pos.y + fy * along + ry * lat
        local sp = spark_speed * (0.85 + math.random() * 0.3)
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

-- ============================================================
-- Lifecycle Events
-- ============================================================
script.on_init(rescan_all_trains)
script.on_configuration_changed(rescan_all_trains)

script.on_event(defines.events.on_train_created, function(event)
  ensure_storage()
  if event.old_train_id_1 then
    storage.snowpiercer_trains[event.old_train_id_1] = nil
  end
  if event.old_train_id_2 then
    storage.snowpiercer_trains[event.old_train_id_2] = nil
  end
  if event.train and event.train.valid then
    register_train(event.train)
  end
end)

local function on_entity_built(event)
  local ent = event.entity
  if not (ent and ent.valid and SNOW_ENTITIES[ent.name]) then return end
  if ent.name == BATTERY_WAGON_NAME then
    register_battery_wagon(ent)
  end
  if ent.train then
    register_train(ent.train)
  end
end

local function on_entity_removed(event)
  local ent = event.entity
  if not (ent and ent.valid) then return end
  local un = ent.unit_number
  if ent.name == BATTERY_WAGON_NAME and un then
    unregister_battery_wagon(un)
  elseif ELECTRIC_LOCOS[ent.name] and un then
    ensure_storage()
    storage.loco_fuel[un] = nil
  end
end

script.on_event(defines.events.on_built_entity, on_entity_built)
script.on_event(defines.events.on_robot_built_entity, on_entity_built)
script.on_event(defines.events.script_raised_built, on_entity_built)
script.on_event(defines.events.script_raised_revive, on_entity_built)

script.on_event(defines.events.on_player_mined_entity, on_entity_removed)
script.on_event(defines.events.on_robot_mined_entity, on_entity_removed)
script.on_event(defines.events.on_entity_died, on_entity_removed)
script.on_event(defines.events.script_raised_destroy, on_entity_removed)

-- ============================================================
-- 1. Active deceleration wheel brake-shoe sparks (every 2 ticks)
-- ============================================================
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

      if braking then
        for _, carriage in ipairs(train.carriages) do
          if carriage.valid and SNOW_ENTITIES[carriage.name] then
            local un = carriage.unit_number
            local pos = carriage.position
            local lp = un and entry.last_pos[un]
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
            if un then
              entry.last_pos[un] = { x = pos.x, y = pos.y }
            end
          end
        end
      elseif spd > STOP_SPEED then
        -- Keep last_pos fresh only when moving so braking tangent is accurate
        for _, carriage in ipairs(train.carriages) do
          if carriage.valid and SNOW_ENTITIES[carriage.name] then
            local un = carriage.unit_number
            if un then
              local pos = carriage.position
              entry.last_pos[un] = { x = pos.x, y = pos.y }
            end
          end
        end
      end
      entry.last_speed = spd
    end
  end
end)

-- ============================================================
-- 2. Pooled Battery Wagon & Electric Locomotive System (every 15 ticks = 0.25 s)
-- ============================================================
script.on_nth_tick(BATTERY_UPDATE_TICKS, function()
  local tracked = storage.snowpiercer_trains
  if not tracked then return end
  ensure_storage()

  -- Read runtime-global mod settings once per update
  local g = settings.global
  local speed_mode_enabled = g["snowpiercer-speed-charge-enabled"].value
  local min_pct = g["snowpiercer-charge-speed-min-percent"].value
  local max_pct = g["snowpiercer-charge-speed-max-percent"].value
  if max_pct <= min_pct then
    max_pct = math.min(99, min_pct + 1)
  end
  local cruise_charge_mw = g["snowpiercer-cruise-charge-mw"].value
  local standstill_drain_mw = g["snowpiercer-standstill-drain-mw"].value
  local overspeed_drain_mw = g["snowpiercer-overspeed-drain-mw"].value

  local loco_fuel_map = storage.loco_fuel
  local wagons_store = storage.battery_wagons

  for id, entry in pairs(tracked) do
    local train = entry.train
    if not (train and train.valid) then
      tracked[id] = nil
    else
      local bat_wagons = entry.bat_wagons
      local locos = entry.locos

      -- Validate cached lists (refresh only if an entity became invalid)
      local need_refresh = (bat_wagons == nil or locos == nil)
      if not need_refresh then
        for i = 1, #bat_wagons do
          if not bat_wagons[i].valid then need_refresh = true; break end
        end
      end
      if not need_refresh then
        for i = 1, #locos do
          if not locos[i].valid then need_refresh = true; break end
        end
      end
      if need_refresh then
        refresh_train_cache(entry)
        bat_wagons = entry.bat_wagons
        locos = entry.locos
      end

      local num_bat = #bat_wagons
      local num_locos = #locos

      if num_bat > 0 or num_locos > 0 then
        -- 1) Pool energy across all battery wagons in this train
        local total_energy = 0
        local total_capacity = num_bat * WAGON_CAPACITY
        local bat_records = {}
        for i = 1, num_bat do
          local w = bat_wagons[i]
          local rec = wagons_store[w.unit_number] or register_battery_wagon(w)
          if rec then
            bat_records[#bat_records + 1] = rec
            total_energy = total_energy + (rec.energy or 0)
          end
        end
        if total_energy > total_capacity then
          total_energy = total_capacity
        end
        local energy_before = total_energy

        -- 2) Deduct actual locomotive propulsion energy consumed since last update
        local loco_consumed = 0
        for i = 1, num_locos do
          local loco = locos[i]
          local burner = loco.burner
          if burner then
            local un = loco.unit_number
            local current_fuel = burner.remaining_burning_fuel or 0
            local prev_fuel = loco_fuel_map[un]
            if prev_fuel and prev_fuel > current_fuel then
              loco_consumed = loco_consumed + (prev_fuel - current_fuel)
            end
          end
        end
        if loco_consumed > 0 then
          total_energy = math.max(0, total_energy - loco_consumed)
        end

        -- 3) Grid charging from electric poles / substations via hidden EEI chargers
        local grid_charged = 0
        local need_grid = (total_energy < total_capacity)
        for i = 1, #bat_records do
          local rec = bat_records[i]
          local w = rec.entity
          local pos = w.position
          local ch = rec.charger

          -- If wagon moved > 1.5 tiles, recreate hidden EEI at new position so Factorio
          -- cleanly connects/disconnects it to the electric network at the new tile.
          local dx = pos.x - (rec.last_x or pos.x)
          local dy = pos.y - (rec.last_y or pos.y)
          local moved = (dx * dx + dy * dy) > CHARGER_MOVE_DIST_SQ

          if not (ch and ch.valid) or moved then
            if ch and ch.valid then
              -- Salvage any energy already buffered before recreating
              if need_grid and ch.energy > 0 then
                local room = total_capacity - total_energy
                local take = math.min(ch.energy, room)
                total_energy = total_energy + take
                grid_charged = grid_charged + take
                need_grid = (total_energy < total_capacity)
              end
              ch.destroy()
            end
            ch = spawn_charger(w)
            rec.charger = ch
            rec.last_x = pos.x
            rec.last_y = pos.y
          end

          if ch and ch.valid then
            if need_grid then
              if ch.electric_buffer_size ~= CHARGER_BUFFER then
                ch.electric_buffer_size = CHARGER_BUFFER
              end
              local buffered = ch.energy
              if buffered > 0 then
                local room = total_capacity - total_energy
                local take = math.min(buffered, room)
                ch.energy = buffered - take
                total_energy = total_energy + take
                grid_charged = grid_charged + take
                need_grid = (total_energy < total_capacity)
              end
            else
              -- Train battery pool is full: draw 0 W from the electric network
              if ch.electric_buffer_size ~= 0 then
                ch.electric_buffer_size = 0
                ch.energy = 0
              end
            end
          end
        end

        -- 4) Speed-based charge / discharge mechanic (configurable in mod settings)
        local is_overspeed = false
        if speed_mode_enabled and num_bat > 0 then
          local max_speed = math.max(train.max_forward_speed, 0.001)
          local speed_pct = (math.abs(train.speed) / max_speed) * 100.0

          if speed_pct >= min_pct and speed_pct <= max_pct then
            -- Cruise charging band (default 40% - 80%): batteries charge
            if cruise_charge_mw > 0 and total_energy < total_capacity then
              local gain = num_bat * cruise_charge_mw * 1e6 * BATTERY_DT
              total_energy = math.min(total_capacity, total_energy + gain)
            end
          elseif speed_pct < min_pct then
            -- Stopped or below min band (< 40%): batteries discharge
            if standstill_drain_mw > 0 and total_energy > 0 then
              local loss = num_bat * standstill_drain_mw * 1e6 * BATTERY_DT
              total_energy = math.max(0, total_energy - loss)
            end
          else
            -- Above max band (> 80%): discharge scales proportionally with overspeed
            is_overspeed = true
            if overspeed_drain_mw > 0 and total_energy > 0 then
              local overspeed_ratio = (speed_pct - max_pct) / math.max(1.0, 100.0 - max_pct)
              local loss = num_bat * overspeed_drain_mw * overspeed_ratio * 1e6 * BATTERY_DT
              total_energy = math.max(0, total_energy - loss)
            end
          end
        end

        -- 5) Redistribute pooled energy evenly across all battery wagons in this train
        if num_bat > 0 then
          local per_wagon = total_energy / num_bat
          local ratio = (total_capacity > 0) and (total_energy / total_capacity) or 0
          local net_delta = total_energy - energy_before
          local bar_color
          if net_delta > 1e3 or grid_charged > 1e3 then
            bar_color = COLOR_CHARGING
          elseif is_overspeed or ratio < 0.15 then
            bar_color = COLOR_OVERSPEED
          elseif net_delta < -1e3 then
            bar_color = COLOR_DRAINING
          else
            bar_color = COLOR_IDLE_FULL
          end

          for i = 1, #bat_records do
            local rec = bat_records[i]
            rec.energy = per_wagon
            update_charge_bar(rec, ratio, bar_color)
          end
        end

        -- 6) Power both Snowpierser and BigElice locomotives from the train's pooled battery
        if num_locos > 0 then
          if num_bat > 0 and total_energy > 0 then
            local share = math.min(LOCO_FUEL_BUFFER, total_energy / num_locos)
            for i = 1, num_locos do
              local loco = locos[i]
              local burner = loco.burner
              if burner then
                if not burner.currently_burning or burner.currently_burning.name ~= BATTERY_FUEL_NAME then
                  burner.currently_burning = BATTERY_FUEL_NAME
                end
                burner.remaining_burning_fuel = share
                loco_fuel_map[loco.unit_number] = share
              end
            end
          else
            -- No battery wagons or battery depleted -> cut locomotive power
            for i = 1, num_locos do
              local loco = locos[i]
              local burner = loco.burner
              if burner then
                burner.remaining_burning_fuel = 0
                loco_fuel_map[loco.unit_number] = 0
              end
            end
          end
        end
      end
    end
  end
end)
