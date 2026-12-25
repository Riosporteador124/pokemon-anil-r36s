# Cache complete styled glyphs. Essentials normally draws up to nine copies of
# each letter for its outline. Keep the original typography and text timing.
module AnilGlyphs
  @cache = {}
  @hits = @misses = 0
  LIMIT = 384
  def self.color_key(color)
    color && [color.red, color.green, color.blue, color.alpha]
  end
  def self.fetch(key)
    found = @cache.delete(key)
    if found
      @cache[key] = found
      @hits += 1
    else
      @misses += 1
    end
    found
  end
  def self.store(key, bitmap)
    @cache.shift[1].dispose if @cache.length >= LIMIT
    @cache[key] = bitmap
  end
  def self.counts
    [@hits, @misses, @cache.length]
  end
end
module AnilCachedFormattedText
  def drawSingleFormattedChar(bitmap, ch)
    # Images, decorations, and whitespace preserve the original special paths.
    return super if ch[5] || ch[10] || ch[11] || ch[0].strip.empty? || isWaitChar(ch[0]) || ch[3] <= 0
    font = bitmap.font
    key = [ch[0], ch[3], ch[4], ch[6], ch[7], ch[12], ch[13], ch[16],
           AnilGlyphs.color_key(ch[8]), AnilGlyphs.color_key(ch[9]),
           (font.outline if font.respond_to?(:outline)),
           (font.shadow if font.respond_to?(:shadow)),
           (AnilGlyphs.color_key(font.out_color) if font.respond_to?(:out_color))]
    glyph = AnilGlyphs.fetch(key)
    unless glyph
      glyph = Bitmap.new(ch[3] + 4, ch[4] + 4)
      glyph.font = font.clone
      relative = ch.dup; relative[1] = relative[2] = 0
      super(glyph, relative)
      AnilGlyphs.store(key, glyph)
    end
    font.size = ch[13] if font.size != ch[13]
    font.bold = ch[6] if font.bold != ch[6]
    font.italic = ch[7] if font.italic != ch[7]
    font.name = ch[12] if font.name != ch[12]
    font.color = ch[8] if font.color != ch[8]
    bitmap.blt(ch[1], ch[2] - (bitmap.text_offset_y || 0), glyph, Rect.new(0, 0, glyph.width, glyph.height))
  end
end
Object.prepend(AnilCachedFormattedText) if ENV['ANIL_GLYPH_CACHE'] == '1'

# Trainer bars previously repainted both textures on every update and leaked
# their old bitmaps whenever the same bars became visible again.
module AnilTrainerBarCache
  def create(distance)
    return if @created && @anil_distance == distance
    unless @created
      @top.bitmap&.dispose
      @bottom.bitmap&.dispose
    end
    result = super
    @anil_distance = distance
    result
  end
end
TrainerSensor.singleton_class.prepend(AnilTrainerBarCache) if defined?(TrainerSensor)

# Validate real outlined/coloured text pixels against the original renderer.
if ENV['ANIL_VALIDATE_UI'] == '1'
  before, after = Bitmap.new(512, 128), Bitmap.new(512, 128)
  [before, after].each { |bitmap| pbSetSystemFont(bitmap); bitmap.fill_rect(0, 0, 512, 128, Color.new(24, 40, 56)) }
  chars = getFormattedText(before, 8, 4, 490, 128, '¡Pokémon! <c2=043C3AFF>Opciones, diálogos y cinemáticas.</c2> ¿Cómo estás?', 32)
  original = Object.instance_method(:drawSingleFormattedChar)
  original = original.super_method if original.owner == AnilCachedFormattedText
  chars.each { |ch| original.bind(self).call(before, ch) }
  AnilTextRuns.draw(after, chars, self)
  before.to_file('ports/text-before.png'); after.to_file('ports/text-after.png')
  before.dispose; after.dispose
  STDOUT.puts('[anil/text] comparison images written')
end
STDOUT.puts('[anil/ui] trainer textures reused; optional glyph cache disabled by default')
