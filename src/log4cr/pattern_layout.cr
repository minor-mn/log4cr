module Log4cr
  # Formats events with a conversion pattern, equivalent of Log4j's `PatternLayout`.
  #
  # Supported specifiers: `%d %p %c %m %n %t %ex %F %L %r %%` (and their long
  # names), with format modifiers like `%-5p`, `%20.30c`, `%.-10m`.
  #
  # When *always_write_exceptions* is true (default) and the pattern has no
  # throwable converter, the exception is appended after the formatted text.
  class PatternLayout < Layout
    DEFAULT_CONVERSION_PATTERN = "%m%n"
    SIMPLE_CONVERSION_PATTERN  = "%d [%t] %p %c - %m%n"
    TTCC_CONVERSION_PATTERN    = "%r [%t] %p %c - %m%n"

    getter conversion_pattern : String
    getter? always_write_exceptions : Bool
    @formatters : Array(PatternFormatter)

    def initialize(@conversion_pattern : String = DEFAULT_CONVERSION_PATTERN, *, @always_write_exceptions : Bool = true)
      @formatters = PatternParser.parse(@conversion_pattern)
      if @always_write_exceptions && @formatters.none?(&.converter.handles_throwable?)
        @formatters << PatternFormatter.new(ThrowablePatternConverter.new)
      end
    end

    def format(event : LogEvent, io : IO) : Nil
      @formatters.each &.format(event, io)
    end
  end
end
