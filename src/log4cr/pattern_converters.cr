module Log4cr
  # Width/truncation modifiers of a conversion specifier, e.g. `%-5p` or `%.30c`.
  struct FormattingInfo
    getter? left_align : Bool
    getter min_length : Int32
    getter max_length : Int32
    getter? left_truncate : Bool

    def initialize(@left_align = false, @min_length = 0, @max_length = Int32::MAX, @left_truncate = true)
    end

    def default? : Bool
      min_length == 0 && max_length == Int32::MAX
    end

    def format(text : String, io : IO) : Nil
      if text.size > max_length
        text = left_truncate? ? text[(text.size - max_length)..] : text[0, max_length]
      end
      pad = min_length - text.size
      if pad > 0
        if left_align?
          io << text
          pad.times { io << ' ' }
        else
          pad.times { io << ' ' }
          io << text
        end
      else
        io << text
      end
    end
  end

  abstract class PatternConverter
    abstract def format(event : LogEvent, io : IO) : Nil

    def handles_throwable? : Bool
      false
    end
  end

  # A converter together with its formatting modifiers.
  struct PatternFormatter
    getter converter : PatternConverter
    getter info : FormattingInfo

    def initialize(@converter : PatternConverter, @info : FormattingInfo = FormattingInfo.new)
    end

    def format(event : LogEvent, io : IO) : Nil
      if info.default?
        converter.format(event, io)
      else
        info.format(String.build { |str| converter.format(event, str) }, io)
      end
    end
  end

  class LiteralPatternConverter < PatternConverter
    getter text : String

    def initialize(@text : String)
    end

    def format(event : LogEvent, io : IO) : Nil
      io << @text
    end
  end

  # `%d` / `%date`: `%d{pattern}{timezone}`; pattern may be a named format
  # (DEFAULT, ISO8601, ...) or UNIX / UNIX_MILLIS.
  class DatePatternConverter < PatternConverter
    NAMED_PATTERNS = {
      "DEFAULT"       => "yyyy-MM-dd HH:mm:ss,SSS",
      "ISO8601"       => "yyyy-MM-dd'T'HH:mm:ss,SSS",
      "ISO8601_BASIC" => "yyyyMMdd'T'HHmmss,SSS",
      "ABSOLUTE"      => "HH:mm:ss,SSS",
      "COMPACT"       => "yyyyMMddHHmmssSSS",
      "DATE"          => "dd MMM yyyy HH:mm:ss,SSS",
    }

    enum Mode
      Pattern
      Unix
      UnixMillis
    end

    @mode : Mode
    @format : DateFormat?
    @location : Time::Location?

    def initialize(options : Array(String) = [] of String)
      pattern = options[0]? || "DEFAULT"
      @mode = case pattern
              when "UNIX"        then Mode::Unix
              when "UNIX_MILLIS" then Mode::UnixMillis
              else                    Mode::Pattern
              end
      @format = DateFormat.new(NAMED_PATTERNS[pattern]? || pattern) if @mode.pattern?
      if tz = options[1]?
        @location = begin
          Time::Location.load(tz)
        rescue ex
          raise ConfigurationError.new("Unknown time zone in %d: #{tz}", cause: ex)
        end
      end
    end

    def format(event : LogEvent, io : IO) : Nil
      time = event.timestamp
      case @mode
      in .unix?        then io << time.to_unix
      in .unix_millis? then io << time.to_unix_ms
      in .pattern?
        time = time.in(@location.not_nil!) if @location
        @format.not_nil!.format(time, io)
      end
    end
  end

  # `%p` / `%level`
  class LevelPatternConverter < PatternConverter
    def format(event : LogEvent, io : IO) : Nil
      io << event.level.name
    end
  end

  # `%c` / `%logger`: `%c{N}` keeps the rightmost N name elements, `%c{-N}`
  # drops the leftmost N, `%c{N.}` shortens every element but the last to N
  # characters. Both `.` and `::` are treated as separators.
  class LoggerPatternConverter < PatternConverter
    @count = 0
    @abbreviate : Int32?

    def initialize(option : String? = nil)
      return unless option
      if option.matches?(/\A-?\d+\z/)
        @count = parse_precision(option)
      elsif m = option.match(/\A(\d+)\.\z/)
        @abbreviate = parse_precision(m[1])
      else
        raise ConfigurationError.new("Invalid %logger precision: #{option}")
      end
    end

    private def parse_precision(digits : String) : Int32
      digits.to_i? || raise ConfigurationError.new("%logger precision out of range: #{digits}")
    end

    def format(event : LogEvent, io : IO) : Nil
      io << abbreviate(event.logger_name)
    end

    def abbreviate(name : String) : String
      return name if @count == 0 && @abbreviate.nil?
      segments, separators = split(name)
      if len = @abbreviate
        String.build do |str|
          segments.each_with_index do |segment, i|
            last = i == segments.size - 1
            str << (last ? segment : segment[0, len])
            str << separators[i] unless last
          end
        end
      else
        start = @count > 0 ? segments.size - @count : -@count
        return name if start <= 0 || start >= segments.size
        String.build do |str|
          str << segments[start]
          (start + 1...segments.size).each { |i| str << separators[i - 1] << segments[i] }
        end
      end
    end

    private def split(name : String) : {Array(String), Array(String)}
      segments = [] of String
      separators = [] of String
      current = String::Builder.new
      i = 0
      while i < name.size
        char = name[i]
        if char == '.'
          segments << current.to_s
          separators << "."
          current = String::Builder.new
          i += 1
        elsif char == ':' && name[i + 1]? == ':'
          segments << current.to_s
          separators << "::"
          current = String::Builder.new
          i += 2
        else
          current << char
          i += 1
        end
      end
      segments << current.to_s
      {segments, separators}
    end
  end

  # `%m` / `%msg` / `%message`
  class MessagePatternConverter < PatternConverter
    def format(event : LogEvent, io : IO) : Nil
      io << event.formatted_message
    end
  end

  # `%n`
  class LineSeparatorPatternConverter < PatternConverter
    def format(event : LogEvent, io : IO) : Nil
      io << LINE_SEPARATOR
    end
  end

  # `%t` / `%thread`: the fiber name.
  class ThreadNamePatternConverter < PatternConverter
    def format(event : LogEvent, io : IO) : Nil
      io << event.thread_name
    end
  end

  # `%ex` / `%exception` / `%throwable`: `{full}` (default), `{short}`,
  # `{none}` or `{N}` (first N lines). Includes the `cause` chain.
  class ThrowablePatternConverter < PatternConverter
    @lines : Int32

    def initialize(option : String? = nil)
      @lines = case option
               when nil, "full" then Int32::MAX
               when "none"      then 0
               when "short"     then 1
               when /\A\d+\z/   then option.to_i? || Int32::MAX
               else                  raise ConfigurationError.new("Invalid %throwable option: #{option}")
               end
    end

    def handles_throwable? : Bool
      true
    end

    def format(event : LogEvent, io : IO) : Nil
      ex = event.thrown
      return if ex.nil? || @lines == 0
      lines = [] of String
      collect(ex, lines, "")
      lines.first(@lines).each { |line| io << line << LINE_SEPARATOR }
    end

    private def collect(ex : Exception, lines : Array(String), prefix : String) : Nil
      header = "#{prefix}#{ex.class.name}"
      if (msg = ex.message) && !msg.empty?
        header += ": #{msg}"
      end
      lines << header
      ex.backtrace?.try &.each { |frame| lines << "\tat #{frame}" }
      if cause = ex.cause
        collect(cause, lines, "Caused by: ")
      end
    end
  end

  # `%F` / `%file`: source file name of the logging call.
  class FileLocationPatternConverter < PatternConverter
    def format(event : LogEvent, io : IO) : Nil
      if file = event.source_file
        io << File.basename(file)
      end
    end
  end

  # `%L` / `%line`: source line of the logging call.
  class LineLocationPatternConverter < PatternConverter
    def format(event : LogEvent, io : IO) : Nil
      if line = event.source_line
        io << line
      end
    end
  end

  # `%r` / `%relative`: milliseconds since the library was loaded.
  class RelativeTimePatternConverter < PatternConverter
    def format(event : LogEvent, io : IO) : Nil
      io << (event.timestamp - Log4cr.start_time).total_milliseconds.to_i64
    end
  end
end
