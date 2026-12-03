module Log4cr
  # Entry point for obtaining loggers, equivalent of Log4j's `LogManager`.
  #
  # The global `LoggerContext` is created on first use from
  # `ConfigurationFactory`, and shut down automatically at exit.
  module LogManager
    ROOT_LOGGER_NAME = LoggerConfig::ROOT_NAME

    @@context : LoggerContext?
    @@mutex = Mutex.new
    @@exit_hook = false

    def self.context : LoggerContext
      @@context || @@mutex.synchronize { @@context ||= create_context(ConfigurationFactory.configuration) }
    end

    def self.get_logger(name : String) : Logger
      context.get_logger(name)
    end

    # Logger named after *type* (e.g. `"MyApp::Db"`).
    def self.get_logger(type : Class) : Logger
      get_logger(type.name)
    end

    def self.root_logger : Logger
      get_logger(ROOT_LOGGER_NAME)
    end

    # Installs *config* into the global context (creating it if needed).
    def self.install(config : Configuration) : LoggerContext
      @@mutex.synchronize do
        if ctx = @@context
          ctx.configuration = config
          ctx
        else
          @@context = create_context(config)
        end
      end
    end

    # Stops the global context (flushing and closing appenders). A new
    # context is created on the next `get_logger`.
    def self.shutdown : Nil
      @@mutex.synchronize do
        @@context.try &.stop
        @@context = nil
      end
    end

    private def self.create_context(config : Configuration) : LoggerContext
      unless @@exit_hook
        @@exit_hook = true
        at_exit { LogManager.shutdown }
      end
      LoggerContext.new(config)
    end
  end
end
