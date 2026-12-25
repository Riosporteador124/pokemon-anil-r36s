# Console integration. Preserve the game's logical viewport and original data.
$stdout.sync = true
$stderr.sync = true
STDOUT.puts("[anil] Ruby #{RUBY_VERSION}; mkxp-z #{defined?(System::VERSION) ? System::VERSION : 'unknown'}")

module AnilConsoleWindow
  def pbSetResizeFactor(_factor)
    unless $ResizeInitialized
      Graphics.resize_screen(Settings::SCREEN_WIDTH, Settings::SCREEN_HEIGHT)
      $ResizeInitialized = true
    end
    Graphics.fullscreen = true unless Graphics.fullscreen
  end
  def pbEnterText(*args)
    return super unless $PokemonSystem
    previous = $PokemonSystem.textinput
    $PokemonSystem.textinput = 1 # This game's actual cursor branch is value 1.
    super
  ensure
    $PokemonSystem.textinput = previous if $PokemonSystem && !previous.nil?
  end
end

# SSH tests use a sparse counter; the reference engine prints its FPS every
# frame, so its printFPS setting stays off during normal play and diagnostics.
if ENV['ANIL_DIAGNOSTIC'] == '1'
  module AnilWorkProfile
    @samples = {}
    def self.record(label, elapsed)
      row = (@samples[label] ||= [0.0, 0])
      row[0] += elapsed
      row[1] += 1
    end
    def self.report
      summary = @samples.map { |label, row| "#{label}=#{format('%.2f', row[0] * 1000 / row[1])}ms/#{row[1]}" }.join(' ')
      STDOUT.puts("[anil/work] #{summary}")
      @samples.clear
    end
    def self.install
      { Scene_Map => 'scene', TilemapRenderer => 'tiles', Game_Map => 'map', Spriteset_Map => 'sprites', Window_AdvancedTextPokemon => 'text' }.each do |klass, label|
        wrapper = Module.new do
          define_method(:update) do |*args|
            started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
            result = super(*args)
            AnilWorkProfile.record(label, Process.clock_gettime(Process::CLOCK_MONOTONIC) - started)
            result
          end
        end
        klass.prepend(wrapper)
      end
      text_refresh = Module.new do
        def refresh
          started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
          result = super
          AnilWorkProfile.record('text_refresh', Process.clock_gettime(Process::CLOCK_MONOTONIC) - started)
          result
        end
      end
      Window_AdvancedTextPokemon.prepend(text_refresh)
    end
  end
  module AnilMetrics
    @last_time = nil
    @frames = 0
    @total = 0
    def self.tick
      @frames += 1
      @total += 1
      now = System.unscaled_uptime
      @last_time ||= now
      if now - @last_time >= 5.0
        elapsed = now - @last_time
        map_id = defined?($game_map) && $game_map ? $game_map.map_id : nil
        scene = defined?($scene) && $scene ? $scene.class.name : 'startup'
        STDOUT.puts(format('[anil/updates] total=%d updates_per_second=%.2f interval=%.2f scene=%s map=%s', @total, @frames / elapsed, elapsed, scene, map_id))
        if defined?($game_player) && $game_player && scene == 'Scene_Map'
          STDOUT.puts("[anil/input] dir=#{Input.dir4} player=#{$game_player.x},#{$game_player.y} forcing=#{$game_player.move_route_forcing} interpreter=#{pbMapInterpreterRunning?} turbo=#{$GameSpeed}")
        end
        AnilWorkProfile.report
        STDOUT.puts("[anil/glyphs] hits,misses,resident=#{AnilGlyphs.counts.join(',')}") if defined?(AnilGlyphs)
        AnilTextDiagnostic.report if defined?(AnilTextDiagnostic)
        @last_time = now
        @frames = 0
      end
      if @total % 20 == 0 && File.exist?('ports/capture.req')
        File.delete('ports/capture.req')
        bitmap = Graphics.snap_to_bitmap
        bitmap.to_file('ports/capture.png')
        bitmap.dispose
        STDOUT.puts("[anil/capture] frame=#{@total}")
      end
    end
  end
  module AnilMeasuredGraphics
    def update
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      result = super
      AnilWorkProfile.record('render', Process.clock_gettime(Process::CLOCK_MONOTONIC) - started)
      AnilMetrics.tick
      result
    end
  end
  def AnilMetrics.install
    return if @installed
    @installed = true
    Graphics.singleton_class.prepend(AnilMeasuredGraphics)
    AnilWorkProfile.install if ENV['ANIL_PROFILE'] == '1'
    STDOUT.puts('[anil/metrics] sparse counter installed after all plugins')
  end
end

at_exit do
  if $! && !$!.is_a?(SystemExit)
    STDERR.puts("[anil/error] #{$!.class}: #{$!.message}")
    STDERR.puts($!.backtrace)
  end
end
