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
local GRID_CHARGE_W_PER_WAGON = 10e6 -- 10 MW grid charge rate per battery wagon in the train (scaled by total N)
local LOCO_FUEL_VALUE = 5e9          -- fuel_value of snowpiercer-battery-energy (5 GJ); loco fuel bar = charge %
local LOCO_FUEL_FLOOR = 25e6         -- 25 MJ safety floor while the train still has energy (> max draw per 15-tick update)
local HUD_NAME = "snowpiercer_battery_hud"
local BATTERY_UPDATE_TICKS = 15      -- 0.25 s update period (fast UPS for 1,000-car trains)
local BATTERY_DT = BATTERY_UPDATE_TICKS / 60.0
local CHARGER_MOVE_DIST_SQ = 2.25    -- re-sync hidden EEI when wagon moves > 1.5 tiles

-- Reference top speed for the battery speed logic and the hover HUD.
-- prototypes/entities.lua sets max_speed = Snowpiercer-speed-coefficient (tiles/tick,
-- i.e. 216 * k km/h) on every Snowpiercer rolling stock, so 100% speed is exactly
-- that coefficient. train.max_forward_speed is NOT used: it is the average of all
-- rolling stock max speeds in the train and drops when slower (e.g. vanilla) stock
-- is coupled. The setting is startup-only, so it is read once and cached.
local mod_reference_max_speed = nil
local function get_mod_reference_max_speed()
  if not mod_reference_max_speed then
    local st = settings.startup and settings.startup["Snowpiercer-speed-coefficient"]
    local k = st and tonumber(st.value) or nil
    if not k or k ~= k or k <= 0 or k == math.huge then
      k = 1.0
    end
    mod_reference_max_speed = k
  end
  return mod_reference_max_speed
end

local function train_speed_percent(train)
  local ref = get_mod_reference_max_speed()
  if not (ref and ref > 0) then ref = 1.0 end
  local spd = math.abs((train and train.speed) or 0)
  return (spd / ref) * 100.0
end

local TWO_PI = math.pi * 2
local refresh_all_huds  -- forward declaration (side-panel HUD refresh, defined below)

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
    charger.electric_buffer_size = 0  -- configured per update: (N x 10 MW / K) scaled intake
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

-- Braking spark viewport culling.
-- Sparks are only spawned for carriages inside the view of a connected player who is
-- actually looking at the world: render_mode "game" or "chart_zoomed_in" (zoomed-in
-- map view still draws the world and particles); players in the "chart" map view are
-- skipped. The camera zoom cannot be read from Lua, so each viewer gets a generous
-- axis-aligned box of +/- SPARK_VIEW_RADIUS tiles around player.position (which
-- follows the camera, including remote view).
local SPARK_VIEW_RADIUS = 140

-- Returns { [surface_index] = { {x=, y=}, ... } } of active viewers, or nil if none.
local function collect_spark_viewers()
  local viewers = nil
  local chart_mode = defines.render_mode.chart
  for _, player in pairs(game.connected_players) do
    if player.render_mode ~= chart_mode then
      local idx = player.surface_index
      local pos = player.position
      viewers = viewers or {}
      local list = viewers[idx]
      if not list then
        list = {}
        viewers[idx] = list
      end
      list[#list + 1] = { x = pos.x, y = pos.y }
    end
  end
  return viewers
end

local function is_in_spark_view(viewers, pos)
  local x, y = pos.x, pos.y
  for i = 1, #viewers do
    local v = viewers[i]
    if math.abs(x - v.x) <= SPARK_VIEW_RADIUS and math.abs(y - v.y) <= SPARK_VIEW_RADIUS then
      return true
    end
  end
  return false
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
-- Connector constant headlight (same oriented light-cone style as the Snowpiercer locomotive)
-- ============================================================
-- "snowpiercer-connector-light-cone" is the locomotive's light-cone picture shifted
-- forward inside its canvas, so the beam starts at the Connector's nose headlight.
local CONNECTOR_NAME = "snowpiercer-connector"
local CONNECTOR_LIGHTS = {
  -- Central roof cyclops headlight beam
  { sprite = "snowpiercer-connector-light-cone", scale = 2.4, intensity = 0.85, minimum_darkness = 0.25, color = { r = 0.85, g = 0.94, b = 1.0 } }
}

local function attach_connector_lights(ent)
  if not (ent and ent.valid and ent.name == CONNECTOR_NAME and ent.unit_number) then return end
  ensure_storage()
  storage.connector_lights = storage.connector_lights or {}
  local un = ent.unit_number
  local existing = storage.connector_lights[un]
  if existing then
    local all_valid = #existing == #CONNECTOR_LIGHTS
    for _, obj in pairs(existing) do
      if not (obj and obj.valid) then all_valid = false end
    end
    if all_valid then return end
    for _, obj in pairs(existing) do
      destroy_render(obj)
    end
  end
  local objs = {}
  for i, def in ipairs(CONNECTOR_LIGHTS) do
    objs[i] = rendering.draw_light({
      sprite = def.sprite,
      target = ent,
      surface = ent.surface,
      oriented = true,
      scale = def.scale,
      intensity = def.intensity,
      minimum_darkness = def.minimum_darkness,
      color = def.color
    })
  end
  storage.connector_lights[un] = objs
end

local function detach_connector_lights(un)
  local lights = storage.connector_lights
  if not (lights and un and lights[un]) then return end
  for _, obj in pairs(lights[un]) do
    destroy_render(obj)
  end
  lights[un] = nil
end

-- Attach lights to every existing connector; drop records of connectors that are gone.
local function refresh_connector_lights()
  ensure_storage()
  storage.connector_lights = storage.connector_lights or {}
  -- Recreate every light so existing saves pick up changes to the light definition.
  for un in pairs(storage.connector_lights) do
    detach_connector_lights(un)
  end
  local seen = {}
  for _, surface in pairs(game.surfaces) do
    for _, ent in pairs(surface.find_entities_filtered({ name = CONNECTOR_NAME })) do
      if ent.valid and ent.unit_number then
        seen[ent.unit_number] = true
        attach_connector_lights(ent)
      end
    end
  end
  for un, objs in pairs(storage.connector_lights) do
    if not seen[un] then
      for _, obj in pairs(objs) do
        destroy_render(obj)
      end
      storage.connector_lights[un] = nil
    end
  end
end

-- ============================================================
-- Lifecycle Events
-- ============================================================
-- The energy cell (perpetual-motion-cell) is no longer craftable: trains run on
-- battery wagons. The recipe stays in the prototypes (disabled + hidden) and the
-- item stays (hidden) so existing saves keep any cells they already have.
local function disable_energy_cell_recipe()
  for _, force in pairs(game.forces) do
    local recipe = force.recipes["perpetual-motion-cell"]
    if recipe and recipe.enabled then
      recipe.enabled = false
    end
  end
end

script.on_init(function()
  rescan_all_trains()
  disable_energy_cell_recipe()
  refresh_connector_lights()
end)
script.on_configuration_changed(function()
  rescan_all_trains()
  disable_energy_cell_recipe()
  refresh_connector_lights()
end)
script.on_event(defines.events.on_force_created, function(event)
  local recipe = event.force and event.force.recipes["perpetual-motion-cell"]
  if recipe and recipe.enabled then
    recipe.enabled = false
  end
end)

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
  if ent.name == CONNECTOR_NAME then
    attach_connector_lights(ent)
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
  elseif ent.name == CONNECTOR_NAME and un then
    detach_connector_lights(un)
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

  -- Collected once per update and shared by all tracked trains
  local spark_viewers = collect_spark_viewers()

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
        -- Only carriages near an active viewer get sparks. entry.last_pos is rebuilt
        -- from the carriages sparked on this update, so a carriage that enters the
        -- view mid-braking has no stale position and falls back to its orientation.
        local viewers = nil
        if spark_viewers then
          local stock = train.front_stock
          if stock and stock.valid then
            viewers = spark_viewers[stock.surface_index]
          end
        end
        if viewers then
          local last_pos = entry.last_pos
          local new_last_pos = {}
          for _, carriage in ipairs(train.carriages) do
            if carriage.valid and SNOW_ENTITIES[carriage.name] then
              local pos = carriage.position
              if is_in_spark_view(viewers, pos) then
                local un = carriage.unit_number
                local lp = un and last_pos[un]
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
                  new_last_pos[un] = { x = pos.x, y = pos.y }
                end
              end
            end
          end
          entry.last_pos = new_last_pos
        elseif next(entry.last_pos) ~= nil then
          -- No viewer on this surface: skip the carriage loop entirely
          entry.last_pos = {}
        end
      elseif next(entry.last_pos) ~= nil then
        -- Not braking: last_pos is only tracked while braking, so cruising never
        -- iterates the carriages just to keep positions fresh
        entry.last_pos = {}
      end
      entry.last_speed = spd
    end
  end
end)

-- Grid intake is linear per tick: every connected charger buffer holds at most ONE
-- tick of energy, (N x 10 MW / K) / 60 J, so the electric network sees a steady
-- N x 10 MW draw on every tick instead of a 15-tick lump drawn in a single tick.
-- Each tick the energy the grid actually delivered into the buffer is moved into the
-- wagon record (so brownouts only credit what was really supplied) and the buffer is
-- cleared, ready to be refilled by at most one tick's worth on the next tick.
local function set_charger_intake(ch, buf)
  if ch.power_usage ~= 0 then
    ch.power_usage = 0
  end
  if ch.electric_buffer_size ~= buf then
    ch.electric_buffer_size = buf
  end
end

script.on_event(defines.events.on_tick, function()
  local tracked = storage.snowpiercer_trains
  local wagons_store = storage.battery_wagons
  if not (tracked and wagons_store) then return end

  for _, entry in pairs(tracked) do
    local bat_wagons = entry.bat_wagons
    local n = bat_wagons and #bat_wagons or 0
    if n > 0 then
      local total = 0
      local chargers = {}
      local is_conn = {}
      local k = 0
      for i = 1, n do
        local w = bat_wagons[i]
        local rec = w.valid and wagons_store[w.unit_number] or nil
        local ch = rec and rec.charger
        if ch and ch.valid then
          chargers[i] = ch
          total = total + (rec.energy or 0)
          if ch.is_connected_to_electric_network() then
            is_conn[i] = true
            k = k + 1
          end
        elseif rec then
          total = total + (rec.energy or 0)
        end
      end

      local room = n * WAGON_CAPACITY - total

      -- Move energy actually delivered by the grid since the previous tick
      for i = 1, n do
        local ch = chargers[i]
        if ch then
          local got = ch.energy
          if got > 0 then
            ch.energy = 0
            if room > 0 then
              local take = math.min(got, room)
              local rec = wagons_store[bat_wagons[i].unit_number]
              rec.energy = (rec.energy or 0) + take
              room = room - take
              entry.grid_charged_acc = (entry.grid_charged_acc or 0) + take
            end
          end
        end
      end

      local per_tick = 0
      if k > 0 and room > 0 then
        per_tick = (n * GRID_CHARGE_W_PER_WAGON) / k / 60.0
      end
      for i = 1, n do
        local ch = chargers[i]
        if ch then
          if is_conn[i] and per_tick > 0 then
            -- Never request more than the remaining free capacity (split over K chargers)
            set_charger_intake(ch, math.min(per_tick, room / k))
          else
            -- Disconnected charger, or train battery pool is full: draw 0 W
            set_charger_intake(ch, 0)
          end
        end
      end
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
        -- The train's total grid intake scales with ALL N battery wagons in the train
        -- (N x 10 MW), no matter how many of them (K >= 1) are inside a supply area.
        -- Each of the K connected chargers is therefore allowed to draw (N x 10 MW) / K.
        local grid_charged = entry.grid_charged_acc or 0
        entry.grid_charged_acc = 0
        local num_connected = 0
        local connected = {}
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
            -- Energy drawn from the grid is moved into the wagon records every tick
            -- (see the per-tick linear grid intake handler above).
            local is_conn = ch.is_connected_to_electric_network()
            connected[i] = is_conn
            if is_conn then
              num_connected = num_connected + 1
            end
          else
            connected[i] = false
          end
        end

        -- Configure intake for the next interval
        local missing_energy = total_capacity - total_energy
        local per_charger_power = 0
        if num_connected > 0 and missing_energy > 0 and num_bat > 0 then
          per_charger_power = (num_bat * GRID_CHARGE_W_PER_WAGON) / num_connected
        end
        for i = 1, #bat_records do
          local ch = bat_records[i].charger
          if ch and ch.valid then
            if per_charger_power > 0 and connected[i] then
              -- One tick of intake per charger: (N x 10 MW / K) / 60 J, limited by the
              -- free capacity. The per-tick handler refills/collects this every tick.
              local buf = math.min(missing_energy / num_connected, per_charger_power / 60.0)
              set_charger_intake(ch, buf)
            else
              -- Disconnected charger, or train battery pool is full: draw 0 W
              set_charger_intake(ch, 0)
            end
          end
        end

        -- 4) Speed-based charge / discharge mechanic (configurable in mod settings)
        local is_overspeed = false
        local speed_mode = "disabled"
        local speed_pct_hud = train_speed_percent(train)
        if speed_mode_enabled and num_bat > 0 then
          local speed_pct = speed_pct_hud

          if speed_pct >= min_pct and speed_pct <= max_pct then
            -- Cruise charging band (default 40% - 80%): batteries charge
            speed_mode = "cruise"
            if cruise_charge_mw > 0 and total_energy < total_capacity then
              local gain = num_bat * cruise_charge_mw * 1e6 * BATTERY_DT
              total_energy = math.min(total_capacity, total_energy + gain)
            end
          elseif speed_pct < min_pct then
            -- Stopped or below min band (< 40%): batteries discharge
            speed_mode = (math.abs(train.speed) <= STOP_SPEED) and "standstill" or "low-speed"
            if standstill_drain_mw > 0 and total_energy > 0 then
              local loss = num_bat * standstill_drain_mw * 1e6 * BATTERY_DT
              total_energy = math.max(0, total_energy - loss)
            end
          else
            -- Above max band (> 80%): discharge scales proportionally with overspeed
            is_overspeed = true
            speed_mode = "overspeed"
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

        -- 6) Power both Snowpierser and BigElice locomotives from the train's pooled battery.
        -- remaining_burning_fuel is synced to the train's charge ratio x fuel value so the
        -- native locomotive fuel bar shows the real battery charge %. Consumption between
        -- updates was already measured in step 2 (before this re-sync).
        local charge_ratio = (total_capacity > 0) and (total_energy / total_capacity) or 0
        if num_locos > 0 then
          if num_bat > 0 and total_energy > 0 then
            local fuel_level = charge_ratio * LOCO_FUEL_VALUE
            if fuel_level < LOCO_FUEL_FLOOR then
              fuel_level = LOCO_FUEL_FLOOR
            end
            for i = 1, num_locos do
              local loco = locos[i]
              local burner = loco.burner
              if burner then
                if not burner.currently_burning or burner.currently_burning.name ~= BATTERY_FUEL_NAME then
                  burner.currently_burning = BATTERY_FUEL_NAME
                end
                burner.remaining_burning_fuel = fuel_level
                loco_fuel_map[loco.unit_number] = fuel_level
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

        -- 7) Store live stats for the side-panel battery indicator
        entry.stats = {
          energy = total_energy,
          capacity = total_capacity,
          ratio = charge_ratio,
          num_bat = num_bat,
          num_connected = num_connected,
          grid_power = grid_charged / BATTERY_DT,
          net_power = (total_energy - energy_before) / BATTERY_DT,
          speed_pct = speed_pct_hud,
          speed_mode = speed_mode
        }
      end
    end
  end
  refresh_all_huds()
end)

-- ============================================================
-- 3. Side-panel battery indicator when hovering over a train
-- ============================================================
local function format_energy(joules)
  if joules < 1e9 then
    return string.format("%.1f", joules / 1e6), { "snowpiercer-hud.unit-mj" }
  end
  return string.format("%.1f", joules / 1e9), { "snowpiercer-hud.unit-gj" }
end

local function format_signed_mw(watts)
  local mw = watts / 1e6
  if math.abs(mw) < 0.05 then
    return "0.0"
  end
  return string.format("%+.1f", mw)
end

-- Returns the train if the entity is a carriage of a train that has a
-- Snowpiercer / Big Alice locomotive or a battery wagon.
local function get_relevant_train(entity)
  if not (entity and entity.valid) then return nil end
  local ok, train = pcall(function() return entity.train end)
  if not ok or not (train and train.valid) then return nil end
  for _, c in ipairs(train.carriages) do
    if c.valid and (ELECTRIC_LOCOS[c.name] or c.name == BATTERY_WAGON_NAME) then
      return train
    end
  end
  return nil
end

local function find_train_entry(train)
  local tracked = storage.snowpiercer_trains
  if not tracked then return nil end
  local entry = tracked[train.id]
  if entry and entry.train == train then return entry end
  -- Train ids can change after coupling; fall back to matching the LuaTrain object
  for _, e in pairs(tracked) do
    if e.train == train then return e end
  end
  return nil
end

local function destroy_hud(player)
  local frame = player.gui.left[HUD_NAME]
  if frame and frame.valid then
    frame.destroy()
  end
end

local function build_hud(player)
  local left = player.gui.left
  local frame = left[HUD_NAME]
  if frame and frame.valid then
    return frame
  end
  frame = left.add({ type = "frame", name = HUD_NAME, direction = "vertical", caption = { "snowpiercer-hud.title" } })
  frame.style.minimal_width = 280

  local inner = frame.add({ type = "frame", name = "inner", direction = "vertical", style = "inside_shallow_frame_with_padding" })
  inner.style.horizontally_stretchable = true

  local header = inner.add({ type = "flow", name = "energy_header", direction = "horizontal" })
  header.style.horizontally_stretchable = true
  local title = header.add({ type = "label", name = "energy_title", caption = { "snowpiercer-hud.total-energy" }, style = "caption_label" })
  local spacer = header.add({ type = "empty-widget", name = "spacer" })
  spacer.style.horizontally_stretchable = true
  local value = header.add({ type = "label", name = "energy_value", caption = "" })
  value.style.font = "default-bold"

  local bar = inner.add({ type = "progressbar", name = "charge_bar", value = 0 })
  bar.style.horizontally_stretchable = true
  bar.style.top_margin = 4
  bar.style.bottom_margin = 6

  local tbl = inner.add({ type = "table", name = "stats", column_count = 2 })
  tbl.style.horizontal_spacing = 12
  tbl.style.vertical_spacing = 2
  local rows = {
    { "wagons", "snowpiercer-hud.battery-wagons" },
    { "grid_rate", "snowpiercer-hud.max-grid-rate" },
    { "balance", "snowpiercer-hud.power-balance" },
    { "grid_input", "snowpiercer-hud.grid-input" },
    { "mode", "snowpiercer-hud.speed-mode" },
    { "speed", "snowpiercer-hud.speed" }
  }
  for _, row in ipairs(rows) do
    local l = tbl.add({ type = "label", name = row[1] .. "_label", caption = { row[2] } })
    l.style.font_color = { r = 0.8, g = 0.8, b = 0.8 }
    tbl.add({ type = "label", name = row[1] .. "_value", caption = "" })
  end
  return frame
end

local MODE_KEYS = {
  ["standstill"] = "snowpiercer-hud.mode-standstill",
  ["low-speed"] = "snowpiercer-hud.mode-low-speed",
  ["cruise"] = "snowpiercer-hud.mode-cruise",
  ["overspeed"] = "snowpiercer-hud.mode-overspeed",
  ["disabled"] = "snowpiercer-hud.mode-disabled"
}

local function compute_stats_fallback(train)
  -- Used before the first battery update of a newly created train
  local n, energy = 0, 0
  ensure_storage()
  for _, c in ipairs(train.carriages) do
    if c.valid and c.name == BATTERY_WAGON_NAME then
      n = n + 1
      local rec = c.unit_number and storage.battery_wagons[c.unit_number]
      if rec then energy = energy + (rec.energy or 0) end
    end
  end
  local cap = n * WAGON_CAPACITY
  return {
    energy = energy,
    capacity = cap,
    ratio = (cap > 0) and (energy / cap) or 0,
    num_bat = n,
    num_connected = 0,
    grid_power = 0,
    net_power = 0,
    speed_pct = train_speed_percent(train),
    speed_mode = "disabled"
  }
end

local function update_player_hud(player)
  if not (player and player.valid) then return end
  local selected = player.selected
  local train = get_relevant_train(selected)
  if not train then
    destroy_hud(player)
    return
  end

  local entry = find_train_entry(train)
  local st = (entry and entry.stats) or compute_stats_fallback(train)

  local frame = build_hud(player)
  local inner = frame.inner
  local ratio = math.max(0, math.min(1, st.ratio or 0))

  local e_val, e_unit = format_energy(st.energy or 0)
  local c_val, c_unit = format_energy(st.capacity or 0)
  inner.energy_header.energy_value.caption = {
    "snowpiercer-hud.energy-value",
    e_val, e_unit, c_val, c_unit, string.format("%d", math.floor(ratio * 100 + 0.5))
  }
  inner.charge_bar.value = ratio

  local tbl = inner.stats
  local n = st.num_bat or 0
  tbl.wagons_value.caption = { "snowpiercer-hud.wagons-value", tostring(n), tostring(st.num_connected or 0) }
  tbl.grid_rate_value.caption = { "snowpiercer-hud.mw-value", string.format("%.1f", n * GRID_CHARGE_W_PER_WAGON / 1e6) }

  local net = st.net_power or 0
  tbl.balance_value.caption = { "snowpiercer-hud.mw-value", format_signed_mw(net) }
  if net > 1e3 then
    tbl.balance_value.style.font_color = { r = 0.3, g = 0.95, b = 0.55 }
  elseif net < -1e3 then
    tbl.balance_value.style.font_color = { r = 0.98, g = 0.6, b = 0.25 }
  else
    tbl.balance_value.style.font_color = { r = 1, g = 1, b = 1 }
  end

  tbl.grid_input_value.caption = { "snowpiercer-hud.mw-value", string.format("%.1f", (st.grid_power or 0) / 1e6) }
  tbl.mode_value.caption = { MODE_KEYS[st.speed_mode or "disabled"] or MODE_KEYS["disabled"] }
  tbl.speed_value.caption = { "snowpiercer-hud.percent-value", string.format("%.0f", st.speed_pct or 0) }
end

refresh_all_huds = function()
  for _, player in pairs(game.players) do
    if player.connected and player.selected then
      update_player_hud(player)
    elseif player.gui.left[HUD_NAME] then
      destroy_hud(player)
    end
  end
end

script.on_event(defines.events.on_selected_entity_changed, function(event)
  local player = game.get_player(event.player_index)
  if player then
    update_player_hud(player)
  end
end)

script.on_event(defines.events.on_player_left_game, function(event)
  local player = game.get_player(event.player_index)
  if player then destroy_hud(player) end
end)
