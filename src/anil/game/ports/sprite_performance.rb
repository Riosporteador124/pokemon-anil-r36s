# Keep game events running. Skip sprite, shadow, and empty footstep work for
# culled off-screen events immediately before recomputing screen coordinates.
module AnilVisibleShadows
  def update
    return super if disposed? || !$scene.is_a?(Scene_Map) || @event.jumping?
    unless @rsprite.bitmap && @rsprite.visible && @event.shows_shadow?
      @sprite.visible = false if @sprite && @sprite.visible
      return
    end
    width = @rsprite.src_rect.width * @rsprite.zoom_x
    height = @rsprite.src_rect.height * @rsprite.zoom_y
    x = @event.screen_x
    y = @event.screen_y
    if x + width < -128 || x - width > Graphics.width + 128 ||
       y + height < -128 || y - height > Graphics.height + 128
      @sprite.visible = false if @sprite && @sprite.visible
      return
    end
    super
  end
end
Sprite_OWShadow.prepend(AnilVisibleShadows) unless Sprite_OWShadow.ancestors.include?(AnilVisibleShadows)

module AnilFootstepTracker
  @active = {}.compare_by_identity
  def self.register(sp)
    @active[sp] = true
  end
  def self.unregister(sp)
    @active.delete(sp)
  end
  def self.update_events
    return if @active.empty?
    @active.keys.each do |sp|
      if sp.disposed?
        @active.delete(sp)
      else
        sp.update_footsteps
      end
    end
  end
end

if Sprite_Character.method_defined?(:update_footsteps)
  module AnilFastFootsteps
    def update_footsteps
      if !@steps || @steps.empty?
        AnilFootstepTracker.unregister(self)
        return
      end
      super
      AnilFootstepTracker.unregister(self) if !@steps || @steps.empty?
    end
    def dispose
      AnilFootstepTracker.unregister(self)
      super
    end
  end
  Sprite_Character.prepend(AnilFastFootsteps) unless Sprite_Character.ancestors.include?(AnilFastFootsteps)
end

if Spriteset_Map.method_defined?(:footsteps_update)
  module AnilFastSpritesetFootsteps
    def update
      # Calls chain prior to Footsteps' redundant 113-sprite scan, updates only
      # sprites with active footsteps, and preserves Panorama_Mover scroll.
      footsteps_update
      AnilFootstepTracker.update_events
      if defined?(Panorama_Mover) && @panorama && $game_map.respond_to?(:panorama_ox)
        @panorama.ox += $game_map.panorama_ox
        @panorama.oy += $game_map.panorama_oy
      end
    end
  end
  Spriteset_Map.prepend(AnilFastSpritesetFootsteps) unless Spriteset_Map.ancestors.include?(AnilFastSpritesetFootsteps)
end

module AnilVisibleCharacters
  def anil_hide_graphics
    self.visible = false if self.visible
    if @ow_shadow
      shadow = @ow_shadow.instance_variable_get(:@sprite)
      shadow.visible = false if shadow && !shadow.disposed? && shadow.visible
    end
    @reflection.visible = false if @reflection && @reflection.visible
  end

  def update(*args)
    ch = @character
    if ch.is_a?(Game_Event)
      # Ultra-fast exit for culled off-screen events (zero method dispatch!)
      unless ch.to_update
        unless @anil_culled_hidden
          anil_hide_graphics
          @anil_culled_hidden = true
        end
        return
      end
      @anil_culled_hidden = false
      # Blank event pages still run normally in Game_Map. They have no pixels.
      if ch.tile_id == 0 && ch.character_name.empty? &&
         @character_name == '' && !@charbitmap && ch.animation_id == 0
        anil_hide_graphics
        return
      end
      # Dynamic cast shadows can extend beyond their source; retain their path.
      if @charbitmap && (!@ombrelist || @ombrelist.empty?) && ch.animation_id == 0
        x = ch.screen_x
        y = ch.screen_y
        x = (x - Graphics.width / 2) * TilemapRenderer::ZOOM_X + Graphics.width / 2 if TilemapRenderer::ZOOM_X != 1
        y = (y - Graphics.height / 2) * TilemapRenderer::ZOOM_Y + Graphics.height / 2 if TilemapRenderer::ZOOM_Y != 1
        margin = @reflection ? 256 : 96
        width = (@cw || 0) * TilemapRenderer::ZOOM_X
        height = (@ch || 0) * TilemapRenderer::ZOOM_Y
        if x + width < -margin || x - width > Graphics.width + margin ||
           y + height < -margin || y - height > Graphics.height + margin
          anil_hide_graphics
          return
        end
      end
    end
    res = super
    AnilFootstepTracker.register(self) if @steps && !@steps.empty?
    res
  end
end
Sprite_Character.prepend(AnilVisibleCharacters) unless Sprite_Character.ancestors.include?(AnilVisibleCharacters)
STDOUT.puts('[anil/sprites] zero-dispatch culled events + active-only footsteps; event logic retained')
