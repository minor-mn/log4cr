module Log4cr
  # Writes to STDOUT or STDERR, equivalent of Log4j's `ConsoleAppender`.
  class ConsoleAppender < OutputStreamAppender
    enum Target
      SystemOut
      SystemErr

      # Parses `SYSTEM_OUT` / `SYSTEM_ERR` (case-insensitive).
      def self.from_string(value : String) : Target
        case value.upcase
        when "SYSTEM_OUT" then SystemOut
        when "SYSTEM_ERR" then SystemErr
        else                   raise ConfigurationError.new("Invalid console target: #{value}")
        end
      end
    end

    getter target : Target

    def initialize(name : String, layout : Layout = PatternLayout.new, *, @target : Target = Target::SystemOut, immediate_flush : Bool = true)
      super(name, @target.system_out? ? STDOUT : STDERR, layout, immediate_flush: immediate_flush)
    end
  end
end
