require "./spec_helper"

private def rolling_dir
  File.join(SPEC_TMP, "rolling_#{Random.rand(1_000_000)}")
end

# Each message is 11 bytes ("msgN......" + "\n") so a 10-byte limit rolls on every event after the first.
private def write_events(appender, count)
  appender.start
  (1..count).each { |i| appender.append(make_event("msg#{i}".ljust(10, '.'))) }
  appender.stop
end

private def rolling(dir, pattern, **strategy_opts)
  Log4cr::RollingFileAppender.new("R", File.join(dir, "app.log"), File.join(dir, pattern),
    Log4cr::PatternLayout.new("%m%n"),
    policy: Log4cr::SizeBasedTriggeringPolicy.new(10_i64),
    strategy: Log4cr::DefaultRolloverStrategy.new(**strategy_opts))
end

private def content(dir, name)
  File.read(File.join(dir, name)).strip.rstrip('.')
end

describe Log4cr::FileSize do
  it "parses sizes" do
    Log4cr::FileSize.parse("1024").should eq(1024)
    Log4cr::FileSize.parse("10 KB").should eq(10 * 1024)
    Log4cr::FileSize.parse("10mb").should eq(10 * 1024 * 1024)
    Log4cr::FileSize.parse("1.5 GB").should eq((1.5 * 1024 ** 3).to_i64)
    Log4cr::FileSize.parse("2,5K").should eq(2560)
    expect_raises(Log4cr::ConfigurationError) { Log4cr::FileSize.parse("ten MB") }
  end
end

describe Log4cr::RollingFileAppender do
  it "rolls over by size with fileIndex=max (newest has the highest index)" do
    dir = rolling_dir
    write_events(rolling(dir, "app-%i.log", max: 2), 4)
    Dir.children(dir).sort.should eq(["app-1.log", "app-2.log", "app.log"])
    content(dir, "app-1.log").should eq("msg2")
    content(dir, "app-2.log").should eq("msg3")
    content(dir, "app.log").should eq("msg4")
  end

  it "rolls over by size with fileIndex=min (newest is index 1)" do
    dir = rolling_dir
    write_events(rolling(dir, "app-%i.log", max: 2, file_index: Log4cr::DefaultRolloverStrategy::FileIndex::Min), 4)
    Dir.children(dir).sort.should eq(["app-1.log", "app-2.log", "app.log"])
    content(dir, "app-1.log").should eq("msg3")
    content(dir, "app-2.log").should eq("msg2")
    content(dir, "app.log").should eq("msg4")
  end

  it "does not roll while the file is within the limit" do
    dir = rolling_dir
    appender = Log4cr::RollingFileAppender.new("R", File.join(dir, "app.log"), File.join(dir, "app-%i.log"),
      Log4cr::PatternLayout.new("%m%n"), policy: Log4cr::SizeBasedTriggeringPolicy.new("1 KB"))
    write_events(appender, 3)
    Dir.children(dir).should eq(["app.log"])
  end

  it "takes the existing file size into account when appending" do
    dir = rolling_dir
    Dir.mkdir_p(dir)
    File.write(File.join(dir, "app.log"), "old content\n")
    write_events(rolling(dir, "app-%i.log"), 1)
    content(dir, "app-1.log").should eq("old content")
    content(dir, "app.log").should eq("msg1")
  end

  it "gzips archives and expands %d" do
    dir = rolling_dir
    write_events(rolling(dir, "archive/app-%d{yyyyMMdd}-%i.log.gz"), 2)
    date = Time.local.to_s("%Y%m%d")
    archive = File.join(dir, "archive", "app-#{date}-1.log.gz")
    File.exists?(archive).should be_true
    File.exists?(archive.chomp(".gz")).should be_false
    File.open(archive) { |f| Compress::Gzip::Reader.open(f, &.gets_to_end) }.should eq("msg1......\n")
  end

  it "validates the strategy" do
    expect_raises(Log4cr::ConfigurationError) { Log4cr::DefaultRolloverStrategy.new(max: 0) }
    expect_raises(Log4cr::ConfigurationError) { Log4cr::DefaultRolloverStrategy.new(min: 3, max: 2) }
  end

  it "is configured from YAML" do
    dir = rolling_dir
    config = Log4cr::YamlConfiguration.new(<<-YAML)
      Configuration:
        Appenders:
          RollingFile:
            name: Rolling
            fileName: #{dir}/app.log
            filePattern: "#{dir}/app-%i.log"
            PatternLayout: {pattern: "%m%n"}
            Policies:
              SizeBasedTriggeringPolicy: {size: 10}
            DefaultRolloverStrategy: {max: 3, fileIndex: min}
        Loggers:
          Root: {level: info, AppenderRef: Rolling}
      YAML
    appender = config.appender("Rolling").as(Log4cr::RollingFileAppender)
    appender.policy.max_file_size.should eq(10)
    appender.strategy.max.should eq(3)
    appender.strategy.file_index.min?.should be_true

    ctx = Log4cr::LoggerContext.new(config)
    log = ctx.get_logger("x")
    log.info("first.....")
    log.info("second....")
    ctx.stop
    content(dir, "app-1.log").should eq("first")
    content(dir, "app.log").should eq("second")
  end

  it "requires a triggering policy in YAML" do
    expect_raises(Log4cr::ConfigurationError, /SizeBasedTriggeringPolicy/) do
      Log4cr::YamlConfiguration.new("Configuration: {Appenders: {RollingFile: {name: R, fileName: a.log, filePattern: a-%i.log}}}")
    end
  end

  it "keeps writing and avoids retrying every event if rollover fails" do
    dir = rolling_dir
    Dir.mkdir_p(dir)
    # Use a regular file as the archive parent directory so Dir.mkdir_p fails during rollover.
    blocker = File.join(dir, "blocker")
    File.write(blocker, "x")
    appender = Log4cr::RollingFileAppender.new("R", File.join(dir, "app.log"),
      File.join(blocker, "app-%i.log.gz"),
      Log4cr::PatternLayout.new("%m%n"),
      policy: Log4cr::SizeBasedTriggeringPolicy.new(10_i64))
    appender.start
    appender.append(make_event("msg1......"))
    appender.append(make_event("msg2")) # triggers rollover (fails), resets size counter
    appender.append(make_event("msg3")) # within 10 bytes since reset -> does not re-trigger
    appender.stop
    File.read(File.join(dir, "app.log")).should eq("msg1......\nmsg2\nmsg3\n")
  end

  it "pads the index with %0Ni" do
    dir = rolling_dir
    write_events(rolling(dir, "app-%03i.log"), 3)
    Dir.children(dir).sort.should eq(["app-001.log", "app-002.log", "app.log"])
    expect_raises(Log4cr::ConfigurationError, /%3i/) { Log4cr::FilePattern.new("app-%3i.log") }
  end

  it "gzips every archive when rollovers follow each other" do
    {Log4cr::DefaultRolloverStrategy::FileIndex::Max, Log4cr::DefaultRolloverStrategy::FileIndex::Min}.each do |file_index|
      dir = rolling_dir
      write_events(rolling(dir, "app-%i.log.gz", max: 3, file_index: file_index), 6)
      Dir.children(dir).sort.should eq(["app-1.log.gz", "app-2.log.gz", "app-3.log.gz", "app.log"])
      archives = (1..3).map { |i| File.open(File.join(dir, "app-#{i}.log.gz")) { |f| Compress::Gzip::Reader.open(f, &.gets_to_end) } }
      archives.reverse! if file_index.min?
      archives.should eq(["msg3......\n", "msg4......\n", "msg5......\n"])
    end
  end

  it "keeps the uncompressed archive when compression fails" do
    dir = rolling_dir
    Dir.mkdir_p(File.join(dir, "app-1.log.gz.tmp")) # the temporary file cannot be created
    capture_status { write_events(rolling(dir, "app-%i.log.gz"), 3) }.should contain("Compression of")
    File.read(File.join(dir, "app-1.log.gz.pending")).should eq("msg1......\n")
    File.exists?(File.join(dir, "app-2.log.gz")).should be_true
  end
end
