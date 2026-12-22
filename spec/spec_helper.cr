require "spec"
require "file_utils"
require "../src/log4cr"

SPEC_TMP = File.join(__DIR__, "tmp")

# Files written by an example go under SPEC_TMP and are removed after it.
Spec.after_each { FileUtils.rm_rf(SPEC_TMP) }

# Builds a context whose root logs to an in-memory IO.
def memory_context(pattern = "%p %c - %m%n", level = Log4cr::Level::DEBUG)
  io = IO::Memory.new
  config = Log4cr::Configuration.new
  config.add_appender(Log4cr::OutputStreamAppender.new("Mem", io, Log4cr::PatternLayout.new(pattern)))
  config.root(level, ["Mem"])
  {Log4cr::LoggerContext.new(config), io}
end

def make_event(message = "hello", *, logger = "com.example.Foo", level = Log4cr::Level::INFO,
               time = Time.local(2026, 3, 4, 5, 6, 7, nanosecond: 89_000_000, location: Time::Location::UTC),
               thrown : Exception? = nil, file = "/src/app/foo.cr", line = 42)
  Log4cr::LogEvent.new(logger, level, Log4cr::SimpleMessage.new(message), thrown, time, "main", file, line)
end

def render(pattern : String, event = make_event, **opts) : String
  Log4cr::PatternLayout.new(pattern, **opts).to_serializable(event)
end

# Returns what log4cr reports (normally on STDERR) while the block runs.
def capture_status(&) : String
  previous = Log4cr.status_io
  io = IO::Memory.new
  Log4cr.status_io = io
  yield
  io.to_s
ensure
  Log4cr.status_io = previous if previous
end
