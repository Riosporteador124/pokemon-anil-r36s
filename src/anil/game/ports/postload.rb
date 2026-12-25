load 'ports/resource_lookup.rb'
module AnilNormalSpeed
  def update
    $CanToggle = false; $GameSpeed = 0
    super
  end
end
module AnilNormalClock
  def uptime; unscaled_uptime; end
end
module AnilResponsivePlayer
  def update_command_new
    previous_direction = @lastdir
    result = super
    @lastdirframe -= 0.05 if @lastdir != previous_direction && @lastdir.to_i > 0
    result
  end
end
module AnilPluginStartup
  def runPlugins(*args)
    result = super
    Object.prepend(AnilConsoleWindow) unless Object.ancestors.include?(AnilConsoleWindow)
    Input.singleton_class.prepend(AnilNormalSpeed) unless Input.singleton_class.ancestors.include?(AnilNormalSpeed)
    System.singleton_class.prepend(AnilNormalClock) unless System.singleton_class.ancestors.include?(AnilNormalClock)
    Game_Player.prepend(AnilResponsivePlayer) unless Game_Player.ancestors.include?(AnilResponsivePlayer)
    $GameSpeed = 0; $CanToggle = false; $SpeedDiference = 0; $buttonframes = 150
    MenuHandlers.remove(:options_menu,:turbo)
    # The Windows updater cannot replace the Linux runtime; hide its actions.
    if defined?(PokeUpdater)
      [:check_for_updates,:validate_game_version_and_update].each do |name|
        PokeUpdater.singleton_class.send(:undef_method,name) if PokeUpdater.respond_to?(name)
      end
    end
    $DiscordRPC = nil
    load 'ports/tile_updates.rb'
    load 'ports/ground_cpu.rb'
    load 'ports/ground_banks.rb' if File.file?('ports/tile-banks/index.json')
    load 'ports/ground_cache.rb'
    load 'ports/text_runs.rb'
    load 'ports/ui_performance.rb'
    load 'ports/pause_snapshot.rb'
    load 'ports/options_cache.rb'
    load 'ports/fps_hud.rb'
    load 'ports/frame_opt.rb'
    load 'ports/live_patch.rb'
    load 'ports/hotreload.rb' if ENV['ANIL_HOTRELOAD'] == '1'
    AnilMetrics.install if ENV['ANIL_DIAGNOSTIC'] == '1'
    STDOUT.puts('[anil/console] fullscreen 4:3; native timing; ground/text/options caches; visible FPS')
    result
  end
end
PluginManager.singleton_class.prepend(AnilPluginStartup)
