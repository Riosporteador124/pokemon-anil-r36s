# An actual pause menu uses one frozen background instead of continuing to
# simulate and draw all connected maps beneath its opaque interface.
module AnilPauseSnapshot
  def call_menu
    viewports = [0, 1, 3].map { |i| Spriteset_Map.class_variable_get("@@viewport#{i}") }.uniq
    visibility = viewports.map(&:visible)
    snapshot = Graphics.snap_to_bitmap
    viewport = Viewport.new(0, 0, Graphics.width, Graphics.height); viewport.z = 1000
    sprite = Sprite.new(viewport); sprite.bitmap = snapshot
    viewports.each { |v| v.visible = false }
    @anil_pause_frozen = true
    super
  ensure
    @anil_pause_frozen = false
    viewports&.each_with_index { |v, i| v.visible = visibility[i] unless v.disposed? }
    sprite&.dispose; snapshot&.dispose; viewport&.dispose
    Graphics.frame_reset
  end
  def miniupdate
    return if @anil_pause_frozen
    super
  end
end
Scene_Map.prepend(AnilPauseSnapshot)
STDOUT.puts('[anil/menu] paused background snapshot; world restored on close')
