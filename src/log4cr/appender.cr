module Log4cr
  # Destination of log events, equivalent of Log4j's `Appender`.
  #
  # A configuration starts its appenders when it is installed and stops them
  # when it is replaced or shut down.
  abstract class Appender
    getter name : String
    getter layout : Layout
    getter? started : Bool = false

    def initialize(@name : String, @layout : Layout = PatternLayout.new)
    end

    abstract def append(event : LogEvent) : Nil

    def start : Nil
      @started = true
    end

    def stop : Nil
      @started = false
    end
  end
end
