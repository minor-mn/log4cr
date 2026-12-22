require "./spec_helper"

class Unprintable
  def to_s(io : IO) : Nil
    raise "boom"
  end
end

describe Log4cr::Logger do
  it "filters by level" do
    ctx, io = memory_context(level: Log4cr::Level::INFO)
    log = ctx.get_logger("app")
    log.debug("no")
    log.info("yes")
    log.error("err")
    log.log(Log4cr::Level::OFF, "never")
    io.to_s.should eq("INFO app - yes\nERROR app - err\n")
    log.debug_enabled?.should be_false
    log.info_enabled?.should be_true
    log.enabled?(Log4cr::Level::OFF).should be_false

    log.level = Log4cr::Level::OFF
    log.enabled?(Log4cr::Level::OFF).should be_false
    log.enabled?(Log4cr::Level::FATAL).should be_false
    log.fatal("also never")
    log.log(Log4cr::Level::OFF, "still never")
    io.to_s.should eq("INFO app - yes\nERROR app - err\n")
  end

  it "evaluates blocks lazily" do
    ctx, io = memory_context(level: Log4cr::Level::INFO)
    log = ctx.get_logger("app")
    called = false
    log.debug { called = true; "x" }
    called.should be_false
    log.info { "lazy" }
    io.to_s.should eq("INFO app - lazy\n")
  end

  it "formats parameters and attaches exceptions" do
    ctx, io = memory_context("%m|%ex{short}%n")
    log = ctx.get_logger("app")
    log.info("a={} b={}", 1, :sym)
    log.error("failed {}", 7, Exception.new("boom"))
    log.warn("explicit", exception: ArgumentError.new("bad"))
    log.error(Exception.new("as object"))
    io.to_s.should eq(
      "a=1 b=sym|\n" \
      "failed 7|Exception: boom\n\n" \
      "explicit|ArgumentError: bad\n\n" \
      "as object|Exception: as object\n\n")
  end

  it "does not interpret {} without parameters" do
    ctx, io = memory_context("%m%n")
    ctx.get_logger("app").info("{} literal")
    io.to_s.should eq("{} literal\n")
  end

  it "records the caller location" do
    ctx, io = memory_context("%F:%L%n")
    ctx.get_logger("app").info("here"); line = __LINE__
    io.to_s.should eq("logger_spec.cr:#{line}\n")
  end

  it "logs at a custom level" do
    notice = Log4cr::Level.for_name("NOTICE", 350)
    ctx, io = memory_context(level: Log4cr::Level::WARN)
    log = ctx.get_logger("app")
    log.log(notice, "hidden")
    log.level = notice
    log.log(notice, "shown {}", 1)
    io.to_s.should eq("NOTICE app - shown 1\n")
  end

  it "returns the same instance for the same name" do
    ctx, _ = memory_context
    ctx.get_logger("a").should be(ctx.get_logger("a"))
  end
end

describe "logger hierarchy" do
  it "inherits the nearest configured ancestor's level ('.' and '::')" do
    ctx, io = memory_context(level: Log4cr::Level::WARN)
    ctx.configuration.add_logger("com.example", Log4cr::Level::DEBUG)
    ctx.configuration.add_logger("MyApp", Log4cr::Level::INFO)
    ctx.update_loggers

    ctx.get_logger("com.example.deep.Foo").level.should be(Log4cr::Level::DEBUG)
    ctx.get_logger("MyApp::Db::Conn").level.should be(Log4cr::Level::INFO)
    ctx.get_logger("other").level.should be(Log4cr::Level::WARN)
    ctx.get_logger("MyApp::Db::Conn").debug("x")
    ctx.get_logger("com.example.deep.Foo").debug("y")
    io.to_s.should eq("DEBUG com.example.deep.Foo - y\n")
  end

  it "propagates to parent appenders unless additivity is false" do
    root_io = IO::Memory.new
    db_io = IO::Memory.new
    config = Log4cr::Configuration.new
    config.add_appender(Log4cr::OutputStreamAppender.new("Root", root_io, Log4cr::PatternLayout.new("root:%m%n")))
    config.add_appender(Log4cr::OutputStreamAppender.new("Db", db_io, Log4cr::PatternLayout.new("db:%m%n")))
    config.root(Log4cr::Level::INFO, ["Root"])
    config.add_logger("db", Log4cr::Level::DEBUG, appenders: ["Db"])
    config.add_logger("quiet", Log4cr::Level::INFO, additive: false, appenders: ["Db"])
    ctx = Log4cr::LoggerContext.new(config)

    ctx.get_logger("db.pool").debug("d1")
    ctx.get_logger("quiet.x").info("q1")
    root_io.to_s.should eq("root:d1\n")
    db_io.to_s.should eq("db:d1\ndb:q1\n")
  end

  it "applies appender ref levels" do
    io = IO::Memory.new
    config = Log4cr::Configuration.new
    app = config.add_appender(Log4cr::OutputStreamAppender.new("Mem", io, Log4cr::PatternLayout.new("%p%n")))
    config.root(Log4cr::Level::DEBUG)
    config.root_logger.add_appender(app, Log4cr::Level::WARN)
    ctx = Log4cr::LoggerContext.new(config)
    log = ctx.get_logger("x")
    log.info("i")
    log.warn("w")
    log.error("e")
    io.to_s.should eq("WARN\nERROR\n")
  end

  it "changes levels at runtime and restores inheritance" do
    ctx, _ = memory_context(level: Log4cr::Level::INFO)
    child = ctx.get_logger("a.b.c")
    child.level.should be(Log4cr::Level::INFO)
    ctx.set_level("a", Log4cr::Level::TRACE)
    child.level.should be(Log4cr::Level::TRACE)
    child.level = Log4cr::Level::ERROR
    child.level.should be(Log4cr::Level::ERROR)
    ctx.get_logger("a.b").level.should be(Log4cr::Level::TRACE)
    child.level = nil
    child.level.should be(Log4cr::Level::TRACE)
  end

  it "logs an exception passed after a non-String message" do
    ctx, io = memory_context("%m%ex{short}")
    log = ctx.get_logger("x")
    log.error(:failed, Exception.new("one"))
    log.log(Log4cr::Level::ERROR, 42, Exception.new("two"))
    log.error(Log4cr::SimpleMessage.new("msg"), Exception.new("three"))
    io.to_s.should eq("failedException: one\n42Exception: two\nmsgException: three\n")
  end

  it "does not raise when an argument cannot be converted" do
    ctx, io = memory_context("%m%n")
    ctx.get_logger("x").info("a {} b", Unprintable.new)
    ctx.get_logger("x").info(Unprintable.new)
    io.to_s.should eq("a [!!!Unprintable=>Exception:boom!!!] b\n[!!!Unprintable=>Exception:boom!!!]\n")
  end

  it "rebinds loggers when the configuration is replaced" do
    ctx, io1 = memory_context(level: Log4cr::Level::ERROR)
    log = ctx.get_logger("app")
    log.info("before")

    io2 = IO::Memory.new
    config = Log4cr::Configuration.new
    config.add_appender(Log4cr::OutputStreamAppender.new("Mem2", io2, Log4cr::PatternLayout.new("%m%n")))
    config.root(Log4cr::Level::INFO, ["Mem2"])
    ctx.configuration = config
    log.info("after")

    io1.to_s.should eq("")
    io2.to_s.should eq("after\n")
  end
end

describe Log4cr::LoggerConfig do
  it "computes parent names" do
    Log4cr::LoggerConfig.parent_name("a.b.c").should eq("a.b")
    Log4cr::LoggerConfig.parent_name("A::B::C").should eq("A::B")
    Log4cr::LoggerConfig.parent_name("A.B::C").should eq("A.B")
    Log4cr::LoggerConfig.parent_name("A::B.C").should eq("A::B")
    Log4cr::LoggerConfig.parent_name("a").should eq("")
    Log4cr::LoggerConfig.parent_name("").should be_nil
  end
end
