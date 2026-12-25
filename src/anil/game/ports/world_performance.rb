# Keep these caches outside Game_Map/Game_Event so saves contain no performance state.
module AnilTerrainCache
  @maps = {}
  def self.fetch(map, x, y, bridge)
    data = map.data; terrain = map.terrain_tags
    revision = data.instance_variable_get(:@anil_revision)
    terrain_revision = terrain.instance_variable_get(:@anil_revision)
    global_bridge = $PokemonGlobal&.bridge
    entry = @maps[map]
    if !entry || !entry[0].equal?(data) || !entry[1].equal?(terrain) ||
       entry[2] != revision || entry[3] != terrain_revision || entry[4] != global_bridge
      @maps.shift if !entry && @maps.length >= 4
      entry = @maps[map] = [data, terrain, revision, terrain_revision, global_bridge, {}]
    end
    key = ((y * map.width + x) * 2) + (bridge ? 1 : 0)
    cache = entry[5]
    return cache[key] if cache.key?(key)
    value = yield
    cache.clear if cache.length >= 1024
    cache[key] = value
  end
end
module AnilCachedTerrain
  def terrain_tag(x, y, count_bridge = false)
    return super unless x.is_a?(Integer) && y.is_a?(Integer) && valid?(x, y)
    AnilTerrainCache.fetch(self, x, y, count_bridge) { super }
  end
end
Game_Map.prepend(AnilCachedTerrain) unless Game_Map.ancestors.include?(AnilCachedTerrain)

# Grass masking can change without the sprite file changing. Reuse the
# original character bitmap and two depth masks rather than reloading it.
module AnilBushMasks
  def refresh_graphic
    same_graphic = @tile_id == @character.tile_id &&
                   @character_name == @character.character_name &&
                   @character_hue == @character.character_hue
    if same_graphic && @charbitmap && @oldbushdepth != @character.bush_depth
      @anil_bush_masks ||= {}
      if @bushbitmap
        @anil_bush_masks.shift[1].dispose if @anil_bush_masks.length >= 2
        @anil_bush_masks[@oldbushdepth] = @bushbitmap
      end
      @oldbushdepth = @character.bush_depth
      @bushbitmap = @anil_bush_masks.delete(@oldbushdepth)
      return
    end
    unless same_graphic
      @anil_bush_masks&.each_value(&:dispose)
      @anil_bush_masks&.clear
    end
    super
  end
  def dispose
    @anil_bush_masks&.each_value(&:dispose)
    @anil_bush_masks&.clear
    super
  end
end
Sprite_Character.prepend(AnilBushMasks) unless Sprite_Character.ancestors.include?(AnilBushMasks)

# The game configuration tries automatic spawning once per rendered
# frame (AUTO_SPAWN_SPEED=1). Preserve step-triggered encounters, species,
# probabilities and existing Pokemon; schedule only automatic checks at 4 Hz.
module AnilAutomaticSpawns
  @last = nil; @map_id = nil
  def self.tick
    return unless $player && $PokemonGlobal && $game_temp && $game_map
    return if $game_temp.in_battle || $game_temp.in_menu || $game_temp.message_window_showing || $game_temp.player_transferring
    return unless $PokemonSystem.salvajes_visibles_en_ow == 0
    repel = $PokemonGlobal.repel > 0 || $PokemonGlobal&.infRepel == true
    return if repel
    now = System.real_uptime
    return if @map_id == $game_map.map_id && @last && now - @last < 0.25
    @last = now; @map_id = $game_map.map_id
    pbSpawnOnStepTaken(repel) unless pbBattleOrSpawnOnStepTaken(repel)
  end
end
if defined?(VisibleEncounterSettings::AUTO_SPAWN_SPEED) && defined?(Game_PokeEvent)
  EventHandlers.add(:on_frame_update, :automatic_spawning, proc { AnilAutomaticSpawns.tick })
  STDOUT.puts('[anil/world] automatic spawn checks: 4 Hz real time; step encounters preserved')
end
STDOUT.puts('[anil/world] terrain cache and reused grass masks; no performance cache in saves')

module AnilTrainerIndex
  @version ||= 0
  def self.changed; @version += 1; end
  def self.events(map)
    if !@map.equal?(map) || !@events.equal?(map.events) ||
       @count != map.events.length || @indexed_version != @version
      @map = map; @events = map.events; @count = @events.length
      @indexed_version = @version
      @trainers = @events.each_value.select { |event| event.name.match?(/^Trainer\((\d+)\)$/) }
    end
    @trainers
  end
end
module AnilTrainerRefresh
  def refresh(*args)
    result = super
    AnilTrainerIndex.changed
    result
  end
end
module AnilTrainerBars
  def update_trainer_bars
    return super unless $game_map && $game_player
    closest = RANGE_BARS_TRAINER + 1
    px, py = $game_player.x, $game_player.y
    AnilTrainerIndex.events($game_map).each do |event|
      next unless event.isOff?(TrainerSensor::SELF_SWITCH)
      length = event.name[8...9].to_i + 1 # Preserve the author's exact range.
      x, y = event.x, event.y
      case event.direction
      when 8
        distance = (px - x).abs + (py < y - length ? y - length - py : py > y ? py - y : 0)
      when 2
        distance = (px - x).abs + (py < y ? y - py : py > y + length ? py - y - length : 0)
      when 6
        distance = (py - y).abs + (px < x ? x - px : px > x + length ? px - x - length : 0)
      when 4
        distance = (py - y).abs + (px < x - length ? x - length - px : px > x ? px - x : 0)
      else
        next
      end
      closest = distance if distance < closest
    end
    if closest == RANGE_BARS_TRAINER + 1
      TrainerSensor.hide if TrainerSensor.triggered?
    else
      TrainerSensor.show(closest)
    end
  end
end
if defined?(TrainerSensor)
  Game_Event.prepend(AnilTrainerRefresh) unless Game_Event.ancestors.include?(AnilTrainerRefresh)
  Object.prepend(AnilTrainerBars) unless Object.ancestors.include?(AnilTrainerBars)
  Kernel.singleton_class.prepend(AnilTrainerBars) unless Kernel.singleton_class.ancestors.include?(AnilTrainerBars)
  STDOUT.puts('[anil/trainers] indexed trainers; exact nearest segment calculation')
end

# Index Auto-Weather plugin events ONCE per map instead of running a regex on
# every event of $game_map inside every connected map's Game_Map#update (400+
# Onigmo regexes/frame in large cities!). Exact behavior preserved 100%.
if Game_Map.method_defined?(:weather_update)
  module AnilWeatherIndex
    @map = nil; @events = nil; @count = -1; @list = []
    def self.entries(map)
      evs = map.events
      if !@map.equal?(map) || !@events.equal?(evs) || @count != evs.length
        @map = map; @events = evs; @count = evs.length
        @list = []
        evs.each_value do |event|
          m = event.name.match(/(\w+)\((\d+),(\d+),(\w+)\)/)
          next unless m
          @list << [event, m[1].to_sym, m[2].to_i, m[3].to_i, m[4].downcase.to_sym]
        end
      end
      @list
    end
    def self.tick
      return unless $game_map && $game_player && $game_screen
      list = entries($game_map)
      return if list.empty?
      px = $game_player.x; py = $game_player.y; pdir = $game_player.direction
      list.each do |entry|
        event, weather_type, start_distance, end_distance, direction = entry
        case direction
        when :up
          distance = event.y - py
          in_range = (px == event.x && distance >= 0 && distance <= start_distance)
          out_of_range = (px == event.x && (distance.abs == end_distance || distance.abs == end_distance + 1) && pdir == 8)
        when :left
          distance = event.x - px
          in_range = (py == event.y && distance >= 0 && distance <= start_distance)
          out_of_range = (py == event.y && (distance.abs == end_distance || distance.abs == end_distance + 1) && pdir == 4)
        when :right
          distance = px - event.x
          in_range = (py == event.y && distance >= 0 && distance <= start_distance)
          out_of_range = (py == event.y && (distance.abs == end_distance || distance.abs == end_distance + 1) && pdir == 6)
        when :down
          distance = py - event.y
          in_range = (px == event.x && distance >= 0 && distance <= start_distance)
          out_of_range = (px == event.x && (distance.abs == end_distance || distance.abs == end_distance + 1) && pdir == 2)
        else
          next
        end
        if in_range
          if $game_screen.weather_type != weather_type
            $old_weather = [$game_screen.weather_type, $game_screen.weather_max, $game_screen.weather_type == :None ? 0 : 100]
            $game_screen.weather(weather_type, 1, 0)
          end
        elsif out_of_range
          $game_screen.weather($old_weather[0], $old_weather[1], 1) if $old_weather
          $old_weather = nil
        end
      end
    end
  end
  module AnilFastAutoWeather
    def update
      PortCullState.update_bounds(self) if defined?(PortCullState)
      weather_update
      AnilWeatherIndex.tick if equal?($game_map)
    end
  end
  Game_Map.prepend(AnilFastAutoWeather) unless Game_Map.ancestors.include?(AnilFastAutoWeather)
  STDOUT.puts('[anil/weather] indexed Auto-Weather events; zero per-frame regex scans')
end

# Cache Lens of Truth (#EOT) event check once per event (external identity hash,
# zero extra ivars in saves) instead of running /#EOT/ regex on all events every frame.
if Game_Event.method_defined?(:_update_lens)
  module AnilLensIndex
    @cache = {}.compare_by_identity
    def self.has_eot?(ev)
      val = @cache[ev]
      return val unless val.nil?
      @cache.clear if @cache.length >= 1024
      raw = ev.instance_variable_get(:@event)
      name = raw && raw.name
      @cache[ev] = !!(name && name.include?('#EOT'))
    end
  end
  module AnilFastLensUpdate
    def update
      return _update_lens unless AnilLensIndex.has_eot?(self)
      super
    end
  end
  Game_Event.prepend(AnilFastLensUpdate) unless Game_Event.ancestors.include?(AnilFastLensUpdate)
  STDOUT.puts('[anil/lens] cached #EOT checks; zero per-frame regex scans')
end
