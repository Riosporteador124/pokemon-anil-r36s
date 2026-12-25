# Executed on the RGSS thread between updates, for live SSH code experiments.
module AnilHotreload
  ALLOWED = %w[ground_cache.rb tile_updates.rb text_runs.rb options_cache.rb ui_performance.rb fps_hud.rb live_patch.rb] unless const_defined?(:ALLOWED, false)
  @ticks ||= 0
  def self.tick
    @ticks += 1
    return unless @ticks % 40 == 0 && File.file?('ports/hotreload.request')
    names = File.read('ports/hotreload.request').lines.map(&:strip).reject(&:empty?)
    File.delete('ports/hotreload.request')
    begin
      raise 'Unapproved live module' unless names.all? { |name| ALLOWED.include?(name) }
      names.each { |name| RubyVM::InstructionSequence.compile(File.read('ports/' + name), name) }
      names.each { |name| load('ports/' + name) }
      File.write('ports/hotreload.status', 'OK ' + names.join(',') + "\n")
      STDOUT.puts('[anil/hotreload] applied ' + names.join(','))
    rescue Exception => error
      raise if error.is_a?(SystemExit)
      File.write('ports/hotreload.status', "ERROR #{error.class}: #{error.message}\n")
      STDERR.puts("[anil/hotreload] #{error.class}: #{error.message}")
    end
  end
end
module AnilLiveInput
  def update
    result = super
    AnilHotreload.tick
    result
  end
end
Input.singleton_class.prepend(AnilLiveInput)
STDOUT.puts('[anil/hotreload] SSH live Ruby updates enabled')
