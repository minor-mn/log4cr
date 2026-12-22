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
  # * *timestamp_format*: formats the time as a `"timestamp"` string using a
  #   `DateFormat` pattern, or `"ISO8601"` (`yyyy-MM-dd'T'HH:mm:ss.SSSXXX`).
  #   Takes precedence over *include_time_millis* and `"instant"`.
  # * *additional_fields*: extra string fields added to every event (Log4j's `KeyValuePair`).
  #
  # An additional field may not have the name of a field the layout writes itself.
  # Invalid UTF-8 is replaced by U+FFFD.
  #
  # The exception's `cause` is written as a nested `"cause"` object.
  class JsonLayout < Layout
    ISO8601_PATTERN = "yyyy-MM-dd'T'HH:mm:ss.SSSXXX"

    getter? location_info : Bool
    getter? include_stacktrace : Bool
    getter? stacktrace_as_string : Bool
    getter? include_time_millis : Bool
    getter timestamp_format : String?
    getter additional_fields : Hash(String, String)
    @date_format : DateFormat?

    def initialize(*, @location_info : Bool = false, @include_stacktrace : Bool = true,
                   @stacktrace_as_string : Bool = false, @include_time_millis : Bool = false,
                   @timestamp_format : String? = nil,
                   @additional_fields : Hash(String, String) = {} of String => String)
      if pattern = @timestamp_format
        resolved = pattern.compare("ISO8601", case_insensitive: true) == 0 ? ISO8601_PATTERN : pattern
        @date_format = DateFormat.new(resolved)
      end
      if key = @additional_fields.each_key.find { |name| own_field?(name) }
        raise ConfigurationError.new("JsonLayout: additional field '#{key}' conflicts with a field of the layout")
      end
    end

    def format(event : LogEvent, io : IO) : Nil
      JSON.build(io) do |json|
        json.object do
          write_time(json, event.timestamp)
          json.field "thread", event.thread_name.scrub
          json.field "level", event.level.name
          json.field "loggerName", event.logger_name.scrub
          json.field "message", event.formatted_message.scrub
          if thrown = event.thrown
            json.field("thrown") { write_thrown(json, thrown) }
          end
          write_source(json, event) if location_info?
          @additional_fields.each { |key, value| json.field key.scrub, value.scrub }
        end
      end
      io << '\n'
    end

    private def own_field?(name : String) : Bool
      case name
      when "thread", "level", "loggerName", "message", "thrown" then true
      when "source"                                             then location_info?
      when "timestamp"                                          then !@date_format.nil?
      when "timeMillis"                                         then @date_format.nil? && include_time_millis?
      when "instant"                                            then @date_format.nil? && !include_time_millis?
      else                                                           false
      end
    end

    private def write_time(json : JSON::Builder, time : Time) : Nil
      if format = @date_format
        json.field "timestamp", format.format(time)
      elsif include_time_millis?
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
          json.field "message", message.scrub
        end
        if include_stacktrace? && (frames = ex.backtrace?)
          frames = frames.map(&.scrub)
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
          json.field "file", File.basename(file).scrub if file
          json.field "line", line if line
        end
      end
    end
  end
end
