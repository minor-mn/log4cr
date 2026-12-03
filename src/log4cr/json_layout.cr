require "json"

module Log4cr
  # Formats each event as one compact JSON object followed by `\n`, i.e.
  # NDJSON / JSON Lines. Field names follow Log4j's `JsonLayout` (as used
  # with `compact="true" eventEol="true"`):
  #
  # ```json
  # {"instant":{"epochSecond":1772600767,"nanoOfSecond":89000000},"thread":"main","level":"ERROR","loggerName":"MyApp::Db","message":"query failed","thrown":{"name":"IO::Error","message":"connection lost","extendedStackTrace":["src/db.cr:9:7 in 'query'"]}}
  # ```
  #
  # * *location_info*: adds `"source":{"file":...,"line":...}`.
  # * *include_stacktrace*: when false, `thrown` has no `extendedStackTrace`.
  # * *stacktrace_as_string*: `extendedStackTrace` as one string instead of an array of frames.
  # * *include_time_millis*: `"timeMillis"` instead of `"instant"`.
  # * *additional_fields*: extra string fields added to every event (Log4j's `KeyValuePair`).
  #
  # The exception's `cause` is written as a nested `"cause"` object.
  class JsonLayout < Layout
    getter? location_info : Bool
    getter? include_stacktrace : Bool
    getter? stacktrace_as_string : Bool
    getter? include_time_millis : Bool
    getter additional_fields : Hash(String, String)

    def initialize(*, @location_info : Bool = false, @include_stacktrace : Bool = true,
                   @stacktrace_as_string : Bool = false, @include_time_millis : Bool = false,
                   @additional_fields : Hash(String, String) = {} of String => String)
    end

    def format(event : LogEvent, io : IO) : Nil
      JSON.build(io) do |json|
        json.object do
          write_time(json, event.timestamp)
          json.field "thread", event.thread_name
          json.field "level", event.level.name
          json.field "loggerName", event.logger_name
          json.field "message", event.formatted_message
          if thrown = event.thrown
            json.field("thrown") { write_thrown(json, thrown) }
          end
          write_source(json, event) if location_info?
          @additional_fields.each { |key, value| json.field key, value }
        end
      end
      io << '\n'
    end

    private def write_time(json : JSON::Builder, time : Time) : Nil
      if include_time_millis?
        json.field "timeMillis", time.to_unix_ms
      else
        json.field "instant" do
          json.object do
            json.field "epochSecond", time.to_unix
            json.field "nanoOfSecond", time.nanosecond
          end
        end
      end
    end

    private def write_thrown(json : JSON::Builder, ex : Exception) : Nil
      json.object do
        json.field "name", ex.class.name
        if message = ex.message
          json.field "message", message
        end
        if include_stacktrace? && (frames = ex.backtrace?)
          if stacktrace_as_string?
            json.field "extendedStackTrace", frames.join('\n')
          else
            json.field "extendedStackTrace", frames
          end
        end
        if cause = ex.cause
          json.field("cause") { write_thrown(json, cause) }
        end
      end
    end

    private def write_source(json : JSON::Builder, event : LogEvent) : Nil
      file = event.source_file
      line = event.source_line
      return unless file || line
      json.field "source" do
        json.object do
          json.field "file", File.basename(file) if file
          json.field "line", line if line
        end
      end
    end
  end
end
