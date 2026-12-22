module Log4cr
  # Writes formatted events to an `IO`, equivalent of Log4j's
  # `OutputStreamAppender`. The IO is not closed on `stop`.
  class OutputStreamAppender < Appender
    getter? immediate_flush : Bool
    @io : IO?
    @mutex = Mutex.new

    def initialize(name : String, io : IO?, layout : Layout = PatternLayout.new, *, @immediate_flush : Bool = true)
      super(name, layout)
      @io = io
    end

    def append(event : LogEvent) : Nil
      data = layout.to_serializable(event)
      @mutex.synchronize { write(data) }
    end

    # Writes already formatted *data*; called with the mutex held.
    private def write(data : String) : Nil
      io = @io || raise IO::Error.new("Appender #{name} has no output stream")
      io << data
      io.flush if @immediate_flush
    end

    def stop : Nil
      @mutex.synchronize { @io.try &.flush }
    ensure
      super
    end
  end
end
