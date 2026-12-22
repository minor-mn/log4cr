require "compress/gzip"

module Log4cr
  # Parses sizes such as `"10 MB"`, `"500KB"`, `"1.5 GB"` or `"1024"` (bytes),
  # like Log4j's `FileSize`. Units are binary (1 KB = 1024 bytes).
  module FileSize
    def self.parse(value : String) : Int64
      m = value.strip.match(/\A(\d+(?:[.,]\d+)?)\s*([KMGT]?)B?\z/i) ||
          raise ConfigurationError.new("Invalid file size: #{value}")
      multiplier = case m[2].upcase
                   when "K" then 1024_i64
                   when "M" then 1024_i64 ** 2
                   when "G" then 1024_i64 ** 3
                   when "T" then 1024_i64 ** 4
                   else          1_i64
                   end
      (m[1].sub(',', '.').to_f * multiplier).to_i64
    end
  end

  # Triggers a rollover once the file has grown past *max_file_size*, like
  # Log4j's `SizeBasedTriggeringPolicy`. As in Log4j the check happens before
  # each write, so a file can exceed the limit by one event.
  class SizeBasedTriggeringPolicy
    DEFAULT_MAX_FILE_SIZE = 10_i64 * 1024 * 1024

    getter max_file_size : Int64

    def initialize(@max_file_size : Int64 = DEFAULT_MAX_FILE_SIZE)
    end

    def self.new(size : String) : self
      new(FileSize.parse(size))
    end

    def triggering?(file_size : Int64) : Bool
      file_size > @max_file_size
    end
  end

  # The archive file name pattern of a rolling appender, e.g.
  # `logs/app-%d{yyyy-MM-dd}-%i.log.gz`. `%i` is the archive index (`%03i` pads
  # it with zeros to 3 digits) and
  # `%d{...}` a date (default `yyyy-MM-dd`) taken from the time the rolled
  # file was started.
  class FilePattern
    TOKEN = /%d(?:\{([^}]*)\})?|%(?:0(\d+))?i|(%[-.\d]+[di])/

    # The archive index, padded with zeros to *width* digits.
    record Index, width : Int32

    alias Part = String | Index | DateFormat

    getter pattern : String
    getter? indexed : Bool = false
    @parts = [] of Part

    def initialize(@pattern : String)
      pos = 0
      @pattern.scan(TOKEN) do |m|
        start = m.begin(0)
        @parts << @pattern[pos...start] if start > pos
        if unsupported = m[3]?
          raise ConfigurationError.new("Unsupported specifier '#{unsupported}' in file pattern: #{@pattern}")
        elsif m[0].ends_with?('i')
          width = m[2]?.try { |digits| digits.to_i? || raise ConfigurationError.new("Index width out of range in file pattern: #{@pattern}") }
          @parts << Index.new(width || 0)
          @indexed = true
        else
          @parts << DateFormat.new(m[1]? || "yyyy-MM-dd")
        end
        pos = m.end(0)
      end
      @parts << @pattern[pos..] if pos < @pattern.size
    end

    def compressed? : Bool
      @pattern.ends_with?(".gz")
    end

    def format(time : Time, index : Int32? = nil) : String
      String.build do |io|
        @parts.each do |part|
          case part
          in String     then io << part
          in Index      then io << index.to_s.rjust(part.width, '0')
          in DateFormat then part.format(time, io)
          end
        end
      end
    end
  end

  # Renames the current file to an archive and keeps at most `max - min + 1`
  # indexed archives, like Log4j's `DefaultRolloverStrategy`.
  #
  # * `FileIndex::Max` (default): the newest archive has the highest index;
  #   when full, the lowest is deleted and the others shift down.
  # * `FileIndex::Min`: the newest archive is always `min`; older ones shift up
  #   and the one past `max` is deleted.
  #
  # A pattern ending in `.gz` gzips the archive. Until that is done the archive
  # is stored uncompressed under its name plus `PENDING_SUFFIX`; it stays there
  # if compression fails.
  class DefaultRolloverStrategy
    PENDING_SUFFIX = ".pending"

    enum FileIndex
      Max
      Min

      def self.from_string(value : String) : FileIndex
        case value.downcase
        when "max" then Max
        when "min" then Min
        else            raise ConfigurationError.new("Invalid fileIndex: #{value}")
        end
      end
    end

    DEFAULT_MAX = 7

    getter min : Int32
    getter max : Int32
    getter file_index : FileIndex

    def initialize(*, @max : Int32 = DEFAULT_MAX, @min : Int32 = 1, @file_index : FileIndex = FileIndex::Max)
      raise ConfigurationError.new("DefaultRolloverStrategy: min must be >= 1") if @min < 1
      raise ConfigurationError.new("DefaultRolloverStrategy: max must be >= min") if @max < @min
    end

    # Moves *file_name* to its archive name, compressing it if the pattern says
    # so, and returns that name.
    def rollover(file_name : String, pattern : FilePattern, time : Time) : String
      target = archive(file_name, pattern, time)
      compress(target) if pattern.compressed?
      target
    end

    # The quick part of `rollover`: only renames files. If the pattern is a
    # compressed one, `compress` must be called with the returned name.
    def archive(file_name : String, pattern : FilePattern, time : Time) : String
      # Fails here, before any archive is touched, if the directory is unusable.
      Dir.mkdir_p(File.dirname(pattern.format(time, @min)))
      target = pattern.indexed? ? make_room(pattern, time) : pattern.format(time)
      Dir.mkdir_p(File.dirname(target))
      delete_archive(target)
      File.rename(file_name, pattern.compressed? ? "#{target}#{PENDING_SUFFIX}" : target)
      target
    end

    # Gzips the archive *target* left pending by `archive`. Other fibers get to
    # run between chunks.
    def compress(target : String) : Nil
      pending = "#{target}#{PENDING_SUFFIX}"
      tmp = "#{target}.tmp"
      begin
        File.open(tmp, "w") do |output|
          Compress::Gzip::Writer.open(output) do |gzip|
            File.open(pending) do |input|
              buffer = Bytes.new(64 * 1024)
              while (count = input.read(buffer)) > 0
                gzip.write(buffer[0, count])
                Fiber.yield
              end
            end
          end
        end
        File.rename(tmp, target)
      rescue ex
        File.delete?(tmp)
        raise ex
      end
      File.delete(pending)
    end

    private def make_room(pattern : FilePattern, time : Time) : String
      archive = ->(i : Int32) { pattern.format(time, i) }
      case @file_index
      in .max?
        highest = (@min..@max).reverse_each.find { |i| archived?(archive.call(i)) }
        return archive.call(@min) unless highest
        return archive.call(highest + 1) if highest < @max
        delete_archive(archive.call(@min))
        (@min + 1..@max).each { |i| rename(archive.call(i), archive.call(i - 1)) }
        archive.call(@max)
      in .min?
        delete_archive(archive.call(@max))
        (@max - 1).downto(@min) { |i| rename(archive.call(i), archive.call(i + 1)) }
        archive.call(@min)
      end
    end

    private def archived?(name : String) : Bool
      File.exists?(name) || File.exists?("#{name}#{PENDING_SUFFIX}")
    end

    private def delete_archive(name : String) : Nil
      File.delete?(name)
      File.delete?("#{name}#{PENDING_SUFFIX}")
    end

    private def rename(from : String, to : String) : Nil
      {"", PENDING_SUFFIX}.each do |suffix|
        File.rename("#{from}#{suffix}", "#{to}#{suffix}") if File.exists?("#{from}#{suffix}")
      end
    end
  end

  # A `FileAppender` that archives the file according to a triggering policy
  # and rollover strategy, equivalent of Log4j's `RollingFileAppender`.
  #
  # Archives are compressed in a separate fiber, one at a time: a rollover that
  # comes before the previous archive is compressed waits for it, as does `stop`.
  #
  # ```
  # Log4cr::RollingFileAppender.new("Rolling", "logs/app.log", "logs/app-%i.log.gz",
  #   Log4cr::PatternLayout.new("%d %-5p %c - %m%n"),
  #   policy: Log4cr::SizeBasedTriggeringPolicy.new("10 MB"),
  #   strategy: Log4cr::DefaultRolloverStrategy.new(max: 5))
  # ```
  class RollingFileAppender < FileAppender
    getter file_pattern : FilePattern
    getter policy : SizeBasedTriggeringPolicy
    getter strategy : DefaultRolloverStrategy
    @size : Int64 = 0
    @file_time : Time = Time.local
    # Closed when the running compression ends.
    @compression : Channel(Nil)?

    def initialize(name : String, file_name : String, file_pattern : String, layout : Layout = PatternLayout.new, *,
                   @policy : SizeBasedTriggeringPolicy, @strategy : DefaultRolloverStrategy = DefaultRolloverStrategy.new,
                   append : Bool = true, immediate_flush : Bool = true)
      @file_pattern = FilePattern.new(file_pattern)
      super(name, file_name, layout, append: append, immediate_flush: immediate_flush)
    end

    def start : Nil
      super
      @mutex.synchronize { sync_file_state }
    end

    def stop : Nil
      super
    ensure
      @mutex.synchronize { wait_for_compression }
    end

    private def write(data : String) : Nil
      rollover if @policy.triggering?(@size)
      super
      @size += data.bytesize
    end

    private def rollover : Nil
      close_file
      rolled = false
      begin
        if File.exists?(file_name) && File.size(file_name) > 0
          wait_for_compression
          target = @strategy.archive(file_name, @file_pattern, @file_time)
          start_compression(target) if @file_pattern.compressed?
        end
        rolled = true
      rescue ex
        Log4cr.status_error("Rollover of #{file_name} failed", ex)
      end
      @io = open_file(true)
      if rolled
        sync_file_state
      else
        @size = 0_i64
      end
    end

    private def start_compression(target : String) : Nil
      done = @compression = Channel(Nil).new
      spawn(name: "log4cr-compress") do
        @strategy.compress(target)
      rescue ex
        Log4cr.status_error("Compression of #{target} failed", ex)
      ensure
        done.close
      end
    end

    private def wait_for_compression : Nil
      @compression.try &.receive?
      @compression = nil
    end

    private def sync_file_state : Nil
      info = File.info(file_name)
      @size = info.size
      @file_time = info.modification_time.to_local
    end
  end
end
