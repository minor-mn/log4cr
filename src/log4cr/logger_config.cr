module Log4cr
  # Configuration of one node in the logger hierarchy, equivalent of Log4j's
  # `LoggerConfig`. Loggers without their own config use the nearest ancestor.
  #
  # Names form a hierarchy split on `.` and `::` (`"MyApp::Db"` is a child of
  # `"MyApp"`). The root config's name is `""`.
  class LoggerConfig
    ROOT_NAME = ""

    record AppenderControl, appender : Appender, level : Level?

    getter name : String
    property parent : LoggerConfig?
    property? additive : Bool
    @level : Level?
    @appenders = [] of AppenderControl

    def initialize(@name : String, @level : Level? = nil, *, @additive : Bool = true)
    end

    def root? : Bool
      @name == ROOT_NAME
    end

    # Effective level: own level, else inherited from the parent, else ERROR.
    def level : Level
      @level || parent.try(&.level) || Level::ERROR
    end

    # Level set on this config itself (`nil` means inherited).
    def explicit_level : Level?
      @level
    end

    def level=(@level : Level?)
    end

    # Attaches *appender*. Events less severe than *level* (if given) are not
    # passed to it (an `AppenderRef` with a level in Log4j).
    def add_appender(appender : Appender, level : Level? = nil) : Nil
      remove_appender(appender.name)
      @appenders << AppenderControl.new(appender, level)
    end

    def remove_appender(name : String) : Nil
      @appenders.reject! { |control| control.appender.name == name }
    end

    def appenders : Array(Appender)
      @appenders.map(&.appender)
    end

    # Delivers *event* to this config's appenders and, if additive, to the
    # parent's. Parent levels are not re-checked (same as Log4j).
    def log(event : LogEvent) : Nil
      @appenders.each do |control|
        if (min = control.level) && !event.level.more_specific_than?(min)
          next
        end
        call_appender(control.appender, event)
      end
      if additive? && (p = parent)
        p.log(event)
      end
    end

    private def call_appender(appender : Appender, event : LogEvent) : Nil
      unless appender.started?
        Log4cr.status_error("Attempted to append to non-started appender #{appender.name}")
        return
      end
      appender.append(event)
    rescue ex
      Log4cr.status_error("An exception occurred processing Appender #{appender.name}", ex)
    end

    # Name of the parent node in the hierarchy (`nil` for the root).
    def self.parent_name(name : String) : String?
      return nil if name.empty?
      dot = name.rindex('.')
      colons = name.rindex("::")
      if colons && (dot.nil? || colons > dot)
        name[0, colons]
      elsif dot
        name[0, dot]
      else
        ROOT_NAME
      end
    end
  end
end
