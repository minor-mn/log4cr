module Log4cr
  # The logging API, equivalent of `org.apache.logging.log4j.Logger`.
  #
  # ```
  # logger = Log4cr::LogManager.get_logger(MyApp::Db)
  # logger.info("Hello")
  # logger.debug("user={} id={}", name, id)   # {} placeholders
  # logger.error("query failed: {}", sql, ex) # trailing exception -> stack trace
  # logger.error("query failed", exception: ex)
  # logger.debug { expensive_dump } # evaluated only if enabled
  # ```
  #
  # Every call records the caller's file and line (`%F`, `%L`).
  class Logger
    getter name : String
    getter context : LoggerContext
    @logger_config : LoggerConfig
    @level : Level

    def initialize(@context : LoggerContext, @name : String, logger_config : LoggerConfig)
      @logger_config = logger_config
      @level = logger_config.level
    end

    # Effective level of this logger.
    def level : Level
      @level
    end

    # Sets this logger's level in the active configuration (creating a
    # `LoggerConfig` for it if needed). `nil` restores inheritance.
    def level=(level : Level?) : Level?
      @context.set_level(@name, level)
      level
    end

    def logger_config : LoggerConfig
      @logger_config
    end

    # :nodoc:
    def update_config(config : LoggerConfig) : Nil
      @logger_config = config
      @level = config.level
    end

    def enabled?(level : Level) : Bool
      level.int_level > 0 && level.int_level <= @level.int_level
    end

    # Logs *message* at *level*. A `String` with extra arguments is treated as
    # a `{}` pattern; any other object is converted with `to_s`.
    def log(level : Level, message, *args, exception : Exception? = nil, file : String = __FILE__, line : Int32 = __LINE__) : Nil
      return unless enabled?(level)
      dispatch(level, build_message(message, args), exception, file, line)
    end

    # Logs the block's value at *level*; the block runs only if enabled.
    def log(level : Level, *, exception : Exception? = nil, file : String = __FILE__, line : Int32 = __LINE__, &) : Nil
      return unless enabled?(level)
      dispatch(level, build_message(yield, Tuple.new), exception, file, line)
    end

    {% for name in %w(trace debug info warn error fatal) %}
      {% level = "Level::#{name.upcase.id}".id %}

      def {{name.id}}(message, *args, exception : Exception? = nil, file : String = __FILE__, line : Int32 = __LINE__) : Nil
        log({{level}}, message, *args, exception: exception, file: file, line: line)
      end

      def {{name.id}}(*, exception : Exception? = nil, file : String = __FILE__, line : Int32 = __LINE__, &) : Nil
        log({{level}}, exception: exception, file: file, line: line) { yield }
      end

      def {{name.id}}_enabled? : Bool
        enabled?({{level}})
      end
    {% end %}

    private def dispatch(level : Level, message : Message, exception : Exception?, file : String, line : Int32) : Nil
      event = LogEvent.new(@name, level, message, exception || message.throwable,
        Time.local, LogEvent.current_thread_name, file, line)
      @logger_config.log(event)
    end

    private def build_message(message : Message, args : Tuple) : Message
      message
    end

    private def build_message(message : String, args : Tuple) : Message
      return SimpleMessage.new(message) if args.empty?
      params = Array(ParameterizedMessage::Parameter).new(args.size)
      args.each { |arg| params << ParameterizedMessage.parameter(arg) }
      ParameterizedMessage.new(message, params)
    end

    private def build_message(message, args : Tuple) : Message
      ObjectMessage.new(message)
    end
  end
end
