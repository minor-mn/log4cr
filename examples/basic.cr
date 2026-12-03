require "../src/log4cr"

module MyApp
  class Db
    include Log4cr::Loggable

    def query(sql)
      logger.debug("executing {}", sql)
      raise "connection lost"
    rescue ex
      logger.error("query failed: {}", sql, ex)
    end
  end
end

Log4cr.configure do |config|
  config.add_appender Log4cr::ConsoleAppender.new("Console",
    Log4cr::PatternLayout.new("%d{HH:mm:ss.SSS} [%t] %-5level %c{1} (%F:%L) - %msg%n"))
  config.root level: Log4cr::Level::INFO, appenders: ["Console"]
  config.add_logger "MyApp::Db", level: Log4cr::Level::DEBUG
end

log = Log4cr::LogManager.get_logger("main")
log.info("starting, pid={}", Process.pid)
log.debug { "not shown (root is INFO)" }
MyApp::Db.new.query("SELECT 1")
