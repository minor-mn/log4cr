require "./spec_helper"

module SpecApp
  class Service
    include Log4cr::Loggable

    def work
      logger.info("working")
    end
  end

  module Mixin
    include Log4cr::Loggable

    def mixed
      logger.info("mixed")
    end
  end

  class MixinUser
    include Mixin
  end

  class SubService < Service
  end

  class GrandSubService < SubService
  end
end

# Installs a global configuration whose root (INFO) logs to the returned IO.
private def configure_memory(pattern = "%m%n") : IO::Memory
  io = IO::Memory.new
  Log4cr.configure do |config|
    config.add_appender(Log4cr::OutputStreamAppender.new("Mem", io, Log4cr::PatternLayout.new(pattern)))
    config.root(Log4cr::Level::INFO, ["Mem"])
  end
  io
end

describe Log4cr::LogManager do
  after_each { Log4cr::LogManager.shutdown }

  it "names loggers after types and serves Loggable" do
    io = configure_memory("%c{1} %c %m%n")
    Log4cr::LogManager.get_logger(SpecApp::Service).name.should eq("SpecApp::Service")
    SpecApp::Service.new.work
    SpecApp::Service.logger.should be(Log4cr::LogManager.get_logger("SpecApp::Service"))
    io.to_s.should eq("Service SpecApp::Service working\n")
  end

  it "refreshes Loggable loggers after shutdown" do
    first_io = configure_memory
    SpecApp::Service.new.work
    Log4cr::LogManager.shutdown

    second_io = configure_memory
    SpecApp::Service.new.work
    first_io.to_s.should eq("working\n")
    second_io.to_s.should eq("working\n")
  end

  it "gives subclasses their own Loggable logger" do
    io = configure_memory("%c %m%n")
    SpecApp::Service.logger.name.should eq("SpecApp::Service")
    SpecApp::SubService.logger.name.should eq("SpecApp::SubService")
    SpecApp::GrandSubService.logger.name.should eq("SpecApp::GrandSubService")
    SpecApp::SubService.new.work
    SpecApp::GrandSubService.new.work
    io.to_s.should eq("SpecApp::SubService working\nSpecApp::GrandSubService working\n")
  end

  it "matches VERSION to shard.yml" do
    shard_version = Libyaml.to_json_any(File.read(File.join(__DIR__, "..", "shard.yml")))["version"].as_s
    Log4cr::VERSION.should eq(shard_version)
  end

  it "uses the default configuration (ERROR) without a config file" do
    Log4cr::LogManager.shutdown
    Log4cr::LogManager.root_logger.level.should be(Log4cr::Level::ERROR)
    Log4cr::LogManager.context.configuration.should be_a(Log4cr::DefaultConfiguration)
  end

  it "gives types including a Loggable module their own logger" do
    io = configure_memory("%c %m%n")
    SpecApp::MixinUser.new.mixed
    SpecApp::Mixin.logger.name.should eq("SpecApp::Mixin")
    io.to_s.should eq("SpecApp::MixinUser mixed\n")
  end

  it "falls back to the default configuration when an appender cannot start" do
    Log4cr::LogManager.shutdown
    Dir.mkdir_p(SPEC_TMP)
    path = File.join(SPEC_TMP, "unopenable.yaml")
    File.write(path, "Configuration: {Appenders: {File: {name: F, fileName: /dev/null/app.log}}}")
    previous = ENV["LOG4CR_CONFIGURATION_FILE"]?
    ENV["LOG4CR_CONFIGURATION_FILE"] = path
    begin
      output = capture_status { Log4cr::LogManager.get_logger("x") }
      output.should contain("Unable to start the configuration")
      Log4cr::LogManager.context.configuration.should be_a(Log4cr::DefaultConfiguration)
    ensure
      ENV["LOG4CR_CONFIGURATION_FILE"] = previous
    end
  end

  it "resumes the same configuration for logging after the exit hook" do
    path = File.join(SPEC_TMP, "exit.log")
    Log4cr.configure do |config|
      config.add_appender(Log4cr::FileAppender.new("File", path, append: false, immediate_flush: false))
      config.root(Log4cr::Level::INFO, ["File"])
    end
    SpecApp::Service.new.work
    Log4cr::LogManager.stop_at_exit
    SpecApp::Service.new.work
    Log4cr::LogManager.stop_at_exit
    File.read(path).should eq("working\nworking\n")
  end
end
