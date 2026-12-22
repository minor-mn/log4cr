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
    # a `{}` pattern; any other object is converted with `to_s` and may be
    # followed by an exception (`logger.error(object, ex)`).
    def log(level : Level, message : Message, *, exception : Exception? = nil, file : String = __FILE__, line : Int32 = __LINE__) : Nil
      return unless enabled?(level)
      dispatch(level, message, exception, file, line)
    end

    def log(level : Level, message : String, *, exception : Exception? = nil, file : String = __FILE__, line : Int32 = __LINE__) : Nil
      return unless enabled?(level)
      dispatch(level, SimpleMessage.new(message), exception, file, line)
    end

    def log(level : Level, message : String, first_arg, *rest_args, exception : Exception? = nil, file : String = __FILE__, line : Int32 = __LINE__) : Nil
      return unless enabled?(level)
      params = Array(ParameterizedMessage::Parameter).new(rest_args.size + 1)
      params << ParameterizedMessage.parameter(first_arg)
      rest_args.each { |arg| params << ParameterizedMessage.parameter(arg) }
      dispatch_parameterized(level, message, params, exception, file, line)
    end

    def log(level : Level, message, *args, exception : Exception? = nil, file : String = __FILE__, line : Int32 = __LINE__) : Nil
      return unless enabled?(level)
      dispatch(level, build_single_message(message), exception || trailing_exception(*args), file, line)
    end

    # Logs the block's value at *level*; the block runs only if enabled.
    def log(level : Level, *, exception : Exception? = nil, file : String = __FILE__, line : Int32 = __LINE__, &) : Nil
      return unless enabled?(level)
      dispatch(level, build_single_message(yield), exception, file, line)
    end

    {% for name in %w(trace debug info warn error fatal) %}
      {% level = "Level::#{name.upcase.id}".id %}

      def {{name.id}}(message : Message, *, exception : Exception? = nil, file : String = __FILE__, line : Int32 = __LINE__) : Nil
        return unless enabled?({{level}})
        dispatch({{level}}, message, exception, file, line)
      end

      def {{name.id}}(message : String, *, exception : Exception? = nil, file : String = __FILE__, line : Int32 = __LINE__) : Nil
        return unless enabled?({{level}})
        dispatch({{level}}, SimpleMessage.new(message), exception, file, line)
      end

      def {{name.id}}(message : String, first_arg, *rest_args, exception : Exception? = nil, file : String = __FILE__, line : Int32 = __LINE__) : Nil
        return unless enabled?({{level}})
        params = Array(ParameterizedMessage::Parameter).new(rest_args.size + 1)
        params << ParameterizedMessage.parameter(first_arg)
        rest_args.each { |arg| params << ParameterizedMessage.parameter(arg) }
        dispatch_parameterized({{level}}, message, params, exception, file, line)
      end

      def {{name.id}}(message, *args, exception : Exception? = nil, file : String = __FILE__, line : Int32 = __LINE__) : Nil
        return unless enabled?({{level}})
        dispatch({{level}}, build_single_message(message), exception || trailing_exception(*args), file, line)
      end

      def {{name.id}}(*, exception : Exception? = nil, file : String = __FILE__, line : Int32 = __LINE__, &) : Nil
        return unless enabled?({{level}})
        dispatch({{level}}, build_single_message(yield), exception, file, line)
      end

      def {{name.id}}_enabled? : Bool
        enabled?({{level}})
      end
    {% end %}

    private def dispatch_parameterized(
      level : Level,
      message : String,
      params : Array(ParameterizedMessage::Parameter),
      exception : Exception?,
      file : String,
      line : Int32,
    ) : Nil
      dispatch(level, ParameterizedMessage.new(message, params), exception, file, line)
    end

    private def dispatch(level : Level, message : Message, exception : Exception?, file : String, line : Int32) : Nil
      event = LogEvent.new(@name, level, message, exception || message.throwable,
        Time.local, LogEvent.current_thread_name, file, line)
      @logger_config.log(event)
    end

    # The exception passed as the last argument after a non-`String` message.
    private def trailing_exception(*args) : Exception?
      args.last?.as?(Exception)
    end

    private def trailing_exception : Exception?
      nil
    end

    private def build_single_message(message : Message) : Message
      message
    end

    private def build_single_message(message : String) : Message
      SimpleMessage.new(message)
    end

    private def build_single_message(message) : Message
      ObjectMessage.new(message)
    end
  end
end
