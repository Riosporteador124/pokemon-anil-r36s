# World-aligned ground chunks at z = -10 (strictly above water -100 and
# reflections -50..-49, strictly below shadows -1 and z=0 TileSprites/plants/
# footsteps/events). Recycles chunk bitmaps/sprites in a pool to avoid Mali-G31
# texture allocation hitches, and guards against covering -100 reflection layers.
module AnilGroundCache
  CHUNK_TILES = 4
  MAX_CHUNKS = 160
  TRIM_TO = 128
  MAX_POOL = 64

  def initialize(*args)
    super
    @anil_chunks = {}
    @anil_chunk_pool = []
    @anil_dirty_cells = {}
    @anil_ground_generation = 0
    @anil_chunk_tone = nil
    @anil_chunk_color = nil
    @tiles.each do |col|
      col.each do |cell|
        id = cell.object_id
        @anil_dirty_cells[id] = true
        cell.each do |tile|
          tile.instance_variable_set(:@anil_ground_owner, self)
          tile.instance_variable_set(:@anil_ground_cell, id)
        end
      end
    end
  end

  def anil_ground_invalidate(cell_id)
    @anil_dirty_cells[cell_id] = true if @anil_dirty_cells
  end

  def refresh_tile(tile, *args)
    anil_ground_invalidate(tile.instance_variable_get(:@anil_ground_cell))
    super
  end

  def refresh_tile_coordinates(tile, *args)
    return if tile.instance_variable_get(:@anil_ground_merged)
    super
  end

  def refresh_tile_z(tile, *args)
    return if tile.instance_variable_get(:@anil_ground_merged)
    super
  end

  def anil_recycle_chunk(chunk)
    sp = chunk[:sprite]
    sp.visible = false if sp.visible
    if @anil_chunk_pool.length < MAX_POOL
      chunk[:cells].fill(nil)
      chunk[:cpu_dirty] = false
      @anil_chunk_pool << chunk
    else
      sp.dispose
      chunk[:bitmap].dispose
    end
  end

  def anil_acquire_chunk(cx, cy, dtw, dth)
    w = CHUNK_TILES * dtw
    h = CHUNK_TILES * dth
    chunk = nil
    while !@anil_chunk_pool.empty?
      cand = @anil_chunk_pool.pop
      if cand[:bitmap].width == w && cand[:bitmap].height == h
        chunk = cand
        break
      else
        cand[:sprite].dispose
        cand[:bitmap].dispose
      end
    end
    if chunk
      sp = chunk[:sprite]
      sp.tone = @tone
      sp.color = @color
      chunk[:cx] = cx
      chunk[:cy] = cy
      chunk[:used] = @anil_ground_generation
      chunk[:cells].fill(nil)
      # Clear full recycled chunk buffer via native C memset & mark dirty for upload
      AnilGroundCPU.paint_xy(chunk, 0, 0, w, h, [])
      return chunk
    end
    bitmap = Bitmap.new(w, h)
    sprite = Sprite.new(@viewport)
    sprite.bitmap = bitmap
    # z = -10 sits above water (-100) and reflections (-50..-49) and strictly
    # below shadows (-1), footsteps (0), plants/flowers/events (0+).
    sprite.z = -10
    sprite.tone = @tone
    sprite.color = @color
    {
      bitmap: bitmap, sprite: sprite, cx: cx, cy: cy,
      cells: Array.new(16), used: @anil_ground_generation
    }
  end

  def anil_clear_chunks
    @anil_chunks.each_value { |chunk| anil_recycle_chunk(chunk) }
    @anil_chunks.clear
    @anil_chunk_tone = nil
    @anil_chunk_color = nil
  end

  def anil_dispose_all_chunks
    @anil_chunks.each_value { |chunk| chunk[:sprite].dispose; chunk[:bitmap].dispose }
    @anil_chunks.clear
    @anil_chunk_pool.each { |chunk| chunk[:sprite].dispose; chunk[:bitmap].dispose }
    @anil_chunk_pool.clear
  end

  def anil_process_ground_cell(x, y, cell, dtw, dth)
    # Restore any previously merged tiles in this cell before re-evaluating
    i = 0
    while i < 3
      tile = cell[i]
      if tile.instance_variable_get(:@anil_ground_merged)
        tile.instance_variable_set(:@anil_ground_merged, false)
        vis = !tile.bitmap.nil?
        tile.visible = vis if tile.visible != vis
        refresh_tile_coordinates(tile, x, y)
        refresh_tile_z(tile, nil, y, i, tile.tile_id)
        @anil_visible_tiles[tile] = true if vis && @anil_visible_tiles
      end
      i += 1
    end

    wx = x + @tile_offset_x
    wy = y + @tile_offset_y
    cx = wx >> 2
    cy = wy >> 2
    key = (cx << 16) | (cy & 0xFFFF)
    chunk = @anil_chunks[key] || (@anil_chunks[key] = anil_acquire_chunk(cx, cy, dtw, dth))

    # Reflection-layer guard: if ANY layer at (x,y) shows_reflection (z = -100),
    # merge ZERO layers here so the z = -10 chunk NEVER covers a -100 puddle/water tile!
    t0 = cell[0]; t1 = cell[1]; t2 = cell[2]
    has_refl = (t0.bitmap && t0.shows_reflection) ||
               (t1.bitmap && t1.shows_reflection) ||
               (t2.bitmap && t2.shows_reflection)

    # Contiguous bottom-layer prefix: never merge a higher layer underneath an
    # unmerged animated / priority>0 / bridge tile!
    selected = []
    fp0 = fp1 = fp2 = 0
    unless has_refl
      i = 0
      while i < 3
        tile = cell[i]
        bmp = tile.bitmap
        if bmp
          break if tile.animated || tile.z != 0 || tile.priority != 0 || tile.bridge
          selected << tile
          sx = tile.anil_sx
          sy = tile.anil_sy
          if sx.nil? || sy.nil?
            sr = tile.src_rect
            sx = sr.x
            sy = sr.y
          end
          sig = (bmp.object_id << 28) ^ (tile.tile_id << 16) ^ ((sx & 0xFF) << 8) ^ (sy & 0xFF)
          if i == 0 then fp0 = sig
          elsif i == 1 then fp1 = sig
          else fp2 = sig
          end
        end
        i += 1
      end
    end

    slot = ((wy & 3) << 2) | (wx & 3)
    fp = (selected.length == 0) ? 0 : (fp0 ^ (fp1 * 31) ^ (fp2 * 997) ^ selected.length)
    if chunk[:cells][slot] != fp
      AnilGroundCPU.paint_xy(chunk, (wx & 3) * dtw, (wy & 3) * dth, dtw, dth, selected)
      chunk[:cells][slot] = fp
    end

    si = 0
    slen = selected.length
    while si < slen
      tile = selected[si]
      tile.visible = false if tile.visible
      tile.instance_variable_set(:@anil_ground_merged, true)
      @anil_visible_tiles.delete(tile) if @anil_visible_tiles
      si += 1
    end
  end

  def update
    super
    full = @anil_cache_map != @current_map_id || @anil_cache_bridge != @bridge
    if @anil_cache_map != @current_map_id
      anil_clear_chunks
      @anil_cache_map = @current_map_id
    end
    @anil_cache_bridge = @bridge
    off_x = @tile_offset_x
    off_y = @tile_offset_y
    offset_changed = off_x != @anil_chunk_ox || off_y != @anil_chunk_oy
    if full || !@anil_dirty_cells.empty? || offset_changed
      dtw = TilemapRenderer::DISPLAY_TILE_WIDTH
      dth = TilemapRenderer::DISPLAY_TILE_HEIGHT
      AnilGroundCPU.begin_update

      if !full && @anil_dirty_coords && !@anil_dirty_coords.empty?
        coords = @anil_dirty_coords
        ci = 0
        clen = coords.length
        while ci < clen
          pair = coords[ci]
          x = pair[0]
          y = pair[1]
          cell = @tiles[x][y]
          anil_process_ground_cell(x, y, cell, dtw, dth)
          @anil_dirty_cells.delete(cell.object_id)
          ci += 1
        end
        unless @anil_dirty_cells.empty?
          cols = @tiles.length
          rows = @tiles[0].length
          x = 0
          while x < cols
            col = @tiles[x]
            y = 0
            while y < rows
              cell = col[y]
              anil_process_ground_cell(x, y, cell, dtw, dth) if @anil_dirty_cells.key?(cell.object_id)
              y += 1
            end
            x += 1
          end
        end
        @anil_dirty_coords.clear
      else
        cols = @tiles.length
        rows = @tiles[0].length
        x = 0
        while x < cols
          col = @tiles[x]
          y = 0
          while y < rows
            cell = col[y]
            if full || @anil_dirty_cells.key?(cell.object_id)
              anil_process_ground_cell(x, y, cell, dtw, dth)
            end
            y += 1
          end
          x += 1
        end
      end

      AnilGroundCPU.finish_update

      min_x = off_x >> 2
      max_x = (off_x + @tiles.length - 1) >> 2
      min_y = off_y >> 2
      max_y = (off_y + @tiles[0].length - 1) >> 2
      gen = @anil_ground_generation
      @anil_chunks.each_value do |chunk|
        cx = chunk[:cx]
        cy = chunk[:cy]
        visible = cx >= min_x && cx <= max_x && cy >= min_y && cy <= max_y
        sp = chunk[:sprite]
        sp.visible = visible if sp.visible != visible
        chunk[:used] = gen if visible
      end
      if @anil_chunks.length > MAX_CHUNKS
        @anil_chunks.keys.sort_by { |key| @anil_chunks[key][:used] || -1 }.each do |key|
          next if @anil_chunks[key][:sprite].visible
          chunk = @anil_chunks.delete(key)
          anil_recycle_chunk(chunk)
          break if @anil_chunks.length <= TRIM_TO
        end
      end
      @anil_dirty_cells.clear
      @anil_chunk_ox = off_x
      @anil_chunk_oy = off_y
      @anil_ground_generation = gen + 1
    end
    anil_position_chunks
  end

  def anil_position_chunks
    dtw = TilemapRenderer::DISPLAY_TILE_WIDTH
    dth = TilemapRenderer::DISPLAY_TILE_HEIGHT
    ox = @tile_offset_x
    oy = @tile_offset_y
    px = @pixel_offset_x
    py = @pixel_offset_y
    tone_dirty = @anil_chunk_tone != @tone
    color_dirty = @anil_chunk_color != @color
    if tone_dirty || color_dirty
      @anil_chunk_tone = @tone.clone
      @anil_chunk_color = @color.clone
    end
    @anil_chunks.each_value do |chunk|
      sprite = chunk[:sprite]
      next unless sprite.visible
      nx = (chunk[:cx] * CHUNK_TILES - ox) * dtw - px
      ny = (chunk[:cy] * CHUNK_TILES - oy) * dth - py
      sprite.x = nx if sprite.x != nx
      sprite.y = ny if sprite.y != ny
      sprite.tone = @tone if tone_dirty
      sprite.color = @color if color_dirty
    end
  end

  def dispose
    anil_dispose_all_chunks if @anil_chunks
    super
  end
end

module AnilGroundTileChanges
  def set_bitmap(*args)
    @anil_ground_merged = false
    @anil_ground_owner&.anil_ground_invalidate(@anil_ground_cell)
    super
  end
end

TilemapRenderer.prepend(AnilGroundCache)
TilemapRenderer::TileSprite.prepend(AnilGroundTileChanges)
STDOUT.puts('[anil/ground] z=-10 reflection-safe chunks; bitmap pool; 160-chunk LRU')
