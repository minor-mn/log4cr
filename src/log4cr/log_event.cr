module Log4cr
  # A single logging event, equivalent of `org.apache.logging.log4j.core.LogEvent`.
  class LogEvent
    getter logger_name : String
    getter level : Level
    getter message : Message
    getter thrown : Exception?
    getter timestamp : Time
    getter thread_name : String
    getter source_file : String?
    getter source_line : Int32?

    def initialize(@logger_name : String, @level : Level, @message : Message,
                   @thrown : Exception? = nil, @timestamp : Time = Time.local,
                   @thread_name : String = LogEvent.current_thread_name,
                   @source_file : String? = nil, @source_line : Int32? = nil)
    end

    def formatted_message : String
      message.formatted_message
    end

    # Name of the current fiber (Crystal's equivalent of a Java thread).
    def self.current_thread_name : String
      fiber = Fiber.current
      fiber.name || "fiber-#{fiber.object_id}"
    end
  end
end
