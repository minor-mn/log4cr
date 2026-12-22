# Log4cr — a Crystal port of Apache Log4j 2 (core).
#
# ```
# require "log4cr"
#
# class MyService
#   include Log4cr::Loggable
#
#   def run(id)
#     logger.info("processing {}", id)
#   end
# end
# ```
module Log4cr
  VERSION = {{ `shards version #{__DIR__}/..`.chomp.stringify }}

  LINE_SEPARATOR = {% if flag?(:windows) %}"\r\n"{% else %}"\n"{% end %}

  # Raised when a configuration (programmatic, pattern or YAML) is invalid.
  class ConfigurationError < Exception
  end

  @@start_time = Time.utc

  # Time at which the library was loaded; used by `%r` (relative time).
  def self.start_time : Time
    @@start_time
  end

  # Where internal errors and warnings are written.
  class_property status_io : IO = STDERR

  # Reports an internal error (equivalent of Log4j's StatusLogger).
  def self.status_error(message : String, ex : Exception? = nil) : Nil
    write_status("ERROR", message, ex)
  end

  # Reports an internal warning, e.g. an ignored configuration key.
  def self.status_warn(message : String, ex : Exception? = nil) : Nil
    write_status("WARN", message, ex)
  end

  private def self.write_status(level : String, message : String, ex : Exception?) : Nil
    io = status_io
    io << "log4cr " << level << ' ' << message
    io << ": " << ex.class.name << ": " << ex.message if ex
    io << '\n'
    io.flush
  end

  # Builds a new `Configuration`, yields it, and installs it into the global context.
  #
  # ```
  # Log4cr.configure do |config|
  #   config.add_appender Log4cr::ConsoleAppender.new("Console", Log4cr::PatternLayout.new("%d %-5p %c - %m%n"))
  #   config.root level: Log4cr::Level::INFO, appenders: ["Console"]
  # end
  # ```
  def self.configure(& : Configuration ->) : LoggerContext
    config = Configuration.new
    yield config
    Configurator.configure(config)
  end
end

require "./log4cr/level"
require "./log4cr/message"
require "./log4cr/log_event"
require "./log4cr/date_format"
require "./log4cr/layout"
require "./log4cr/pattern_converters"
require "./log4cr/pattern_parser"
require "./log4cr/pattern_layout"
require "./log4cr/json_layout"
require "./log4cr/appender"
require "./log4cr/output_stream_appender"
require "./log4cr/console_appender"
require "./log4cr/file_appender"
require "./log4cr/rolling_file_appender"
require "./log4cr/logger_config"
require "./log4cr/configuration"
require "./log4cr/default_configuration"
require "./log4cr/yaml_configuration"
require "./log4cr/configuration_factory"
require "./log4cr/logger_context"
require "./log4cr/logger"
require "./log4cr/log_manager"
require "./log4cr/configurator"
require "./log4cr/loggable"
