# Ground tiles come from pre-extracted original PNG pixels. Read/decompress a
# 4 KiB tile instead of reading a 25-32 MiB texture back from the GPU.
module AnilGroundBanks
  @catalog = HTTPLite::JSON.parse(File.read('ports/tile-banks/index.json'))
  @files = {}
  def self.identity(filename, bitmap, rect)
    return nil unless rect.width == 32 && rect.height == 32
    name = filename.to_s.tr('\\','/').sub(/\.png\z/i,'').downcase
    meta = @catalog[name]
    return nil unless meta
    x = rect.x % 256
    y = rect.y + (rect.x / 256) * bitmap.height
    return nil if x % 32 != 0 || y % 32 != 0
    index = (y / 32) * 8 + x / 32
    return nil if index < 0 || index >= meta['tiles']
    [meta, index]
  end
  def self.read(meta, index)
    file = @files[meta['bank']]
    unless file
      if @files.length >= 4
        @files.shift[1][0].close
      end
      file = @files[meta['bank']] = [File.open('ports/tile-banks/'+meta['bank'],'rb'),
                                   File.binread('ports/tile-banks/'+meta['index'])]
    end
    offset = file[1].unpack1('Q<',offset:index*12)
    length = file[1].unpack1('L<',offset:index*12+8)
    file[0].seek(offset)
    data = Zlib::Inflate.inflate(file[0].read(length)).force_encoding(Encoding::BINARY)
    raise 'Invalid ground tile bank length' unless data.bytesize == 4096
    data
  end
end
STDOUT.puts('[anil/ground-banks] exact original PNG tiles; no full tileset GPU readback for ground')
