module Log4cr
  # Parses Log4j conversion patterns such as `%d{HH:mm:ss} [%t] %-5level %c{1} - %m%n`.
  module PatternParser
    extend self

    # Log4j converters that are not implemented but start with the name of one
    # that is. Without this list `%pid` would be read as `%p` followed by "id".
    UNSUPPORTED_CONVERTERS = {
      "class", "loggerFqcn", "magenta", "map", "marker", "markerSimpleName", "maxLen", "maxLength",
      "mdc", "method", "nano", "notEmpty", "pid", "processId", "rEx", "rException", "rThrowable",
      "red", "replace", "threadId", "threadPriority", "tid", "tp",
    }

    def parse(pattern : String) : Array(PatternFormatter)
      formatters = [] of PatternFormatter
      literal = [] of Char
      chars = pattern.chars
      i = 0

      flush = -> {
        unless literal.empty?
          formatters << PatternFormatter.new(LiteralPatternConverter.new(literal.join))
          literal.clear
        end
      }

      while i < chars.size
        char = chars[i]
        if char != '%'
          literal << char
          i += 1
          next
        end

        i += 1
        raise ConfigurationError.new("Pattern ends with '%': #{pattern}") if i >= chars.size
        if chars[i] == '%'
          literal << '%'
          i += 1
          next
        end

        info, i = read_formatting_info(chars, i, pattern)
        name, rest, i = read_converter_name(chars, i, pattern)

        # Options belong to the converter only when its name is not followed by literal text.
        options = [] of String
        if rest.empty?
          while chars[i]? == '{'
            option, i = read_option(chars, i, pattern)
            options << option
          end
        end

        flush.call
        formatters << PatternFormatter.new(build_converter(name, options), info)
        literal.concat(rest.chars)
      end
      flush.call
      formatters
    end

    # Format modifiers: `[-][min][.[-]max]`.
    private def read_formatting_info(chars : Array(Char), i : Int32, pattern : String) : {FormattingInfo, Int32}
      left_align = false
      if chars[i]? == '-'
        left_align = true
        i += 1
      end
      min, i = read_int(chars, i, pattern)
      max = Int32::MAX
      left_truncate = true
      if chars[i]? == '.'
        i += 1
        if chars[i]? == '-'
          left_truncate = false
          i += 1
        end
        value, i = read_int(chars, i, pattern)
        max = value || raise ConfigurationError.new("Missing maximum width after '.' in: #{pattern}")
      end
      {FormattingInfo.new(left_align, min || 0, max, left_truncate), i}
    end

    # Reads the letters at *i* and returns the longest known converter name
    # they start with, plus the remaining letters (literal text).
    private def read_converter_name(chars : Array(Char), i : Int32, pattern : String) : {String, String, Int32}
      start = i
      while i < chars.size && chars[i].ascii_letter?
        i += 1
      end
      word = chars[start...i].join
      len = word.size
      while len > 0 && !known_converter?(word[0, len])
        len -= 1
      end
      raise ConfigurationError.new("Unrecognized conversion specifier '%#{word}' in: #{pattern}") if len == 0
      if unsupported = UNSUPPORTED_CONVERTERS.find { |name| name.size > len && word.starts_with?(name) }
        raise ConfigurationError.new("Unsupported conversion specifier '%#{unsupported}' in: #{pattern}")
      end
      {word[0, len], word[len..], i}
    end

    private def read_int(chars : Array(Char), i : Int32, pattern : String) : {Int32?, Int32}
      start = i
      while i < chars.size && chars[i].ascii_number?
        i += 1
      end
      return {nil, i} if i == start
      digits = chars[start...i].join
      {digits.to_i? || raise(ConfigurationError.new("Width out of range '#{digits}' in: #{pattern}")), i}
    end

    private def read_option(chars : Array(Char), i : Int32, pattern : String) : {String, Int32}
      depth = 0
      start = i + 1
      while i < chars.size
        case chars[i]
        when '{' then depth += 1
        when '}'
          depth -= 1
          return {chars[start...i].join, i + 1} if depth == 0
        end
        i += 1
      end
      raise ConfigurationError.new("Unterminated '{' in: #{pattern}")
    end

    private def known_converter?(name : String) : Bool
      case name
      when "d", "date",
           "p", "level",
           "c", "logger",
           "m", "msg", "message",
           "n",
           "t", "thread", "tn", "threadName",
           "ex", "exception", "throwable",
           "F", "file",
           "L", "line",
           "r", "relative"
        true
      else
        false
      end
    end

    private def build_converter(name : String, options : Array(String)) : PatternConverter
      case name
      when "d", "date"                       then DatePatternConverter.new(options)
      when "p", "level"                      then LevelPatternConverter.new
      when "c", "logger"                     then LoggerPatternConverter.new(options[0]?)
      when "m", "msg", "message"             then MessagePatternConverter.new
      when "n"                               then LineSeparatorPatternConverter.new
      when "t", "thread", "tn", "threadName" then ThreadNamePatternConverter.new
      when "ex", "exception", "throwable"    then ThrowablePatternConverter.new(options[0]?)
      when "F", "file"                       then FileLocationPatternConverter.new
      when "L", "line"                       then LineLocationPatternConverter.new
      when "r", "relative"                   then RelativeTimePatternConverter.new
      else
        raise ConfigurationError.new("Unrecognized conversion specifier '%#{name}'")
      end
    end
  end
end
