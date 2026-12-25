# Render contiguous, identically styled characters as a single string. The
# original glyph path remains for graphics/decorations and unverified fonts.
module AnilTextRuns
  def self.signature(ch)
    return nil if ch[5] || ch[10] || ch[11] || ch[3] <= 0 || isWaitChar(ch[0]) || ch[0].include?("\n") || ch[0].include?("\r")
    return nil unless ch[12].to_s.start_with?('Power Green') && !ch[7] && (ch[16].to_i & 2) == 0
    [ch[2], ch[4], ch[6], ch[7], ch[12], ch[13], ch[16],
     AnilGlyphs.color_key(ch[8]), AnilGlyphs.color_key(ch[9])]
  end
  def self.draw(bitmap, chars, receiver)
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC) if ENV['ANIL_TEXT_DIAGNOSTIC'] == '1'
    calls = 0
    original = Object.instance_method(:drawSingleFormattedChar)
    original = original.super_method if original.owner == AnilCachedFormattedText
    draw = original.bind(receiver)
    run = nil; key = nil
    flush = proc { if run; draw.call(bitmap, run); calls += 1; end }
    chars.each do |ch|
      current = signature(ch)
      # Essentials stores a 2px drawing margin in width, not in the advance.
      if run && current && current == key && run[1] + run[3] - 2 == ch[1]
        run[0] += ch[0]; run[3] = ch[1] + ch[3] - run[1]
      else
        flush.call
        run = nil
        if current
          run = ch.dup; run[0] = ch[0].dup; key = current
        else
          draw.call(bitmap, ch); calls += 1; key = nil
        end
      end
    end
    flush.call
    if started && Process.clock_gettime(Process::CLOCK_MONOTONIC) - started > 0.1
      fonts = chars.map { |ch| [ch[12], ch[7], ch[16]] }.uniq
      STDOUT.puts("[anil/text-runs-slow] chars=#{chars.length} calls=#{calls} fonts=#{fonts.inspect} first=#{chars.first(3).map { |ch| ch.first(5) }.inspect}")
    end
  end
end

module AnilWindowTextRuns
  # Same refresh bookkeeping as Essentials: pause markers, scrolling and the
  # number of revealed characters still come from its original update logic.
  def refresh
    oldcontents = self.contents
    self.contents = pbDoEnsureBitmap(oldcontents, @bitmapwidth, @bitmapheight)
    self.oy = @scrollY
    numchars = @letterbyletter ? [@curchar, @numtextchars].min : @numtextchars
    return if busy? && @drawncurchar == @curchar && !@scroll_timer_start
    if !@letterbyletter || !oldcontents.equal?(self.contents)
      @drawncurchar = -1; @needclear = true
    end
    if @needclear
      self.contents.font = @oldfont if @oldfont
      self.contents.clear; @needclear = false
    end
    if @nodraw
      @nodraw = false
      return
    end
    max_x, max_y = self.width - self.borderX, self.height - self.borderY
    chars = []
    (@drawncurchar + 1..numchars).each do |i|
      next if i >= @fmtchars.length
      ch = @fmtchars[i]
      next if !@letterbyletter && (ch[1] >= max_x || ch[2] >= max_y)
      chars << ch; @lastDrawnChar = i
    end
    AnilTextRuns.draw(self.contents, chars, self)
    self.contents.font = @oldfont if !@letterbyletter && @oldfont
    if numchars > 0 && numchars != @numtextchars && (ch = @fmtchars[numchars - 1])
      rect = Rect.new(ch[1], ch[2], ch[3], ch[4])
      if @textchars[numchars] == "\1"
        @endOfText = rect; allocPause; moveCursor
      else
        @endOfText = Rect.new(rect.x + rect.width, rect.y, 8, 1)
      end
    end
    @drawncurchar = @curchar
  end
end
Window_AdvancedTextPokemon.prepend(AnilWindowTextRuns) if ENV['ANIL_TEXT_RUNS'] != '0'
STDOUT.puts('[anil/text-runs] lines grouped; original dialogue controls retained')
