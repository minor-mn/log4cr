module Log4cr
  # Parses Log4j conversion patterns such as `%d{HH:mm:ss} [%t] %-5level %c{1} - %m%n`.
  module PatternParser
    extend self

    # Builds a converter from the `{...}` options that follow its name.
    alias Factory = Array(String) -> PatternConverter

    # Every name of each conversion specifier and how to build its converter.
    FACTORIES = {
      {"d", "date"}                       => Factory.new { |options| DatePatternConverter.new(options) },
      {"p", "level"}                      => Factory.new { |_options| LevelPatternConverter.new },
      {"c", "logger"}                     => Factory.new { |options| LoggerPatternConverter.new(options[0]?) },
      {"m", "msg", "message"}             => Factory.new { |_options| MessagePatternConverter.new },
      {"n"}                               => Factory.new { |_options| LineSeparatorPatternConverter.new },
      {"t", "thread", "tn", "threadName"} => Factory.new { |_options| ThreadNamePatternConverter.new },
      {"ex", "exception", "throwable"}    => Factory.new { |options| ThrowablePatternConverter.new(options[0]?) },
      {"F", "file"}                       => Factory.new { |_options| FileLocationPatternConverter.new },
      {"L", "line"}                       => Factory.new { |_options| LineLocationPatternConverter.new },
      {"r", "relative"}                   => Factory.new { |_options| RelativeTimePatternConverter.new },
    }

    # `FACTORIES` keyed by each single name.
    CONVERTERS = FACTORIES.each_with_object({} of String => Factory) do |(names, factory), converters|
      names.each { |name| converters[name] = factory }
    end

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
        formatters << PatternFormatter.new(CONVERTERS[name].call(options), info)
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
      min, i = read_int(chars, i)
      max = Int32::MAX
      left_truncate = true
      if chars[i]? == '.'
        i += 1
        if chars[i]? == '-'
          left_truncate = false
          i += 1
        end
        value, i = read_int(chars, i)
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
      while len > 0 && !CONVERTERS.has_key?(word[0, len])
        len -= 1
      end
      raise ConfigurationError.new("Unrecognized conversion specifier '%#{word}' in: #{pattern}") if len == 0
      {word[0, len], word[len..], i}
    end

    private def read_int(chars : Array(Char), i : Int32) : {Int32?, Int32}
      start = i
      while i < chars.size && chars[i].ascii_number?
        i += 1
      end
      return {nil, i} if i == start
      {chars[start...i].join.to_i, i}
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
  end
end
