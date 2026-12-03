module Log4cr
  # Used when no configuration file is found: ERROR level, console output
  # (same defaults as Log4j's `DefaultConfiguration`).
  class DefaultConfiguration < Configuration
    DEFAULT_PATTERN = "%d{HH:mm:ss.SSS} [%t] %-5level %logger{36} - %msg%n"

    def initialize
      super
      add_appender(ConsoleAppender.new("Console", PatternLayout.new(DEFAULT_PATTERN)))
      root(Level::ERROR, ["Console"])
    end
  end
end
