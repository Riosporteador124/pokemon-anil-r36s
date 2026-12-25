# Compose ground chunks in RGBA memory and upload each changed chunk once.
# Uses native C rect clear + straight-alpha source-over (libanil_blit.so)
# to avoid Ruby row-slicing loops and Mali Bitmap#blt driver faults.
module AnilGroundCPU
  SOURCE_LIMIT = 48 * 1024 * 1024
  TILE_LIMIT = 16 * 1024 * 1024
  @sources = {}
  @tiles = {}
  @source_bytes = 0
  @tile_bytes = 0
  @dirty = {}

  def self.lib_path
    @lib_path ||= File.expand_path('ports/libanil_blit.so')
  end

  def self.api
    @api ||= MiniFFI.new(lib_path, 'opalo_rgba_blt', 'piiiiipiii', 'i')
  end

  def self.clear_api
    return @clear_api if defined?(@clear_api)
    @clear_api = begin
      MiniFFI.new(lib_path, 'anil_rgba_clear_rect', 'piiiiiii', 'i')
    rescue StandardError
      nil
    end
  end

  def self.begin_update
    @dirty.clear
  end

  def self.source(bitmap)
    id = bitmap.object_id
    if (entry = @sources.delete(id))
      @sources[id] = entry
      return entry[1]
    end
    data = bitmap.raw_data.force_encoding(Encoding::BINARY)
    raise 'Invalid source RGBA length' unless data.bytesize == bitmap.width * bitmap.height * 4
    if data.bytesize <= SOURCE_LIMIT
      while @source_bytes + data.bytesize > SOURCE_LIMIT && !@sources.empty?
        @source_bytes -= @sources.shift[1][1].bytesize
      end
      @sources[id] = [bitmap, data]
      @source_bytes += data.bytesize
    end
    data
  end

  def self.tile(bitmap, rect, filename = nil)
    bank = filename && defined?(AnilGroundBanks) && AnilGroundBanks.identity(filename, bitmap, rect)
    key = bank ? ((bank[0].object_id << 20) | bank[1]) : [bitmap.object_id, rect.x, rect.y, rect.width, rect.height]
    if (entry = @tiles[key])
      return entry[1]
    end
    if bank
      data = AnilGroundBanks.read(*bank)
    else
      raise 'Tile outside source bitmap' if rect.x < 0 || rect.y < 0 ||
        rect.x + rect.width > bitmap.width || rect.y + rect.height > bitmap.height
      full = source(bitmap)
      rw = rect.width
      rh = rect.height
      bw = bitmap.width
      data = String.new(capacity: rw * rh * 4, encoding: Encoding::BINARY)
      row = 0
      while row < rh
        data << full.byteslice(((rect.y + row) * bw + rect.x) * 4, rw * 4)
        row += 1
      end
    end
    while @tile_bytes + data.bytesize > TILE_LIMIT && !@tiles.empty?
      @tile_bytes -= @tiles.shift[1][1].bytesize
    end
    @tiles[key] = [bank ? nil : bitmap, data]
    @tile_bytes += data.bytesize
    data
  end

  def self.paint_xy(chunk, rx, ry, rw, rh, selected)
    bitmap = chunk[:bitmap]
    bw = bitmap.width
    bh = bitmap.height
    data = (chunk[:cpu] ||= bitmap.raw_data.force_encoding(Encoding::BINARY))
    capi = clear_api
    if capi
      capi.call(data, bw, bh, data.bytesize, rx, ry, rw, rh)
    else
      @zero ||= {}
      zero = (@zero[rw] ||= "\0".b * (rw * 4))
      row = 0
      while row < rh
        data[((ry + row) * bw + rx) * 4, rw * 4] = zero
        row += 1
      end
    end
    bapi = api
    i = 0
    len = selected.length
    while i < len
      tile = selected[i]
      sr = tile.src_rect
      pixels = self.tile(tile.bitmap, sr, tile.is_autotile ? nil : tile.filename)
      result = bapi.call(data, bw, bh, data.bytesize, rx, ry, pixels, sr.width, sr.height, pixels.bytesize)
      raise 'Ground RGBA composition rejected' unless result == 0
      i += 1
    end
    @dirty[chunk.object_id] = chunk
  end

  # Keep backwards-compatible signature for any external caller
  def self.paint(chunk, rect, selected)
    paint_xy(chunk, rect.x, rect.y, rect.width, rect.height, selected)
  end

  def self.finish_update
    @dirty.each_value { |chunk| chunk[:bitmap].raw_data = chunk[:cpu] }
    @dirty.clear
  end
end
STDOUT.puts('[anil/ground-cpu] native C clear+blt; 16 MiB tile cache; one upload per changed block')
