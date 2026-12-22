module Log4cr
  # Finds the configuration used when the global context is first created.
  #
  # 1. The file named by the `LOG4CR_CONFIGURATION_FILE` environment variable
  # 2. `log4cr.yaml` or `log4cr.yml` in the current directory
  # 3. `DefaultConfiguration`
  #
  # If the file cannot be loaded, or its appenders cannot be started, the error
  # is reported on STDERR and the default configuration is used.
  module ConfigurationFactory
    CONFIGURATION_FILE_ENV = "LOG4CR_CONFIGURATION_FILE"
    DEFAULT_FILE_NAMES     = {"log4cr.yaml", "log4cr.yml"}

    def self.configuration : Configuration
      path = ENV[CONFIGURATION_FILE_ENV]?.presence || DEFAULT_FILE_NAMES.find { |name| File.file?(name) }
      return DefaultConfiguration.new unless path
      begin
        YamlConfiguration.from_file(path)
      rescue ex
        Log4cr.status_error("Unable to load configuration from #{path}", ex)
        DefaultConfiguration.new
      end
    end
  end
end
