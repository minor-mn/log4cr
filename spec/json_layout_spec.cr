require "./spec_helper"

private def raised(ex : Exception) : Exception
  raise ex
rescue e
  e
end

private def json_line(event = make_event, layout = Log4cr::JsonLayout.new) : String
  layout.to_serializable(event)
end

private def parse(line : String) : JSON::Any
  JSON.parse(line)
end

describe Log4cr::JsonLayout do
  it "writes one compact object per line with Log4j field names" do
    line = json_line
    line.should end_with("\n")
    line.count('\n').should eq(1)
    line.should eq(
      %({"instant":{"epochSecond":#{make_event.timestamp.to_unix},"nanoOfSecond":89000000},) +
      %("thread":"main","level":"INFO","loggerName":"com.example.Foo","message":"hello"}\n))
  end

  it "keeps multi-line messages and special characters on one line" do
    line = json_line(make_event("line1\nline2 \"quoted\" \t tab"))
    line.count('\n').should eq(1)
    parse(line)["message"].as_s.should eq("line1\nline2 \"quoted\" \t tab")
  end

  it "writes the exception with its stack trace and cause" do
    ex = raised(IO::Error.new("bad", cause: Exception.new("root")))
    thrown = parse(json_line(make_event(thrown: ex)))["thrown"]
    thrown["name"].as_s.should eq("IO::Error")
    thrown["message"].as_s.should eq("bad")
    thrown["extendedStackTrace"].as_a.should_not be_empty
    thrown["cause"]["name"].as_s.should eq("Exception")
    thrown["cause"]["message"].as_s.should eq("root")
    thrown["cause"]["extendedStackTrace"]?.should be_nil # never raised, so no backtrace
  end

  it "can write the stack trace as a string or omit it" do
    ex = raised(Exception.new("boom"))
    as_string = parse(json_line(make_event(thrown: ex), Log4cr::JsonLayout.new(stacktrace_as_string: true)))
    as_string["thrown"]["extendedStackTrace"].as_s.should eq(ex.backtrace.join('\n'))
    omitted = parse(json_line(make_event(thrown: ex), Log4cr::JsonLayout.new(include_stacktrace: false)))
    omitted["thrown"]["extendedStackTrace"]?.should be_nil
    omitted["thrown"]["message"].as_s.should eq("boom")
  end

  it "adds source location, time millis and additional fields when asked" do
    layout = Log4cr::JsonLayout.new(location_info: true, include_time_millis: true,
      additional_fields: {"service" => "api", "env" => "prod"})
    json = parse(json_line(make_event, layout))
    json["source"].should eq(JSON.parse(%({"file":"foo.cr","line":42})))
    json["timeMillis"].as_i64.should eq(make_event.timestamp.to_unix_ms)
    json["instant"]?.should be_nil
    json["service"].as_s.should eq("api")
    json["env"].as_s.should eq("prod")
  end

  it "formats parameterized messages logged through a logger" do
    io = IO::Memory.new
    config = Log4cr::Configuration.new
    config.add_appender(Log4cr::OutputStreamAppender.new("Mem", io, Log4cr::JsonLayout.new))
    config.root(Log4cr::Level::INFO, ["Mem"])
    log = Log4cr::LoggerContext.new(config).get_logger("app")
    log.info("user={}", 7)
    log.error("failed", exception: Exception.new("x"))
    lines = io.to_s.lines
    lines.size.should eq(2)
    parse(lines[0])["message"].as_s.should eq("user=7")
    parse(lines[1])["thrown"]["message"].as_s.should eq("x")
  end

  it "formats timestamps as ISO 8601 or custom DateFormat when timestamp_format is set" do
    iso = parse(json_line(make_event, Log4cr::JsonLayout.new(timestamp_format: "ISO8601")))
    iso["timestamp"].as_s.should eq("2026-03-04T05:06:07.089Z")
    iso["instant"]?.should be_nil
    iso["timeMillis"]?.should be_nil

    jst_time = Time.local(2026, 3, 4, 14, 6, 7, nanosecond: 89_000_000, location: Time::Location.fixed(9 * 3600))
    jst = parse(json_line(make_event(time: jst_time), Log4cr::JsonLayout.new(timestamp_format: "iso8601")))
    jst["timestamp"].as_s.should eq("2026-03-04T14:06:07.089+09:00")

    custom = parse(json_line(make_event, Log4cr::JsonLayout.new(timestamp_format: "yyyy/MM/dd HH:mm:ss")))
    custom["timestamp"].as_s.should eq("2026/03/04 05:06:07")
  end

  it "is configured from YAML" do
    config = Log4cr::YamlConfiguration.new(<<-YAML)
      Configuration:
        Appenders:
          Console:
            name: Out
            JsonLayout:
              locationInfo: true
              stacktraceAsString: true
              timestampFormat: ISO8601
              KeyValuePair:
                - {key: service, value: api}
          File:
            name: Plain
            fileName: #{SPEC_TMP}/plain.ndjson
            JsonLayout:
      YAML
    layout = config.appender("Out").layout.as(Log4cr::JsonLayout)
    layout.location_info?.should be_true
    layout.stacktrace_as_string?.should be_true
    layout.include_stacktrace?.should be_true
    layout.timestamp_format.should eq("ISO8601")
    layout.additional_fields.should eq({"service" => "api"})
    plain = config.appender("Plain").layout.as(Log4cr::JsonLayout)
    plain.location_info?.should be_false
    plain.timestamp_format.should be_nil
    plain.additional_fields.should be_empty
  end

  it "writes valid JSON for invalid UTF-8" do
    invalid = String.new(Bytes[0x61, 0xff, 0x62])
    event = make_event(invalid, logger: invalid, thrown: Exception.new(invalid))
    line = Log4cr::JsonLayout.new(additional_fields: {"field" => invalid}).to_serializable(event)
    line.valid_encoding?.should be_true
    json = JSON.parse(line)
    json["message"].should eq("a\uFFFDb")
    json["thrown"]["message"].should eq("a\uFFFDb")
    json["field"].should eq("a\uFFFDb")
  end

  it "rejects additional fields that conflict with its own" do
    expect_raises(Log4cr::ConfigurationError, /'message'/) { Log4cr::JsonLayout.new(additional_fields: {"message" => "x"}) }
    expect_raises(Log4cr::ConfigurationError, /'source'/) { Log4cr::JsonLayout.new(location_info: true, additional_fields: {"source" => "x"}) }
    Log4cr::JsonLayout.new(additional_fields: {"source" => "x", "timestamp" => "y"})
  end
end
