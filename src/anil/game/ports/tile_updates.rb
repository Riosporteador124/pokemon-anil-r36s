# Track edits so the fast path also respects event scripts changing map tiles.
module AnilTableRevision
  def []=(*args)
    @anil_revision = (@anil_revision || 0) + 1
    super
  end
  def resize(*args)
    @anil_revision = (@anil_revision || 0) + 1
    super
  end
end
Table.prepend(AnilTableRevision)

# Eliminate per-tile Rect.new allocations, redundant empty-slot resets, and
# store cached src_rect coordinates on TileSprite for zero-C++-call reads.
module AnilFastTileSprite
  attr_accessor :anil_wx, :anil_wy, :anil_sx, :anil_sy, :anil_skip_src_reset
  def set_bitmap(filename, tile_id, autotile, animated, priority, bitmap)
    if bitmap.nil? && self.bitmap.nil? && @tile_id == tile_id && !self.visible
      @filename = filename
      @is_autotile = false
      @animated = false
      @priority = 0
      @shows_reflection = false
      @bridge = false
      @need_refresh = false
      @anil_sx = 0
      @anil_sy = 0
      return
    end
    self.bitmap = bitmap unless self.bitmap.equal?(bitmap)
    unless @anil_skip_src_reset
      sr = self.src_rect
      if sr
        sr.set(0, 0, TilemapRenderer::SOURCE_TILE_WIDTH, TilemapRenderer::SOURCE_TILE_HEIGHT)
      else
        self.src_rect = Rect.new(0, 0, TilemapRenderer::SOURCE_TILE_WIDTH, TilemapRenderer::SOURCE_TILE_HEIGHT)
      end
    end
    unless @anil_zoom_set
      self.zoom_x = TilemapRenderer::ZOOM_X
      self.zoom_y = TilemapRenderer::ZOOM_Y
      @anil_zoom_set = true
    end
    @filename = filename
    @tile_id = tile_id
    @is_autotile = autotile
    @animated = animated
    @priority = priority
    @shows_reflection = false
    @bridge = false
    vis = !bitmap.nil?
    self.visible = vis if self.visible != vis
    @need_refresh = true
  end
end
TilemapRenderer::TileSprite.prepend(AnilFastTileSprite) unless TilemapRenderer::TileSprite.ancestors.include?(AnilFastTileSprite)

module AnilStableTiles
  @@anil_tag_flags = {}

  def anil_tag_flags(tag)
    flags = @@anil_tag_flags[tag]
    return flags unless flags.nil?
    data = GameData::TerrainTag.try_get(tag)
    @@anil_tag_flags[tag] = data ? [!!data.shows_reflections, !!data.bridge] : [false, false]
  end

  def anil_set_tileset_src_rect(tile, filename, bmp, tile_id)
    @anil_src_cache ||= {}
    cache = (@anil_src_cache[filename] ||= {})
    pair = cache[tile_id]
    unless pair
      idx = tile_id - TilemapRenderer::TILESET_START_ID
      sx = (idx % TilemapRenderer::TILESET_TILES_PER_ROW) * TilemapRenderer::SOURCE_TILE_WIDTH
      sy = (idx / TilemapRenderer::TILESET_TILES_PER_ROW) * TilemapRenderer::SOURCE_TILE_HEIGHT
      wraps = @tilesets.instance_variable_get(:@bitmap_wraps)
      if wraps && wraps[filename] && bmp
        h = bmp.height
        col = idx * TilemapRenderer::SOURCE_TILE_HEIGHT / (TilemapRenderer::TILESET_TILES_PER_ROW * h)
        sx += col * TilemapRenderer::TILESET_TILES_PER_ROW * TilemapRenderer::SOURCE_TILE_WIDTH
        sy -= col * h
      end
      pair = cache[tile_id] = [sx, sy]
    end
    sx = pair[0]
    sy = pair[1]
    tile.anil_sx = sx
    tile.anil_sy = sy
    sr = tile.src_rect
    if sr
      sr.set(sx, sy, TilemapRenderer::SOURCE_TILE_WIDTH, TilemapRenderer::SOURCE_TILE_HEIGHT)
    else
      tile.src_rect = Rect.new(sx, sy, TilemapRenderer::SOURCE_TILE_WIDTH, TilemapRenderer::SOURCE_TILE_HEIGHT)
    end
  end

  def refresh_tile_bitmap(tile, map, tile_id)
    if tile_id < TilemapRenderer::TILES_PER_AUTOTILE
      tile.tile_id = tile_id
      tile.set_bitmap('', tile_id, false, false, 0, nil)
      tile.shows_reflection = false
      tile.bridge = false
      return
    end
    extra = TilemapRenderer::EXTRA_AUTOTILES[map.tileset_id]
    if extra || tile_id < TilemapRenderer::TILESET_START_ID
      res = super
      sr = tile.src_rect
      if sr
        tile.anil_sx = sr.x
        tile.anil_sy = sr.y
      end
      return res
    end
    # Fast path for standard static tileset tiles (~90% of all map tiles):
    # single C++ src_rect.set via cached [sx, sy], zero TerrainTag object lookup.
    tile.tile_id = tile_id
    tag = map.terrain_tags[tile_id] || 0
    flags = anil_tag_flags(tag)
    priority = map.priorities[tile_id] || 0
    filename = map.tileset_name
    bmp = @tilesets[filename]
    tile.anil_skip_src_reset = true
    tile.set_bitmap(filename, tile_id, false, false, priority, bmp)
    tile.anil_skip_src_reset = false
    tile.shows_reflection = flags[0]
    tile.bridge = flags[1]
    anil_set_tileset_src_rect(tile, filename, bmp, tile_id)
  end

  def anil_sync_all_tile_lists
    @anil_visible_tiles ||= {}
    @anil_animated_tiles ||= {}
    @anil_visible_tiles.clear
    @anil_animated_tiles.clear
    ox = @tile_offset_x
    oy = @tile_offset_y
    @tiles.each_with_index do |col, i|
      wx = i + ox
      col.each_with_index do |cell, j|
        wy = j + oy
        cell.each do |tile|
          tile.anil_wx = wx
          tile.anil_wy = wy
          next unless tile.bitmap
          @anil_animated_tiles[tile] = true if tile.animated
          @anil_visible_tiles[tile] = true unless tile.instance_variable_get(:@anil_ground_merged)
        end
      end
    end
  end

  def anil_register_tile(tile, i, j)
    tile.anil_wx = i + @tile_offset_x
    tile.anil_wy = j + @tile_offset_y
    if tile.bitmap
      @anil_visible_tiles[tile] = true unless tile.instance_variable_get(:@anil_ground_merged)
      if tile.animated
        @anil_animated_tiles[tile] = true
      else
        @anil_animated_tiles.delete(tile)
      end
    else
      @anil_visible_tiles.delete(tile)
      @anil_animated_tiles.delete(tile)
    end
  end

  def anil_refresh_cell(cell, i, j, ranges)
    owner = nil
    tx = 0
    ty = 0
    rlen = ranges.length
    ri = 0
    while ri < rlen
      entry = ranges[ri]
      map = entry[0]
      nx = i + entry[1]
      ny = j + entry[2]
      if nx >= 0 && ny >= 0 && nx < map.width && ny < map.height
        owner = map
        tx = nx
        ty = ny
      end
      ri += 1
    end
    data = owner ? owner.data : nil
    wx = i + @tile_offset_x
    wy = j + @tile_offset_y
    layer = 0
    while layer < 3
      tile = cell[layer]
      if owner
        tid = data[tx, ty, layer]
        # Skip empty-to-empty Layer 1/2 slots with ZERO C++ binding calls!
        if tid < TilemapRenderer::TILES_PER_AUTOTILE && tile.bitmap.nil? && !tile.visible
          tile.tile_id = tid
          tile.anil_wx = wx
          tile.anil_wy = wy
          tile.need_refresh = false
          layer += 1
          next
        end
        refresh_tile(tile, i, j, owner, layer, tid)
      else
        if tile.bitmap.nil? && !tile.visible
          tile.anil_wx = wx
          tile.anil_wy = wy
          tile.need_refresh = false
          layer += 1
          next
        end
        tile.set_bitmap('', 0, false, false, 0, nil)
        tile.shows_reflection = false
        tile.bridge = false
        tile.need_refresh = false
      end
      anil_register_tile(tile, i, j)
      layer += 1
    end
  end

  def anil_refresh_camera_edges(maps, dx_tiles, dy_tiles)
    @anil_visible_tiles ||= {}
    @anil_animated_tiles ||= {}
    @anil_dirty_coords ||= []
    @anil_dirty_coords.clear

    zoom_x = TilemapRenderer::ZOOM_X
    zoom_y = TilemapRenderer::ZOOM_Y
    dtw = TilemapRenderer::DISPLAY_TILE_WIDTH
    dth = TilemapRenderer::DISPLAY_TILE_HEIGHT
    gw2 = Graphics.width / 2
    gh2 = Graphics.height / 2

    ranges = maps.map do |map|
      dx = (map.display_x.to_f / Game_Map::X_SUBPIXELS).round
      dy = (map.display_y.to_f / Game_Map::Y_SUBPIXELS).round
      dx = (dx + gw2) * zoom_x - gw2 if zoom_x != 1
      dy = (dy + gh2) * zoom_y - gh2 if zoom_y != 1
      [map, dx / dtw, dy / dth]
    end

    cols = @tiles.length
    rows = @tiles[0].length

    # Fast exact edge scan: 98% of running steps shift by 1 column or 1 row!
    if dx_tiles.abs <= 1 && dy_tiles.abs <= 1
      if dx_tiles != 0
        i = dx_tiles > 0 ? (cols - 1) : 0
        col = @tiles[i]
        j = 0
        while j < rows
          cell = col[j]
          anil_refresh_cell(cell, i, j, ranges)
          @anil_dirty_coords << [i, j]
          j += 1
        end
      end
      if dy_tiles != 0
        j = dy_tiles > 0 ? (rows - 1) : 0
        i = 0
        while i < cols
          if dx_tiles == 0 || i != (dx_tiles > 0 ? (cols - 1) : 0)
            cell = @tiles[i][j]
            anil_refresh_cell(cell, i, j, ranges)
            @anil_dirty_coords << [i, j]
          end
          i += 1
        end
      end
    else
      i = 0
      while i < cols
        col = @tiles[i]
        j = 0
        while j < rows
          cell = col[j]
          if cell[0].need_refresh || cell[1].need_refresh || cell[2].need_refresh
            anil_refresh_cell(cell, i, j, ranges)
            @anil_dirty_coords << [i, j]
          end
          j += 1
        end
        i += 1
      end
    end
  end

  def update
    x = ($game_map.display_x.to_f / Game_Map::X_SUBPIXELS).round
    y = ($game_map.display_y.to_f / Game_Map::Y_SUBPIXELS).round
    maps = $map_factory.maps
    maps_unchanged = @anil_maps && @anil_maps.length == maps.length
    i = 0
    while maps_unchanged && i < maps.length
      map = maps[i]
      previous = @anil_maps[i]
      maps_unchanged = previous[0] == map.map_id &&
                       previous[1] == map.data.object_id &&
                       previous[2] == map.data.instance_variable_get(:@anil_revision) &&
                       previous[3] == map.tileset_id
      i += 1
    end
    stable = !@need_refresh && @current_map_id == $game_map.map_id &&
             @bridge == $PokemonGlobal.bridge && maps_unchanged &&
             @viewport.ox == @old_viewport_ox && @viewport.oy == @old_viewport_oy &&
             @old_tone == @tone && @old_color == @color
    unless stable
      result = super
      @anil_maps = maps.map { |map| [map.map_id, map.data.object_id, map.data.instance_variable_get(:@anil_revision), map.tileset_id] }
      @anil_dirty_coords = nil # signal full check for ground cache
      anil_sync_all_tile_lists
      return result
    end
    @tilesets.update
    @autotiles.update
    new_tx = (x / TilemapRenderer::SOURCE_TILE_WIDTH) * TilemapRenderer::ZOOM_X
    new_ty = (y / TilemapRenderer::SOURCE_TILE_HEIGHT) * TilemapRenderer::ZOOM_Y
    dx_tiles = new_tx - @tile_offset_x
    dy_tiles = new_ty - @tile_offset_y
    grid_moved = dx_tiles != 0 || dy_tiles != 0
    if grid_moved
      @screen_moved = false
      @screen_moved_vertically = false
      check_if_screen_moved
      anil_refresh_camera_edges(maps, dx_tiles, dy_tiles)
    else
      new_px = (x % TilemapRenderer::SOURCE_TILE_WIDTH) * TilemapRenderer::ZOOM_X
      new_py = (y % TilemapRenderer::SOURCE_TILE_HEIGHT) * TilemapRenderer::ZOOM_Y
      @screen_moved = new_px != @pixel_offset_x || new_py != @pixel_offset_y
      @screen_moved_vertically = new_py != @pixel_offset_y
      @pixel_offset_x = new_px
      @pixel_offset_y = new_py
    end
    if @screen_moved && @anil_visible_tiles
      dtw = TilemapRenderer::DISPLAY_TILE_WIDTH
      dth = TilemapRenderer::DISPLAY_TILE_HEIGHT
      stw = TilemapRenderer::SOURCE_TILE_HEIGHT
      ox = @tile_offset_x
      oy = @tile_offset_y
      base_x = ox * dtw + @pixel_offset_x
      base_y = oy * dth + @pixel_offset_y
      update_z = grid_moved && dy_tiles != 0
      bridge_active = $PokemonGlobal.bridge > 0
      @anil_visible_tiles.each_key do |tile|
        tile.x = tile.anil_wx * dtw - base_x
        tile.y = tile.anil_wy * dth - base_y
        if update_z
          if tile.shows_reflection
            tile.z = -100
          elsif tile.bridge && bridge_active
            tile.z = 0
          else
            pr = tile.priority
            tile.z = pr == 0 ? 0 : ((tile.anil_wy - oy) + pr + 1) * stw + 1
          end
        end
      end
    end
    if @autotiles.changed && @anil_animated_tiles
      @anil_animated_tiles.each_key { |tile| refresh_tile_frame(tile, tile.tile_id) }
    end
    @autotiles.changed = false
  end
end
TilemapRenderer.prepend(AnilStableTiles)
STDOUT.puts('[anil/tiles] incremental edge refresh; cached src_rect; empty-slot bypass; O(visible) scrolling')
