# Options originally refresh in []=, their parent update, and again in update.
# Each refresh repaints every visible label/value with four native text draws.
# Render rows in small textures; repaint only changed rows on the main surface.
module AnilOptionsRows
  PAD = 8
  LIMIT = 64
  def drawCursor(index, rect)
    return Rect.new(rect.x + 16, rect.y, rect.width - 16, rect.height) if @anil_build_row
    super
  end
  def refresh
    return super if ENV['ANIL_OPTIONS_CACHE'] == '0'
    @anil_row_cache ||= {}
    @anil_visible_rows ||= {}
    @item_max = itemCount
    width, height = self.width - self.borderX, self.height - self.borderY
    previous = self.contents
    self.contents = pbDoEnsureBitmap(previous, width, height)
    main = self.contents
    font = main.font
    style = [font.name, font.size, font.bold, font.italic, main.text_offset_y,
             AnilGlyphs.color_key(self.baseColor), AnilGlyphs.color_key(self.shadowColor)]
    layout = [width, height, self.top_item, self.rowHeight, style]
    full = !previous.equal?(main) || @anil_layout != layout
    @anil_visible_rows.clear if full
    first, last = self.top_item, [self.top_item + self.page_item_max, @item_max - 1].min
    changed = 0; prepared = []
    (first..last).each do |i|
      key = [i, i == self.index, @values[i], @options[i]&.object_id, style, width, self.rowHeight]
      changed += 1 if full || @anil_visible_rows[i] != key
      row = @anil_row_cache.delete(key)
      if row
        @anil_row_cache[key] = row
      else
        row = Bitmap.new([width, 1].max, self.rowHeight + PAD * 2)
        row.font = font.clone; row.text_offset_y = main.text_offset_y
        # contents is a Ruby reader over @contents. Keep its display sprite on
        # the main texture while the original drawItem draws into this row.
        begin
          @contents = row; @anil_build_row = true
          drawItem(i, @item_max, Rect.new(0, PAD, width, self.rowHeight))
        ensure
          @contents = main; @anil_build_row = false
        end
        @anil_row_cache.shift[1].dispose if @anil_row_cache.length >= LIMIT
        @anil_row_cache[key] = row
      end
      prepared << [row, itemRect(i)]
      @anil_visible_rows[i] = key
    end
    if full || @anil_cursor_index != self.index || changed > 0
      # Text/arrow margins can overlap adjacent rows. Composite cached rows
      # in the original order, preserving those pixels while avoiding fonts.
      main.clear
      prepared.each { |row, rect| main.blt(rect.x, rect.y - PAD, row, Rect.new(0, 0, row.width, row.height)) }
      rect = itemRect(self.index)
      drawCursor(self.index, rect)
      @anil_cursor_rect = rect
    end
    @anil_cursor_index = self.index
    @anil_layout = layout
  end
  def dispose
    @anil_row_cache&.each_value(&:dispose)
    @anil_row_cache&.clear
    super
  end
end
Window_PokemonOption.prepend(AnilOptionsRows)
STDOUT.puts('[anil/options] bounded row cache; unchanged labels retained')
