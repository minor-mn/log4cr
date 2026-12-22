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
    # Was the context stopped by the exit hook (rather than by `shutdown`)?
    @@stopped_at_exit = false

    def self.context : LoggerContext
      if (ctx = @@context) && !@@stopped_at_exit
        return ctx
      end
      @@mutex.synchronize do
        if ctx = @@context
          resume(ctx) if @@stopped_at_exit
          ctx
        else
          @@context = create_default_context
        end
      end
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
          @@stopped_at_exit = false
          register_exit_hook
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
        @@stopped_at_exit = false
      end
    end

    # :nodoc:
    #
    # Unlike `shutdown` this keeps the context: `at_exit` handlers registered
    # before ours run later and may still log, which resumes the same configuration.
    def self.stop_at_exit : Nil
      @@mutex.synchronize do
        @@exit_hook = false
        if ctx = @@context
          ctx.stop
          @@stopped_at_exit = true
        end
      end
    end

    private def self.create_context(config : Configuration) : LoggerContext
      ctx = LoggerContext.new(config)
      register_exit_hook
      ctx
    end

    private def self.create_default_context : LoggerContext
      create_context(ConfigurationFactory.configuration)
    rescue ex
      Log4cr.status_error("Unable to start the configuration, using the default one", ex)
      create_context(DefaultConfiguration.new)
    end

    private def self.resume(ctx : LoggerContext) : Nil
      begin
        ctx.start
      rescue ex
        Log4cr.status_error("Unable to restart the configuration, using the default one", ex)
        ctx.configuration = DefaultConfiguration.new
      end
      @@stopped_at_exit = false
      register_exit_hook
    end

    # A handler added while the exit handlers are running runs next, so a
    # resumed context is stopped as well.
    private def self.register_exit_hook : Nil
      return if @@exit_hook
      @@exit_hook = true
      at_exit { LogManager.stop_at_exit }
    end
  end
end
