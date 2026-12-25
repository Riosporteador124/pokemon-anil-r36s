# Image paths are immutable in this port. Resolve them from a prepared index,
# avoiding repeated stat/open calls and allowing the engine's native ZIP mount.
module AnilResources
  @index = {}
  @directories = {}
  File.foreach('ports/resource-index.txt', encoding: 'UTF-8') do |line|
    path, first = line.chomp.split("\t", 2)
    @index[path.downcase] = [path, first.to_i]
    parts = path.downcase.split('/')
    (1...parts.length).each { |n| @directories[parts.first(n).join('/')] = true }
  end
  def self.normalize(path)
    path.to_s.tr('\\', '/').sub(/\A\.\//, '')
  end
  def self.graphic?(path)
    normalize(path).start_with?('Graphics/')
  end
  def self.find(path, extensions = [])
    key = normalize(path).downcase
    found = @index[key]
    return found if found
    extensions.each do |ext|
      found = @index[key + ext]
      return found if found
    end
    nil
  end
  def self.directory?(path)
    @directories.key?(normalize(path).downcase.sub(/\/+\z/, ''))
  end
end

# The menu checks its directory while compiled plugins are evaluated. PhysFS
# can open archived images, but Ruby's filesystem cannot see that directory.
module AnilArchivedFileTests
  def exist?(path)
    return super unless AnilResources.graphic?(path)
    AnilResources.directory?(path) || !AnilResources.find(path).nil?
  end
  alias exists? exist?
  def directory?(path)
    return super unless AnilResources.graphic?(path)
    AnilResources.directory?(path)
  end
  def file?(path)
    return super unless AnilResources.graphic?(path)
    !AnilResources.find(path).nil?
  end
end
FileTest.singleton_class.prepend(AnilArchivedFileTests)
File.singleton_class.prepend(AnilArchivedFileTests)

module AnilImageLookup
  def pbResolveBitmap(path)
    return super unless path && AnilResources.graphic?(path)
    name = path.sub(/\.(bmp|png|gif|jpg|jpeg)\z/i, '')
    match = AnilResources.find(name, ['.png', '.gif'])
    match && match[0]
  end
  def pbGetFileChar(path)
    return super unless AnilResources.graphic?(path)
    match = AnilResources.find(path)
    match && match[1] >= 0 ? match[1].chr(Encoding::BINARY) : nil
  end
end
module AnilRTPImageLookup
  def exists?(path, extensions = [])
    return super unless AnilResources.graphic?(path)
    !AnilResources.find(path, extensions).nil?
  end
  def getPath(path, extensions = [])
    return super unless AnilResources.graphic?(path)
    match = AnilResources.find(path, extensions)
    match ? match[0] : path
  end
end
Object.prepend(AnilImageLookup)
RTP.singleton_class.prepend(AnilRTPImageLookup)
STDOUT.puts('[anil/resources] indexed graphics archive mounted; image data unchanged')
