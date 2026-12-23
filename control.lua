script.on_event(defines.events.on_player_mined_entity, function(event)
  local player = game.get_player(event.player_index)
  if player and player.valid then
    player.insert({ name = "perpetual-motion-cell", count = 1 })
  end
end, {
  { filter = "name", name = "Snowpierser" },
  { filter = "name", name = "BigElice" }
})
