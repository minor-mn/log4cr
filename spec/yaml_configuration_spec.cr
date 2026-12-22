require "./spec_helper"

describe Log4cr::YamlConfiguration do
  it "builds appenders and loggers from log4j2-style YAML" do
    path = File.join(SPEC_TMP, "yaml_#{Random.rand(1_000_000)}.log")
    yaml = <<-YAML
      Configuration:
        status: warn
        appenders:
          Console:
            name: Out
            target: SYSTEM_ERR
            PatternLayout:
              Pattern: "%-5p %c - %m%n"
          File:
            - name: File
              fileName: #{path}
              append: false
              PatternLayout: "%p %m%n"
        Loggers:
          Root:
            level: warn
            AppenderRef:
              ref: Out
          Logger:
            - name: MyApp::Db
              level: debug
              additivity: false
              AppenderRef:
                - ref: File
                  level: info
            - name: MyApp::Web
      YAML

    config = Log4cr::YamlConfiguration.new(yaml)
    out = config.appender("Out").as(Log4cr::ConsoleAppender)
    out.target.should eq(Log4cr::ConsoleAppender::Target::SystemErr)
    out.layout.as(Log4cr::PatternLayout).conversion_pattern.should eq("%-5p %c - %m%n")
    file = config.appender("File").as(Log4cr::FileAppender)
    file.append?.should be_false

    config.root_logger.level.should be(Log4cr::Level::WARN)
    db = config.logger_config?("MyApp::Db").not_nil!
    db.level.should be(Log4cr::Level::DEBUG)
    db.additive?.should be_false
    web = config.logger_config?("MyApp::Web").not_nil!
    web.explicit_level.should be_nil
    web.level.should be(Log4cr::Level::WARN)

    ctx = Log4cr::LoggerContext.new(config)
    log = ctx.get_logger("MyApp::Db::Pool")
    log.debug("skipped by ref level")
    log.info("written")
    ctx.stop
    File.read(path).should eq("INFO written\n")
  end

  it "loads from a file through Configurator" do
    Dir.mkdir_p(SPEC_TMP)
    log_path = File.join(SPEC_TMP, "configurator.log")
    yaml_path = File.join(SPEC_TMP, "log4cr.yaml")
    File.write(yaml_path, <<-YAML)
      Configuration:
        Appenders:
          File: {name: F, fileName: "#{log_path}", PatternLayout: {pattern: "%c %m%n"}}
        Loggers:
          Root: {level: info, AppenderRef: F}
      YAML
    Log4cr::Configurator.configure(yaml_path)
    Log4cr::LogManager.get_logger("cfg").info("via file")
    Log4cr::Configurator.set_level("cfg", Log4cr::Level::ERROR)
    Log4cr::LogManager.get_logger("cfg").info("hidden")
    Log4cr::LogManager.shutdown
    File.read(log_path).should eq("cfg via file\n")
  end

  it "reports errors" do
    expect_raises(Log4cr::ConfigurationError, /Configuration/) { Log4cr::YamlConfiguration.new("Foo: 1") }
    expect_raises(Log4cr::ConfigurationError, /Unknown appender type/) do
      Log4cr::YamlConfiguration.new("Configuration: {Appenders: {Socket: {name: S}}}")
    end
    expect_raises(Log4cr::ConfigurationError, /No appender named/) do
      Log4cr::YamlConfiguration.new("Configuration: {Loggers: {Root: {AppenderRef: {ref: X}}}}")
    end
    expect_raises(Log4cr::ConfigurationError, /Unknown level/) do
      Log4cr::YamlConfiguration.new("Configuration: {Loggers: {Root: {level: loud}}}")
    end
  end

  it "warns about ignored keys and property substitution" do
    output = capture_status do
      Log4cr::YamlConfiguration.new(<<-YAML)
        Configuration:
          status: warn
          Properties: {}
          Appenders:
            RollingFile:
              name: R
              fileName: "${LOGDIR}/a.log"
              filePattern: a-%i.log
              immediateFlsh: false
              Policies:
                TimeBasedTriggeringPolicy: {}
                SizeBasedTriggeringPolicy: {size: 1 MB}
        YAML
    end
    output.lines.size.should eq(4)
    output.should contain("'Properties'")
    output.should contain("'immediateFlsh'")
    output.should contain("'TimeBasedTriggeringPolicy'")
    output.should contain("${LOGDIR}/a.log")
  end

  it "reports syntax errors as configuration errors" do
    expect_raises(Log4cr::ConfigurationError, /Invalid YAML/) { Log4cr::YamlConfiguration.new("a: [") }
  end
end
