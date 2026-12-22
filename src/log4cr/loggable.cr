module Log4cr
  # Adds `logger` class and instance methods returning a logger named after
  # the including type (the equivalent of
  # `private static final Logger LOGGER = LogManager.getLogger();`).
  #
  # ```
  # class MyApp::Db
  #   include Log4cr::Loggable
  #
  #   def connect
  #     logger.info("connecting")
  #   end
  # end
  # ```
  #
  # When included in a module, the types including that module get their own
  # logger too.
  module Loggable
    # :nodoc:
    macro __define_logger(type_name)
      private module Log4crLoggerCache
        @@logger : ::Log4cr::Logger?

        def self.get(name : String) : ::Log4cr::Logger
          context = ::Log4cr::LogManager.context
          cached = @@logger
          if cached && cached.context.same?(context)
            cached
          else
            @@logger = context.get_logger(name)
          end
        end
      end

      def self.logger : ::Log4cr::Logger
        Log4crLoggerCache.get({{ type_name }})
      end
    end

    macro included
      ::Log4cr::Loggable.__define_logger({{ @type.name.stringify }})

      def logger : ::Log4cr::Logger
        self.class.logger
      end

      {% if @type.module? %}
        macro included
          include ::Log4cr::Loggable
        end
      {% end %}

      macro inherited
        {% verbatim do %}
          ::Log4cr::Loggable.__define_logger({{ @type.name.stringify }})
        {% end %}
      end
    end
  end
end
