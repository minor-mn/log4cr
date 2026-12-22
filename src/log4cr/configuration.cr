module Log4cr
  # A set of appenders and logger configs, equivalent of Log4j's `Configuration`.
  #
  # ```
  # config = Log4cr::Configuration.new
  # config.add_appender Log4cr::FileAppender.new("File", "logs/app.log", Log4cr::PatternLayout.new("%d %-5p %c - %m%n"))
  # config.root level: Log4cr::Level::INFO, appenders: ["File"]
  # config.add_logger "MyApp::Db", level: Log4cr::Level::DEBUG
  # Log4cr::Configurator.configure(config)
  # ```
  class Configuration
    getter root_logger : LoggerConfig
    getter? started : Bool = false
    @appenders = {} of String => Appender
    @loggers = {} of String => LoggerConfig

    def initialize
      @root_logger = LoggerConfig.new(LoggerConfig::ROOT_NAME, Level::ERROR)
      @loggers[LoggerConfig::ROOT_NAME] = @root_logger
    end

    def appenders : Hash(String, Appender)
      @appenders.dup
    end

    # All logger configs keyed by name, including the root (`""`).
    def loggers : Hash(String, LoggerConfig)
      @loggers.dup
    end

    def add_appender(appender : Appender) : Appender
      @appenders[appender.name] = appender
      appender.start if started? && !appender.started?
      appender
    end

    def appender?(name : String) : Appender?
      @appenders[name]?
    end

    def appender(name : String) : Appender
      appender?(name) || raise ConfigurationError.new("No appender named '#{name}'")
    end

    # Sets the root level and/or attaches appenders (by name) to the root.
    def root(level : Level? = nil, appenders : Enumerable(String) = [] of String) : LoggerConfig
      @root_logger.level = level if level
      appenders.each { |name| @root_logger.add_appender(appender(name)) }
      @root_logger
    end

    def add_logger(config : LoggerConfig) : LoggerConfig
      if config.root?
        raise ConfigurationError.new("Use #root_logger to configure the root logger")
      end
      @loggers[config.name] = config
      refresh_parents
      config
    end

    def add_logger(name : String, level : Level? = nil, *, additive : Bool = true, appenders : Enumerable(String) = [] of String) : LoggerConfig
      config = LoggerConfig.new(name, level, additive: additive)
      appenders.each { |appender_name| config.add_appender(appender(appender_name)) }
      add_logger(config)
    end

    def remove_logger(name : String) : Nil
      return if name == LoggerConfig::ROOT_NAME
      @loggers.delete(name)
      refresh_parents
    end

    # The config registered under exactly *name*.
    def logger_config?(name : String) : LoggerConfig?
      @loggers[name]?
    end

    # The config that applies to a logger named *name*: the exact match or the
    # nearest configured ancestor (ultimately the root).
    def get_logger_config(name : String) : LoggerConfig
      current = name
      loop do
        if config = @loggers[current]?
          return config
        end
        current = LoggerConfig.parent_name(current) || return @root_logger
      end
    end

    # Starts the appenders that are not running yet. If one fails, those started
    # by this call are stopped again and the exception is raised.
    def start : Nil
      newly_started = [] of Appender
      begin
        @appenders.each_value do |appender|
          next if appender.started?
          appender.start
          newly_started << appender
        end
      rescue ex
        newly_started.each { |appender| stop_appender(appender) }
        raise ex
      end
      @started = true
    end

    # Stops the appenders, except those also used by *successor* (the
    # configuration replacing this one). An appender that fails to stop is
    # reported and does not keep the others from stopping.
    def stop(successor : Configuration? = nil) : Nil
      @appenders.each_value do |appender|
        stop_appender(appender) unless successor.try(&.uses?(appender))
      end
      @started = false
    end

    protected def uses?(appender : Appender) : Bool
      @appenders.each_value.any?(&.same?(appender))
    end

    private def stop_appender(appender : Appender) : Nil
      appender.stop
    rescue ex
      Log4cr.status_error("Unable to stop appender #{appender.name}", ex)
    end

    private def refresh_parents : Nil
      @loggers.each_value do |config|
        next if config.root?
        parent_name = LoggerConfig.parent_name(config.name).not_nil!
        config.parent = get_logger_config(parent_name)
      end
    end
  end
end
