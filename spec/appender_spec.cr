require "./spec_helper"

private class FailingAppender < Log4cr::Appender
  def append(event : Log4cr::LogEvent) : Nil
    raise "appender broke"
  end
end

describe Log4cr::FileAppender do
  it "creates directories and appends to the file" do
    path = File.join(SPEC_TMP, "file_#{Random.rand(1_000_000)}", "nested", "app.log")
    app = Log4cr::FileAppender.new("File", path, Log4cr::PatternLayout.new("%p %m%n"))
    app.start
    app.append(make_event("one"))
    app.stop

    app2 = Log4cr::FileAppender.new("File", path, Log4cr::PatternLayout.new("%p %m%n"))
    app2.start
    app2.append(make_event("two", level: Log4cr::Level::WARN))
    app2.stop
    File.read(path).should eq("INFO one\nWARN two\n")
  end

  it "truncates when append is false" do
    path = File.join(SPEC_TMP, "trunc.log")
    Dir.mkdir_p(SPEC_TMP)
    File.write(path, "old\n")
    app = Log4cr::FileAppender.new("File", path, append: false)
    app.start
    app.append(make_event("new"))
    app.stop
    File.read(path).should eq("new\n")
  end
end

describe Log4cr::ConsoleAppender do
  it "parses targets" do
    Log4cr::ConsoleAppender::Target.from_string("system_err").should eq(Log4cr::ConsoleAppender::Target::SystemErr)
    expect_raises(Log4cr::ConfigurationError) { Log4cr::ConsoleAppender::Target.from_string("nope") }
  end
end

describe "appender errors" do
  it "keeps logging to other appenders when one fails" do
    io = IO::Memory.new
    config = Log4cr::Configuration.new
    config.add_appender(FailingAppender.new("Bad"))
    config.add_appender(Log4cr::OutputStreamAppender.new("Mem", io))
    config.root(Log4cr::Level::INFO, ["Bad", "Mem"])
    ctx = Log4cr::LoggerContext.new(config)
    ctx.get_logger("x").info("still here")
    io.to_s.should eq("still here\n")
  end
end
