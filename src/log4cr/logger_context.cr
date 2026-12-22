module Log4cr
  # Owns the active configuration and the logger instances, equivalent of
  # Log4j's `LoggerContext`. Replacing the configuration updates existing
  # loggers in place.
  class LoggerContext
    getter configuration : Configuration
    getter? stopped : Bool = false
    @loggers = {} of String => Logger
    @mutex = Mutex.new

    def initialize(configuration : Configuration = DefaultConfiguration.new)
      @configuration = configuration
      configuration.start unless configuration.started?
    end

    def get_logger(name : String) : Logger
      @mutex.synchronize do
        @loggers[name] ||= Logger.new(self, name, @configuration.get_logger_config(name))
      end
    end

    def has_logger?(name : String) : Bool
      @mutex.synchronize { @loggers.has_key?(name) }
    end

    def loggers : Array(Logger)
      @mutex.synchronize { @loggers.values }
    end

    # Installs *config*: starts it, re-binds every logger, then stops the old one
    # (except the appenders both of them use).
    def configuration=(config : Configuration) : Configuration
      old = @mutex.synchronize do
        config.start unless config.started?
        previous = @configuration
        @configuration = config
        @stopped = false
        refresh_loggers
        previous
      end
      old.stop(successor: config) unless old.same?(config)
      config
    end

    # Sets the level of the config named exactly *name*, creating an additive
    # config for it if needed (like `Configurator.setLevel`). `nil` makes a
    # non-root logger inherit its parent's level again.
    def set_level(name : String, level : Level?) : Nil
      @mutex.synchronize do
        if config = @configuration.logger_config?(name)
          config.level = level
        else
          @configuration.add_logger(LoggerConfig.new(name, level))
        end
        refresh_loggers
      end
    end

    # Re-binds loggers after the configuration was modified directly.
    def update_loggers : Nil
      @mutex.synchronize { refresh_loggers }
    end

    # Starts the configuration again after `stop`.
    def start : Nil
      @mutex.synchronize do
        @configuration.start unless @configuration.started?
        @stopped = false
      end
    end

    def stop : Nil
      @mutex.synchronize do
        @configuration.stop
        @stopped = true
      end
    end

    private def refresh_loggers : Nil
      @loggers.each { |name, logger| logger.update_config(@configuration.get_logger_config(name)) }
    end
  end
end
