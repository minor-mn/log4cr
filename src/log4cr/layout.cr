module Log4cr
  # Turns a `LogEvent` into text, equivalent of Log4j's `Layout`.
  abstract class Layout
    abstract def format(event : LogEvent, io : IO) : Nil

    def to_serializable(event : LogEvent) : String
      String.build { |io| format(event, io) }
    end
  end
end
